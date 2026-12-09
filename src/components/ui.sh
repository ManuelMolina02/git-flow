# [MODULE TARGET: src/components/ui.sh]
# Runtime state owned by terminal/UI lifecycle.
ui_enabled=0
ui_saved_stty=''
ui_cursor_hidden=0
UI_STEP_TMPFILE=''
UI_WORDMARK_BUF=''
UI_WORDMARK_LINES=0
UI_PROGRESS_BUF=''
UI_PROGRESS_LINES=0
UI_TITLE_SUFFIX="${UI_TITLE_SUFFIX:-}"
declare -a UI_CUSTOM_STEPS=()
UI_CUSTOM_ACTIVE_INDEX=-1
UI_CUSTOM_CONTEXT=''

# Active flow step for the horizontal stepper:
# branch | select | commit | push | integrate | cleanup | done
UI_STEP=''

# Cached terminal geometry (queried once at startup, refreshed only on SIGWINCH,
# never per keypress or per step transition).
UI_TERM_ROWS=24
UI_TERM_COLS=80
UI_WIDTH=76
UI_TERM_SIZE_INITIALIZED=0

UI_RULE=''
UI_RULE_WIDTH=0
UI_KEYCAP_W=0
UI_ITEM_W=0

# 160 ASCII spaces: padding is a substring slice (locale-safe, zero loops).
UI_SPACES='                                                                                                                                                                '

# [MODULE TARGET: src/components/ui.sh]
# ---------- UI lifecycle ----------
start_ui() {
    [[ "$ui_enabled" == '1' ]] && return
    if [[ -t 0 && -z "$ui_saved_stty" ]]; then
        ui_saved_stty=$(stty -g 2>/dev/null || true)
    fi
    printf '%s' "${ALT_SCREEN_ON}${HIDE_CURSOR}"
    ui_enabled=1
    ui_cursor_hidden=1
}

cleanup_ui() {
    trap - WINCH
    if [[ -n "${UI_STEP_TMPFILE:-}" ]]; then
        rm -f -- "$UI_STEP_TMPFILE"
        UI_STEP_TMPFILE=''
    fi
    if [[ -n "${REVISE_TMPDIR:-}" && -d "$REVISE_TMPDIR" ]]; then
        rm -rf -- "$REVISE_TMPDIR"
        REVISE_TMPDIR=''
    fi
    if [[ "$ui_enabled" == '1' ]]; then
        printf '%s' "${RESET}${SYNC_END}${LINE_WRAP_ON}${SHOW_CURSOR}${ALT_SCREEN_OFF}"
        ui_enabled=0
        ui_cursor_hidden=0
    elif [[ "$ui_cursor_hidden" == '1' ]]; then
        printf '%s' "${RESET}${SYNC_END}${LINE_WRAP_ON}${SHOW_CURSOR}"
        ui_cursor_hidden=0
    fi
    if [[ -t 0 ]]; then
        if [[ -n "$ui_saved_stty" ]]; then
            stty "$ui_saved_stty" 2>/dev/null || stty echo 2>/dev/null || true
            ui_saved_stty=''
        fi
    fi
}

trap cleanup_ui EXIT
trap 'cleanup_ui; exit 130' INT TERM

# [MODULE TARGET: src/components/ui.sh]
# ---------- Layout primitives (pure Bash, zero subshells) ----------

# Display width of a plain string, independent of the active locale:
# count every byte that is not a UTF-8 continuation byte.
ui_strwidth_into() {
    local -n __ui_sw_out=$1
    local __ui_sw_str=$2
    local LC_ALL=C
    __ui_sw_str=${__ui_sw_str//[$'\x80'-$'\xbf']/}
    __ui_sw_out=${#__ui_sw_str}
}

# Truncate a plain string to a display width, ending with an ellipsis.
ui_truncate_into() {
    local -n __ui_tr_out=$1
    local __ui_tr_str=$2 __ui_tr_max=$3 __ui_tr_w=0
    ui_strwidth_into __ui_tr_w "$__ui_tr_str"
    if (( __ui_tr_w <= __ui_tr_max )); then
        __ui_tr_out=$__ui_tr_str
        return 0
    fi
    if (( __ui_tr_max <= 1 )); then
        __ui_tr_out=$ICON_ELLIPSIS
        return 0
    fi
    local LC_ALL=C __ui_tr_i __ui_tr_c __ui_tr_count=0 __ui_tr_len
    local __ui_tr_keep=$((__ui_tr_max - 1))
    __ui_tr_len=${#__ui_tr_str}
    for ((__ui_tr_i = 0; __ui_tr_i < __ui_tr_len; __ui_tr_i++)); do
        __ui_tr_c=${__ui_tr_str:__ui_tr_i:1}
        if [[ "$__ui_tr_c" != [$'\x80'-$'\xbf'] ]]; then
            (( __ui_tr_count == __ui_tr_keep )) && break
            ((__ui_tr_count++))
        fi
    done
    __ui_tr_out="${__ui_tr_str:0:__ui_tr_i}${ICON_ELLIPSIS}"
}

ui_repeat_into() {
    local -n __ui_rp_out=$1
    local __ui_rp_char=$2 __ui_rp_count=$3 __ui_rp_i
    __ui_rp_out=''
    for ((__ui_rp_i = 0; __ui_rp_i < __ui_rp_count; __ui_rp_i++)); do
        __ui_rp_out+="$__ui_rp_char"
    done
}

# Append spaces so that a string of display width $3 occupies $4 columns.
ui_pad_into() {
    local -n __ui_pd_out=$1
    local __ui_pd_n=$(( $4 - $3 ))
    (( __ui_pd_n > 0 )) || { __ui_pd_out=$2; return 0; }
    (( __ui_pd_n <= ${#UI_SPACES} )) || __ui_pd_n=${#UI_SPACES}
    __ui_pd_out="$2${UI_SPACES:0:__ui_pd_n}"
}

ui_compute_width() {
    local width=$((UI_TERM_COLS - ${#UI_GUTTER} * 2))
    (( width <= UI_MAX_WIDTH )) || width=$UI_MAX_WIDTH
    (( width >= UI_MIN_WIDTH )) || width=$UI_MIN_WIDTH
    UI_WIDTH=$width
}

# Query terminal size via `stty size` once at startup (or when passed 'force'
# after SIGWINCH). Zero subshells on subsequent calls.
ui_refresh_term_size() {
    local force="${1:-}"
    if (( UI_TERM_SIZE_INITIALIZED )) && [[ "$force" != 'force' ]]; then
        return 0
    fi
    local dimensions='' rows="${LINES:-24}" cols="${COLUMNS:-80}"
    if [[ -t 0 ]]; then
        dimensions=$(stty size 2>/dev/null) || dimensions=''
        if [[ "$dimensions" == *' '* ]]; then
            rows=${dimensions%% *}
            cols=${dimensions##* }
        fi
    fi
    [[ "$rows" =~ ^[1-9][0-9]*$ ]] || rows=24
    [[ "$cols" =~ ^[1-9][0-9]*$ ]] || cols=80
    UI_TERM_ROWS=$rows
    UI_TERM_COLS=$cols
    UI_TERM_SIZE_INITIALIZED=1
    ui_compute_width
}

# Full-width chrome divider (cached per width).
ui_rule_into() {
    local -n __ui_rl_out=$1
    local __ui_rl_w=${2:-$UI_WIDTH} __ui_rl_line=''
    if (( __ui_rl_w != UI_RULE_WIDTH )) || [[ -z "$UI_RULE" ]]; then
        ui_repeat_into __ui_rl_line "$BOX_H" "$__ui_rl_w"
        UI_RULE="${C_CHROME}${__ui_rl_line}${RESET}"
        UI_RULE_WIDTH=$__ui_rl_w
    fi
    __ui_rl_out="${UI_GUTTER}${UI_RULE}"
}

# Keycap pill: ` Enter ` on a subtle surface (or `[Enter]` under NO_COLOR).
# Optional $3 = minimum inner width (label is centered). Display width is
# published in UI_KEYCAP_W.
ui_keycap_into() {
    local -n __ui_kc_out=$1
    local __ui_kc_label=$2 __ui_kc_min=${3:-0} __ui_kc_w=0 __ui_kc_l=0 __ui_kc_r=0
    ui_strwidth_into __ui_kc_w "$__ui_kc_label"
    if (( __ui_kc_min > __ui_kc_w )); then
        __ui_kc_l=$(( (__ui_kc_min - __ui_kc_w) / 2 ))
        __ui_kc_r=$(( __ui_kc_min - __ui_kc_w - __ui_kc_l ))
        __ui_kc_w=$__ui_kc_min
    fi
    if [[ -n "$BG_KEY" ]]; then
        __ui_kc_out="${BG_KEY}${C_TEXT}${BOLD} ${UI_SPACES:0:__ui_kc_l}${__ui_kc_label}${UI_SPACES:0:__ui_kc_r} ${RESET}"
    else
        __ui_kc_out="[${UI_SPACES:0:__ui_kc_l}${__ui_kc_label}${UI_SPACES:0:__ui_kc_r}]"
    fi
    UI_KEYCAP_W=$((__ui_kc_w + 2))
}

# "key|description" -> keycap + muted description. Width in UI_ITEM_W.
ui_hint_item_into() {
    local -n __ui_hi_out=$1
    local __ui_hi_key=${2%%|*} __ui_hi_desc=${2#*|} __ui_hi_cap='' __ui_hi_w=0
    ui_keycap_into __ui_hi_cap "$__ui_hi_key"
    ui_strwidth_into __ui_hi_w "$__ui_hi_desc"
    __ui_hi_out="${__ui_hi_cap} ${C_MUTED}${__ui_hi_desc}${RESET}"
    UI_ITEM_W=$((UI_KEYCAP_W + 1 + __ui_hi_w))
}

# Pack hint items into as many lines as needed for UI_WIDTH.
# Items: "key|desc" or "@Label" (an accented leading label).
# $1 = output buffer (appended), $2 = output line counter (incremented).
ui_hint_bar_into() {
    local -n __ui_hb_buf=$1
    local -n __ui_hb_lines=$2
    shift 2
    local __ui_hb_item __ui_hb_piece='' __ui_hb_line='' __ui_hb_used=0 __ui_hb_w=0 __ui_hb_sep=2

    for __ui_hb_item in "$@"; do
        if [[ "$__ui_hb_item" == @* ]]; then
            __ui_hb_piece="${C_ACCENT}${BOLD}${__ui_hb_item#@}${RESET}"
            ui_strwidth_into __ui_hb_w "${__ui_hb_item#@}"
        else
            ui_hint_item_into __ui_hb_piece "$__ui_hb_item"
            __ui_hb_w=$UI_ITEM_W
        fi

        if (( __ui_hb_used > 0 && __ui_hb_used + __ui_hb_sep + __ui_hb_w > UI_WIDTH )); then
            __ui_hb_buf+="${UI_GUTTER}${__ui_hb_line}${CLEAR_EOL}"$'\n'
            ((__ui_hb_lines++))
            __ui_hb_line=''
            __ui_hb_used=0
        fi

        if (( __ui_hb_used > 0 )); then
            __ui_hb_line+="${UI_SPACES:0:__ui_hb_sep}"
            __ui_hb_used=$((__ui_hb_used + __ui_hb_sep))
        fi
        __ui_hb_line+="$__ui_hb_piece"
        __ui_hb_used=$((__ui_hb_used + __ui_hb_w))
    done

    if (( __ui_hb_used > 0 )); then
        __ui_hb_buf+="${UI_GUTTER}${__ui_hb_line}${CLEAR_EOL}"$'\n'
        ((__ui_hb_lines++))
    fi
}

# ---------- Rounded boxes ----------
# Total box width (corners included) = $2. Titles are pre-styled strings with
# their display width passed explicitly so ANSI never skews alignment.

# $1 out, $2 box width, $3 title (styled), $4 title width, $5 right (styled), $6 right width
ui_box_top_into() {
    local -n __ui_bt_out=$1
    local __ui_bt_bw=$2 __ui_bt_title=${3:-} __ui_bt_tw=${4:-0}
    local __ui_bt_right=${5:-} __ui_bt_rw=${6:-0}
    local __ui_bt_inner=$((__ui_bt_bw - 2)) __ui_bt_fill=0 __ui_bt_seg='' __ui_bt_line=''

    if [[ -z "$__ui_bt_title" ]]; then
        ui_repeat_into __ui_bt_seg "$BOX_H" "$__ui_bt_inner"
        __ui_bt_out="${UI_GUTTER}${C_CHROME}${BOX_TL}${__ui_bt_seg}${BOX_TR}${RESET}"
        return 0
    fi

    __ui_bt_fill=$((__ui_bt_inner - 3 - __ui_bt_tw))
    if [[ -n "$__ui_bt_right" ]]; then
        if (( __ui_bt_fill - __ui_bt_rw - 3 >= 1 )); then
            __ui_bt_fill=$((__ui_bt_fill - __ui_bt_rw - 3))
        else
            __ui_bt_right=''
        fi
    fi
    (( __ui_bt_fill >= 0 )) || __ui_bt_fill=0

    ui_repeat_into __ui_bt_seg "$BOX_H" "$__ui_bt_fill"
    __ui_bt_line="${UI_GUTTER}${C_CHROME}${BOX_TL}${BOX_H}${RESET} ${__ui_bt_title} ${C_CHROME}${__ui_bt_seg}${RESET}"
    if [[ -n "$__ui_bt_right" ]]; then
        __ui_bt_line+=" ${__ui_bt_right} ${C_CHROME}${BOX_H}${RESET}"
    fi
    __ui_bt_line+="${C_CHROME}${BOX_TR}${RESET}"
    __ui_bt_out=$__ui_bt_line
}

# $1 out, $2 box width, $3 content (styled), $4 content width
ui_box_row_into() {
    local -n __ui_br_out=$1
    local __ui_br_bw=$2 __ui_br_content=${3:-} __ui_br_cw=${4:-0}
    local __ui_br_padded=''
    ui_pad_into __ui_br_padded "$__ui_br_content" "$__ui_br_cw" $((__ui_br_bw - 4))
    __ui_br_out="${UI_GUTTER}${C_CHROME}${BOX_V}${RESET} ${__ui_br_padded} ${C_CHROME}${BOX_V}${RESET}"
}

# $1 out, $2 box width, $3 inline label (styled, optional), $4 label width
ui_box_bottom_into() {
    local -n __ui_bb_out=$1
    local __ui_bb_bw=$2 __ui_bb_label=${3:-} __ui_bb_lw=${4:-0}
    local __ui_bb_inner=$((__ui_bb_bw - 2)) __ui_bb_seg='' __ui_bb_fill=0

    if [[ -z "$__ui_bb_label" ]] || (( __ui_bb_lw + 4 > __ui_bb_inner )); then
        ui_repeat_into __ui_bb_seg "$BOX_H" "$__ui_bb_inner"
        __ui_bb_out="${UI_GUTTER}${C_CHROME}${BOX_BL}${__ui_bb_seg}${BOX_BR}${RESET}"
        return 0
    fi

    __ui_bb_fill=$((__ui_bb_inner - 3 - __ui_bb_lw))
    ui_repeat_into __ui_bb_seg "$BOX_H" "$__ui_bb_fill"
    __ui_bb_out="${UI_GUTTER}${C_CHROME}${BOX_BL}${BOX_H}${RESET} ${__ui_bb_label} ${C_CHROME}${__ui_bb_seg}${BOX_BR}${RESET}"
}

ui_status_color_into() {
    local -n __ui_sc_out=$1
    case "$2" in
        A) __ui_sc_out=$C_ADDED ;;
        M) __ui_sc_out=$C_MODIFIED ;;
        D) __ui_sc_out=$C_DELETED ;;
        R) __ui_sc_out=$C_RENAMED ;;
        C) __ui_sc_out=$C_COPIED ;;
        '?') __ui_sc_out=$C_UNTRACKED ;;
        *) __ui_sc_out=$C_TEXT ;;
    esac
}

# [MODULE TARGET: src/components/ui.sh]
# ---------- Header: wordmark + repo/branch pill ----------
ui_build_wordmark() {
    local left left_w right='' right_w=0 gap w=0 repo branch warn_line=''

    left="${C_ACCENT}${BOLD}${ICON_BRAND}${RESET} ${BOLD}${C_TEXT}GIT${C_ACCENT}FLOW${RESET}"
    left_w=9
    if [[ -n "${UI_TITLE_SUFFIX:-}" ]]; then
        local _suf_w=0
        left+=" ${C_CHROME}·${RESET} ${BOLD}${C_ACCENT_SOFT}${UI_TITLE_SUFFIX}${RESET}"
        ui_strwidth_into _suf_w "$UI_TITLE_SUFFIX"
        left_w=$((left_w + 3 + _suf_w))
    fi
    if [[ -n "$GITFLOW_VERSION" ]]; then
        left+="  ${C_CHROME}v${GITFLOW_VERSION}${RESET}"
        left_w=$((left_w + 3 + ${#GITFLOW_VERSION}))
    fi

    repo=${PWD##*/}
    branch=${FLOW_WORK_BRANCH:-${FLOW_ORIGIN_BRANCH:-}}

    if [[ -n "$repo" ]]; then
        ui_truncate_into repo "$repo" 28
        ui_strwidth_into w "$repo"
        right="${C_MUTED}${repo}${RESET}"
        right_w=$w
    fi
    if [[ -n "$branch" ]]; then
        ui_truncate_into branch "$branch" 36
        ui_strwidth_into w "$branch"
        if [[ -n "$right" ]]; then
            right+=" ${C_CHROME}/${RESET} "
            right_w=$((right_w + 3))
        fi
        right+="${C_ACCENT_SOFT}${branch}${RESET}"
        right_w=$((right_w + w))
    fi

    gap=$((UI_WIDTH - left_w - right_w))
    if (( gap < 3 )); then
        right=''
        gap=0
    fi

    UI_WORDMARK_BUF="${CLEAR_EOL}"$'\n'
    UI_WORDMARK_BUF+="${UI_GUTTER}${left}${UI_SPACES:0:gap}${right}${CLEAR_EOL}"$'\n'
    UI_WORDMARK_LINES=2

    if (( ${FLOW_GUARD_BROKEN:-0} > 0 )); then
        printf -v warn_line '%s%s%s%s %s%d broken import(s) in %d module(s) — run '\''gitflow revise'\''%s%s\n' \
            "$UI_GUTTER" "$C_WARN" "$ICON_WARN" "$RESET" "$C_WARN" \
            "$FLOW_GUARD_BROKEN" "${FLOW_GUARD_MODULES:-0}" "$RESET" "$CLEAR_EOL"
        UI_WORDMARK_BUF+="$warn_line"
        ((UI_WORDMARK_LINES++))
    fi
}

# [MODULE TARGET: src/components/ui.sh]
# ---------- Feedback lines ----------
print_ok() {
    printf '%s%s%s%s %s\n' "$UI_GUTTER" "$C_SUCCESS" "$ICON_OK" "$RESET" "$1"
}

print_warn() {
    printf '%s%s%s %s%s\n' "$UI_GUTTER" "$C_WARN" "$ICON_WARN" "$1" "$RESET"
}

print_error() {
    printf '%s%s%s %s%s\n' "$UI_GUTTER" "$C_ERROR" "$ICON_ERR" "$1" "$RESET" >&2
}

# Section title + optional muted subtitle, followed by a chrome divider.
ui_render_section() {
    local title=$1 subtitle=${2:-} rule='' buf=''
    ui_rule_into rule
    buf="${UI_GUTTER}${BOLD}${C_TEXT}${title}${RESET}"
    [[ -z "$subtitle" ]] || buf+="  ${C_MUTED}${subtitle}${RESET}"
    buf+=$'\n'"${rule}"$'\n'
    printf '%s' "$buf"
}

# Aligned menu entry: centered keycap + description.
ui_render_menu_item() {
    local key=$1 desc=$2 cap=''
    ui_keycap_into cap "$key" 5
    printf '%s  %s  %s\n' "$UI_GUTTER" "$cap" "$desc"
}

# Styled question prompt. $1 = variable name, $2 = label, $3 = optional hint.
# Typed input is echoed in the accent color; default IFS trimming is kept.
ui_prompt() {
    local __ui_pr_prompt="${UI_GUTTER}${C_ACCENT}${BOLD}${ICON_PROMPT}${RESET} ${BOLD}${C_TEXT}$2${RESET}"
    local __ui_pr_rc=0
    [[ -z "${3:-}" ]] || __ui_pr_prompt+=" ${C_MUTED}$3${RESET}"
    __ui_pr_prompt+=" ${C_ACCENT_SOFT}"
    read -rp "$__ui_pr_prompt" "$1" || __ui_pr_rc=$?
    printf '%s' "$RESET"
    return "$__ui_pr_rc"
}

# Menu choice prompt (accent pointer).
ui_choice_prompt() {
    local __ui_cp_rc=0
    read -rp "${UI_GUTTER}${C_ACCENT}${BOLD}${ICON_POINTER}${RESET} ${C_ACCENT_SOFT}" "$1" || __ui_cp_rc=$?
    printf '%s' "$RESET"
    return "$__ui_cp_rc"
}

# Clean step transition: replace stale intermediate prompts with a single
# unified GitFlow header + horizontal stepper.
ui_render_step_header() {
    local buf=''
    ui_refresh_term_size
    ui_build_wordmark
    ui_build_progress
    if [[ -t 1 ]]; then
        buf+="${SYNC_START}${CLEAR_SCREEN}"
    fi
    buf+="${UI_WORDMARK_BUF}"
    if [[ -n "$UI_PROGRESS_BUF" ]]; then
        buf+="${UI_PROGRESS_BUF}"
    else
        buf+="${CLEAR_EOL}"$'\n'
    fi
    if [[ -t 1 ]]; then
        buf+="${SYNC_END}"
    fi
    printf '%s' "$buf"
}

# Elapsed time since a ${EPOCHREALTIME} digits snapshot ("" when unsupported).
ui_elapsed_into() {
    local -n __ui_el_out=$1
    local __ui_el_start=$2 __ui_el_now __ui_el_us
    __ui_el_out=''
    [[ -n "$__ui_el_start" && -n "${EPOCHREALTIME:-}" ]] || return 0
    __ui_el_now=${EPOCHREALTIME//[!0-9]/}
    __ui_el_us=$((10#$__ui_el_now - 10#$__ui_el_start))
    (( __ui_el_us >= 0 )) || return 0
    if (( __ui_el_us < 1000000 )); then
        __ui_el_out="$((__ui_el_us / 1000))ms"
    else
        __ui_el_out="$((__ui_el_us / 1000000)).$(( (__ui_el_us % 1000000) / 100000 ))s"
    fi
}

# Run a Git command cleanly: suppress verbose success output (unless
# GITFLOW_VERBOSE=1), show crisp loading/completion feedback with elapsed
# timing, and print raw output inside a subtle chrome rail only on failure.
run_git_step() {
    local loading_msg="$1"
    local success_msg="$2"
    shift 2

    local output_file rc=0 started='' elapsed='' line='' finish_buf=''
    output_file=$(mktemp "${TMPDIR:-/tmp}/gitflow-step.XXXXXX" 2>/dev/null) || {
        "$@"
        return $?
    }
    UI_STEP_TMPFILE="$output_file"

    [[ -z "${EPOCHREALTIME:-}" ]] || started=${EPOCHREALTIME//[!0-9]/}

    if [[ -t 1 && -n "$loading_msg" ]]; then
        ui_cursor_hidden=1
        printf '%s%s%s%s%s%s %s%s%s%s' "$SYNC_START" "$HIDE_CURSOR" "$UI_GUTTER" \
            "$C_ACCENT" "$ICON_SPINNER" "$RESET" "$C_SUBTLE" "$loading_msg" "$RESET" "$SYNC_END"
    fi

    "$@" >"$output_file" 2>&1 || rc=$?

    if [[ -t 1 && -n "$loading_msg" ]]; then
        finish_buf="${SYNC_START}"$'\r'"${CLEAR_EOL}"
        if (( rc == 0 )) && [[ -n "$success_msg" && "${GITFLOW_VERBOSE:-0}" != '1' ]]; then
            ui_elapsed_into elapsed "$started"
            if [[ -n "$elapsed" ]]; then
                finish_buf+="${UI_GUTTER}${C_SUCCESS}${ICON_OK}${RESET} ${success_msg}  ${C_CHROME}${elapsed}${RESET}"$'\n'
            else
                finish_buf+="${UI_GUTTER}${C_SUCCESS}${ICON_OK}${RESET} ${success_msg}"$'\n'
            fi
            finish_buf+="${SHOW_CURSOR}${SYNC_END}"
            printf '%s' "$finish_buf"
            ui_cursor_hidden=0
            rm -f -- "$output_file"
            UI_STEP_TMPFILE=''
            return 0
        fi
        printf '%s%s%s' "$finish_buf" "$SHOW_CURSOR" "$SYNC_END"
        ui_cursor_hidden=0
    fi

    if (( rc == 0 )); then
        if [[ "${GITFLOW_VERBOSE:-0}" == '1' && -s "$output_file" ]]; then
            cat "$output_file"
        fi
        if [[ -n "$success_msg" ]]; then
            ui_elapsed_into elapsed "$started"
            if [[ -n "$elapsed" ]]; then
                printf '%s%s%s%s %s  %s%s%s\n' "$UI_GUTTER" "$C_SUCCESS" "$ICON_OK" "$RESET" \
                    "$success_msg" "$C_CHROME" "$elapsed" "$RESET"
            else
                print_ok "$success_msg"
            fi
        fi
    else
        if [[ -s "$output_file" ]]; then
            {
                while IFS= read -r line || [[ -n "$line" ]]; do
                    printf '%s%s%s%s %s%s%s\n' "$UI_GUTTER" "$C_CHROME" "$BOX_V" "$RESET" "$C_MUTED" "$line" "$RESET"
                done < "$output_file"
            } >&2
        fi
    fi

    rm -f -- "$output_file"
    UI_STEP_TMPFILE=''
    return "$rc"
}

# $1 = array of selected paths, $2 = max visible rows, $3 = optional array of
# status labels aligned with $1.
ui_render_selected_files_summary() {
    local -n selected_list=$1
    local max_visible="${2:-5}" labels_name="${3:-}"
    local total=${#selected_list[@]} i shown remaining path dir base label color buf=''

    if [[ -n "$labels_name" ]]; then
        local -n selected_labels="$labels_name"
    fi

    buf+="${UI_GUTTER}${BOLD}${C_ACCENT}${total}${RESET}${BOLD}${C_TEXT} file(s) selected:${RESET}"$'\n'

    shown=$total
    (( shown > max_visible )) && shown=$max_visible

    for ((i = 0; i < shown; i++)); do
        path="${selected_list[$i]}"
        if [[ "$path" == */* ]]; then
            dir="${path%/*}/"
            base="${path##*/}"
        else
            dir=''
            base="$path"
        fi
        if [[ -n "$labels_name" ]]; then
            label="${selected_labels[$i]:-M}"
        else
            label="$ICON_BULLET"
        fi
        ui_status_color_into color "$label"
        buf+="${UI_GUTTER}  ${color}${BOLD}${label}${RESET}  ${C_MUTED}${dir}${RESET}${C_TEXT}${base}${RESET}"$'\n'
    done

    if (( total > max_visible )); then
        remaining=$((total - max_visible))
        buf+="${UI_GUTTER}  ${C_MUTED}${ICON_ELLIPSIS} and ${remaining} more file(s)${RESET}"$'\n'
    fi
    printf '%s' "$buf"
}

# Recompute the viewport on every frame using cached terminal rows (zero stty
# subshells per keypress). Callers may pass explicit rows as $5.
ui_selector_viewport() {
    local -n offset=$1
    local cursor=$2 count=$3 reserved=$4
    local rows="${5:-${LINES:-24}}"
    [[ "$rows" =~ ^[1-9][0-9]*$ ]] || rows=24
    ui_row_end=$'\n'
    (( rows != 1 )) || ui_row_end=$'\r'
    ui_viewport_compact=0
    if (( rows <= reserved + 1 )); then
        ui_viewport_compact=1
        reserved=1
    fi
    ui_viewport_size=$((rows - reserved))
    (( ui_viewport_size > 0 )) || ui_viewport_size=1
    (( offset <= cursor )) || offset=$cursor
    (( cursor < offset + ui_viewport_size )) || offset=$((cursor - ui_viewport_size + 1))
    (( offset + ui_viewport_size <= count )) || offset=$((count - ui_viewport_size))
    (( offset >= 0 )) || offset=0
    ui_viewport_end=$((offset + ui_viewport_size))
    (( ui_viewport_end <= count )) || ui_viewport_end=$count
    return 0
}

# [MODULE TARGET: src/components/ui.sh]
# ---------- Horizontal stepper + active context ----------
ui_build_progress() {
    local -a steps=(Branch Select Commit Push)
    local -a pieces=() piece_widths=()
    local active=-1 with_merge=0 i n name conn conn_w=3 total=0 line='' rule=''
    local w=0 a='' b='' detail='' used=0 sep_w=5

    UI_PROGRESS_BUF=''
    UI_PROGRESS_LINES=0

    if (( ${#UI_CUSTOM_STEPS[@]} > 0 )); then
        steps=("${UI_CUSTOM_STEPS[@]}")
        active=$UI_CUSTOM_ACTIVE_INDEX
    else
        [[ -n "$UI_STEP" ]] || return 0

        if [[ "${FLOW_MERGE_DONE:-0}" == 1 || -n "${FLOW_CLEANUP:-}" ]]; then
            with_merge=1
        fi
        case "$UI_STEP" in
            branch) active=0 ;;
            select) active=1 ;;
            commit) active=2 ;;
            push) active=3 ;;
            integrate) active=4; with_merge=1 ;;
            cleanup) active=5; with_merge=1 ;;
        esac
        (( with_merge )) && steps+=(Integrate Cleanup)
    fi
    n=${#steps[@]}
    (( active >= 0 )) || active=$n

    # Pick connector length that fits the content width.
    for name in "${steps[@]}"; do
        total=$((total + ${#name} + 2))
    done
    if (( total + (n - 1) * 5 > UI_WIDTH )); then
        conn_w=1
    fi
    ui_repeat_into conn "$BOX_H" "$conn_w"

    for ((i = 0; i < n; i++)); do
        name=${steps[$i]}
        if (( i > 0 )); then
            if (( i <= active )); then
                line+=" ${C_ACCENT_DEEP}${conn}${RESET} "
            else
                line+=" ${C_FAINT}${conn}${RESET} "
            fi
        fi
        if (( i < active )); then
            line+="${C_SUCCESS}${ICON_STEP_DONE}${RESET} ${C_SUBTLE}${name}${RESET}"
        elif (( i == active )); then
            line+="${C_ACCENT}${BOLD}${ICON_STEP_ACTIVE}${RESET} ${BOLD}${C_TEXT}${name}${RESET}"
        else
            line+="${C_FAINT}${ICON_STEP_TODO}${RESET} ${C_MUTED}${name}${RESET}"
        fi
    done
    UI_PROGRESS_BUF+="${UI_GUTTER}${line}${CLEAR_EOL}"$'\n'
    ((UI_PROGRESS_LINES++))

    if (( ${#UI_CUSTOM_STEPS[@]} > 0 )); then
        if [[ -n "${UI_CUSTOM_CONTEXT:-}" ]]; then
            UI_PROGRESS_BUF+="${UI_GUTTER}${UI_CUSTOM_CONTEXT}${CLEAR_EOL}"$'\n'
            ((UI_PROGRESS_LINES++))
        fi
    else
    # ----- Single concise context line -----
    if [[ -n "${FLOW_ORIGIN_BRANCH:-}" && -n "${FLOW_WORK_BRANCH:-}" &&
          "$FLOW_ORIGIN_BRANCH" != "$FLOW_WORK_BRANCH" ]]; then
        ui_truncate_into a "$FLOW_ORIGIN_BRANCH" 24
        ui_truncate_into b "$FLOW_WORK_BRANCH" 28
        ui_strwidth_into w "$a $ICON_ARROW $b"
        pieces+=("${C_SUBTLE}${a}${RESET} ${C_MUTED}${ICON_ARROW}${RESET} ${C_ACCENT_SOFT}${b}${RESET}")
        piece_widths+=("$w")
    fi

    if [[ -n "${FLOW_SELECTED_COUNT:-}" ]]; then
        if [[ "$FLOW_SELECTED_COUNT" == 1 ]]; then a='file'; else a='files'; fi
        pieces+=("${C_TEXT}${FLOW_SELECTED_COUNT}${RESET} ${C_MUTED}${a}${RESET}")
        piece_widths+=($(( ${#FLOW_SELECTED_COUNT} + 1 + ${#a} )))
    fi

    if [[ -n "${FLOW_COMMIT_HASH:-}" || -n "${FLOW_COMMIT_MESSAGE:-}" ]]; then
        detail=''
        w=0
        if [[ -n "${FLOW_COMMIT_HASH:-}" ]]; then
            detail="${C_ACCENT_SOFT}${FLOW_COMMIT_HASH}${RESET}"
            w=${#FLOW_COMMIT_HASH}
        fi
        if [[ -n "${FLOW_COMMIT_MESSAGE:-}" ]]; then
            ui_truncate_into a "$FLOW_COMMIT_MESSAGE" 44
            ui_strwidth_into used "$a"
            [[ -z "$detail" ]] || { detail+=' '; ((w++)); }
            detail+="${C_TEXT}\"${a}\"${RESET}"
            w=$((w + used + 2))
        fi
        pieces+=("$detail")
        piece_widths+=("$w")
    fi

    if [[ -n "${FLOW_PUSH_TARGET:-}" ]]; then
        ui_strwidth_into w "$FLOW_PUSH_TARGET"
        pieces+=("${C_MUTED}${ICON_ARROW}${RESET} ${C_SUBTLE}${FLOW_PUSH_TARGET}${RESET}")
        piece_widths+=($((w + 2)))
    fi

    if [[ -n "${FLOW_TARGET_BRANCH:-}" ]] && (( with_merge )); then
        ui_truncate_into a "$FLOW_TARGET_BRANCH" 28
        ui_strwidth_into w "$a"
        if [[ "${FLOW_MERGE_PUSH_DONE:-0}" == 1 ]]; then
            pieces+=("${C_MUTED}merged into${RESET} ${C_ACCENT_SOFT}${a}${RESET}")
            piece_widths+=($((w + 12)))
        else
            pieces+=("${C_MUTED}into${RESET} ${C_ACCENT_SOFT}${a}${RESET}")
            piece_widths+=($((w + 5)))
        fi
    elif [[ "${FLOW_SYNC_DONE:-0}" == 1 && -n "${FLOW_TARGET_BRANCH:-}" ]]; then
        ui_truncate_into a "$FLOW_TARGET_BRANCH" 28
        ui_strwidth_into w "$a"
        pieces+=("${C_MUTED}synced${RESET} ${C_SUBTLE}${a}${RESET}")
        piece_widths+=($((w + 7)))
    fi

    if [[ "${FLOW_LOCAL_BRANCH_DELETED:-0}" == 1 || "${FLOW_REMOTE_BRANCH_DELETED:-0}" == 1 ]]; then
        if [[ "${FLOW_LOCAL_BRANCH_DELETED:-0}" == 1 && "${FLOW_REMOTE_BRANCH_DELETED:-0}" == 1 ]]; then
            detail='local + remote deleted'
        elif [[ "${FLOW_LOCAL_BRANCH_DELETED:-0}" == 1 ]]; then
            detail='local branch deleted'
        else
            detail='remote branch deleted'
        fi
        pieces+=("${C_MUTED}${detail}${RESET}")
        piece_widths+=("${#detail}")
    fi

    if (( ${#pieces[@]} > 0 )); then
        line=''
        used=0
        for i in "${!pieces[@]}"; do
            w=${piece_widths[$i]}
            if (( used > 0 )); then
                (( used + sep_w + w <= UI_WIDTH )) || break
                line+="  ${C_CHROME}·${RESET}  "
                used=$((used + sep_w))
            fi
            line+="${pieces[$i]}"
            used=$((used + w))
        done
        UI_PROGRESS_BUF+="${UI_GUTTER}${line}${CLEAR_EOL}"$'\n'
        ((UI_PROGRESS_LINES++))
    fi
    fi

    ui_rule_into rule
    UI_PROGRESS_BUF+="${rule}${CLEAR_EOL}"$'\n'
    UI_PROGRESS_BUF+="${CLEAR_EOL}"$'\n'
    UI_PROGRESS_LINES=$((UI_PROGRESS_LINES + 2))
}

# [MODULE TARGET: src/components/ui.sh]
# ---------- Final summary card ----------
# $1 = optional flow return code (styles the card title).
ui_render_final_summary() {
    local rc="${1:-0}"
    local branch='' commit='' integration='' synchronization='' action='' cleanup=''
    local buf='' line='' title='' title_w=0 icon_color box_w inner label_w=14 value_max
    local -a labels=() values=()
    local i w=0 max_w=0 value

    if [[ -n "${FLOW_ORIGIN_BRANCH:-}" && -n "${FLOW_WORK_BRANCH:-}" ]]; then
        if [[ "$FLOW_ORIGIN_BRANCH" == "$FLOW_WORK_BRANCH" ]]; then
            branch="$FLOW_WORK_BRANCH"
        else
            branch="$FLOW_ORIGIN_BRANCH → $FLOW_WORK_BRANCH"
        fi
    elif [[ -n "${FLOW_WORK_BRANCH:-}" ]]; then
        branch=$FLOW_WORK_BRANCH
    elif [[ -n "${FLOW_ORIGIN_BRANCH:-}" ]]; then
        branch=$FLOW_ORIGIN_BRANCH
    fi

    if [[ -n "${FLOW_COMMIT_MESSAGE:-}" && -n "${FLOW_COMMIT_HASH:-}" ]]; then
        commit="$FLOW_COMMIT_MESSAGE ($FLOW_COMMIT_HASH)"
    elif [[ -n "${FLOW_COMMIT_HASH:-}" ]]; then
        commit=$FLOW_COMMIT_HASH
    elif [[ "${FLOW_COMMIT_CREATED:-0}" == 1 ]]; then
        commit="${FLOW_COMMIT_MESSAGE:-Local commit created} (hash unavailable)"
    fi

    if [[ "${FLOW_MERGE_PUSH_DONE:-}" == '1' ]]; then
        integration='merged and pushed'
    elif [[ "${FLOW_MERGE_DONE:-}" == '1' ]]; then
        integration='merged locally'
    fi
    if [[ -n "$integration" && -n "${FLOW_TARGET_BRANCH:-}" ]]; then
        integration="$integration → $FLOW_TARGET_BRANCH"
    fi

    if [[ "${FLOW_SYNC_DONE:-}" == '1' && -n "${FLOW_TARGET_BRANCH:-}" ]]; then
        synchronization=$FLOW_TARGET_BRANCH
    fi

    case "${FLOW_FINAL_ACTION:-}" in
        stay)
            action='stayed on current branch'
        ;;
        return_origin)
            action="returned to ${FLOW_TARGET_BRANCH:-$FLOW_ORIGIN_BRANCH}"
        ;;
        switch_branch)
            action="switched to ${FLOW_TARGET_BRANCH:-$FLOW_FINAL_BRANCH}"
        ;;
    esac

    if [[ "${FLOW_LOCAL_BRANCH_DELETED:-}" == '1' && "${FLOW_REMOTE_BRANCH_DELETED:-}" == '1' ]]; then
        cleanup='local and remote branches deleted'
    elif [[ "${FLOW_LOCAL_BRANCH_DELETED:-}" == '1' ]]; then
        cleanup='local branch deleted'
    elif [[ "${FLOW_REMOTE_BRANCH_DELETED:-}" == '1' ]]; then
        cleanup='remote branch deleted'
    elif [[ -n "${FLOW_CLEANUP:-}" ]]; then
        cleanup=$FLOW_CLEANUP
    fi

    [[ -z "$branch" ]] || { labels+=('Branch'); values+=("$branch"); }
    [[ -z "$commit" ]] || { labels+=('Commit'); values+=("$commit"); }
    [[ -z "${FLOW_PUSH_TARGET:-}" ]] || { labels+=('Push'); values+=("$FLOW_PUSH_TARGET"); }
    [[ -z "$integration" ]] || { labels+=('Integration'); values+=("$integration"); }
    [[ -z "$synchronization" ]] || { labels+=('Synchronized'); values+=("$synchronization"); }
    [[ -z "$cleanup" ]] || { labels+=('Cleanup'); values+=("$cleanup"); }
    [[ -z "$action" ]] || { labels+=('Action'); values+=("$action"); }

    ui_refresh_term_size

    for value in "${values[@]}"; do
        ui_strwidth_into w "$value"
        (( w > max_w )) && max_w=$w
    done

    # Card hugs its content (min 48 columns) but never exceeds the content width.
    box_w=$((max_w + label_w + 6))
    (( box_w >= 48 )) || box_w=48
    (( box_w <= UI_WIDTH )) || box_w=$UI_WIDTH
    inner=$((box_w - 4))
    value_max=$((inner - label_w - 2))
    (( value_max >= 8 )) || value_max=8

    if (( rc == 0 )); then
        icon_color=$C_SUCCESS
        title="${icon_color}${ICON_OK}${RESET} ${BOLD}${C_TEXT}GitFlow Summary${RESET}"
    else
        icon_color=$C_WARN
        title="${icon_color}${ICON_WARN}${RESET} ${BOLD}${C_TEXT}GitFlow Summary${RESET}"
    fi
    title_w=17

    buf+=$'\n'
    ui_box_top_into line "$box_w" "$title" "$title_w"
    buf+="${line}"$'\n'

    for i in "${!labels[@]}"; do
        ui_truncate_into value "${values[$i]}" "$value_max"
        ui_strwidth_into w "$value"
        ui_pad_into line "${C_MUTED}${labels[$i]}${RESET}" "${#labels[$i]}" "$label_w"
        ui_box_row_into line "$box_w" " ${line} ${C_TEXT}${value}${RESET}" $((1 + label_w + 1 + w))
        buf+="${line}"$'\n'
    done

    ui_box_bottom_into line "$box_w"
    buf+="${line}"$'\n'
    printf '%s' "$buf"
}

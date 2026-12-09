# [MODULE TARGET: src/main/revise/tui.sh]
# Zero-flicker interactive AST triage, preview, and safe mutation TUI.

revise_cursor=0
revise_offset=0
revise_jump_first_item=0
revise_mode='normal'
revise_filter='all'
revise_search=''
revise_notice=''
revise_help_visible=0
revise_rendered_once=0
revise_term_resized=0
revise_term_rows=24
revise_view_row=0
revise_status_row=0
revise_list_start_row=1
revise_footer_row=0
revise_visible_item_count=0
revise_hint_cache_width=0
revise_hint_normal=''
revise_hint_filter=''

revise_refresh_term_size() {
    ui_refresh_term_size "${1:-}"
    revise_term_rows=$UI_TERM_ROWS
    revise_term_resized=0
}

revise_view_is_filtered() {
    [[ "$revise_filter" != 'all' || -n "$revise_search" ]]
}

revise_item_matches_view() {
    local idx="$1"
    local badge="${revise_badges[$idx]}"
    local state="${revise_states[$idx]}"
    local file="${revise_files[$idx]}"
    local symbol="${revise_symbols[$idx]}"
    local meta="${revise_meta[$idx]}"
    local detail="${revise_details[$idx]}"
    local q_lower hay_lower

    case "$revise_filter" in
        R|B|D)
            [[ "$badge" == "$revise_filter" ]] || return 1
            ;;
        imports)
            [[ "$badge" == 'R' || "$badge" == 'B' ]] || return 1
            ;;
        pending)
            [[ "$state" == 'pending' ]] || return 1
            ;;
    esac

    if [[ -n "$revise_search" ]]; then
        q_lower="${revise_search,,}"
        hay_lower="${file,,} ${symbol,,} ${meta,,} ${detail,,}"
        [[ "$hay_lower" == *"$q_lower"* ]] || return 1
    fi

    return 0
}

revise_compute_visible_count() {
    local i count=0
    for i in "${!revise_ids[@]}"; do
        revise_item_matches_view "$i" && ((count++))
    done
    revise_visible_item_count=$count
}

revise_dir_has_visible_items() {
    local dir="$1" i
    for i in "${!revise_files[@]}"; do
        [[ "${revise_files[$i]}" == "$dir/"* ]] || continue
        revise_item_matches_view "$i" && return 0
    done
    return 1
}

revise_dir_visible_count_into() {
    local -n out_cnt=$1
    local dir="$2" i count=0
    for i in "${!revise_files[@]}"; do
        [[ "${revise_files[$i]}" == "$dir/"* ]] || continue
        revise_item_matches_view "$i" && ((count++))
    done
    out_cnt=$count
}

revise_build_visible_tree() {
    revise_vis_types=()
    revise_vis_vals=()
    revise_vis_idxs=()
    revise_vis_prefixes=()
    revise_build_level '' ''
}

revise_build_level() {
    local parent="$1" prefix="${2:-}"
    local dir parentdir file fileparent i c n is_last connector next_prefix
    local -a child_types=() child_vals=() child_idxs=()

    for dir in "${revise_dirs[@]}"; do
        parentdir="${dir%/*}"
        [[ "$dir" != */* ]] && parentdir=''
        if [[ "$parentdir" == "$parent" ]]; then
            if revise_view_is_filtered && ! revise_dir_has_visible_items "$dir"; then
                continue
            fi
            child_types+=('dir')
            child_vals+=("$dir")
            child_idxs+=('-1')
        fi
    done

    for i in "${!revise_files[@]}"; do
        file="${revise_files[$i]}"
        fileparent="${file%/*}"
        [[ "$file" != */* ]] && fileparent=''
        if [[ "$fileparent" == "$parent" ]] && revise_item_matches_view "$i"; then
            child_types+=('item')
            child_vals+=("$file")
            child_idxs+=("$i")
        fi
    done

    n=${#child_types[@]}
    for ((c = 0; c < n; c++)); do
        is_last=$(( c == n - 1 ))
        if [[ -z "$parent" ]]; then
            connector=''
            next_prefix='  '
        else
            if (( is_last )); then
                connector="${prefix}${TREE_END} "
                next_prefix="${prefix}   "
            else
                connector="${prefix}${TREE_MID} "
                next_prefix="${prefix}${TREE_PIPE} "
            fi
        fi

        revise_vis_types+=("${child_types[$c]}")
        revise_vis_vals+=("${child_vals[$c]}")
        revise_vis_idxs+=("${child_idxs[$c]}")
        revise_vis_prefixes+=("$connector")

        if [[ "${child_types[$c]}" == 'dir' ]]; then
            dir="${child_vals[$c]}"
            if [[ "${revise_expanded[$dir]}" == '1' ]] || revise_view_is_filtered; then
                revise_build_level "$dir" "$next_prefix"
            fi
        fi
    done
}

revise_resolved_count_into() {
    local -n __rrc_out=$1
    local i count=0
    for i in "${!revise_states[@]}"; do
        [[ "${revise_states[$i]}" != 'pending' ]] && ((count++))
    done
    __rrc_out=$count
}

revise_collect_pending_siblings_into() {
    local -n __rcps_out=$1
    local idx="$2"
    local badge="${revise_badges[$idx]}"
    local rk="${revise_root_keys[$idx]:-}"
    local i

    __rcps_out=()
    [[ "$badge" == 'R' || "$badge" == 'B' ]] || return 0
    [[ -n "$rk" && "$rk" != '-' ]] || return 0

    if [[ "${revise_states[$idx]}" == 'pending' ]]; then
        __rcps_out+=("$idx")
    fi

    for i in "${!revise_ids[@]}"; do
        (( i == idx )) && continue
        [[ "${revise_states[$i]}" == 'pending' ]] || continue
        [[ "${revise_badges[$i]}" == 'R' || "${revise_badges[$i]}" == 'B' ]] || continue
        if [[ "${revise_root_keys[$i]:-}" == "$rk" ]]; then
            __rcps_out+=("$i")
        fi
    done
}

revise_has_any_siblings() {
    local idx="$1"
    local rk="${revise_root_keys[$idx]:-}"
    local i
    [[ -n "$rk" && "$rk" != '-' ]] || return 1
    for i in "${!revise_ids[@]}"; do
        (( i == idx )) && continue
        if [[ "${revise_root_keys[$i]:-}" == "$rk" ]]; then
            return 0
        fi
    done
    return 1
}

revise_format_status_line_into() {
    local -n __rfsl_out=$1
    local resolved=0 total=${#revise_ids[@]}
    local col="$C_SUBTLE"
    revise_resolved_count_into resolved
    (( resolved > 0 )) && col="$C_SUCCESS"
    __rfsl_out="${UI_GUTTER}${C_MUTED}Resolved:${RESET} ${col}${BOLD}${resolved}${RESET} ${C_CHROME}/${RESET} ${C_MUTED}${total}${RESET}"
    __rfsl_out+="   ${C_CHROME}·${RESET}   ${C_MUTED}Config:${RESET} ${C_SUBTLE}${REVISE_TSCONFIG_REL}${RESET}${CLEAR_EOL}"
}

revise_format_row_into() {
    local -n out_row=$1
    local vidx="$2"
    local type="${revise_vis_types[$vidx]}"
    local value="${revise_vis_vals[$vidx]}"
    local idx="${revise_vis_idxs[$vidx]}"
    local prefix="${revise_vis_prefixes[$vidx]}"
    local arrow name dir_total dir_vis count_str
    local badge color file_base line symbol meta state origin tag_str sym_disp max_sym=22
    local rk='' sib_cnt=0 sib_str=''

    if [[ "$type" == 'dir' ]]; then
        dir_total="${revise_dir_total_counts[$value]:-0}"
        if revise_view_is_filtered || [[ "${revise_expanded[$value]}" == '1' ]]; then
            arrow=$ICON_DIR_OPEN
        else
            arrow=$ICON_DIR_CLOSED
        fi
        name="${value##*/}"
        if revise_view_is_filtered; then
            revise_dir_visible_count_into dir_vis "$value"
            count_str="(${dir_vis}/${dir_total})"
        else
            count_str="(${dir_total})"
        fi

        if [[ "$vidx" == "$revise_cursor" ]]; then
            out_row="${UI_GUTTER}${C_ACCENT}${BOLD}${ICON_POINTER}${RESET} ${BG_ROW_ACTIVE} ${prefix:+${C_CHROME}${prefix}}${C_ACCENT_SOFT}${arrow} ${C_INFO}${BOLD}${name}/${RESET}${BG_ROW_ACTIVE} ${C_MUTED}${count_str} ${RESET}${CLEAR_EOL}"
        else
            out_row="${UI_GUTTER}   ${prefix:+${C_CHROME}${prefix}}${C_MUTED}${arrow} ${C_INFO}${BOLD}${name}/${RESET} ${C_MUTED}${count_str}${RESET}${CLEAR_EOL}"
        fi
        return 0
    fi

    badge="${revise_badges[$idx]}"
    file_base="${value##*/}"
    line="${revise_lines[$idx]}"
    symbol="${revise_symbols[$idx]}"
    meta="${revise_meta[$idx]}"
    state="${revise_states[$idx]}"
    origin="${revise_origins[$idx]}"
    revise_badge_color_into color "$badge"

    ui_truncate_into sym_disp "$symbol" "$max_sym"

    case "$state" in
        restored)          tag_str="${C_SUCCESS}${ICON_OK} Restored${RESET}" ;;
        restored_via_root) tag_str="${C_SUCCESS}${ICON_OK} Restored via root${RESET}" ;;
        removed)           tag_str="${C_SUCCESS}${ICON_OK} Removed${RESET}" ;;
        safelisted)        tag_str="${C_SUCCESS}${ICON_OK} SafeListed${RESET}" ;;
        ignored)           tag_str="${C_MUTED}${ICON_STEP_TODO} Ignored${RESET}" ;;
        *)
            case "$badge" in
                R) tag_str="${C_ACCENT_SOFT}git ${origin%%:*}${RESET}" ;;
                B) tag_str="${C_MUTED}${meta}${RESET}" ;;
                D) tag_str="${C_MUTED}unused ${meta}${RESET}" ;;
            esac
            ;;
    esac

    rk="${revise_root_keys[$idx]:-}"
    if [[ "$state" == 'pending' && ( "$badge" == 'R' || "$badge" == 'B' ) && -n "$rk" && "$rk" != '-' ]]; then
        sib_cnt="${revise_root_pending_counts["$rk"]:-0}"
    fi

    if [[ "$vidx" == "$revise_cursor" ]]; then
        if (( sib_cnt > 1 )); then
            sib_str="${BG_ROW_ACTIVE} ${C_CHROME}·${RESET}${BG_ROW_ACTIVE} ${C_MUTED}${sib_cnt} files${RESET}"
        fi
        out_row="${UI_GUTTER}${C_ACCENT}${BOLD}${ICON_POINTER}${RESET} ${BG_ROW_ACTIVE} ${prefix:+${C_CHROME}${prefix}}${color}${BOLD}${badge}${RESET}${BG_ROW_ACTIVE}  ${C_TEXT}${file_base}:${C_SUBTLE}${line}${RESET}${BG_ROW_ACTIVE}  ${BOLD}${C_TEXT}${sym_disp}${RESET}${BG_ROW_ACTIVE}  ${tag_str}${sib_str} ${RESET}${CLEAR_EOL}"
    else
        local name_col="$C_TEXT"
        [[ "$state" == 'pending' ]] || name_col="$C_MUTED"
        if (( sib_cnt > 1 )); then
            sib_str=" ${C_CHROME}·${RESET} ${C_MUTED}${sib_cnt} files${RESET}"
        fi
        out_row="${UI_GUTTER}   ${prefix:+${C_CHROME}${prefix}}${color}${BOLD}${badge}${RESET}  ${C_SUBTLE}${file_base}:${line}${RESET}  ${name_col}${sym_disp}${RESET}  ${tag_str}${sib_str}${CLEAR_EOL}"
    fi
}

ensure_revise_hint_cache() {
    (( revise_hint_cache_width == UI_WIDTH )) && [[ -n "$revise_hint_normal" ]] && return 0
    local dummy=0
    revise_hint_normal=''
    revise_hint_filter=''
    ui_hint_bar_into revise_hint_normal dummy \
        '↑↓|Move' 'Tab|Toggle' 'V|Preview' 'R|Restore' 'S|SafeList' 'D|Remove' 'I|Ignore' '/|Search' 'F|Filter' 'G|Re-scan' 'H|Help' 'Enter|Finish' 'Esc|Exit'
    ui_hint_bar_into revise_hint_filter dummy \
        '@FILTER' 'R|Recoverable' 'B|Broken' 'I|Imports(R+B)' 'D|Dead' 'P|Pending' 'X|Clear' 'Esc|Back'
    revise_hint_cache_width=$UI_WIDTH
}

append_revise_help_panel() {
    local -n out_buf=$1
    local box_w=$UI_WIDTH inner=$((UI_WIDTH - 4))
    local line='' title_s right_s cap_l='' cap_r='' col_l='' col_r=''
    local half_w desc_l desc_r w_l=0 w_r=0 i
    local -a left_keys=('↑ / ↓' 'Tab' 'V' 'R' 'S' 'D' 'I')
    local -a left_desc=('Move cursor' 'Expand / collapse' 'Full preview & diff' 'Restore symbol (R)' 'Add safeList (D)' 'Remove import/export' 'Ignore / un-ignore')
    local -a right_keys=('/' 'F' 'G' 'H / ?' 'Enter / Q' 'Esc' '')
    local -a right_desc=('Search items' 'Filter findings' 'Re-scan AST' 'Toggle help' 'Finish & summary' 'Exit Revise' '')

    out_buf+="${CLEAR_EOL}"$'\n'
    title_s="${C_ACCENT}${ICON_INFO}${RESET} ${BOLD}${C_TEXT}GitFlow Revise Help${RESET}"
    right_s="${C_MUTED}H to close${RESET}"
    ui_box_top_into line "$box_w" "$title_s" 21 "$right_s" 10
    out_buf+="${line}${CLEAR_EOL}"$'\n'

    if (( inner >= 58 )); then
        half_w=$(( (inner - 4) / 2 ))
        for ((i = 0; i < ${#left_keys[@]}; i++)); do
            ui_keycap_into cap_l "${left_keys[$i]}" 6
            desc_l="${left_desc[$i]}"
            ui_strwidth_into w_l "$desc_l"
            col_l=" ${cap_l} ${C_SUBTLE}${desc_l}${RESET}"
            w_l=$((1 + UI_KEYCAP_W + 1 + w_l))
            ui_pad_into col_l "$col_l" "$w_l" "$half_w"

            if [[ -n "${right_keys[$i]}" ]]; then
                ui_keycap_into cap_r "${right_keys[$i]}" 6
                desc_r="${right_desc[$i]}"
                ui_strwidth_into w_r "$desc_r"
                col_r="${cap_r} ${C_SUBTLE}${desc_r}${RESET}"
                w_r=$((UI_KEYCAP_W + 1 + w_r))
            else
                col_r=''
                w_r=0
            fi

            ui_box_row_into line "$box_w" "${col_l}  ${C_CHROME}${BOX_V}${RESET}  ${col_r}" $((half_w + 5 + w_r))
            out_buf+="${line}${CLEAR_EOL}"$'\n'
        done
    else
        for ((i = 0; i < ${#left_keys[@]}; i++)); do
            ui_keycap_into cap_l "${left_keys[$i]}" 6
            desc_l="${left_desc[$i]}"
            ui_strwidth_into w_l "$desc_l"
            ui_box_row_into line "$box_w" " ${cap_l} ${C_SUBTLE}${desc_l}${RESET}" $((1 + UI_KEYCAP_W + 1 + w_l))
            out_buf+="${line}${CLEAR_EOL}"$'\n'
        done
        for ((i = 0; i < ${#right_keys[@]}; i++)); do
            [[ -n "${right_keys[$i]}" ]] || continue
            ui_keycap_into cap_r "${right_keys[$i]}" 6
            desc_r="${right_desc[$i]}"
            ui_strwidth_into w_r "$desc_r"
            ui_box_row_into line "$box_w" " ${cap_r} ${C_SUBTLE}${desc_r}${RESET}" $((1 + UI_KEYCAP_W + 1 + w_r))
            out_buf+="${line}${CLEAR_EOL}"$'\n'
        done
    fi

    ui_box_bottom_into line "$box_w"
    out_buf+="${line}${CLEAR_EOL}"$'\n'
}

append_revise_footer_body_into() {
    local -n __arfb_buf=$1
    ensure_revise_hint_cache
    case "$revise_mode" in
        filter) __arfb_buf+="$revise_hint_filter" ;;
        *)      __arfb_buf+="$revise_hint_normal" ;;
    esac

    if [[ -n "$revise_notice" ]]; then
        __arfb_buf+="${UI_GUTTER}${C_ACCENT_SOFT}${ICON_INFO}${RESET} ${C_SUBTLE}${revise_notice}${RESET}${CLEAR_EOL}"$'\n'
    fi

    if (( revise_help_visible )); then
        append_revise_help_panel __arfb_buf
    fi
}

revise_filter_label() {
    case "$revise_filter" in
        R)       printf 'Recoverable (R)' ;;
        B)       printf 'Broken Imports (B)' ;;
        imports) printf 'Recovery & Broken Imports (R+B)' ;;
        D)       printf 'Dead Code (D)' ;;
        pending) printf 'Pending only' ;;
        *)       printf '%s' "$revise_filter" ;;
    esac
}

draw_revise_full() {
    local count idx reserved_lines=16
    local frame_buf='' row_str='' cur_row=1 view_line='' status_line='' rule=''
    local scroll_hint=''

    if (( revise_term_resized )); then
        revise_refresh_term_size force
        ui_build_wordmark
        ui_build_progress
        (( REVISE_DISTRIBUTION_WIDTH == UI_WIDTH )) || build_revise_distribution_cache
    fi

    revise_recompute_root_counts
    revise_build_visible_tree
    count=${#revise_vis_types[@]}
    if (( revise_jump_first_item )); then
        revise_jump_first_item=0
        for ((idx = 0; idx < count; idx++)); do
            if [[ "${revise_vis_types[$idx]}" == 'item' ]]; then
                revise_cursor=$idx
                break
            fi
        done
    fi
    (( revise_cursor >= count )) && revise_cursor=$((count - 1))
    (( revise_cursor < 0 )) && revise_cursor=0
    (( revise_help_visible )) && reserved_lines=26
    reserved_lines=$((reserved_lines + REVISE_DISTRIBUTION_LINE_COUNT))
    ui_selector_viewport revise_offset "$revise_cursor" "$count" "$reserved_lines" "$revise_term_rows"

    revise_compute_visible_count

    frame_buf="${SYNC_START}${LINE_WRAP_OFF}${CURSOR_HOME}"
    cur_row=1
    revise_view_row=0
    revise_status_row=0
    revise_footer_row=0

    if (( ! ui_viewport_compact )); then
        frame_buf+="$UI_WORDMARK_BUF"
        cur_row=$((cur_row + UI_WORDMARK_LINES))

        if [[ -n "$UI_PROGRESS_BUF" ]]; then
            frame_buf+="$UI_PROGRESS_BUF"
            cur_row=$((cur_row + UI_PROGRESS_LINES))
        fi

        if [[ -n "$REVISE_DISTRIBUTION_CACHE" ]]; then
            frame_buf+="$REVISE_DISTRIBUTION_CACHE"
            cur_row=$((cur_row + REVISE_DISTRIBUTION_LINE_COUNT))
        fi

        if [[ -n "$REVISE_STATUS_SUMMARY_LINE" ]]; then
            frame_buf+="${REVISE_STATUS_SUMMARY_LINE}${CLEAR_EOL}"$'\n'
            ((cur_row++))
        fi

        revise_view_row=$cur_row
        if revise_view_is_filtered; then
            view_line=''
            if [[ "$revise_filter" != 'all' ]]; then
                view_line+="Filter: $(revise_filter_label)"
            fi
            if [[ -n "$revise_search" ]]; then
                [[ -n "$view_line" ]] && view_line+='   '
                view_line+="Search: ${revise_search}"
            fi
            frame_buf+="${UI_GUTTER}${C_WARN}${ICON_INFO}${RESET} ${C_WARN}${view_line}${RESET} ${C_MUTED}(${revise_visible_item_count} visible)${RESET}${CLEAR_EOL}"$'\n'
        else
            frame_buf+="${UI_GUTTER}${C_MUTED}Showing all findings (${revise_visible_item_count})${RESET}${CLEAR_EOL}"$'\n'
        fi
        ((cur_row++))

        revise_status_row=$cur_row
        revise_format_status_line_into status_line
        frame_buf+="${status_line}"$'\n'
        ((cur_row++))

        frame_buf+="${CLEAR_EOL}"$'\n'
        ((cur_row++))

        if (( count > ui_viewport_size )); then
            scroll_hint="  ${C_MUTED}($((revise_offset + 1))-${ui_viewport_end} of ${count})${RESET}"
        fi
        frame_buf+="${UI_GUTTER}${BOLD}${C_TEXT}Inspect & act:${RESET}${scroll_hint}${CLEAR_EOL}"$'\n'
        ((cur_row++))
    fi

    revise_list_start_row=$cur_row

    if (( count == 0 )); then
        revise_cursor=0
        frame_buf+="${UI_GUTTER}${C_WARN}${ICON_WARN} No findings match the current filter/search.${RESET}${CLEAR_EOL}"$'\n'
        ((cur_row++))
    else
        for ((idx = revise_offset; idx < ui_viewport_end; idx++)); do
            revise_format_row_into row_str "$idx"
            frame_buf+="${row_str}${ui_row_end}"
            ((cur_row++))
        done
    fi

    if (( ! ui_viewport_compact )); then
        frame_buf+="${CLEAR_EOL}"$'\n'
        ((cur_row++))
        ui_rule_into rule
        frame_buf+="${rule}${CLEAR_EOL}"$'\n'
        ((cur_row++))
        revise_footer_row=$cur_row
        append_revise_footer_body_into frame_buf
    fi

    frame_buf+="${CLEAR_EOS}${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
    revise_rendered_once=1
}

draw_revise_move() {
    local old_idx="$1" new_idx="$2"
    local old_row=$((revise_list_start_row + old_idx - revise_offset))
    local new_row=$((revise_list_start_row + new_idx - revise_offset))
    local old_str='' new_str='' frame_buf=''

    revise_format_row_into old_str "$old_idx"
    revise_format_row_into new_str "$new_idx"

    frame_buf="${SYNC_START}${LINE_WRAP_OFF}"
    frame_buf+=$'\033'"[${old_row};1H${old_str}"
    frame_buf+=$'\033'"[${new_row};1H${new_str}"
    frame_buf+="${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
}

draw_revise_footer() {
    local frame_buf="${SYNC_START}${LINE_WRAP_OFF}"$'\033'"[${revise_footer_row};1H"
    append_revise_footer_body_into frame_buf
    frame_buf+="${CLEAR_EOS}${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
}

draw_revise_row_update() {
    local vidx="$1"
    local row_num=$((revise_list_start_row + vidx - revise_offset))
    local row_str='' status_line='' frame_buf="${SYNC_START}${LINE_WRAP_OFF}"

    if (( ! ui_viewport_compact && revise_status_row > 0 )); then
        revise_format_status_line_into status_line
        frame_buf+=$'\033'"[${revise_status_row};1H${status_line}"
    fi

    revise_format_row_into row_str "$vidx"
    frame_buf+=$'\033'"[${row_num};1H${row_str}"

    if (( ! ui_viewport_compact && revise_footer_row > 0 )); then
        frame_buf+=$'\033'"[${revise_footer_row};1H"
        append_revise_footer_body_into frame_buf
        frame_buf+="${CLEAR_EOS}"
    fi

    frame_buf+="${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
}

revise_leave_alt_screen_keep_tmp() {
    local _keep_tmp=$REVISE_TMPDIR
    REVISE_TMPDIR=''
    cleanup_ui
    REVISE_TMPDIR=$_keep_tmp
}

revise_enter_fullscreen() {
    revise_leave_alt_screen_keep_tmp
    ui_refresh_term_size
    printf '%s' "$CLEAR_SCREEN"
}

revise_wait_any_key() {
    local return_key extra_key rule='' cap=''
    printf '\n'
    ui_rule_into rule
    printf '%s\n' "$rule"
    ui_keycap_into cap 'Any key'
    printf '%s%s %sPress any key to return to Revise...%s' "$UI_GUTTER" "$cap" "$C_MUTED" "$RESET"
    IFS= read -rsn1 return_key || return 2
    if [[ "$return_key" == $'\x1b' ]]; then
        extra_key=''
        read -rsn2 -t 0.05 extra_key || true
    fi
    printf '\n'
    start_ui
}

revise_render_preview_stream() {
    local preview_file="$1" line in_diff=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == 'SOURCE ('* || "$line" == 'RECOVERED FROM GIT ('* || \
              "$line" == 'DIAGNOSTIC ('* || "$line" == 'DEAD CODE ('* || \
              "$line" == 'PREVIEW ['* ]]; then
            in_diff=0
            [[ "$line" == 'PREVIEW ['* ]] && in_diff=1
            render_diff_section_header "$line" "$C_ACCENT"
        elif (( in_diff )); then
            printf '%s\n' "$line" | render_diff_stream
        elif [[ "$line" == '> '* ]]; then
            printf '%s%s%s%s %s%s%s%s\n' "$UI_GUTTER" "$C_WARN" "$BOX_V" "$RESET" "$C_WARN" "$BOLD" "$line" "$RESET"
        else
            printf '%s%s%s%s %s%s%s\n' "$UI_GUTTER" "$C_CHROME" "$BOX_V" "$RESET" "$C_SUBTLE" "$line" "$RESET"
        fi
    done < "$preview_file"
}

revise_preview_item() {
    local idx="$1"
    local badge="${revise_badges[$idx]}"
    local file="${revise_files[$idx]}"
    local ln="${revise_lines[$idx]}"
    local sym="${revise_symbols[$idx]}"
    local meta="${revise_meta[$idx]}"
    local origin="${revise_origins[$idx]}"
    local preview_file="${revise_previews[$idx]}"
    local color='' badge_label='' box_w=$UI_WIDTH inner val_max disp='' w=0 line=''

    revise_badge_color_into color "$badge"
    case "$badge" in
        R) badge_label='Recoverable' ;;
        B) badge_label='Broken Import' ;;
        D) badge_label='Dead Code' ;;
    esac

    revise_enter_fullscreen
    inner=$((box_w - 4))
    val_max=$((inner - 13))
    (( val_max >= 12 )) || val_max=12

    printf '\n'
    ui_box_top_into line "$box_w" "${C_ACCENT}${ICON_BRAND}${RESET} ${BOLD}${C_TEXT}GITFLOW — REVISE PREVIEW${RESET}" 26 \
        "${color}${BOLD}${badge_label}${RESET}" "${#badge_label}"
    printf '%s\n' "$line"

    ui_truncate_into disp "${file}:${ln}" "$val_max"
    ui_strwidth_into w "$disp"
    ui_box_row_into line "$box_w" " ${C_MUTED}Location: ${RESET}${C_TEXT}${BOLD}${disp}${RESET}" $((11 + w))
    printf '%s\n' "$line"

    ui_truncate_into disp "$sym" "$val_max"
    ui_strwidth_into w "$disp"
    ui_box_row_into line "$box_w" " ${C_MUTED}Symbol:   ${RESET}${C_ACCENT_SOFT}${BOLD}${disp}${RESET}" $((11 + w))
    printf '%s\n' "$line"

    ui_truncate_into disp "$meta" "$val_max"
    ui_strwidth_into w "$disp"
    ui_box_row_into line "$box_w" " ${C_MUTED}Target:   ${RESET}${C_SUBTLE}${disp}${RESET}" $((11 + w))
    printf '%s\n' "$line"

    if [[ "$origin" != '-' ]]; then
        ui_truncate_into disp "$origin" "$val_max"
        ui_strwidth_into w "$disp"
        ui_box_row_into line "$box_w" " ${C_MUTED}Git Hist: ${RESET}${C_SUBTLE}${disp}${RESET}" $((11 + w))
        printf '%s\n' "$line"
    fi

    local rk="${revise_root_keys[$idx]:-}" sib_cnt=0
    if [[ ( "$badge" == 'R' || "$badge" == 'B' ) && -n "$rk" && "$rk" != '-' ]]; then
        sib_cnt="${revise_root_pending_counts["$rk"]:-0}"
        if (( sib_cnt > 1 )); then
            ui_truncate_into disp "${sib_cnt} pending files (${rk})" "$val_max"
            ui_strwidth_into w "$disp"
            ui_box_row_into line "$box_w" " ${C_MUTED}Linked:   ${RESET}${C_ACCENT_SOFT}${disp}${RESET}" $((11 + w))
            printf '%s\n' "$line"
        fi
    fi

    ui_box_bottom_into line "$box_w"
    printf '%s\n' "$line"

    if [[ -r "$preview_file" ]]; then
        revise_render_preview_stream "$preview_file"
    else
        printf '\n'
        print_warn 'Preview details unavailable for this item.'
    fi

    revise_wait_any_key
}

revise_action_restore() {
    local idx="$1"
    local id="${revise_ids[$idx]}"
    local file="${revise_files[$idx]}"
    local sym="${revise_symbols[$idx]}"
    local mod="${revise_meta[$idx]}"
    local target="${revise_targets[$idx]}"
    local rk="${revise_root_keys[$idx]:-}"
    local code_file="$REVISE_TMPDIR_NODE/recovered/${id}.ts"
    local dest='' diff_out='' key='' out_msg=''
    local -a sib_idxs=()
    local other_sibs=0 cascaded=0 sib_i

    if [[ ! -f "$REVISE_TMPDIR/recovered/${id}.ts" ]]; then
        revise_notice='Extracted recovery file not found.'
        return 0
    fi

    revise_collect_pending_siblings_into sib_idxs "$idx"
    for sib_i in "${sib_idxs[@]}"; do
        (( sib_i != idx )) && ((other_sibs++))
    done

    local default_dest='recovery'
    [[ -n "$target" ]] && default_dest='module'

    diff_out=$(revise_exec_action --mode restore --file "$file" --module "$mod" --symbol "$sym" --code-file "$code_file" --dest "$default_dest" --dry-run 2>&1) || true

    revise_enter_fullscreen
    printf '\n'
    ui_render_section "Restore Symbol: ${sym}" "from Git history (${revise_origins[$idx]})"
    printf '%s\n' "$diff_out" | render_diff_stream
    printf '\n'

    if [[ -n "$target" ]]; then
        if (( other_sibs > 0 )); then
            ui_render_menu_item 'M' "Restore directly into ${C_ACCENT_SOFT}${target}${RESET} ${C_MUTED}(Recommended · resolves +${other_sibs} linked)${RESET}"
        else
            ui_render_menu_item 'M' "Restore directly into ${C_ACCENT_SOFT}${target}${RESET} ${C_MUTED}(Recommended)${RESET}"
        fi
        ui_render_menu_item 'F' "Save extracted snippet to ${C_SUBTLE}flow/reports/recovery/${sym}.ts${RESET}"
        ui_render_menu_item 'Esc' 'Cancel'
    else
        ui_render_menu_item 'F / Y' "Save extracted snippet to ${C_SUBTLE}flow/reports/recovery/${sym}.ts${RESET}"
        ui_render_menu_item 'Esc' 'Cancel'
    fi
    printf '\n'
    printf '%s%s%s%s %sSelect destination:%s ' "$UI_GUTTER" "$C_ACCENT" "$BOLD" "$ICON_POINTER" "$C_TEXT" "$RESET"

    IFS= read -rsn1 key || { start_ui; return 2; }
    if [[ "$key" == $'\x1b' ]]; then
        read -rsn2 -t 0.05 _ || true
        revise_notice='Restore cancelled.'
        start_ui
        return 0
    fi

    case "$key" in
        m|M)
            if [[ -n "$target" ]]; then
                dest='module'
            else
                revise_notice='No local target module; cancelled.'
                start_ui
                return 0
            fi
            ;;
        f|F|y|Y)
            dest='recovery'
            ;;
        *)
            revise_notice='Restore cancelled.'
            start_ui
            return 0
            ;;
    esac

    if out_msg=$(revise_exec_action --mode restore --file "$file" --line "${revise_lines[$idx]}" --module "$mod" --symbol "$sym" --code-file "$code_file" --dest "$dest" --journal "$REVISE_TMPDIR_NODE/journal.json" --apply 2>&1); then
        revise_states[$idx]='restored'
        ((revise_cnt_restored++))
        if [[ "$dest" == 'module' && -n "$rk" && "$rk" != '-' ]]; then
            for sib_i in "${!revise_ids[@]}"; do
                (( sib_i == idx )) && continue
                [[ "${revise_states[$sib_i]}" == 'pending' ]] || continue
                [[ "${revise_badges[$sib_i]}" == 'R' || "${revise_badges[$sib_i]}" == 'B' ]] || continue
                if [[ "${revise_root_keys[$sib_i]:-}" == "$rk" ]]; then
                    revise_states[$sib_i]='restored_via_root'
                    ((revise_cnt_restored++))
                    ((cascaded++))
                fi
            done
        fi
        revise_recompute_root_counts
        if (( cascaded > 0 )); then
            revise_notice="${ICON_OK} Restored '${sym}' in ${target} (+ ${cascaded} linked occurrences resolved)"
        else
            revise_notice="$out_msg"
        fi
    else
        revise_notice="Restore failed: $out_msg"
    fi

    start_ui
    return 0
}

revise_write_batch_targets_file() {
    local out_file="$1"
    shift
    local sib_i sib_badge sib_sym_arg
    : > "$out_file"
    for sib_i in "$@"; do
        sib_badge="${revise_badges[$sib_i]}"
        sib_sym_arg=''
        if [[ "$sib_badge" == 'R' ]]; then
            sib_sym_arg="${revise_symbols[$sib_i]}"
        elif [[ -n "${revise_targets[$sib_i]}" ]]; then
            sib_sym_arg="${revise_targets[$sib_i]}"
        fi
        printf '%s\t%s\t%s\t%s\n' \
            "${revise_files[$sib_i]}" \
            "${revise_lines[$sib_i]}" \
            "${revise_meta[$sib_i]}" \
            "$sib_sym_arg" >> "$out_file"
    done
}

revise_action_remove() {
    local idx="$1"
    local badge="${revise_badges[$idx]}"
    local file="${revise_files[$idx]}"
    local ln="${revise_lines[$idx]}"
    local sym="${revise_symbols[$idx]}"
    local meta="${revise_meta[$idx]}"
    local target="${revise_targets[$idx]}"
    local diff_out='' key='' out_msg=''
    local -a action_args=() sib_idxs=()
    local sib_count=0 batch_file='' batch_file_node='' sib_i

    if [[ "$badge" == 'D' ]]; then
        action_args=(--mode remove-export --file "$file" --line "$ln" --symbol "$sym")
        if [[ -f "$REVISE_TMPDIR/symbol-usages.json" ]]; then
            action_args+=(--usages "$REVISE_TMPDIR_NODE/symbol-usages.json")
        fi
    else
        action_args=(--mode remove-import --file "$file" --line "$ln" --module "$meta")
        if [[ "$badge" == 'R' ]]; then
            action_args+=(--symbol "$sym")
        elif [[ -n "$target" ]]; then
            action_args+=(--symbol "$target")
        fi
        if [[ "${revise_states[$idx]}" == 'pending' ]]; then
            revise_collect_pending_siblings_into sib_idxs "$idx"
            sib_count=${#sib_idxs[@]}
        fi
    fi

    if (( sib_count > 1 )); then
        batch_file="$REVISE_TMPDIR/batch-targets.tsv"
        batch_file_node="$REVISE_TMPDIR_NODE/batch-targets.tsv"
        revise_write_batch_targets_file "$batch_file" "${sib_idxs[@]}"
        diff_out=$(revise_exec_action --mode remove-import --targets-file "$batch_file_node" --dry-run 2>&1) || true
    else
        diff_out=$(revise_exec_action "${action_args[@]}" --dry-run 2>&1) || true
    fi

    revise_enter_fullscreen
    printf '\n'
    if [[ "$badge" == 'D' ]]; then
        ui_render_section "AST Dead Code Cleanup: ${sym}" "${file}:${ln}"
    elif (( sib_count > 1 )); then
        ui_render_section "AST Broken Import Removal: ${meta}" "${file}:${ln} · ${sib_count} linked files"
    else
        ui_render_section "AST Broken Import Removal: ${meta}" "${file}:${ln}"
    fi
    printf '%s\n' "$diff_out" | render_diff_stream
    printf '\n'
    if (( sib_count > 1 )); then
        ui_render_menu_item 'Y' "Apply to this file only (${file}:${ln})"
        ui_render_menu_item 'A' "Apply to all ${sib_count} linked files"
        ui_render_menu_item 'N / Esc' 'Cancel'
        printf '\n'
        printf '%s%s%s%s %sApply this AST edit? [y/A/N]:%s ' "$UI_GUTTER" "$C_ACCENT" "$BOLD" "$ICON_POINTER" "$C_TEXT" "$RESET"
    else
        ui_render_menu_item 'Y' 'Apply AST edit'
        ui_render_menu_item 'N / Esc' 'Cancel'
        printf '\n'
        printf '%s%s%s%s %sApply this AST edit? [y/N]:%s ' "$UI_GUTTER" "$C_ACCENT" "$BOLD" "$ICON_POINTER" "$C_TEXT" "$RESET"
    fi

    IFS= read -rsn1 key || { start_ui; return 2; }
    if [[ "$key" == $'\x1b' ]]; then
        read -rsn2 -t 0.05 _ || true
        revise_notice='AST edit cancelled.'
        start_ui
        return 0
    fi

    case "$key" in
        y|Y)
            if out_msg=$(revise_exec_action "${action_args[@]}" --journal "$REVISE_TMPDIR_NODE/journal.json" --apply 2>&1); then
                revise_states[$idx]='removed'
                if [[ "$badge" == 'D' ]]; then
                    ((revise_cnt_exports_removed++))
                else
                    ((revise_cnt_imports_removed++))
                fi
                revise_recompute_root_counts
                revise_notice="$out_msg"
            else
                revise_notice="AST edit failed: $out_msg"
            fi
            ;;
        a|A)
            if (( sib_count > 1 )); then
                if out_msg=$(revise_exec_action --mode remove-import --targets-file "$batch_file_node" --journal "$REVISE_TMPDIR_NODE/journal.json" --apply 2>&1); then
                    for sib_i in "${sib_idxs[@]}"; do
                        revise_states[$sib_i]='removed'
                    done
                    revise_cnt_imports_removed=$((revise_cnt_imports_removed + sib_count))
                    revise_recompute_root_counts
                    revise_notice="$out_msg"
                else
                    revise_notice="Batch AST edit failed: $out_msg"
                fi
            else
                revise_notice='AST edit cancelled.'
            fi
            ;;
        *)
            revise_notice='AST edit cancelled.'
            ;;
    esac

    start_ui
    return 0
}

revise_action_ignore() {
    local idx="$1"
    local badge="${revise_badges[$idx]}"
    local file="${revise_files[$idx]}"
    local ln="${revise_lines[$idx]}"
    local sym="${revise_symbols[$idx]}"
    local meta="${revise_meta[$idx]}"
    local -a sib_idxs=()
    local sib_count=0 sib_i key=''

    if [[ "${revise_states[$idx]}" == 'ignored' ]]; then
        revise_states[$idx]='pending'
        ((revise_cnt_ignored > 0)) && ((revise_cnt_ignored--))
        revise_recompute_root_counts
        revise_notice="Marked ${sym} as pending."
        return 0
    fi

    if [[ "${revise_states[$idx]}" != 'pending' ]]; then
        revise_notice="Item already ${revise_states[$idx]}."
        return 0
    fi

    if [[ "$badge" == 'R' || "$badge" == 'B' ]]; then
        revise_collect_pending_siblings_into sib_idxs "$idx"
        sib_count=${#sib_idxs[@]}
    fi

    if (( sib_count <= 1 )); then
        revise_states[$idx]='ignored'
        ((revise_cnt_ignored++))
        revise_recompute_root_counts
        revise_notice="Ignored ${sym}."
        return 0
    fi

    revise_enter_fullscreen
    printf '\n'
    ui_render_section "Ignore Linked Finding: ${sym}" "${meta} · ${sib_count} pending occurrences"
    ui_render_menu_item '1' "Ignore this file only (${file}:${ln})"
    ui_render_menu_item 'A' "Ignore all ${sib_count} linked occurrences"
    ui_render_menu_item 'Esc' 'Cancel'
    printf '\n'
    printf '%s%s%s%s %sChoose ignore scope [1/A/Esc]:%s ' "$UI_GUTTER" "$C_ACCENT" "$BOLD" "$ICON_POINTER" "$C_TEXT" "$RESET"

    IFS= read -rsn1 key || { start_ui; return 2; }
    if [[ "$key" == $'\x1b' ]]; then
        read -rsn2 -t 0.05 _ || true
        revise_notice='Ignore cancelled.'
        start_ui
        return 10
    fi

    case "$key" in
        1)
            revise_states[$idx]='ignored'
            ((revise_cnt_ignored++))
            revise_recompute_root_counts
            revise_notice="Ignored ${sym} in ${file}."
            ;;
        a|A)
            for sib_i in "${sib_idxs[@]}"; do
                revise_states[$sib_i]='ignored'
            done
            revise_cnt_ignored=$((revise_cnt_ignored + sib_count))
            revise_recompute_root_counts
            revise_notice="Ignored '${sym}' across ${sib_count} linked occurrences."
            ;;
        *)
            revise_notice='Ignore cancelled.'
            ;;
    esac

    start_ui
    return 10
}

revise_action_safelist() {
    local idx="$1"
    local symbol_id="${revise_targets[$idx]}"
    local out_msg=''

    if out_msg=$(revise_exec_action --mode safelist --symbol-id "$symbol_id" --journal "$REVISE_TMPDIR_NODE/journal.json" --apply 2>&1); then
        revise_states[$idx]='safelisted'
        ((revise_cnt_safelisted++))
        revise_notice="$out_msg"
    else
        revise_notice="SafeList failed: $out_msg"
    fi
}

prompt_revise_search() {
    local search_term
    printf '\n%s%s%s%s %sSearch term%s %s(Enter clears):%s %s%s' \
        "$UI_GUTTER" "$C_ACCENT" "$BOLD" "$ICON_PROMPT" "$BOLD$C_TEXT" "$RESET" \
        "$C_MUTED" "$RESET" "$C_ACCENT_SOFT" "$SHOW_CURSOR"
    ui_cursor_hidden=0
    if ! IFS= read -r search_term; then
        printf '%s' "$RESET"
        cleanup_ui
        return 2
    fi
    printf '%s%s' "$RESET" "$HIDE_CURSOR"
    ui_cursor_hidden=1

    revise_search="$search_term"
    revise_cursor=0
    revise_offset=0
    revise_jump_first_item=1
    if [[ -n "$revise_search" ]]; then
        revise_notice="Search: $revise_search"
    else
        revise_notice='Search cleared.'
    fi
}

revise_render_verify_errors() {
    local i total=${#revise_err_files[@]}
    local max_show=15 shown=0
    local err_file err_line err_code err_msg disp_msg=''

    printf '\r\n'
    ui_render_section "TypeScript Verification Alert" "${REVISE_VERIFY_NEW_ERRORS} newly introduced compiler error(s)"
    for ((i = 0; i < total && i < max_show; i++)); do
        err_file="${revise_err_files[$i]}"
        err_line="${revise_err_lines[$i]}"
        err_code="${revise_err_codes[$i]}"
        err_msg="${revise_err_msgs[$i]}"
        ui_truncate_into disp_msg "$err_msg" 96
        printf '%s%s%s%s %s%s:%s%s %s·%s %s%s%s %s·%s %s%s%s\n' \
            "$UI_GUTTER" "$C_DELETED" "$ICON_FAIL" "$RESET" \
            "$C_TEXT$BOLD" "$err_file" "$err_line" "$RESET" \
            "$C_CHROME" "$RESET" \
            "$C_WARN$BOLD" "$err_code" "$RESET" \
            "$C_CHROME" "$RESET" \
            "$C_SUBTLE" "$disp_msg" "$RESET"
        ((shown++))
    done
    if (( total > max_show )); then
        printf '%s%s... and %d more error(s)%s\n' "$UI_GUTTER" "$C_MUTED" "$((total - max_show))" "$RESET"
    fi
}

revise_pick_entry_to_revert() {
    local tsv_out='' id action file ln sym rel_cnt summary
    local -a j_ids=() j_actions=() j_files=() j_lines=() j_syms=() j_rels=() j_sums=()
    local i choice='' chosen_idx=0 out_msg=''

    tsv_out=$(revise_exec_verify_tool --list-journal --journal "$REVISE_TMPDIR_NODE/journal.json" 2>/dev/null) || true
    while IFS=$'\t' read -r id action file ln sym rel_cnt summary || [[ -n "${id:-}" ]]; do
        [[ -n "$id" ]] || continue
        j_ids+=("$id")
        j_actions+=("$action")
        j_files+=("$file")
        j_lines+=("$ln")
        j_syms+=("$sym")
        j_rels+=("$rel_cnt")
        j_sums+=("$summary")
    done <<< "$tsv_out"

    if (( ${#j_ids[@]} == 0 )); then
        print_warn 'No active edits left to revert.'
        return 1
    fi

    printf '\n'
    ui_render_section "Pick Edit to Revert" "select entry number (Enter to go back)"
    for i in "${!j_ids[@]}"; do
        local num=$((i + 1))
        local extra=''
        if (( j_rels[i] > 0 )); then
            local rel_unit='file'
            (( j_rels[i] > 1 )) && rel_unit='files'
            extra=" ${C_MUTED}(+${j_rels[$i]} related ${rel_unit})${RESET}"
        fi
        printf '%s%s[%d]%s %s%s%s %s·%s %s%s:%s%s %s·%s %s%s%s%s\n' \
            "$UI_GUTTER" "$C_ACCENT$BOLD" "$num" "$RESET" \
            "$C_SUBTLE" "${j_ids[$i]}" "$RESET" \
            "$C_CHROME" "$RESET" \
            "$C_TEXT" "${j_files[$i]}" "${j_lines[$i]}" "$RESET" \
            "$C_CHROME" "$RESET" \
            "$C_ACCENT_SOFT" "${j_syms[$i]}" "$RESET" \
            "$extra"
    done
    printf '\n'
    printf '%s%s%s%s %sEntry number to revert (blank to cancel):%s ' \
        "$UI_GUTTER" "$C_ACCENT" "$BOLD" "$ICON_POINTER" "$C_TEXT" "$RESET"
    if ! IFS= read -r choice; then
        return 1
    fi
    choice="${choice//[[:space:]]/}"
    if [[ -z "$choice" || ! "$choice" =~ ^[0-9]+$ ]]; then
        print_warn 'Revert selection cancelled.'
        return 1
    fi
    chosen_idx=$((choice - 1))
    if (( chosen_idx < 0 || chosen_idx >= ${#j_ids[@]} )); then
        print_warn "Invalid entry number: ${choice}."
        return 1
    fi

    if out_msg=$(revise_exec_verify_tool --rollback --journal "$REVISE_TMPDIR_NODE/journal.json" --entry-id "${j_ids[$chosen_idx]}" 2>&1); then
        print_ok "$out_msg"
        return 0
    else
        print_error "Rollback failed: $out_msg"
        return 1
    fi
}

revise_verify_and_rollback() {
    local key='' out_msg=''

    UI_CUSTOM_STEPS=(Scan Triage Verify Summary)
    UI_CUSTOM_ACTIVE_INDEX=2
    printf '\r\n'

    if ! revise_run_verify; then
        REVISE_VERIFY_OUTCOME='error'
        print_warn 'Could not complete TypeScript verification.'
        return 0
    fi

    if (( REVISE_VERIFY_NEW_ERRORS == 0 )); then
        REVISE_VERIFY_OUTCOME='passed'
        print_ok "TypeScript verification passed: 0 new compiler errors (baseline: ${REVISE_VERIFY_BASELINE}, current: ${REVISE_VERIFY_AFTER})."
        return 0
    fi

    while (( REVISE_VERIFY_NEW_ERRORS > 0 )); do
        revise_render_verify_errors
        printf '\n'
        ui_render_menu_item 'U' 'Rollback all session edits'
        ui_render_menu_item 'P' 'Pick edit to revert'
        ui_render_menu_item 'K' 'Keep edits anyway'
        printf '\n'
        printf '%s%s%s%s %sChoose action [U/P/K]:%s ' \
            "$UI_GUTTER" "$C_ACCENT" "$BOLD" "$ICON_POINTER" "$C_TEXT" "$RESET"

        if ! IFS= read -rsn1 key; then
            REVISE_VERIFY_OUTCOME='kept'
            printf '\n'
            break
        fi
        printf '\n'
        if [[ "$key" == $'\x1b' ]]; then
            read -rsn2 -t 0.05 _ || true
            REVISE_VERIFY_OUTCOME='kept'
            print_warn "Keeping edits with ${REVISE_VERIFY_NEW_ERRORS} new TypeScript error(s)."
            break
        fi

        case "$key" in
            u|U)
                if out_msg=$(revise_exec_verify_tool --rollback --journal "$REVISE_TMPDIR_NODE/journal.json" 2>&1); then
                    print_ok "$out_msg"
                    REVISE_VERIFY_OUTCOME='rolled_back'
                    revise_run_verify || true
                else
                    print_error "Rollback failed: $out_msg"
                    REVISE_VERIFY_OUTCOME='error'
                fi
                break
                ;;
            p|P)
                if revise_pick_entry_to_revert; then
                    if revise_run_verify; then
                        if (( REVISE_VERIFY_NEW_ERRORS == 0 )); then
                            REVISE_VERIFY_OUTCOME='passed'
                            print_ok "TypeScript verification passed after revert: 0 new compiler errors."
                            break
                        fi
                    else
                        REVISE_VERIFY_OUTCOME='error'
                        break
                    fi
                fi
                ;;
            k|K)
                REVISE_VERIFY_OUTCOME='kept'
                print_warn "Keeping edits with ${REVISE_VERIFY_NEW_ERRORS} new TypeScript error(s)."
                break
                ;;
            *)
                print_warn 'Press U (Rollback all), P (Pick edit), or K (Keep anyway).'
                ;;
        esac
    done
}

revise_render_summary() {
    local pending=0 i box_w=$UI_WIDTH line='' title='' verify_label=''
    local -a labels=() values=()
    local max_w=0 w=0

    for i in "${!revise_states[@]}"; do
        [[ "${revise_states[$i]}" == 'pending' ]] && ((pending++))
    done

    case "$REVISE_VERIFY_OUTCOME" in
        passed)      verify_label="0 new errors (baseline ${REVISE_VERIFY_BASELINE} -> ${REVISE_VERIFY_AFTER})" ;;
        rolled_back) verify_label="Rolled back all session edits" ;;
        kept)        verify_label="Kept with ${REVISE_VERIFY_NEW_ERRORS} new error(s)" ;;
        error)       verify_label="Verification error" ;;
        *)           verify_label="Skipped (no edits)" ;;
    esac

    labels=('Config' 'Restored' 'Imports removed' 'Exports cleaned' 'SafeListed' 'Ignored' 'Remaining' 'Verify')
    values=(
        "$REVISE_TSCONFIG_REL"
        "$revise_cnt_restored"
        "$revise_cnt_imports_removed"
        "$revise_cnt_exports_removed"
        "$revise_cnt_safelisted"
        "$revise_cnt_ignored"
        "$pending"
        "$verify_label"
    )

    if (( REVISE_JOURNAL_SAVED )); then
        labels+=('Journal')
        values+=('flow/reports/revise-journal.json')
    fi

    printf '\r\n\n'
    title="${C_SUCCESS}${ICON_OK}${RESET} ${BOLD}${C_TEXT}GitFlow Revise Summary${RESET}"
    ui_box_top_into line "$box_w" "$title" 24
    printf '%s\n' "$line"

    for i in "${!labels[@]}"; do
        ui_strwidth_into w "${values[$i]}"
        (( w > max_w )) && max_w=$w
    done

    for i in "${!labels[@]}"; do
        local lbl='' val="${values[$i]}" disp_val=''
        ui_pad_into lbl "${C_MUTED}${labels[$i]}${RESET}" "${#labels[$i]}" 16
        ui_truncate_into disp_val "$val" $((box_w - 23))
        ui_strwidth_into w "$disp_val"
        ui_box_row_into line "$box_w" " ${lbl}  ${C_TEXT}${BOLD}${disp_val}${RESET}" $((1 + 16 + 2 + w))
        printf '%s\n' "$line"
    done

    ui_box_bottom_into line "$box_w"
    printf '%s\n\n' "$line"
}

revise_finish_session() {
    local total_mutations=$((revise_cnt_restored + revise_cnt_imports_removed + revise_cnt_exports_removed + revise_cnt_safelisted))
    local closed_via_esc="${1:-0}"

    trap - WINCH
    revise_leave_alt_screen_keep_tmp

    if (( total_mutations > 0 )) && [[ -f "$REVISE_TMPDIR/journal.json" ]]; then
        revise_verify_and_rollback
        revise_export_journal_summary
        UI_CUSTOM_ACTIVE_INDEX=3
        revise_render_summary
    elif (( closed_via_esc )); then
        printf '\r\n'
        print_warn 'Revise closed.'
    else
        UI_CUSTOM_ACTIVE_INDEX=3
        revise_render_summary
    fi
}

revise_triage_loop() {
    local key k1 k2 type value idx visible_count
    local prev_cursor prev_offset reserved_lines need_full_redraw=1
    local _keep_tmp=''

    UI_TITLE_SUFFIX='Revise'
    UI_CUSTOM_STEPS=(Scan Triage Verify Summary)
    UI_CUSTOM_ACTIVE_INDEX=1
    UI_CUSTOM_CONTEXT="${C_SUBTLE}R:${revise_count_r:-$REVISE_COUNT_R} recoverable${RESET}  ${C_CHROME}·${RESET}  ${C_SUBTLE}B:${REVISE_COUNT_B} broken${RESET}  ${C_CHROME}·${RESET}  ${C_SUBTLE}D:${REVISE_COUNT_D} dead code${RESET}"

    revise_cursor=0
    revise_offset=0
    revise_mode='normal'
    revise_help_visible=0
    revise_rendered_once=0
    revise_search=''

    if [[ "$REVISE_ENTRY_MODE" == 'recover' ]]; then
        revise_filter='imports'
        revise_notice='Recover mode: showing recoverable & broken imports (F -> X for all).'
    else
        revise_filter='all'
        revise_notice=''
    fi

    revise_refresh_term_size
    ui_build_wordmark
    ui_build_progress

    trap 'revise_term_resized=1' WINCH
    start_ui

    while true; do
        if (( need_full_redraw || revise_term_resized || ! revise_rendered_once )); then
            draw_revise_full
            need_full_redraw=0
        fi

        if ! IFS= read -rsn1 key; then
            trap - WINCH
            cleanup_ui
            return 2
        fi

        if [[ "$revise_mode" == 'filter' ]]; then
            if [[ "$key" == $'\x1b' ]]; then
                read -rsn2 -t 0.05 _ || true
                revise_mode='normal'
                revise_notice=''
                if (( ! ui_viewport_compact && ! revise_term_resized && revise_rendered_once && revise_footer_row > 0 )); then
                    draw_revise_footer
                else
                    need_full_redraw=1
                fi
                continue
            fi

            case "$key" in
                r|R) revise_filter='R' ;;
                b|B) revise_filter='B' ;;
                i|I) revise_filter='imports' ;;
                d|D) revise_filter='D' ;;
                p|P) revise_filter='pending' ;;
                x|X) revise_filter='all' ;;
                *)
                    revise_notice='Unknown filter. Use R, B, I, D, P or X.'
                    revise_mode='normal'
                    need_full_redraw=1
                    continue
                    ;;
            esac

            revise_cursor=0
            revise_offset=0
            revise_jump_first_item=1
            revise_mode='normal'
            if [[ "$revise_filter" == 'all' ]]; then
                revise_notice='Filter cleared.'
            else
                revise_notice="Filter: $(revise_filter_label)"
            fi
            need_full_redraw=1
            continue
        fi

        if [[ -z "$key" ]] || [[ "$key" == 'q' || "$key" == 'Q' ]]; then
            break
        fi

        if [[ "$key" == $'\x1b' ]]; then
            k1=''
            k2=''
            read -rsn1 -t 0.2 k1 || true
            if [[ -z "$k1" ]]; then
                revise_finish_session 1
                return 0
            fi

            if [[ "$k1" == '[' ]]; then
                read -rsn1 -t 0.2 k2 || true
                visible_count=${#revise_vis_types[@]}
                if (( visible_count > 0 )); then
                    prev_cursor=$revise_cursor
                    prev_offset=$revise_offset
                    case "$k2" in
                        A) ((revise_cursor > 0)) && ((revise_cursor--)) ;;
                        B) ((revise_cursor < visible_count - 1)) && ((revise_cursor++)) ;;
                    esac
                    if (( revise_cursor != prev_cursor )); then
                        reserved_lines=16
                        (( revise_help_visible )) && reserved_lines=26
                        reserved_lines=$((reserved_lines + REVISE_DISTRIBUTION_LINE_COUNT))
                        ui_selector_viewport revise_offset "$revise_cursor" "$visible_count" "$reserved_lines" "$revise_term_rows"
                        if (( revise_offset == prev_offset && ! revise_term_resized && revise_rendered_once )); then
                            draw_revise_move "$prev_cursor" "$revise_cursor"
                        else
                            need_full_redraw=1
                        fi
                    fi
                fi
            fi
            continue
        fi

        visible_count=${#revise_vis_types[@]}

        case "$key" in
            $'\t'|' ')
                revise_notice=''
                if (( visible_count == 0 )); then
                    revise_notice='No visible items.'
                    need_full_redraw=1
                    continue
                fi
                if [[ "${revise_vis_types[$revise_cursor]}" == 'dir' ]]; then
                    if revise_view_is_filtered; then
                        revise_notice='Filtered views auto-expand matching directories.'
                    else
                        value="${revise_vis_vals[$revise_cursor]}"
                        if [[ "${revise_expanded[$value]}" == '1' ]]; then
                            revise_expanded["$value"]=0
                        else
                            revise_expanded["$value"]=1
                        fi
                    fi
                    need_full_redraw=1
                fi
                ;;

            '/')
                if ! prompt_revise_search; then
                    trap - WINCH
                    cleanup_ui
                    return 2
                fi
                need_full_redraw=1
                ;;

            f|F)
                revise_mode='filter'
                revise_notice=''
                if (( ! ui_viewport_compact && ! revise_term_resized && revise_rendered_once && revise_footer_row > 0 )); then
                    draw_revise_footer
                else
                    need_full_redraw=1
                fi
                ;;

            v|V)
                revise_notice=''
                if (( visible_count == 0 )) || [[ "${revise_vis_types[$revise_cursor]}" != 'item' ]]; then
                    revise_notice='Select a finding item to preview.'
                    need_full_redraw=1
                    continue
                fi
                revise_preview_item "${revise_vis_idxs[$revise_cursor]}" || return $?
                need_full_redraw=1
                ;;

            r|R)
                revise_notice=''
                if (( visible_count == 0 )) || [[ "${revise_vis_types[$revise_cursor]}" != 'item' ]]; then
                    revise_notice='Select a finding item first.'
                    need_full_redraw=1
                    continue
                fi
                idx="${revise_vis_idxs[$revise_cursor]}"
                if [[ "${revise_badges[$idx]}" != 'R' ]]; then
                    revise_notice='[R] Restore is available only for recoverable symbols (R).'
                    need_full_redraw=1
                    continue
                fi
                revise_action_restore "$idx" || return $?
                need_full_redraw=1
                ;;

            d|D)
                revise_notice=''
                if (( visible_count == 0 )) || [[ "${revise_vis_types[$revise_cursor]}" != 'item' ]]; then
                    revise_notice='Select a finding item first.'
                    need_full_redraw=1
                    continue
                fi
                idx="${revise_vis_idxs[$revise_cursor]}"
                revise_action_remove "$idx" || return $?
                need_full_redraw=1
                ;;

            s|S)
                revise_notice=''
                if (( visible_count == 0 )) || [[ "${revise_vis_types[$revise_cursor]}" != 'item' ]]; then
                    revise_notice='Select a dead-code item first.'
                    need_full_redraw=1
                    continue
                fi
                idx="${revise_vis_idxs[$revise_cursor]}"
                if [[ "${revise_badges[$idx]}" != 'D' ]]; then
                    revise_notice='[S] SafeList is available for dead-code exports (D).'
                    need_full_redraw=1
                    continue
                fi
                revise_action_safelist "$idx"
                if (( ! ui_viewport_compact && ! revise_term_resized && revise_rendered_once )); then
                    draw_revise_row_update "$revise_cursor"
                else
                    need_full_redraw=1
                fi
                ;;

            i|I)
                revise_notice=''
                if (( visible_count == 0 )) || [[ "${revise_vis_types[$revise_cursor]}" != 'item' ]]; then
                    revise_notice='Select a finding item first.'
                    need_full_redraw=1
                    continue
                fi
                idx="${revise_vis_idxs[$revise_cursor]}"
                local ignore_rc=0
                revise_action_ignore "$idx" || ignore_rc=$?
                if (( ignore_rc == 2 )); then
                    return 2
                elif (( ignore_rc == 10 )) || revise_has_any_siblings "$idx"; then
                    need_full_redraw=1
                elif (( ! ui_viewport_compact && ! revise_term_resized && revise_rendered_once )); then
                    draw_revise_row_update "$revise_cursor"
                else
                    need_full_redraw=1
                fi
                ;;

            g|G)
                revise_leave_alt_screen_keep_tmp
                printf '\n'
                if revise_run_scan --keep-baseline && revise_load_results; then
                    UI_CUSTOM_CONTEXT="${C_SUBTLE}R:${REVISE_COUNT_R} recoverable${RESET}  ${C_CHROME}·${RESET}  ${C_SUBTLE}B:${REVISE_COUNT_B} broken${RESET}  ${C_CHROME}·${RESET}  ${C_SUBTLE}D:${REVISE_COUNT_D} dead code${RESET}"
                    revise_notice='Re-scan complete.'
                else
                    revise_notice='Re-scan failed.'
                fi
                start_ui
                revise_cursor=0
                revise_offset=0
                need_full_redraw=1
                ;;

            h|H|'?')
                revise_notice=''
                if (( revise_help_visible )); then
                    revise_help_visible=0
                else
                    revise_help_visible=1
                fi
                need_full_redraw=1
                ;;
        esac
    done

    revise_finish_session 0
    return 0
}

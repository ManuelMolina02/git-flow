# [MODULE TARGET: src/selector.sh]
# Change selector state
declare -a selected=()
declare -a dirs=()
declare -A expanded=()
declare -a visible_types=()
declare -a visible_values=()
declare -a visible_file_indexes=()
declare -a visible_tree_prefixes=()
declare -a file_labels=()
declare -a file_colors=()
declare -A dir_total_counts=()
declare -A path_depths=()

selector_term_rows=24
selector_term_resized=0
selector_rendered_once=0
selector_list_start_row=1
selector_view_row=0
selector_selected_row=0
selector_footer_row=0
selector_selected_count=0
selector_visible_change_count=0
selector_hint_cache_width=0
selector_hint_normal=''
selector_hint_select=''
selector_hint_filter=''

reset_change_state() {
    local i
    selected=() dirs=() expanded=()
    visible_types=() visible_values=() visible_file_indexes=() visible_tree_prefixes=()
    file_labels=() file_colors=()
    dir_total_counts=() path_depths=()
    selector_cursor=0
    selector_offset=0
    selector_mode='normal'
    selector_notice=''
    selector_help_visible=0
    selector_filter='all'
    selector_search=''
    selector_rendered_once=0
    selector_selected_count=0
    for i in "${!files[@]}"; do selected[$i]=0; done
}
reset_change_state

load_changes() {
    local rc=0
    read_changes files statuses original_paths || rc=$?
    reset_change_state
    (( rc == 0 )) || return "$rc"
    build_directories
    precompute_selector_metadata
    build_change_distribution_cache
    return 0
}

# [MODULE TARGET: src/selector.sh]
# ---------- Build directories ----------
add_dir() {
    local dir="$1"
    local existing

    [[ -z "$dir" || "$dir" == '.' ]] && return

    for existing in "${dirs[@]}"; do
        [[ "$existing" == "$dir" ]] && return
    done

    dirs+=("$dir")
}

build_directories() {
    local file path dir

    dirs=()
    expanded=()

    for file in "${files[@]}"; do
        path="$file"

        while [[ "$path" == */* ]]; do
            path="${path%/*}"
            add_dir "$path"
        done
    done

    for dir in "${dirs[@]}"; do
        expanded["$dir"]=0
    done
}

# Precompute labels, colors, depths and directory counts once (zero subshells).
precompute_selector_metadata() {
    local i status label color file dir slashes count

    file_labels=()
    file_colors=()
    dir_total_counts=()
    path_depths=()

    for i in "${!files[@]}"; do
        status="${statuses[$i]}"
        if [[ "$status" == '??' ]]; then
            label='?'
            color="$C_UNTRACKED"
        elif [[ "$status" == *R* ]]; then
            label='R'
            color="$C_RENAMED"
        elif [[ "$status" == *C* ]]; then
            label='C'
            color="$C_COPIED"
        elif [[ "$status" == *D* ]]; then
            label='D'
            color="$C_DELETED"
        elif [[ "$status" == *A* ]]; then
            label='A'
            color="$C_ADDED"
        else
            label='M'
            color="$C_MODIFIED"
        fi
        file_labels[$i]="$label"
        file_colors[$i]="$color"

        file="${files[$i]}"
        slashes="${file//[^\/]/}"
        path_depths["$file"]="${#slashes}"
    done

    for dir in "${dirs[@]}"; do
        slashes="${dir//[^\/]/}"
        path_depths["$dir"]="${#slashes}"
        count=0
        for i in "${!files[@]}"; do
            [[ "${files[$i]}" == "$dir/"* ]] && ((count++))
        done
        dir_total_counts["$dir"]=$count
    done
}

# [MODULE TARGET: src/selector.sh]
# ---------- Change selector helpers (zero-subshell hot path) ----------
is_selected() {
    [[ "${selected[$1]}" == '1' ]]
}

status_label() {
    local status="$1"

    # Keep untracked separate from tracked additions.
    if [[ "$status" == '??' ]]; then
        echo '?'
    elif [[ "$status" == *R* ]]; then
        echo 'R'
    elif [[ "$status" == *C* ]]; then
        echo 'C'
    elif [[ "$status" == *D* ]]; then
        echo 'D'
    elif [[ "$status" == *A* ]]; then
        echo 'A'
    else
        echo 'M'
    fi
}

status_color() {
    case "$1" in
        A) echo "$C_ADDED" ;;
        M) echo "$C_MODIFIED" ;;
        D) echo "$C_DELETED" ;;
        R) echo "$C_RENAMED" ;;
        C) echo "$C_COPIED" ;;
        '?') echo "$C_UNTRACKED" ;;
        *) echo "$C_TEXT" ;;
    esac
}

view_is_filtered() {
    [[ "$selector_filter" != 'all' || -n "$selector_search" ]]
}

file_matches_view() {
    local index="$1"
    local label="${file_labels[$index]}"
    local file="${files[$index]}"
    local search_lower file_lower

    if [[ "$selector_filter" != 'all' && "$label" != "$selector_filter" ]]; then
        return 1
    fi

    if [[ -n "$selector_search" ]]; then
        search_lower="${selector_search,,}"
        file_lower="${file,,}"
        [[ "$file_lower" != *"$search_lower"* ]] && return 1
    fi

    return 0
}

compute_visible_change_count() {
    local i count=0

    for i in "${!files[@]}"; do
        file_matches_view "$i" && ((count++))
    done

    selector_visible_change_count=$count
}

recompute_selected_count() {
    local i count=0
    for i in "${!files[@]}"; do
        [[ "${selected[$i]}" == '1' ]] && ((count++))
    done
    selector_selected_count=$count
}

dir_has_visible_files() {
    local dir="$1"
    local i

    for i in "${!files[@]}"; do
        [[ "${files[$i]}" != "$dir/"* ]] && continue
        file_matches_view "$i" && return 0
    done

    return 1
}

dir_visible_change_count_into() {
    local -n out_count=$1
    local dir="$2"
    local i count=0

    for i in "${!files[@]}"; do
        [[ "${files[$i]}" != "$dir/"* ]] && continue
        file_matches_view "$i" && ((count++))
    done

    out_count=$count
}

dir_selection_state_into() {
    local -n out_state=$1
    local dir="$2"
    local total=0 checked=0 i

    for i in "${!files[@]}"; do
        [[ "${files[$i]}" != "$dir/"* ]] && continue

        # In a filtered/search view, directory selection reflects only visible files.
        if view_is_filtered && ! file_matches_view "$i"; then
            continue
        fi

        ((total++))
        [[ "${selected[$i]}" == '1' ]] && ((checked++))
    done

    if (( total == 0 || checked == 0 )); then
        out_state='none'
    elif (( checked == total )); then
        out_state='all'
    else
        out_state='partial'
    fi
}

toggle_directory() {
    local dir="$1"
    local state='' value i

    dir_selection_state_into state "$dir"

    if [[ "$state" == 'all' ]]; then
        value=0
    else
        value=1
    fi

    for i in "${!files[@]}"; do
        [[ "${files[$i]}" != "$dir/"* ]] && continue

        if view_is_filtered && ! file_matches_view "$i"; then
            continue
        fi

        if [[ "${selected[$i]}" != "$value" ]]; then
            selected[$i]=$value
            if (( value == 1 )); then
                ((selector_selected_count++))
            else
                ((selector_selected_count--))
            fi
        fi
    done
}

toggle_file() {
    local index="$1"

    if [[ "${selected[$index]}" == '1' ]]; then
        selected[$index]=0
        ((selector_selected_count--))
    else
        selected[$index]=1
        ((selector_selected_count++))
    fi
}

toggle_status_group() {
    local target_label="$1"
    local i label matched=0 all_selected=1 new_value scope_word='file(s)'

    for i in "${!statuses[@]}"; do
        label="${file_labels[$i]}"
        [[ "$label" != "$target_label" ]] && continue

        # When a view is filtered/searched, group selection is scoped to what is visible.
        if view_is_filtered && ! file_matches_view "$i"; then
            continue
        fi

        ((matched++))
        if [[ "${selected[$i]}" != '1' ]]; then
            all_selected=0
        fi
    done

    if (( matched == 0 )); then
        selector_notice="No visible files with status $target_label."
        return 0
    fi

    view_is_filtered && scope_word='visible file(s)'

    if (( all_selected == 1 )); then
        new_value=0
        selector_notice="Deselected $matched $scope_word with status $target_label."
    else
        new_value=1
        selector_notice="Selected $matched $scope_word with status $target_label."
    fi

    for i in "${!statuses[@]}"; do
        label="${file_labels[$i]}"
        [[ "$label" != "$target_label" ]] && continue

        if view_is_filtered && ! file_matches_view "$i"; then
            continue
        fi

        selected[$i]=$new_value
    done
    recompute_selected_count
}

select_visible_changes() {
    local i count=0

    for i in "${!files[@]}"; do
        if file_matches_view "$i"; then
            selected[$i]=1
            ((count++))
        fi
    done

    recompute_selected_count
    selector_notice="Selected $count visible file(s)."
}

# [MODULE TARGET: src/selector.sh]
# ---------- Visible change tree (with precomputed box-drawing connectors) ----------
build_visible_tree() {
    visible_types=()
    visible_values=()
    visible_file_indexes=()
    visible_tree_prefixes=()
    build_level '' ''
}

build_level() {
    local parent="$1" prefix="${2:-}"
    local dir parentdir file fileparent i c n is_last connector next_prefix
    local -a child_types=() child_vals=() child_idxs=()

    # Direct child directories. Empty directories are hidden in filtered views.
    for dir in "${dirs[@]}"; do
        parentdir="${dir%/*}"
        [[ "$dir" != */* ]] && parentdir=''

        if [[ "$parentdir" == "$parent" ]]; then
            if view_is_filtered && ! dir_has_visible_files "$dir"; then
                continue
            fi
            child_types+=('dir')
            child_vals+=("$dir")
            child_idxs+=('-1')
        fi
    done

    # Direct child files.
    for i in "${!files[@]}"; do
        file="${files[$i]}"
        fileparent="${file%/*}"
        [[ "$file" != */* ]] && fileparent=''

        if [[ "$fileparent" == "$parent" ]] && file_matches_view "$i"; then
            child_types+=('file')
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

        visible_types+=("${child_types[$c]}")
        visible_values+=("${child_vals[$c]}")
        visible_file_indexes+=("${child_idxs[$c]}")
        visible_tree_prefixes+=("$connector")

        if [[ "${child_types[$c]}" == 'dir' ]]; then
            dir="${child_vals[$c]}"
            # Active filters/search auto-expand matching paths so results are visible.
            if [[ "${expanded[$dir]}" == '1' ]] || view_is_filtered; then
                build_level "$dir" "$next_prefix"
            fi
        fi
    done
}

# [MODULE TARGET: src/selector.sh]
# Review/help interactions belong to the selector feature.
# ---------- Review / help UI ----------
append_selector_help_panel() {
    local -n out_buf=$1
    local box_w=$UI_WIDTH inner=$((UI_WIDTH - 4))
    local line='' title_s right_s cap_l='' cap_r='' col_l='' col_r=''
    local col_w half_w desc_l desc_r w_l=0 w_r=0 i
    local -a left_keys=('↑ / ↓' 'Space' 'Tab' 'Enter' 'Ctrl+A' 'Ctrl+D' 'Esc')
    local -a left_desc=('Move cursor' 'Toggle item' 'Expand / collapse' 'Confirm selection' 'Select scope' 'Clear selection' 'Cancel')
    local -a right_keys=('S' 'F' '/' 'V' 'H / ?' 'Ctrl+C' '')
    local -a right_desc=('Select by status' 'Filter by status' 'Search paths' 'Diff preview' 'Toggle help' 'Abort session' '')

    out_buf+="${CLEAR_EOL}"$'\n'

    title_s="${C_ACCENT}${ICON_INFO}${RESET} ${BOLD}${C_TEXT}GitFlow Help${RESET}"
    right_s="${C_MUTED}H to close${RESET}"
    ui_box_top_into line "$box_w" "$title_s" 14 "$right_s" 10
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

# Colorize unified diff lines cleanly using our design-system palette and a subtle left rail.
render_diff_stream() {
    local diff_line
    while IFS= read -r diff_line || [[ -n "$diff_line" ]]; do
        if [[ "$diff_line" == 'diff --git '* || "$diff_line" == 'index '* ||
              "$diff_line" == 'new file mode '* || "$diff_line" == 'deleted file mode '* ||
              "$diff_line" == 'similarity index '* || "$diff_line" == 'rename '* ]]; then
            printf '%s%s%s%s %s%s%s\n' "$UI_GUTTER" "$C_CHROME" "$BOX_V" "$RESET" "$C_CHROME" "$diff_line" "$RESET"
        elif [[ "$diff_line" == '--- '* || "$diff_line" == '+++ '* ]]; then
            printf '%s%s%s%s %s%s%s\n' "$UI_GUTTER" "$C_CHROME" "$BOX_V" "$RESET" "$C_MUTED" "$diff_line" "$RESET"
        elif [[ "$diff_line" == '@@ '* ]]; then
            printf '%s%s%s%s %s%s%s%s\n' "$UI_GUTTER" "$C_CHROME" "$BOX_V" "$RESET" "$C_INFO" "$BOLD" "$diff_line" "$RESET"
        elif [[ "$diff_line" == '+'* ]]; then
            printf '%s%s%s%s %s%s%s\n' "$UI_GUTTER" "$C_ADDED" "$BOX_V" "$RESET" "$C_ADDED" "$diff_line" "$RESET"
        elif [[ "$diff_line" == '-'* ]]; then
            printf '%s%s%s%s %s%s%s\n' "$UI_GUTTER" "$C_DELETED" "$BOX_V" "$RESET" "$C_DELETED" "$diff_line" "$RESET"
        else
            printf '%s%s%s%s %s%s%s\n' "$UI_GUTTER" "$C_CHROME" "$BOX_V" "$RESET" "$C_SUBTLE" "$diff_line" "$RESET"
        fi
    done
}

render_diff_section_header() {
    local label="$1" color="$2" rule=''
    printf '\n%s%s%s%s %s%s%s\n' "$UI_GUTTER" "$color" "$ICON_INFO" "$RESET" "$BOLD$color" "$label" "$RESET"
    ui_rule_into rule
    printf '%s\n' "$rule"
}

preview_change() {
    local index="$1"
    local file status original x_status y_status label color
    local has_preview=0 box_w inner val_max disp='' w=0 line='' rule='' cap=''
    local status_badge='' status_badge_w=0
    local -a preview_paths=()

    file="${files[$index]}"
    status="${statuses[$index]}"
    original="${original_paths[$index]}"
    label="${file_labels[$index]}"
    color="${file_colors[$index]}"
    x_status="${status:0:1}"
    y_status="${status:1:1}"

    preview_paths+=("$file")
    [[ -n "$original" ]] && preview_paths+=("$original")

    # Leave the alternate screen so long diffs can use the terminal scrollback.
    cleanup_ui
    ui_refresh_term_size
    printf '%s' "$CLEAR_SCREEN"

    box_w=$UI_WIDTH
    inner=$((box_w - 4))
    val_max=$((inner - 13))
    (( val_max >= 12 )) || val_max=12

    case "$label" in
        A) status_badge='Added' ;;
        M) status_badge='Modified' ;;
        D) status_badge='Deleted' ;;
        R) status_badge='Renamed' ;;
        C) status_badge='Copied' ;;
        '?') status_badge='Untracked' ;;
        *) status_badge="$label" ;;
    esac
    status_badge_w=${#status_badge}

    printf '\n'
    ui_box_top_into line "$box_w" "${C_ACCENT}${ICON_BRAND}${RESET} ${BOLD}${C_TEXT}GITFLOW — DIFF PREVIEW${RESET}" 24 \
        "${color}${BOLD}${status_badge}${RESET}" "$status_badge_w"
    printf '%s\n' "$line"

    ui_truncate_into disp "$file" "$val_max"
    ui_strwidth_into w "$disp"
    ui_box_row_into line "$box_w" " ${C_MUTED}File:     ${RESET}${C_TEXT}${BOLD}${disp}${RESET}" $((11 + w))
    printf '%s\n' "$line"

    if [[ -n "$original" ]]; then
        ui_truncate_into disp "$original" "$val_max"
        ui_strwidth_into w "$disp"
        ui_box_row_into line "$box_w" " ${C_MUTED}Original: ${RESET}${C_SUBTLE}${disp}${RESET}" $((11 + w))
        printf '%s\n' "$line"
    fi

    ui_strwidth_into w "$status"
    ui_box_row_into line "$box_w" " ${C_MUTED}Status:   ${RESET}${color}${BOLD}${status}${RESET}" $((11 + w))
    printf '%s\n' "$line"

    ui_box_bottom_into line "$box_w"
    printf '%s\n' "$line"

    if [[ "$status" == '??' ]]; then
        render_diff_section_header 'Untracked file' "$C_UNTRACKED"
        git --literal-pathspecs --no-pager diff --no-index --color=never -- /dev/null "$file" | render_diff_stream || true
        has_preview=1
    else
        # X (first porcelain column) represents the index/staged state.
        if [[ "$x_status" != ' ' && "$x_status" != '?' ]]; then
            if ! git --literal-pathspecs --no-pager diff --cached --quiet -- "${preview_paths[@]}"; then
                render_diff_section_header 'Staged changes' "$C_ADDED"
                git --literal-pathspecs --no-pager diff --cached --color=never -- "${preview_paths[@]}" | render_diff_stream || true
                has_preview=1
            fi
        fi

        # Y (second porcelain column) represents the working-tree state.
        if [[ "$y_status" != ' ' && "$y_status" != '?' ]]; then
            if ! git --literal-pathspecs --no-pager diff --quiet -- "${preview_paths[@]}"; then
                render_diff_section_header 'Unstaged changes' "$C_MODIFIED"
                git --literal-pathspecs --no-pager diff --color=never -- "${preview_paths[@]}" | render_diff_stream || true
                has_preview=1
            fi
        fi

        # Defensive fallback for status combinations Git may report differently.
        if (( has_preview == 0 )); then
            if ! git --literal-pathspecs --no-pager diff HEAD --quiet -- "${preview_paths[@]}" 2>/dev/null; then
                render_diff_section_header 'Changes against HEAD' "$C_INFO"
                git --literal-pathspecs --no-pager diff HEAD --color=never -- "${preview_paths[@]}" | render_diff_stream || true
                has_preview=1
            fi
        fi
    fi

    if (( has_preview == 0 )); then
        printf '\n'
        print_warn 'No textual diff is available for this file.'
    fi

    printf '\n'
    ui_rule_into rule
    printf '%s\n' "$rule"
    ui_keycap_into cap 'Any key'
    printf '%s%s %sPress any key to return to the selector...%s' "$UI_GUTTER" "$cap" "$C_MUTED" "$RESET"
    local return_key extra_key
    IFS= read -rsn1 return_key || return 2

    # Drain the remaining bytes of an escape sequence (for example arrow keys)
    # so they are not interpreted as selector commands after the preview closes.
    if [[ "$return_key" == $'\x1b' ]]; then
        extra_key=''
        read -rsn2 -t 0.05 extra_key || true
    fi

    printf '\n'
    start_ui
}

# [MODULE TARGET: src/selector.sh]
# ---------- Zero-flicker buffered & incremental Change Selector UI ----------
selector_refresh_term_size() {
    ui_refresh_term_size "${1:-}"
    selector_term_rows=$UI_TERM_ROWS
    selector_term_resized=0
}

format_selector_selected_line_into() {
    local -n __fssl_out=$1
    local sel_color="$C_SUBTLE"
    (( selector_selected_count > 0 )) && sel_color="$C_ACCENT"
    __fssl_out="${UI_GUTTER}${C_MUTED}Selected:${RESET} ${sel_color}${BOLD}${selector_selected_count}${RESET} ${C_CHROME}/${RESET} ${C_MUTED}${#files[@]}${RESET}${CLEAR_EOL}"
}

# Format a single visible row (at index $2) into nameref $1 (zero subshells).
format_selector_row_into() {
    local -n out_row=$1
    local idx="$2"
    local type="${visible_types[$idx]}"
    local value="${visible_values[$idx]}"
    local file_index="${visible_file_indexes[$idx]}"
    local tree_prefix="${visible_tree_prefixes[$idx]}"
    local state='' cb_icon cb_color arrow name label color name_color
    local dir_count dir_visible_count=0 count_str=''

    if [[ "$type" == 'dir' ]]; then
        dir_selection_state_into state "$value"
        dir_count="${dir_total_counts[$value]:-0}"

        case "$state" in
            all)     cb_icon=$ICON_CHECK_ON;      cb_color="${C_ACCENT}${BOLD}" ;;
            partial) cb_icon=$ICON_CHECK_PARTIAL; cb_color="${C_WARN}${BOLD}" ;;
            *)       cb_icon=$ICON_CHECK_OFF;     cb_color="$C_CHROME" ;;
        esac

        if view_is_filtered || [[ "${expanded[$value]}" == '1' ]]; then
            arrow=$ICON_DIR_OPEN
        else
            arrow=$ICON_DIR_CLOSED
        fi

        name="${value##*/}"

        if view_is_filtered; then
            dir_visible_change_count_into dir_visible_count "$value"
            count_str="(${dir_visible_count}/${dir_count})"
        else
            count_str="(${dir_count})"
        fi

        if [[ "$idx" == "$selector_cursor" ]]; then
            out_row="${UI_GUTTER}${C_ACCENT}${BOLD}${ICON_POINTER}${RESET} ${BG_ROW_ACTIVE} ${tree_prefix:+${C_CHROME}${tree_prefix}}${cb_color}${cb_icon}${RESET}${BG_ROW_ACTIVE} ${C_ACCENT_SOFT}${arrow} ${C_INFO}${BOLD}${name}/${RESET}${BG_ROW_ACTIVE} ${C_MUTED}${count_str} ${RESET}${CLEAR_EOL}"
        else
            out_row="${UI_GUTTER}   ${tree_prefix:+${C_CHROME}${tree_prefix}}${cb_color}${cb_icon}${RESET} ${C_MUTED}${arrow} ${C_INFO}${BOLD}${name}/${RESET} ${C_MUTED}${count_str}${RESET}${CLEAR_EOL}"
        fi
    else
        if [[ "${selected[$file_index]}" == '1' ]]; then
            cb_icon=$ICON_CHECK_ON
            cb_color="${C_ACCENT}${BOLD}"
            name_color="$C_TEXT"
        else
            cb_icon=$ICON_CHECK_OFF
            cb_color="$C_CHROME"
            name_color="$C_SUBTLE"
        fi

        label="${file_labels[$file_index]}"
        color="${file_colors[$file_index]}"
        name="${value##*/}"

        if [[ "$idx" == "$selector_cursor" ]]; then
            out_row="${UI_GUTTER}${C_ACCENT}${BOLD}${ICON_POINTER}${RESET} ${BG_ROW_ACTIVE} ${tree_prefix:+${C_CHROME}${tree_prefix}}${cb_color}${cb_icon}${RESET}${BG_ROW_ACTIVE} ${color}${BOLD}${label}  ${C_TEXT}${name} ${RESET}${CLEAR_EOL}"
        else
            out_row="${UI_GUTTER}   ${tree_prefix:+${C_CHROME}${tree_prefix}}${cb_color}${cb_icon}${RESET} ${color}${BOLD}${label}${RESET}  ${name_color}${name}${RESET}${CLEAR_EOL}"
        fi
    fi
}

ensure_selector_hint_cache() {
    (( selector_hint_cache_width == UI_WIDTH )) && [[ -n "$selector_hint_normal" ]] && return 0
    local dummy=0
    selector_hint_normal=''
    selector_hint_select=''
    selector_hint_filter=''
    ui_hint_bar_into selector_hint_normal dummy \
        '↑↓|Move' 'Space|Select' 'Tab|Toggle' 'Enter|Confirm' '/|Search' 'F|Filter' 'V|Preview' 'H|Help' 'Esc|Cancel'
    ui_hint_bar_into selector_hint_select dummy \
        '@SELECT TYPE' 'A|Added' 'M|Modified' 'D|Deleted' 'R|Renamed' 'C|Copied' 'U|Untracked' 'Esc|Back'
    ui_hint_bar_into selector_hint_filter dummy \
        '@FILTER' 'A|Added' 'M|Modified' 'D|Deleted' 'R|Renamed' 'C|Copied' 'U|Untracked' 'X|Clear' 'Esc|Back'
    selector_hint_cache_width=$UI_WIDTH
}

append_selector_footer_body_into() {
    local -n __asfb_buf=$1
    ensure_selector_hint_cache
    case "$selector_mode" in
        select_status) __asfb_buf+="$selector_hint_select" ;;
        filter_status) __asfb_buf+="$selector_hint_filter" ;;
        *)             __asfb_buf+="$selector_hint_normal" ;;
    esac

    if [[ -n "$selector_notice" ]]; then
        __asfb_buf+="${UI_GUTTER}${C_ACCENT_SOFT}${ICON_INFO}${RESET} ${C_SUBTLE}${selector_notice}${RESET}${CLEAR_EOL}"$'\n'
    fi

    if (( selector_help_visible )); then
        append_selector_help_panel __asfb_buf
    fi
}

# Full single-write buffered frame render (no screen wipe, synchronized output).
draw_change_selector_full() {
    local count idx reserved_lines=16
    local frame_buf='' row_str='' cur_row=1 view_line='' sel_line='' rule=''
    local scroll_hint=''

    if (( selector_term_resized )); then
        selector_refresh_term_size force
        ui_build_wordmark
        ui_build_progress
        (( CHANGE_DISTRIBUTION_WIDTH == UI_WIDTH )) || build_change_distribution_cache
    fi

    build_visible_tree
    count=${#visible_types[@]}
    (( selector_cursor >= count )) && selector_cursor=$((count - 1))
    (( selector_cursor < 0 )) && selector_cursor=0
    (( selector_help_visible )) && reserved_lines=26
    reserved_lines=$((reserved_lines + CHANGE_DISTRIBUTION_LINE_COUNT))
    ui_selector_viewport selector_offset "$selector_cursor" "$count" "$reserved_lines" "$selector_term_rows"

    compute_visible_change_count

    frame_buf="${SYNC_START}${LINE_WRAP_OFF}${CURSOR_HOME}"
    cur_row=1
    selector_view_row=0
    selector_selected_row=0
    selector_footer_row=0

    if (( ! ui_viewport_compact )); then
        frame_buf+="$UI_WORDMARK_BUF"
        cur_row=$((cur_row + UI_WORDMARK_LINES))

        if [[ -n "$UI_PROGRESS_BUF" ]]; then
            frame_buf+="$UI_PROGRESS_BUF"
            cur_row=$((cur_row + UI_PROGRESS_LINES))
        fi

        if [[ -n "$CHANGE_DISTRIBUTION_CACHE" ]]; then
            frame_buf+="$CHANGE_DISTRIBUTION_CACHE"
            cur_row=$((cur_row + CHANGE_DISTRIBUTION_LINE_COUNT))
        fi

        if [[ -n "$CHANGE_STATUS_SUMMARY_LINE" ]]; then
            frame_buf+="${CHANGE_STATUS_SUMMARY_LINE}${CLEAR_EOL}"$'\n'
            ((cur_row++))
        fi

        selector_view_row=$cur_row
        if view_is_filtered; then
            view_line=''
            if [[ "$selector_filter" != 'all' ]]; then
                view_line+="Filter: ${selector_filter}"
            fi
            if [[ -n "$selector_search" ]]; then
                [[ -n "$view_line" ]] && view_line+='   '
                view_line+="Search: ${selector_search}"
            fi
            frame_buf+="${UI_GUTTER}${C_WARN}${ICON_INFO}${RESET} ${C_WARN}${view_line}${RESET} ${C_MUTED}(${selector_visible_change_count} visible)${RESET}${CLEAR_EOL}"$'\n'
        else
            frame_buf+="${UI_GUTTER}${C_MUTED}Showing all changes (${selector_visible_change_count})${RESET}${CLEAR_EOL}"$'\n'
        fi
        ((cur_row++))

        selector_selected_row=$cur_row
        format_selector_selected_line_into sel_line
        frame_buf+="${sel_line}"$'\n'
        ((cur_row++))

        frame_buf+="${CLEAR_EOL}"$'\n'
        ((cur_row++))

        if (( count > ui_viewport_size )); then
            scroll_hint="  ${C_MUTED}($((selector_offset + 1))–${ui_viewport_end} of ${count})${RESET}"
        fi
        frame_buf+="${UI_GUTTER}${BOLD}${C_TEXT}Select changes:${RESET}${scroll_hint}${CLEAR_EOL}"$'\n'
        ((cur_row++))
    fi

    selector_list_start_row=$cur_row

    if (( count == 0 )); then
        selector_cursor=0
        frame_buf+="${UI_GUTTER}${C_WARN}${ICON_WARN} No changes match the current filter/search.${RESET}${CLEAR_EOL}"$'\n'
        ((cur_row++))
    else
        for ((idx = selector_offset; idx < ui_viewport_end; idx++)); do
            format_selector_row_into row_str "$idx"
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
        selector_footer_row=$cur_row
        append_selector_footer_body_into frame_buf
    fi

    frame_buf+="${CLEAR_EOS}${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
    selector_rendered_once=1
}

# Incremental redraw from the filter/search bar downward (keeps header & stats untouched).
draw_change_selector_view_refresh() {
    local count idx reserved_lines=16
    local frame_buf='' row_str='' cur_row=$selector_view_row view_line='' sel_line='' rule=''
    local scroll_hint=''

    build_visible_tree
    count=${#visible_types[@]}
    (( selector_cursor >= count )) && selector_cursor=$((count - 1))
    (( selector_cursor < 0 )) && selector_cursor=0
    (( selector_help_visible )) && reserved_lines=26
    reserved_lines=$((reserved_lines + CHANGE_DISTRIBUTION_LINE_COUNT))
    ui_selector_viewport selector_offset "$selector_cursor" "$count" "$reserved_lines" "$selector_term_rows"

    if (( ui_viewport_compact )); then
        draw_change_selector_full
        return 0
    fi

    compute_visible_change_count

    frame_buf="${SYNC_START}${LINE_WRAP_OFF}"$'\033'"[${cur_row};1H"

    if view_is_filtered; then
        view_line=''
        if [[ "$selector_filter" != 'all' ]]; then
            view_line+="Filter: ${selector_filter}"
        fi
        if [[ -n "$selector_search" ]]; then
            [[ -n "$view_line" ]] && view_line+='   '
            view_line+="Search: ${selector_search}"
        fi
        frame_buf+="${UI_GUTTER}${C_WARN}${ICON_INFO}${RESET} ${C_WARN}${view_line}${RESET} ${C_MUTED}(${selector_visible_change_count} visible)${RESET}${CLEAR_EOL}"$'\n'
    else
        frame_buf+="${UI_GUTTER}${C_MUTED}Showing all changes (${selector_visible_change_count})${RESET}${CLEAR_EOL}"$'\n'
    fi
    ((cur_row++))

    selector_selected_row=$cur_row
    format_selector_selected_line_into sel_line
    frame_buf+="${sel_line}"$'\n'
    ((cur_row++))

    frame_buf+="${CLEAR_EOL}"$'\n'
    ((cur_row++))

    if (( count > ui_viewport_size )); then
        scroll_hint="  ${C_MUTED}($((selector_offset + 1))–${ui_viewport_end} of ${count})${RESET}"
    fi
    frame_buf+="${UI_GUTTER}${BOLD}${C_TEXT}Select changes:${RESET}${scroll_hint}${CLEAR_EOL}"$'\n'
    ((cur_row++))

    selector_list_start_row=$cur_row

    if (( count == 0 )); then
        selector_cursor=0
        frame_buf+="${UI_GUTTER}${C_WARN}${ICON_WARN} No changes match the current filter/search.${RESET}${CLEAR_EOL}"$'\n'
        ((cur_row++))
    else
        for ((idx = selector_offset; idx < ui_viewport_end; idx++)); do
            format_selector_row_into row_str "$idx"
            frame_buf+="${row_str}${ui_row_end}"
            ((cur_row++))
        done
    fi

    frame_buf+="${CLEAR_EOL}"$'\n'
    ((cur_row++))
    ui_rule_into rule
    frame_buf+="${rule}${CLEAR_EOL}"$'\n'
    ((cur_row++))
    selector_footer_row=$cur_row
    append_selector_footer_body_into frame_buf

    frame_buf+="${CLEAR_EOS}${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
}

# Incremental footer-only redraw for entering/exiting mode prompts (s/f/Esc).
draw_change_selector_footer() {
    local frame_buf="${SYNC_START}${LINE_WRAP_OFF}"$'\033'"[${selector_footer_row};1H"
    append_selector_footer_body_into frame_buf
    frame_buf+="${CLEAR_EOS}${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
}

# Incremental redraw for bulk/status/dir selection updates without repainting header/stats.
draw_change_selector_selection_refresh() {
    local row_num row_str='' sel_line='' frame_buf="${SYNC_START}${LINE_WRAP_OFF}" idx

    if (( selector_selected_row > 0 )); then
        format_selector_selected_line_into sel_line
        frame_buf+=$'\033'"[${selector_selected_row};1H${sel_line}"
    fi

    for ((idx = selector_offset; idx < ui_viewport_end; idx++)); do
        row_num=$((selector_list_start_row + idx - selector_offset))
        format_selector_row_into row_str "$idx"
        frame_buf+=$'\033'"[${row_num};1H${row_str}"
    done

    if (( selector_footer_row > 0 )); then
        frame_buf+=$'\033'"[${selector_footer_row};1H"
        append_selector_footer_body_into frame_buf
        frame_buf+="${CLEAR_EOS}"
    fi

    frame_buf+="${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
}

# Incremental 2-row redraw for cursor movement (↑/↓) when viewport did not scroll.
draw_change_selector_move() {
    local old_idx="$1" new_idx="$2"
    local old_row=$((selector_list_start_row + old_idx - selector_offset))
    local new_row=$((selector_list_start_row + new_idx - selector_offset))
    local old_str='' new_str='' frame_buf=''

    format_selector_row_into old_str "$old_idx"
    format_selector_row_into new_str "$new_idx"

    frame_buf="${SYNC_START}${LINE_WRAP_OFF}"
    frame_buf+=$'\033'"[${old_row};1H${old_str}"
    frame_buf+=$'\033'"[${new_row};1H${new_str}"
    frame_buf+="${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
}

# Incremental redraw for toggling a single file row (updates file row, visible
# parent directory checkboxes, and Selected: N counter in a single write).
draw_change_selector_toggle_file() {
    local target_idx="$1" file_path="$2"
    local row_num row_str='' sel_line='' frame_buf='' idx

    frame_buf="${SYNC_START}${LINE_WRAP_OFF}"

    if (( ! ui_viewport_compact && selector_selected_row > 0 )); then
        format_selector_selected_line_into sel_line
        frame_buf+=$'\033'"[${selector_selected_row};1H${sel_line}"
    fi

    row_num=$((selector_list_start_row + target_idx - selector_offset))
    format_selector_row_into row_str "$target_idx"
    frame_buf+=$'\033'"[${row_num};1H${row_str}"

    # Update any visible ancestor directories so ○/◐/◉ stays accurate.
    for ((idx = selector_offset; idx < ui_viewport_end; idx++)); do
        [[ "${visible_types[$idx]}" == 'dir' ]] || continue
        if [[ "$file_path" == "${visible_values[$idx]}/"* ]]; then
            row_num=$((selector_list_start_row + idx - selector_offset))
            format_selector_row_into row_str "$idx"
            frame_buf+=$'\033'"[${row_num};1H${row_str}"
        fi
    done

    frame_buf+="${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
}

draw_change_selector() {
    draw_change_selector_full
}

prompt_selector_search() {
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

    selector_search="$search_term"
    selector_cursor=0

    if [[ -n "$selector_search" ]]; then
        selector_notice="Search: $selector_search"
    else
        selector_notice='Search cleared.'
    fi
}

select_changes() {
    local key k1 k2 type value i visible_count
    local prev_cursor prev_offset reserved_lines need_full_redraw=1 had_notice

    UI_STEP='select'
    selector_mode='normal'
    selector_notice=''
    selector_help_visible=0
    selector_rendered_once=0
    selector_refresh_term_size
    (( CHANGE_DISTRIBUTION_WIDTH == UI_WIDTH )) || build_change_distribution_cache
    ui_build_wordmark
    ui_build_progress
    recompute_selected_count

    trap 'selector_term_resized=1' WINCH
    start_ui

    while true; do
        if (( need_full_redraw || selector_term_resized || ! selector_rendered_once )); then
            draw_change_selector_full
            need_full_redraw=0
        fi

        if ! IFS= read -rsn1 key; then
            trap - WINCH
            cleanup_ui
            return 2
        fi

        if [[ "$selector_mode" == 'select_status' ]]; then
            if [[ "$key" == $'\x1b' ]]; then
                selector_mode='normal'
                selector_notice=''
                if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && selector_footer_row > 0 )); then
                    draw_change_selector_footer
                else
                    need_full_redraw=1
                fi
                continue
            fi

            case "$key" in
                a|A) toggle_status_group 'A' ;;
                m|M) toggle_status_group 'M' ;;
                d|D) toggle_status_group 'D' ;;
                r|R) toggle_status_group 'R' ;;
                c|C) toggle_status_group 'C' ;;
                u|U) toggle_status_group '?' ;;
                *) selector_notice='Unknown status. Use A, M, D, R, C or U.' ;;
            esac

            selector_mode='normal'
            if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && ${#visible_types[@]} > 0 )); then
                draw_change_selector_selection_refresh
            else
                need_full_redraw=1
            fi
            continue
        fi

        if [[ "$selector_mode" == 'filter_status' ]]; then
            if [[ "$key" == $'\x1b' ]]; then
                selector_mode='normal'
                selector_notice=''
                if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && selector_footer_row > 0 )); then
                    draw_change_selector_footer
                else
                    need_full_redraw=1
                fi
                continue
            fi

            case "$key" in
                a|A) selector_filter='A' ;;
                m|M) selector_filter='M' ;;
                d|D) selector_filter='D' ;;
                r|R) selector_filter='R' ;;
                c|C) selector_filter='C' ;;
                u|U) selector_filter='?' ;;
                x|X) selector_filter='all' ;;
                *)
                    selector_notice='Unknown filter. Use A, M, D, R, C, U or X.'
                    selector_mode='normal'
                    if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && selector_footer_row > 0 )); then
                        draw_change_selector_footer
                    else
                        need_full_redraw=1
                    fi
                    continue
                ;;
            esac

            selector_cursor=0
            selector_offset=0
            selector_mode='normal'
            if [[ "$selector_filter" == 'all' ]]; then
                selector_notice='Status filter cleared.'
            else
                selector_notice="Filter: $selector_filter"
            fi
            if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && selector_view_row > 0 )); then
                draw_change_selector_view_refresh
            else
                need_full_redraw=1
            fi
            continue
        fi

        if [[ -z "$key" ]]; then
            break
        fi

        if [[ "$key" == $'\x1b' ]]; then
            k1=''
            k2=''
            read -rsn1 -t 0.2 k1 || true

            if [[ -z "$k1" ]]; then
                trap - WINCH
                cleanup_ui
                print_warn 'Cancelled.'
                return 2
            fi

            if [[ "$k1" == '[' ]]; then
                read -rsn1 -t 0.2 k2 || true

                visible_count=${#visible_types[@]}
                if (( visible_count > 0 )); then
                    prev_cursor=$selector_cursor
                    prev_offset=$selector_offset

                    case "$k2" in
                        A)
                            ((selector_cursor > 0)) && ((selector_cursor--))
                        ;;
                        B)
                            ((selector_cursor < visible_count - 1)) && ((selector_cursor++))
                        ;;
                    esac

                    if (( selector_cursor != prev_cursor )); then
                        reserved_lines=16
                        (( selector_help_visible )) && reserved_lines=26
                        reserved_lines=$((reserved_lines + CHANGE_DISTRIBUTION_LINE_COUNT))
                        ui_selector_viewport selector_offset "$selector_cursor" "$visible_count" "$reserved_lines" "$selector_term_rows"

                        if (( selector_offset == prev_offset && ! selector_term_resized && selector_rendered_once )); then
                            draw_change_selector_move "$prev_cursor" "$selector_cursor"
                        else
                            need_full_redraw=1
                        fi
                    fi
                fi
            fi

            continue
        fi

        case "$key" in
            ' ')
                had_notice=0
                [[ -n "$selector_notice" ]] && had_notice=1
                selector_notice=''
                visible_count=${#visible_types[@]}

                if (( visible_count == 0 )); then
                    selector_notice='No visible changes to select.'
                    need_full_redraw=1
                    continue
                fi

                type="${visible_types[$selector_cursor]}"
                value="${visible_values[$selector_cursor]}"

                if [[ "$type" == 'dir' ]]; then
                    toggle_directory "$value"
                    if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && visible_count > 0 )); then
                        draw_change_selector_selection_refresh
                    else
                        need_full_redraw=1
                    fi
                else
                    toggle_file "${visible_file_indexes[$selector_cursor]}"
                    if (( ! had_notice && ! selector_term_resized && selector_rendered_once )); then
                        draw_change_selector_toggle_file "$selector_cursor" "$value"
                    else
                        need_full_redraw=1
                    fi
                fi
            ;;

            $'\t')
                selector_notice=''
                visible_count=${#visible_types[@]}

                if (( visible_count == 0 )); then
                    selector_notice='No visible directory to expand.'
                    need_full_redraw=1
                    continue
                fi

                if view_is_filtered; then
                    selector_notice='Filtered views auto-expand matching directories.'
                    need_full_redraw=1
                    continue
                fi

                if [[ "${visible_types[$selector_cursor]}" == 'dir' ]]; then
                    value="${visible_values[$selector_cursor]}"

                    if [[ "${expanded[$value]}" == '1' ]]; then
                        expanded["$value"]=0
                    else
                        expanded["$value"]=1
                    fi
                    need_full_redraw=1
                fi
            ;;

            s|S)
                selector_mode='select_status'
                selector_notice=''
                if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && selector_footer_row > 0 )); then
                    draw_change_selector_footer
                else
                    need_full_redraw=1
                fi
            ;;

            f|F)
                selector_mode='filter_status'
                selector_notice=''
                if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && selector_footer_row > 0 )); then
                    draw_change_selector_footer
                else
                    need_full_redraw=1
                fi
            ;;

            '/')
                if ! prompt_selector_search; then
                    trap - WINCH
                    cleanup_ui
                    return 2
                fi
                if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && selector_view_row > 0 )); then
                    draw_change_selector_view_refresh
                else
                    need_full_redraw=1
                fi
            ;;

            v|V)
                selector_notice=''
                visible_count=${#visible_types[@]}

                if (( visible_count == 0 )); then
                    selector_notice='No visible file to preview.'
                    need_full_redraw=1
                    continue
                fi

                type="${visible_types[$selector_cursor]}"
                if [[ "$type" != 'file' ]]; then
                    selector_notice='Preview is available for files only.'
                    need_full_redraw=1
                    continue
                fi

                if ! preview_change "${visible_file_indexes[$selector_cursor]}"; then
                    trap - WINCH
                    cleanup_ui
                    return 2
                fi
                need_full_redraw=1
            ;;

            h|H|'?')
                selector_notice=''
                if (( selector_help_visible )); then
                    selector_help_visible=0
                else
                    selector_help_visible=1
                fi
                need_full_redraw=1
            ;;

            $'\x01')
                if view_is_filtered; then
                    select_visible_changes
                else
                    for i in "${!selected[@]}"; do
                        selected[$i]=1
                    done
                    recompute_selected_count
                    selector_notice='All changes selected.'
                fi
                if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && ${#visible_types[@]} > 0 )); then
                    draw_change_selector_selection_refresh
                else
                    need_full_redraw=1
                fi
            ;;

            $'\x04'|x|X)
                for i in "${!selected[@]}"; do
                    selected[$i]=0
                done
                selector_selected_count=0
                selector_notice='Selection cleared.'
                if (( ! ui_viewport_compact && ! selector_term_resized && selector_rendered_once && ${#visible_types[@]} > 0 )); then
                    draw_change_selector_selection_refresh
                else
                    need_full_redraw=1
                fi
            ;;
        esac
    done

    trap - WINCH
    cleanup_ui
    selector_mode='normal'
    selector_notice=''
    selector_help_visible=0
    return 0
}

print_selected_status_summary() {
    local i label
    local added=0 modified=0 deleted=0 renamed=0 copied=0 untracked=0
    local tok_a='' tok_m='' tok_d='' tok_r='' tok_c='' tok_u=''

    for i in "${!files[@]}"; do
        is_selected "$i" || continue
        label="${file_labels[$i]}"

        case "$label" in
            A) ((added++)) ;;
            M) ((modified++)) ;;
            D) ((deleted++)) ;;
            R) ((renamed++)) ;;
            C) ((copied++)) ;;
            '?') ((untracked++)) ;;
        esac
    done

    format_status_count_into tok_a 'A' "$added" "$C_ADDED"
    format_status_count_into tok_m 'M' "$modified" "$C_MODIFIED"
    format_status_count_into tok_d 'D' "$deleted" "$C_DELETED"
    format_status_count_into tok_r 'R' "$renamed" "$C_RENAMED"
    format_status_count_into tok_c 'C' "$copied" "$C_COPIED"
    format_status_count_into tok_u '?' "$untracked" "$C_UNTRACKED"

    printf '%s%sSelection:%s  %s  %s  %s  %s  %s  %s\n' \
        "$UI_GUTTER" "$C_MUTED" "$RESET" \
        "$tok_a" "$tok_m" "$tok_d" "$tok_r" "$tok_c" "$tok_u"
}

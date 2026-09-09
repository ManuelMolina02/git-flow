

# [MODULE TARGET: src/selector.sh]
# Change selector state
declare -a selected=()
declare -a dirs=()
declare -A expanded=()
declare -a visible_types=()
declare -a visible_values=()
declare -a visible_file_indexes=()
reset_change_state() {
    local i
    selected=() dirs=() expanded=()
    visible_types=() visible_values=() visible_file_indexes=()
    selector_cursor=0
    selector_offset=0
    selector_mode='normal'
    selector_notice=''
    selector_filter='all'
    selector_search=''
    for i in "${!files[@]}"; do selected[$i]=0; done
}
reset_change_state

load_changes() {
    local rc=0
    read_changes files statuses original_paths || rc=$?
    reset_change_state
    (( rc == 0 )) || return "$rc"
    build_directories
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

# [MODULE TARGET: src/selector.sh]
# ---------- Change selector helpers ----------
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
        A) echo "$GREEN" ;;
        M) echo "$YELLOW" ;;
        D) echo "$RED" ;;
        R|C) echo "$MAGENTA" ;;
        '?') echo "$CYAN" ;;
        *) echo "$WHITE" ;;
    esac
}

view_is_filtered() {
    [[ "$selector_filter" != 'all' || -n "$selector_search" ]]
}

file_matches_view() {
    local index="$1"
    local label file search_lower file_lower
    
    label=$(status_label "${statuses[$index]}")
    file="${files[$index]}"
    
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

visible_change_count() {
    local i count=0
    
    for i in "${!files[@]}"; do
        file_matches_view "$i" && ((count++))
    done
    
    echo "$count"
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

dir_change_count() {
    local dir="$1"
    local i count=0
    
    for i in "${!files[@]}"; do
        [[ "${files[$i]}" == "$dir/"* ]] && ((count++))
    done
    
    echo "$count"
}

dir_visible_change_count() {
    local dir="$1"
    local i count=0
    
    for i in "${!files[@]}"; do
        [[ "${files[$i]}" != "$dir/"* ]] && continue
        file_matches_view "$i" && ((count++))
    done
    
    echo "$count"
}

dir_selection_state() {
    local dir="$1"
    local total=0 checked=0 i
    
    for i in "${!files[@]}"; do
        [[ "${files[$i]}" != "$dir/"* ]] && continue
        
        # In a filtered/search view, directory selection reflects only visible files.
        if view_is_filtered && ! file_matches_view "$i"; then
            continue
        fi
        
        ((total++))
        is_selected "$i" && ((checked++))
    done
    
    if (( total == 0 || checked == 0 )); then
        echo 'none'
        elif (( checked == total )); then
        echo 'all'
    else
        echo 'partial'
    fi
}

toggle_directory() {
    local dir="$1"
    local state value i
    
    state=$(dir_selection_state "$dir")
    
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
        
        selected[$i]=$value
    done
}

toggle_file() {
    local index="$1"
    
    if is_selected "$index"; then
        selected[$index]=0
    else
        selected[$index]=1
    fi
}

toggle_status_group() {
    local target_label="$1"
    local i label matched=0 all_selected=1 new_value scope_word='file(s)'
    
    for i in "${!statuses[@]}"; do
        label=$(status_label "${statuses[$i]}")
        [[ "$label" != "$target_label" ]] && continue
        
        # When a view is filtered/searched, group selection is scoped to what is visible.
        if view_is_filtered && ! file_matches_view "$i"; then
            continue
        fi
        
        ((matched++))
        if ! is_selected "$i"; then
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
        label=$(status_label "${statuses[$i]}")
        [[ "$label" != "$target_label" ]] && continue
        
        if view_is_filtered && ! file_matches_view "$i"; then
            continue
        fi
        
        selected[$i]=$new_value
    done
}

select_visible_changes() {
    local i count=0
    
    for i in "${!files[@]}"; do
        if file_matches_view "$i"; then
            selected[$i]=1
            ((count++))
        fi
    done
    
    selector_notice="Selected $count visible file(s)."
}

# [MODULE TARGET: src/selector.sh]
# ---------- Visible change tree ----------
build_visible_tree() {
    visible_types=()
    visible_values=()
    visible_file_indexes=()
    build_level ''
}

build_level() {
    local parent="$1"
    local dir parentdir file fileparent i
    
    # Direct child directories. Empty directories are hidden in filtered views.
    for dir in "${dirs[@]}"; do
        parentdir="${dir%/*}"
        [[ "$dir" != */* ]] && parentdir=''
        
        if [[ "$parentdir" == "$parent" ]]; then
            if view_is_filtered && ! dir_has_visible_files "$dir"; then
                continue
            fi
            
            visible_types+=('dir')
            visible_values+=("$dir")
            visible_file_indexes+=('-1')
            
            # Active filters/search auto-expand matching paths so results are visible.
            if [[ "${expanded[$dir]}" == '1' ]] || view_is_filtered; then
                build_level "$dir"
            fi
        fi
    done
    
    # Direct child files.
    for i in "${!files[@]}"; do
        file="${files[$i]}"
        fileparent="${file%/*}"
        [[ "$file" != */* ]] && fileparent=''
        
        if [[ "$fileparent" == "$parent" ]] && file_matches_view "$i"; then
            visible_types+=('file')
            visible_values+=("$file")
            visible_file_indexes+=("$i")
        fi
    done
}

depth_of() {
    local path="$1"
    local slashes="${path//[^\/]/}"
    echo "${#slashes}"
}

# [MODULE TARGET: src/selector.sh]
# Review/help interactions belong to the selector feature.
# ---------- Review / help UI ----------
draw_help_menu() {
    local current
    current=$(get_current_branch)
    
    printf '\033[H\033[J'
    printf '%bGIT-UP HELP%b\n' "$BOLD" "$RESET"
    printf '%bBranch: %s%b\n\n' "$DIM" "$current" "$RESET"
    
    printf '%b%-12s %-18s %s%b\n' "$BOLD" 'Shortcut' 'Action' 'Description' "$RESET"
    printf '%b────────────────────────────────────────────────────────────────────────%b\n' "$DIM" "$RESET"
    
    printf '\n%bNavigation%b\n' "$BOLD" "$RESET"
    printf '%-12s %-18s %s\n' '↑ / ↓' 'Move cursor' 'Navigate visible files and directories.'
    printf '%-12s %-18s %s\n' 'TAB' 'Expand/collapse' 'Toggle the focused directory (disabled in filtered views).'
    printf '%-12s %-18s %s\n' 'ENTER' 'Confirm' 'Confirm the current file selection.'
    printf '%-12s %-18s %s\n' 'ESC' 'Cancel/back' 'Cancel the selector or leave a contextual mode.'
    
    printf '\n%bSelection%b\n' "$BOLD" "$RESET"
    printf '%-12s %-18s %s\n' 'SPACE' 'Toggle item' 'Select a file or the visible files inside a directory.'
    printf '%-12s %-18s %s\n' 'S' 'Select by type' 'Choose A/M/D/R/C/U and toggle that status group.'
    printf '%-12s %-18s %s\n' 'CTRL+A' 'Select scope' 'Select all changes, or only visible changes when filtered.'
    printf '%-12s %-18s %s\n' 'CTRL+D / X' 'Clear selection' 'Deselect every selected change.'
    
    printf '\n%bFilters & Search%b\n' "$BOLD" "$RESET"
    printf '%-12s %-18s %s\n' 'F' 'Filter by type' 'Show only A/M/D/R/C/U; X clears the status filter.'
    printf '%-12s %-18s %s\n' '/' 'Search path' 'Filter visible changes by filename or path; Enter clears search.'
    
    printf '\n%bReview%b\n' "$BOLD" "$RESET"
    printf '%-12s %-18s %s\n' 'V' 'Preview diff' 'Inspect staged/unstaged changes for the focused file.'
    
    printf '\n%bStatus symbols%b\n' "$BOLD" "$RESET"
    printf '%bA%b Added   %bM%b Modified   %bD%b Deleted   %bR%b Renamed   %bC%b Copied   %b?%b Untracked\n' \
    "$GREEN" "$RESET" "$YELLOW" "$RESET" "$RED" "$RESET" \
    "$MAGENTA" "$RESET" "$MAGENTA" "$RESET" "$CYAN" "$RESET"
    
    printf '\n%bPress ENTER or ESC to return.%b\n' "$DIM" "$RESET"
}

show_help_menu() {
    local key k1
    
    while true; do
        draw_help_menu
        IFS= read -rsn1 key || return 2
        
        [[ -z "$key" ]] && return 0
        
        if [[ "$key" == $'\x1b' ]]; then
            k1=''
            read -rsn1 -t 0.05 k1 || true
            [[ -z "$k1" ]] && return 0
        fi
    done
}

preview_change() {
    local index="$1"
    local file status original x_status y_status
    local has_preview=0
    local -a preview_paths=()
    
    file="${files[$index]}"
    status="${statuses[$index]}"
    original="${original_paths[$index]}"
    x_status="${status:0:1}"
    y_status="${status:1:1}"
    
    preview_paths+=("$file")
    [[ -n "$original" ]] && preview_paths+=("$original")
    
    # Leave the alternate screen so long diffs can use the terminal scrollback.
    cleanup_ui
    printf '\033[H\033[J'
    
    printf '%bGIT-UP — DIFF PREVIEW%b\n' "$BOLD" "$RESET"
    printf '%bFile:%b %s\n' "$BOLD" "$RESET" "$file"
    [[ -n "$original" ]] && printf '%bOriginal:%b %s\n' "$BOLD" "$RESET" "$original"
    printf '%bStatus:%b %s\n' "$BOLD" "$RESET" "$status"
    printf '%b────────────────────────────────────────────────────────%b\n' "$DIM" "$RESET"
    
    if [[ "$status" == '??' ]]; then
        printf '\n%bUntracked file%b\n\n' "$CYAN" "$RESET"
        git --literal-pathspecs --no-pager diff --no-index --color=always -- /dev/null "$file" || true
        has_preview=1
    else
        # X (first porcelain column) represents the index/staged state.
        if [[ "$x_status" != ' ' && "$x_status" != '?' ]]; then
            if ! git --literal-pathspecs --no-pager diff --cached --quiet -- "${preview_paths[@]}"; then
                printf '\n%bStaged changes%b\n\n' "$GREEN" "$RESET"
                git --literal-pathspecs --no-pager diff --cached --color=always -- "${preview_paths[@]}" || true
                has_preview=1
            fi
        fi
        
        # Y (second porcelain column) represents the working-tree state.
        if [[ "$y_status" != ' ' && "$y_status" != '?' ]]; then
            if ! git --literal-pathspecs --no-pager diff --quiet -- "${preview_paths[@]}"; then
                printf '\n%bUnstaged changes%b\n\n' "$YELLOW" "$RESET"
                git --literal-pathspecs --no-pager diff --color=always -- "${preview_paths[@]}" || true
                has_preview=1
            fi
        fi
        
        # Defensive fallback for status combinations Git may report differently.
        if (( has_preview == 0 )); then
            if ! git --literal-pathspecs --no-pager diff HEAD --quiet -- "${preview_paths[@]}" 2>/dev/null; then
                printf '\n%bChanges against HEAD%b\n\n' "$CYAN" "$RESET"
                git --literal-pathspecs --no-pager diff HEAD --color=always -- "${preview_paths[@]}" || true
                has_preview=1
            fi
        fi
    fi
    
    if (( has_preview == 0 )); then
        printf '\n%bNo textual diff is available for this file.%b\n' "$YELLOW" "$RESET"
    fi
    
    printf '\n%bPress any key to return to the selector...%b' "$DIM" "$RESET"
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
# ---------- Change selector UI ----------
draw_change_selector() {
    local current count idx type value file_index depth indent x pointer
    local state checkbox arrow name label color dir_count dir_visible_count i
    local total selected_count=0 visible_count
    local added=0 modified=0 deleted=0 renamed=0 copied=0 untracked=0
    
    build_visible_tree
    count=${#visible_types[@]}
    (( selector_cursor >= count )) && selector_cursor=$((count - 1))
    (( selector_cursor < 0 )) && selector_cursor=0
    ui_selector_viewport selector_offset "$selector_cursor" "$count" 16
    printf '\033[?7l\033[H\033[J'
    
    current=$(get_current_branch)
    total=${#files[@]}
    visible_count=$(visible_change_count)
    
    for i in "${!files[@]}"; do
        is_selected "$i" && ((selected_count++))
        
        case "$(status_label "${statuses[$i]}")" in
            A) ((added++)) ;;
            M) ((modified++)) ;;
            D) ((deleted++)) ;;
            R) ((renamed++)) ;;
            C) ((copied++)) ;;
            '?') ((untracked++)) ;;
        esac
    done
    
    if (( ! ui_viewport_compact )); then
        printf '%bGIT-UP%b\n' "$BOLD" "$RESET"
        printf '%bOrigin: %s   Current: %s%b\n' "$DIM" "$session_origin_branch" "$current" "$RESET"
        echo
        printf '%bChanges: %d   Selected: %d%b\n' "$BOLD" "$total" "$selected_count" "$RESET"
        printf '  %bA %d%b  %bM %d%b  %bD %d%b  %bR %d%b  %bC %d%b  %b? %d%b\n' \
        "$GREEN" "$added" "$RESET" \
        "$YELLOW" "$modified" "$RESET" \
        "$RED" "$deleted" "$RESET" \
        "$MAGENTA" "$renamed" "$RESET" \
        "$MAGENTA" "$copied" "$RESET" \
        "$CYAN" "$untracked" "$RESET"
        
        if view_is_filtered; then
            printf '%bFilter: %s   Search: %s   Showing: %d%b\n' \
            "$YELLOW" "$selector_filter" "${selector_search:-none}" "$visible_count" "$RESET"
        else
            printf '%bShowing all changes%b\n' "$DIM" "$RESET"
        fi
        
        echo
        printf '%bSelect changes:%b\n\n' "$BOLD" "$RESET"
        
    fi
    
    if (( count == 0 )); then
        selector_cursor=0
        printf '%bNo changes match the current filter/search.%b\n' "$YELLOW" "$RESET"
    else
        for ((idx=selector_offset; idx<ui_viewport_end; idx++)); do
            type="${visible_types[$idx]}"
            value="${visible_values[$idx]}"
            file_index="${visible_file_indexes[$idx]}"
            
            depth=$(depth_of "$value")
            indent=''
            
            for ((x=0; x<depth; x++)); do
                indent+='    '
            done
            
            pointer='  '
            [[ "$idx" == "$selector_cursor" ]] && pointer='❯ '
            
            if [[ "$type" == 'dir' ]]; then
                state=$(dir_selection_state "$value")
                dir_count=$(dir_change_count "$value")
                dir_visible_count=$(dir_visible_change_count "$value")
                
                case "$state" in
                    all) checkbox='[x]' ;;
                    partial) checkbox='[-]' ;;
                    *) checkbox='[ ]' ;;
                esac
                
                if view_is_filtered || [[ "${expanded[$value]}" == '1' ]]; then
                    arrow='v'
                else
                    arrow='>'
                fi
                
                name="${value##*/}"
                
                if view_is_filtered; then
                    if [[ "$idx" == "$selector_cursor" ]]; then
                        printf '%b%s%s%s %s %b%s/%b%b (%d/%d)%b%b' \
                        "$BG_GRAY$WHITE" "$pointer" "$indent" "$checkbox" "$arrow" \
                        "$BOLD" "$name" "$RESET" "$BG_GRAY$WHITE$DIM" "$dir_visible_count" "$dir_count" "$RESET" "$ui_row_end"
                    else
                        printf '%s%s%s %s %b%b%s/%b %b(%d/%d)%b%b' \
                        "$pointer" "$indent" "$checkbox" "$arrow" \
                        "$BLUE" "$BOLD" "$name" "$RESET" "$DIM" "$dir_visible_count" "$dir_count" "$RESET" "$ui_row_end"
                    fi
                else
                    if [[ "$idx" == "$selector_cursor" ]]; then
                        printf '%b%s%s%s %s %b%s/%b%b (%d)%b%b' \
                        "$BG_GRAY$WHITE" "$pointer" "$indent" "$checkbox" "$arrow" \
                        "$BOLD" "$name" "$RESET" "$BG_GRAY$WHITE$DIM" "$dir_count" "$RESET" "$ui_row_end"
                    else
                        printf '%s%s%s %s %b%b%s/%b %b(%d)%b%b' \
                        "$pointer" "$indent" "$checkbox" "$arrow" \
                        "$BLUE" "$BOLD" "$name" "$RESET" "$DIM" "$dir_count" "$RESET" "$ui_row_end"
                    fi
                fi
            else
                if is_selected "$file_index"; then
                    checkbox='[x]'
                else
                    checkbox='[ ]'
                fi
                
                label=$(status_label "${statuses[$file_index]}")
                color=$(status_color "$label")
                name="${value##*/}"
                
                if [[ "$idx" == "$selector_cursor" ]]; then
                    printf '%b%s%s%s %b%s%b%b %s%b%b' \
                    "$BG_GRAY$WHITE" "$pointer" "$indent" "$checkbox" \
                    "$color" "$label" "$RESET" "$BG_GRAY$WHITE" "$name" "$RESET" "$ui_row_end"
                else
                    printf '%s%s%s %b%s%b %b%s%b%b' \
                    "$pointer" "$indent" "$checkbox" \
                    "$color" "$label" "$RESET" "$WHITE" "$name" "$RESET" "$ui_row_end"
                fi
            fi
        done
    fi
    
    if (( ! ui_viewport_compact )); then
        echo
        printf '%b────────────────────────────────────────────────────────%b\n' "$DIM" "$RESET"
        
        case "$selector_mode" in
            select_status)
                printf '%bSELECT TYPE → A Added  M Modified  D Deleted  R Renamed  C Copied  U Untracked%b\n' "$BOLD" "$RESET"
                printf '%bESC Back%b\n' "$DIM" "$RESET"
            ;;
            filter_status)
                printf '%bFILTER → A Added  M Modified  D Deleted  R Renamed  C Copied  U Untracked  X Clear%b\n' "$BOLD" "$RESET"
                printf '%bESC Back%b\n' "$DIM" "$RESET"
            ;;
            *)
                printf '%b↑↓ Move   SPACE Select   TAB Expand/Collapse%b\n' "$DIM" "$RESET"
                printf '%bS Select type   F Filter   / Search   V Preview   ? Help%b\n' "$DIM" "$RESET"
                if view_is_filtered; then
                    printf '%bCTRL+A Visible   CTRL+D/X None   ENTER Confirm   ESC Cancel%b\n' "$DIM" "$RESET"
                else
                    printf '%bCTRL+A All   CTRL+D/X None   ENTER Confirm   ESC Cancel%b\n' "$DIM" "$RESET"
                fi
            ;;
        esac
        
        if [[ -n "$selector_notice" ]]; then
            printf '%b%s%b\n' "$DIM" "$selector_notice" "$RESET"
        fi
    fi
    printf '\033[?7h'
}

prompt_selector_search() {
    local search_term
    
    echo
    printf '%bSearch term (Enter clears): %b' "$BOLD" "$RESET"
    printf '%b' "$SHOW_CURSOR"
    if ! IFS= read -r search_term; then
        cleanup_ui
        return 2
    fi
    printf '%b' "$HIDE_CURSOR"
    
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
    
    selector_mode='normal'
    selector_notice=''
    start_ui
    
    while true; do
        draw_change_selector
        if ! IFS= read -rsn1 key; then
            cleanup_ui
            return 2
        fi
        
        if [[ "$selector_mode" == 'select_status' ]]; then
            if [[ "$key" == $'\x1b' ]]; then
                selector_mode='normal'
                selector_notice=''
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
            continue
        fi
        
        if [[ "$selector_mode" == 'filter_status' ]]; then
            if [[ "$key" == $'\x1b' ]]; then
                selector_mode='normal'
                selector_notice=''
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
                    continue
                ;;
            esac
            
            selector_cursor=0
            selector_mode='normal'
            if [[ "$selector_filter" == 'all' ]]; then
                selector_notice='Status filter cleared.'
            else
                selector_notice="Filter: $selector_filter"
            fi
            continue
        fi
        
        if [[ -z "$key" ]]; then
            break
        fi
        
        if [[ "$key" == $'\x1b' ]]; then
            k1=''
            k2=''
            read -rsn1 -t 0.05 k1 || true
            
            if [[ -z "$k1" ]]; then
                cleanup_ui
                echo 'Cancelled.'
                return 2
            fi
            
            if [[ "$k1" == '[' ]]; then
                read -rsn1 -t 0.05 k2 || true
                
                case "$k2" in
                    A)
                        ((selector_cursor--))
                        ((selector_cursor < 0)) && selector_cursor=0
                    ;;
                    B)
                        ((selector_cursor++))
                    ;;
                esac
            fi
            
            continue
        fi
        
        case "$key" in
            ' ')
                selector_notice=''
                build_visible_tree
                visible_count=${#visible_types[@]}
                
                if (( visible_count == 0 )); then
                    selector_notice='No visible changes to select.'
                    continue
                fi
                
                type="${visible_types[$selector_cursor]}"
                value="${visible_values[$selector_cursor]}"
                
                if [[ "$type" == 'dir' ]]; then
                    toggle_directory "$value"
                else
                    toggle_file "${visible_file_indexes[$selector_cursor]}"
                fi
            ;;
            
            $'\t')
                selector_notice=''
                build_visible_tree
                visible_count=${#visible_types[@]}
                
                if (( visible_count == 0 )); then
                    selector_notice='No visible directory to expand.'
                    continue
                fi
                
                if view_is_filtered; then
                    selector_notice='Filtered views auto-expand matching directories.'
                    continue
                fi
                
                if [[ "${visible_types[$selector_cursor]}" == 'dir' ]]; then
                    value="${visible_values[$selector_cursor]}"
                    
                    if [[ "${expanded[$value]}" == '1' ]]; then
                        expanded["$value"]=0
                    else
                        expanded["$value"]=1
                    fi
                fi
            ;;
            
            s|S)
                selector_mode='select_status'
                selector_notice=''
            ;;
            
            f|F)
                selector_mode='filter_status'
                selector_notice=''
            ;;
            
            '/')
                if ! prompt_selector_search; then
                    cleanup_ui
                    return 2
                fi
            ;;
            
            v|V)
                selector_notice=''
                build_visible_tree
                visible_count=${#visible_types[@]}
                
                if (( visible_count == 0 )); then
                    selector_notice='No visible file to preview.'
                    continue
                fi
                
                type="${visible_types[$selector_cursor]}"
                if [[ "$type" != 'file' ]]; then
                    selector_notice='Preview is available for files only.'
                    continue
                fi
                
                if ! preview_change "${visible_file_indexes[$selector_cursor]}"; then
                    cleanup_ui
                    return 2
                fi
            ;;
            
            '?')
                selector_notice=''
                if ! show_help_menu; then
                    cleanup_ui
                    return 2
                fi
            ;;
            
            $'\x01')
                if view_is_filtered; then
                    select_visible_changes
                else
                    for i in "${!selected[@]}"; do
                        selected[$i]=1
                    done
                    selector_notice='All changes selected.'
                fi
            ;;
            
            $'\x04'|x|X)
                for i in "${!selected[@]}"; do
                    selected[$i]=0
                done
                selector_notice='Selection cleared.'
            ;;
        esac
    done
    
    cleanup_ui
    selector_mode='normal'
    selector_notice=''
    return 0
}

print_selected_status_summary() {
    local i label
    local added=0 modified=0 deleted=0 renamed=0 copied=0 untracked=0
    
    for i in "${!files[@]}"; do
        is_selected "$i" || continue
        label=$(status_label "${statuses[$i]}")
        
        case "$label" in
            A) ((added++)) ;;
            M) ((modified++)) ;;
            D) ((deleted++)) ;;
            R) ((renamed++)) ;;
            C) ((copied++)) ;;
            '?') ((untracked++)) ;;
        esac
    done
    
    printf '%bSelection:%b ' "$BOLD" "$RESET"
    printf '%bA %d%b  %bM %d%b  %bD %d%b  %bR %d%b  %bC %d%b  %b? %d%b\n' \
    "$GREEN" "$added" "$RESET" \
    "$YELLOW" "$modified" "$RESET" \
    "$RED" "$deleted" "$RESET" \
    "$MAGENTA" "$renamed" "$RESET" \
    "$MAGENTA" "$copied" "$RESET" \
    "$CYAN" "$untracked" "$RESET"
}

# [MODULE TARGET: src/branches.sh]
# Branch selector state
declare -a branch_names=()
declare -a branch_kinds=()
declare -a branch_refs=()
branch_cursor=0
branch_offset=0
selected_branch=''
selected_branch_kind=''
selected_branch_ref=''
branch_term_rows=24
branch_term_resized=0
branch_list_start_row=1
branch_rendered_once=0

# [MODULE TARGET: src/branches.sh]
# Basic branch lookup helpers.
get_current_branch() {
    git branch --show-current
}

remote_branch_exists() {
    local branch="$1"
    git show-ref --verify --quiet "refs/remotes/origin/$branch"
}

local_branch_exists() {
    local branch="$1"
    git show-ref --verify --quiet "refs/heads/$branch"
}

# [MODULE TARGET: src/branches.sh]
# Remote branch/reference synchronization helper.
fetch_prune() {
    if ! run_git_step 'Fetching remote branches...' '' git fetch --prune origin; then
        print_error 'git fetch --prune failed.'
        return 1
    fi
}

# [MODULE TARGET: src/branches.sh]
# ---------- Branch creation ----------
choose_work_branch() {
    local current answer new_branch
    current=$(get_current_branch) || return 1
    FLOW_WORK_BRANCH="$current"
    FLOW_BRANCH_CREATED=0

    UI_STEP='branch'
    ui_render_step_header
    ui_prompt answer "Create a new branch from ${current}?" '[Y/n]' || return 2
    answer="${answer:-Y}"

    if [[ ! "$answer" =~ ^[Yy]$ ]]; then
        return 0
    fi

    if ! fetch_prune; then
        return 1
    fi

    while true; do
        printf '\n'
        ui_prompt new_branch 'New branch name:' || return 2

        if [[ -z "$new_branch" ]]; then
            print_error 'Branch name cannot be empty.'
            continue
        fi

        if ! git check-ref-format --branch "$new_branch" >/dev/null 2>&1; then
            print_error 'Invalid branch name.'
            continue
        fi

        if local_branch_exists "$new_branch"; then
            print_error "Local branch '$new_branch' already exists."
            continue
        fi

        if remote_branch_exists "$new_branch"; then
            print_error "Remote branch 'origin/$new_branch' already exists. Choose another name."
            continue
        fi

        if run_git_step "Creating branch $new_branch..." "Created and switched to $new_branch." git switch -c "$new_branch"; then
            FLOW_WORK_BRANCH="$new_branch"
            FLOW_BRANCH_CREATED=1
            FLOW_CREATED_BRANCH="$new_branch"
            FLOW_CREATED_BRANCH_OID=$(git rev-parse --verify HEAD) || FLOW_CREATED_BRANCH_OID=''
            return 0
        fi

        print_error 'Could not create the branch.'
        return 1
    done
}

# [MODULE TARGET: src/branches.sh]
# ---------- Branch listing / selector ----------
build_branch_list() {
    local exclude_branch="${1:-}"
    local branch remote short local_found local_refs remote_refs
    local -a locals=()
    local -a remotes=()

    branch_names=()
    branch_kinds=()
    branch_refs=()

    if ! local_refs=$(git for-each-ref --format='%(refname)' refs/heads/) ||
    ! remote_refs=$(git for-each-ref --format='%(refname)' refs/remotes/origin/); then
        print_error 'Could not read available branches.'
        return 1
    fi
    [[ -z "$local_refs" ]] || mapfile -t locals < <(printf '%s\n' "$local_refs" | LC_ALL=C sort)
    [[ -z "$remote_refs" ]] || mapfile -t remotes < <(printf '%s\n' "$remote_refs" | LC_ALL=C sort)

    for branch in "${locals[@]}"; do
        short="${branch#refs/heads/}"
        [[ -n "$exclude_branch" && "$short" == "$exclude_branch" ]] && continue
        branch_names+=("$short")
        branch_kinds+=('local')
        branch_refs+=("$branch")
    done

    for remote in "${remotes[@]}"; do
        [[ "$remote" == 'refs/remotes/origin/HEAD' ]] && continue
        short="${remote#refs/remotes/origin/}"
        [[ -z "$short" ]] && continue
        [[ -n "$exclude_branch" && "$short" == "$exclude_branch" ]] && continue

        local_found=0
        for branch in "${locals[@]}"; do
            if [[ "$branch" == "refs/heads/$short" ]]; then
                local_found=1
                break
            fi
        done

        if (( local_found == 0 )); then
            branch_names+=("$short")
            branch_kinds+=('remote')
            branch_refs+=("$remote")
        fi
    done
}

branch_refresh_term_size() {
    ui_refresh_term_size "${1:-}"
    branch_term_rows=$UI_TERM_ROWS
    branch_term_resized=0
}

format_branch_row_into() {
    local -n out_row=$1
    local idx="$2"
    local name="${branch_names[$idx]}"
    local badge=''

    if [[ "${branch_kinds[$idx]}" == 'remote' ]]; then
        badge="  ${C_INFO}[remote]${RESET}"
    fi

    if [[ "$idx" == "$branch_cursor" ]]; then
        if [[ "${branch_kinds[$idx]}" == 'remote' ]]; then
            out_row="${UI_GUTTER}${C_ACCENT}${BOLD}${ICON_POINTER}${RESET} ${BG_ROW_ACTIVE} ${C_ACCENT}${ICON_STEP_ACTIVE}${RESET}${BG_ROW_ACTIVE} ${BOLD}${C_TEXT}${name}${RESET}${BG_ROW_ACTIVE}  ${C_INFO}[remote] ${RESET}${CLEAR_EOL}"
        else
            out_row="${UI_GUTTER}${C_ACCENT}${BOLD}${ICON_POINTER}${RESET} ${BG_ROW_ACTIVE} ${C_ACCENT}${ICON_STEP_ACTIVE}${RESET}${BG_ROW_ACTIVE} ${BOLD}${C_TEXT}${name} ${RESET}${CLEAR_EOL}"
        fi
    else
        out_row="${UI_GUTTER}   ${C_CHROME}${ICON_STEP_TODO}${RESET} ${C_ACCENT_SOFT}${name}${RESET}${badge}${CLEAR_EOL}"
    fi
}

draw_branch_selector_full() {
    local title="$1"
    local count idx frame_buf='' row_str='' cur_row=1 rule='' hint_lines=0 scroll_hint=''

    if (( branch_term_resized )); then
        branch_refresh_term_size force
        ui_build_wordmark
        ui_build_progress
    fi

    count=${#branch_names[@]}
    (( branch_cursor >= count )) && branch_cursor=$((count - 1))
    (( branch_cursor < 0 )) && branch_cursor=0
    ui_selector_viewport branch_offset "$branch_cursor" "$count" 12 "$branch_term_rows"

    frame_buf="${SYNC_START}${LINE_WRAP_OFF}${CURSOR_HOME}"
    cur_row=1

    if (( ! ui_viewport_compact )); then
        frame_buf+="$UI_WORDMARK_BUF"
        cur_row=$((cur_row + UI_WORDMARK_LINES))

        if [[ -n "$UI_PROGRESS_BUF" ]]; then
            frame_buf+="$UI_PROGRESS_BUF"
            cur_row=$((cur_row + UI_PROGRESS_LINES))
        fi

        if (( count > ui_viewport_size )); then
            scroll_hint="  ${C_MUTED}($((branch_offset + 1))–${ui_viewport_end} of ${count})${RESET}"
        fi
        frame_buf+="${UI_GUTTER}${BOLD}${C_TEXT}${title}${RESET}${scroll_hint}${CLEAR_EOL}"$'\n'
        ((cur_row++))
        frame_buf+="${CLEAR_EOL}"$'\n'
        ((cur_row++))
    fi

    branch_list_start_row=$cur_row

    for ((idx = branch_offset; idx < ui_viewport_end; idx++)); do
        format_branch_row_into row_str "$idx"
        frame_buf+="${row_str}${ui_row_end}"
    done

    if (( ! ui_viewport_compact )); then
        frame_buf+="${CLEAR_EOL}"$'\n'
        ui_rule_into rule
        frame_buf+="${rule}${CLEAR_EOL}"$'\n'
        hint_lines=0
        ui_hint_bar_into frame_buf hint_lines '↑↓|Move' 'Enter|Confirm' 'Esc|Cancel'
    fi

    frame_buf+="${CLEAR_EOS}${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
    branch_rendered_once=1
}

draw_branch_selector_move() {
    local old_idx="$1" new_idx="$2"
    local old_row=$((branch_list_start_row + old_idx - branch_offset))
    local new_row=$((branch_list_start_row + new_idx - branch_offset))
    local old_str='' new_str='' frame_buf=''

    format_branch_row_into old_str "$old_idx"
    format_branch_row_into new_str "$new_idx"

    frame_buf="${SYNC_START}${LINE_WRAP_OFF}"
    frame_buf+=$'\033'"[${old_row};1H${old_str}"
    frame_buf+=$'\033'"[${new_row};1H${new_str}"
    frame_buf+="${LINE_WRAP_ON}${SYNC_END}"
    printf '%s' "$frame_buf"
}

draw_branch_selector() {
    draw_branch_selector_full "$1"
}

select_branch() {
    local title="$1"
    local exclude_branch="${2:-}"
    local key k1 k2 prev_cursor prev_offset count need_full_redraw=1

    selected_branch=''
    selected_branch_kind=''
    selected_branch_ref=''
    build_branch_list "$exclude_branch" || return 1

    count=${#branch_names[@]}
    if (( count == 0 )); then
        print_warn 'No available branches found.'
        return 1
    fi

    branch_cursor=0
    branch_offset=0
    branch_rendered_once=0
    branch_refresh_term_size
    ui_build_wordmark
    ui_build_progress

    trap 'branch_term_resized=1' WINCH
    start_ui

    while true; do
        if (( need_full_redraw || branch_term_resized || ! branch_rendered_once )); then
            draw_branch_selector_full "$title"
            need_full_redraw=0
        fi

        if ! IFS= read -rsn1 key; then
            trap - WINCH
            cleanup_ui
            return 2
        fi

        if [[ -z "$key" ]]; then
            selected_branch="${branch_names[$branch_cursor]}"
            selected_branch_kind="${branch_kinds[$branch_cursor]}"
            selected_branch_ref="${branch_refs[$branch_cursor]}"
            trap - WINCH
            cleanup_ui
            return 0
        fi

        if [[ "$key" == $'\x1b' ]]; then
            k1=''
            k2=''
            read -rsn1 -t 0.2 k1 || true

            if [[ -z "$k1" ]]; then
                trap - WINCH
                cleanup_ui
                return 2
            fi

            if [[ "$k1" == '[' ]]; then
                read -rsn1 -t 0.2 k2 || true

                prev_cursor=$branch_cursor
                prev_offset=$branch_offset

                case "$k2" in
                    A)
                        ((branch_cursor > 0)) && ((branch_cursor--))
                    ;;
                    B)
                        ((branch_cursor < count - 1)) && ((branch_cursor++))
                    ;;
                esac

                if (( branch_cursor != prev_cursor )); then
                    ui_selector_viewport branch_offset "$branch_cursor" "$count" 12 "$branch_term_rows"
                    if (( branch_offset == prev_offset && ! branch_term_resized && branch_rendered_once )); then
                        draw_branch_selector_move "$prev_cursor" "$branch_cursor"
                    else
                        need_full_redraw=1
                    fi
                fi
            fi
        fi
    done
}

# [MODULE TARGET: src/branches.sh]
# ---------- Branch switching / sync ----------
switch_to_branch() {
    local target="$1"
    local kind="${2:-local}"
    local current target_ref="${3:-}"
    if [[ -z "$target_ref" ]]; then
        target_ref="refs/heads/$target"
        [[ "$kind" != remote ]] || target_ref="refs/remotes/origin/$target"
    fi
    case "$target_ref" in
        refs/heads/*) target="${target_ref#refs/heads/}" ;;
        refs/remotes/origin/*) target="${target_ref#refs/remotes/origin/}" ;;
        *) return 1 ;;
    esac
    current=$(get_current_branch) || return 1

    if [[ "$target" == "$current" ]]; then
        return 0
    fi

    if [[ "$kind" == 'remote' ]] && ! local_branch_exists "$target"; then
        if ! run_git_step "Tracking $target from origin..." "Switched to tracking branch $target." git switch --track -c "$target" "$target_ref"; then
            print_error "Could not create local tracking branch '$target'."
            return 1
        fi
        # switch requires a branch name (a full ref would detach HEAD). Disable
        # remote guessing; this operand can only select an existing local branch.
    elif ! run_git_step "Switching to $target..." "Switched to $target." git -c core.warnAmbiguousRefs=false switch --no-guess -- "$target"; then
        print_error "Could not switch to $target."
        return 1
    fi

    [[ "$(git symbolic-ref --quiet HEAD)" == "refs/heads/$target" ]]
}

sync_current_branch() {
    local branch upstream rc
    branch=$(get_current_branch) || return 1
    upstream=$(git for-each-ref --format='%(upstream:short)' "refs/heads/$branch") || return 1

    if [[ -n "$upstream" ]]; then
        if ! run_git_step "Synchronizing $branch with $upstream..." "Synchronizing $branch with $upstream — up to date." git pull --ff-only; then
            print_error "Could not fast-forward $branch. No automatic merge was created."
            return 1
        fi
        FLOW_SYNC_DONE=1
        return 0
    fi

    if remote_branch_exists "$branch"; then
        if ! git branch --set-upstream-to="refs/remotes/origin/$branch" "$branch" >/dev/null; then
            print_error "Could not configure upstream origin/$branch."
            return 1
        fi

        if ! run_git_step "Synchronizing $branch with origin/$branch..." "Synchronizing $branch with origin/$branch — up to date." git pull --ff-only; then
            print_error "Could not fast-forward $branch. No automatic merge was created."
            return 1
        fi

        FLOW_SYNC_DONE=1
        return 0
    else
        rc=$?
        (( rc == 1 )) || return 1
    fi

    print_warn "$branch has no remote counterpart. Nothing to pull."
    return 0
}

return_to_origin_branch() {
    if ! ensure_clean_worktree; then
        return 1
    fi

    if ! fetch_prune; then
        return 1
    fi

    if ! switch_to_branch "$FLOW_ORIGIN_BRANCH" 'local'; then
        return 1
    fi

    sync_current_branch
}

choose_and_switch_branch() {
    local current rc

    if ! ensure_clean_worktree; then
        return 1
    fi

    if ! fetch_prune; then
        return 1
    fi

    current=$(get_current_branch) || return 1

    select_branch 'Choose a branch:'
    rc=$?
    if (( rc != 0 )); then
        (( rc != 2 )) || print_warn 'Branch selection cancelled.'
        return "$rc"
    fi

    if [[ "$selected_branch" == "$current" ]]; then
        print_ok "Remaining on $current."
        return 0
    fi

    if ! switch_to_branch "$selected_branch" "$selected_branch_kind" "$selected_branch_ref"; then
        return 1
    fi

    sync_current_branch
}

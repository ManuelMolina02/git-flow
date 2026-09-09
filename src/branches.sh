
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
    echo
    printf 'Updating remote references...\n'
    
    if ! git fetch --prune origin; then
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
    
    echo
    printf '%bGIT-UP%b\n' "$BOLD" "$RESET"
    printf '%bCurrent branch: %s%b\n' "$DIM" "$current" "$RESET"
    
    echo
    print_change_distribution || return 1
    
    echo
    read -rp "Create a new branch from $current? [Y/n] " answer || return 2
    answer="${answer:-Y}"
    
    if [[ ! "$answer" =~ ^[Yy]$ ]]; then
        return 0
    fi
    
    if ! fetch_prune; then
        return 1
    fi
    
    while true; do
        echo
        read -rp 'New branch name: ' new_branch || return 2
        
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
        
        if git switch -c "$new_branch"; then
            FLOW_WORK_BRANCH="$new_branch"
            FLOW_BRANCH_CREATED=1
            print_ok "Created and switched to $new_branch."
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

draw_branch_selector() {
    local title="$1"
    local current count idx pointer kind suffix
    
    count=${#branch_names[@]}
    (( branch_cursor >= count )) && branch_cursor=$((count - 1))
    (( branch_cursor < 0 )) && branch_cursor=0
    ui_selector_viewport branch_offset "$branch_cursor" "$count" 9
    printf '\033[?7l\033[H\033[J'
    current=$(get_current_branch)
    
    if (( ! ui_viewport_compact )); then
        printf '%bGIT-UP%b\n' "$BOLD" "$RESET"
        printf '%bOrigin: %s   Current: %s%b\n' "$DIM" "$FLOW_ORIGIN_BRANCH" "$current" "$RESET"
        echo
        printf '%b%s%b\n\n' "$BOLD" "$title" "$RESET"
        
    fi
    
    for ((idx=branch_offset; idx<ui_viewport_end; idx++)); do
        pointer='  '
        [[ "$idx" == "$branch_cursor" ]] && pointer='❯ '
        kind="${branch_kinds[$idx]}"
        suffix=''
        [[ "$kind" == 'remote' ]] && suffix='  [remote]'
        
        if [[ "$idx" == "$branch_cursor" ]]; then
            printf '%b%s%s%s%b%b' "$BG_GRAY$WHITE" "$pointer" "${branch_names[$idx]}" "$suffix" "$RESET" "$ui_row_end"
        else
            printf '%s%b%s%b%s%b' "$pointer" "$CYAN" "${branch_names[$idx]}" "$RESET" "$suffix" "$ui_row_end"
        fi
    done
    
    if (( ! ui_viewport_compact )); then
        echo
        printf '%b────────────────────────────────────────────────────────%b\n' "$DIM" "$RESET"
        printf '%b↑↓ Navigate   ENTER Select   ESC Cancel%b\n' "$DIM" "$RESET"
    fi
    printf '\033[?7h'
}

select_branch() {
    local title="$1"
    local exclude_branch="${2:-}"
    local key k1 k2
    
    selected_branch=''
    selected_branch_kind=''
    selected_branch_ref=''
    build_branch_list "$exclude_branch" || return 1
    
    if (( ${#branch_names[@]} == 0 )); then
        print_warn 'No available branches found.'
        return 1
    fi
    
    branch_cursor=0
    branch_offset=0
    start_ui
    
    while true; do
        draw_branch_selector "$title"
        if ! IFS= read -rsn1 key; then
            cleanup_ui
            return 2
        fi
        
        if [[ -z "$key" ]]; then
            selected_branch="${branch_names[$branch_cursor]}"
            selected_branch_kind="${branch_kinds[$branch_cursor]}"
            selected_branch_ref="${branch_refs[$branch_cursor]}"
            cleanup_ui
            return 0
        fi
        
        if [[ "$key" == $'\x1b' ]]; then
            k1=''
            k2=''
            read -rsn1 -t 0.05 k1 || true
            
            if [[ -z "$k1" ]]; then
                cleanup_ui
                return 2
            fi
            
            if [[ "$k1" == '[' ]]; then
                read -rsn1 -t 0.05 k2 || true
                
                case "$k2" in
                    A)
                        ((branch_cursor--))
                        ((branch_cursor < 0)) && branch_cursor=0
                    ;;
                    B)
                        ((branch_cursor++))
                        ((branch_cursor >= ${#branch_names[@]})) && branch_cursor=$((${#branch_names[@]} - 1))
                    ;;
                esac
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
        if ! git switch --track -c "$target" "$target_ref"; then
            print_error "Could not create local tracking branch '$target'."
            return 1
        fi
        # switch requires a branch name (a full ref would detach HEAD). Disable
        # remote guessing; this operand can only select an existing local branch.
        elif ! git -c core.warnAmbiguousRefs=false switch --no-guess -- "$target"; then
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
        printf 'Synchronizing %s with %s...\n' "$branch" "$upstream"
        if ! git pull --ff-only; then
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
        
        printf 'Synchronizing %s with origin/%s...\n' "$branch" "$branch"
        if ! git pull --ff-only; then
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
        (( rc != 2 )) || echo 'Branch selection cancelled.'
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

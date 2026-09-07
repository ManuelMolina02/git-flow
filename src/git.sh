

# [MODULE TARGET: src/git.sh]
# Repository/worktree state helper.
has_worktree_changes() {
    [[ -n "$(git status --porcelain=v1)" ]]
}

# [MODULE TARGET: src/git.sh]
# ---------- Safety / preflight ----------
validate_repository() {
    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        print_error 'Not inside a Git repository.'
        exit 1
    fi
}

validate_origin() {
    if ! git remote get-url origin >/dev/null 2>&1; then
        print_error "Remote 'origin' is not configured."
        exit 1
    fi
}

validate_branch_state() {
    local branch
    branch=$(get_current_branch)

    if [[ -z "$branch" ]]; then
        print_error 'Detached HEAD. Checkout a branch first.'
        exit 1
    fi
}

validate_git_operation_state() {
    local git_dir
    git_dir=$(git rev-parse --git-dir 2>/dev/null) || exit 1

    if [[ -f "$git_dir/MERGE_HEAD" ]]; then
        print_error 'A merge is already in progress. Finish or abort it before running Git Up.'
        exit 1
    fi

    if [[ -d "$git_dir/rebase-merge" || -d "$git_dir/rebase-apply" ]]; then
        print_error 'A rebase is already in progress. Finish or abort it before running Git Up.'
        exit 1
    fi

    if [[ -f "$git_dir/CHERRY_PICK_HEAD" ]]; then
        print_error 'A cherry-pick is already in progress. Finish or abort it before running Git Up.'
        exit 1
    fi

    if [[ -f "$git_dir/REVERT_HEAD" ]]; then
        print_error 'A revert is already in progress. Finish or abort it before running Git Up.'
        exit 1
    fi
}

ensure_clean_worktree() {
    if has_worktree_changes; then
        echo
        print_warn 'There are local changes that are not fully committed.'
        printf '%bSwitching or integrating branches is blocked to avoid carrying changes into another branch.%b\n' "$DIM" "$RESET"
        return 1
    fi

    return 0
}



# [MODULE TARGET: src/git.sh]
# ---------- Read changed files ----------
reset_change_state() {
    files=()
    original_paths=()
    statuses=()
    selected=()
    dirs=()
    expanded=()
    visible_types=()
    visible_values=()
    visible_file_indexes=()
    selector_cursor=0
    selector_mode='normal'
    selector_notice=''
    selector_filter='all'
    selector_search=''
}

load_changes() {
    local record status file original=''

    reset_change_state

    while IFS= read -r -d '' record; do
        [[ -z "$record" ]] && continue

        status="${record:0:2}"
        file="${record:3}"
        original=''

        if [[ "$status" == *R* || "$status" == *C* ]]; then
            IFS= read -r -d '' original || true
        fi

        statuses+=("$status")
        files+=("$file")
        original_paths+=("$original")
        selected+=(0)
    done < <(git status --porcelain=v1 -z --untracked-files=all)

    build_directories
}


# [MODULE TARGET: src/git.sh]
# Low-level push/upstream operation used by workflows.
push_current_branch() {
    local branch upstream
    branch=$(get_current_branch)
    upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)

    echo 'Pushing...'

    if [[ "$upstream" == "origin/$branch" ]]; then
        git push || return 1
    elif [[ -n "$upstream" ]]; then
        git push origin "$branch" || return 1
    elif remote_branch_exists "$branch"; then
        git push origin "$branch" || return 1
        git branch --set-upstream-to="origin/$branch" "$branch" >/dev/null 2>&1 || true
    else
        git push -u origin "$branch" || return 1
    fi

    last_pushed_branch="$branch"
    return 0
}
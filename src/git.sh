

# [MODULE TARGET: src/git.sh]
# Repository/worktree state helper.
has_worktree_changes() {
    # Predicate status: 0 = changes, 1 = clean, 2 = query error.
    local status_output
    if ! status_output=$(git status --porcelain=v1); then
        print_error 'Could not determine working tree state.'
        return 2
    fi
    [[ -n "$status_output" ]]
}

# [MODULE TARGET: src/git.sh]
# ---------- Safety / preflight ----------
validate_repository() {
    local worktree_root

    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        print_error 'Not inside a Git repository.'
        exit 1
    fi

    # Porcelain paths are relative to this root, regardless of the caller's cwd.
    if ! worktree_root=$(git rev-parse --show-toplevel) || ! cd -- "$worktree_root"; then
        print_error 'Could not access the worktree root.'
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
    local rc
    if has_worktree_changes; then
        echo
        print_warn 'There are local changes that are not fully committed.'
        printf '%bSwitching or integrating branches is blocked to avoid carrying changes into another branch.%b\n' "$DIM" "$RESET"
        return 1
    else
        rc=$?
        (( rc == 1 )) || return 1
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
    local status_fd status_pid read_failed=0

    reset_change_state

    exec {status_fd}< <(git status --porcelain=v1 -z --untracked-files=all) || return 1
    status_pid=$!

    while IFS= read -r -d '' record; do
        [[ -z "$record" ]] && continue

        status="${record:0:2}"
        file="${record:3}"
        original=''

        if [[ "$status" == *R* || "$status" == *C* ]]; then
            IFS= read -r -d '' original || read_failed=1
        fi

        statuses+=("$status")
        files+=("$file")
        original_paths+=("$original")
        selected+=(0)
    done <&"$status_fd"
    exec {status_fd}<&-

    if ! wait "$status_pid" || (( read_failed )) || [[ -n "$record" ]]; then
        reset_change_state
        print_error 'Could not read working tree changes.'
        return 1
    fi

    build_directories
    return 0
}


# [MODULE TARGET: src/git.sh]
# Low-level push/upstream operation used by workflows.
push_current_branch() {
    local branch upstream refspec
    branch=$(get_current_branch) || return 1
    [[ -n "$branch" ]] || return 1
    refspec="refs/heads/$branch:refs/heads/$branch"
    upstream=$(git for-each-ref --format='%(upstream:short)' "refs/heads/$branch") || return 1

    echo 'Pushing...'

    if [[ "$upstream" == "origin/$branch" ]]; then
        git push --no-follow-tags origin "$refspec" || return 4
    elif [[ -n "$upstream" ]]; then
        git push --no-follow-tags origin "$refspec" || return 4
    elif remote_branch_exists "$branch"; then
        git push --no-follow-tags origin "$refspec" || return 4
        if ! git branch --set-upstream-to="origin/$branch" "$branch" >/dev/null 2>&1; then
            last_pushed_branch="$branch"
            FLOW_PUSH_TARGET="origin/$branch"
            print_error 'Push completed, but upstream configuration failed.'
            return 1
        fi
    else
        git push --no-follow-tags -u origin "$refspec" || return 4
    fi

    last_pushed_branch="$branch"
    FLOW_PUSH_TARGET="origin/$branch"
    return 0
}

# Delete only the remote source snapshot included in the published integration.
delete_integrated_remote_branch() {
    local source="$1" expected_oid="$2" integrated_oid="$3"
    local remote_ref="refs/heads/$source" remote_record current_oid

    if ! remote_record=$(git ls-remote --refs origin "$remote_ref"); then
        print_warn "Remote branch origin/$source was preserved: could not verify its current state."
        return 1
    fi

    if [[ -z "$remote_record" ]]; then
        print_warn "Remote branch origin/$source does not exist."
        return 0
    fi

    current_oid="${remote_record%%$'\t'*}"
    if [[ -z "$expected_oid" || "$current_oid" != "$expected_oid" ]]; then
        print_warn "Remote branch origin/$source was preserved: its reference changed since integration started."
        return 1
    fi

    if [[ -z "$integrated_oid" ]] || ! git merge-base --is-ancestor "$expected_oid" "$integrated_oid"; then
        print_warn "Remote branch origin/$source was preserved: its commits could not be verified in the published integration."
        return 1
    fi

    # The explicit lease also rejects changes after ls-remote, even if a fetch runs.
    if ! git push --no-follow-tags --force-with-lease="$remote_ref:$expected_oid" origin ":$remote_ref"; then
        print_error "Could not safely delete remote branch 'origin/$source'. It may have changed or the deletion was rejected."
        return 1
    fi

    FLOW_REMOTE_BRANCH_DELETED=1
    print_ok "Remote branch origin/$source deleted."
    return 0
}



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
        exit "$ERR_OPERATIONAL"
    fi

    # Porcelain paths are relative to this root, regardless of the caller's cwd.
    if ! worktree_root=$(git rev-parse --show-toplevel) || ! cd -- "$worktree_root"; then
        print_error 'Could not access the worktree root.'
        exit "$ERR_OPERATIONAL"
    fi
}

validate_origin() {
    if ! git remote get-url origin >/dev/null 2>&1; then
        print_error "Remote 'origin' is not configured."
        exit "$ERR_OPERATIONAL"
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
    git_dir=$(git rev-parse --git-dir 2>/dev/null) || exit "$ERR_OPERATIONAL"

    if [[ -f "$git_dir/MERGE_HEAD" ]]; then
        print_error 'A merge is already in progress. Finish or abort it before running GitFlow.'
        exit "$ERR_OPERATIONAL"
    fi

    if [[ -d "$git_dir/rebase-merge" || -d "$git_dir/rebase-apply" ]]; then
        print_error 'A rebase is already in progress. Finish or abort it before running GitFlow.'
        exit "$ERR_OPERATIONAL"
    fi

    if [[ -f "$git_dir/CHERRY_PICK_HEAD" ]]; then
        print_error 'A cherry-pick is already in progress. Finish or abort it before running GitFlow.'
        exit "$ERR_OPERATIONAL"
    fi

    if [[ -f "$git_dir/REVERT_HEAD" ]]; then
        print_error 'A revert is already in progress. Finish or abort it before running GitFlow.'
        exit "$ERR_OPERATIONAL"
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

    return "$RC_SUCCESS"
}



# [MODULE TARGET: src/git.sh]
# ---------- Read changed files ----------
declare -a files=() original_paths=() statuses=()

read_changes() {
    local -n changed_files=$1 changed_statuses=$2 changed_originals=$3
    local record status file original=''
    local status_fd status_pid read_failed=0

    changed_files=() changed_statuses=() changed_originals=()

    exec {status_fd}< <(git status --porcelain=v1 -z --untracked-files=all) || return "$ERR_OPERATIONAL"
    status_pid=$!

    while IFS= read -r -d '' record; do
        [[ -z "$record" ]] && continue

        status="${record:0:2}"
        file="${record:3}"
        original=''

        if [[ "$status" == *R* || "$status" == *C* ]]; then
            IFS= read -r -d '' original || read_failed=1
        fi

        changed_statuses+=("$status")
        changed_files+=("$file")
        changed_originals+=("$original")
    done <&"$status_fd"
    exec {status_fd}<&-

    if ! wait "$status_pid" || (( read_failed )) || [[ -n "$record" ]]; then
        changed_files=() changed_statuses=() changed_originals=()
        print_error 'Could not read working tree changes.'
        return "$ERR_OPERATIONAL"
    fi

    return "$RC_SUCCESS"
}


# [MODULE TARGET: src/git.sh]
# Low-level push/upstream operation used by workflows.
push_current_branch() {
    local branch upstream refspec rc
    branch=$(get_current_branch) || return "$ERR_OPERATIONAL"
    [[ -n "$branch" ]] || return "$ERR_OPERATIONAL"
    refspec="refs/heads/$branch:refs/heads/$branch"
    upstream=$(git for-each-ref --format='%(upstream:short)' "refs/heads/$branch") || return "$ERR_OPERATIONAL"

    if [[ "$upstream" == "origin/$branch" ]]; then
        run_git_step "Pushing to origin/$branch..." "Pushed to origin/$branch." git push --no-follow-tags origin "$refspec"; rc=$?
        (( rc == 0 )) || { flow_command_cancelled "$rc" && return "$ERR_CANCELLED"; return "$ERR_PUSH_FAILED"; }
    elif [[ -n "$upstream" ]]; then
        run_git_step "Pushing to origin/$branch..." "Pushed to origin/$branch." git push --no-follow-tags origin "$refspec"; rc=$?
        (( rc == 0 )) || { flow_command_cancelled "$rc" && return "$ERR_CANCELLED"; return "$ERR_PUSH_FAILED"; }
    elif remote_branch_exists "$branch"; then
        run_git_step "Pushing to origin/$branch..." "Pushed to origin/$branch." git push --no-follow-tags origin "$refspec"; rc=$?
        (( rc == 0 )) || { flow_command_cancelled "$rc" && return "$ERR_CANCELLED"; return "$ERR_PUSH_FAILED"; }
        if ! git branch --set-upstream-to="refs/remotes/origin/$branch" "$branch" >/dev/null 2>&1; then
            last_pushed_branch="$branch"
            FLOW_PUSH_TARGET="origin/$branch"
            print_error 'Push completed, but upstream configuration failed.'
            return "$ERR_OPERATIONAL"
        fi
    else
        run_git_step "Pushing to origin/$branch..." "Pushed to origin/$branch." git push --no-follow-tags -u origin "$refspec"; rc=$?
        (( rc == 0 )) || { flow_command_cancelled "$rc" && return "$ERR_CANCELLED"; return "$ERR_PUSH_FAILED"; }
    fi

    last_pushed_branch="$branch"
    FLOW_PUSH_TARGET="origin/$branch"
    return "$RC_SUCCESS"
}

# Delete only the local source snapshot included in the published integration.
delete_integrated_local_branch() {
    local source="$1" expected_oid="$2" integrated_oid="$3"
    local source_ref="refs/heads/$source" worktrees record guard_dir original_hook target_ref

    if [[ -z "$expected_oid" || -z "$integrated_oid" ]] ||
       ! git merge-base --is-ancestor "$expected_oid" "$integrated_oid"; then
        print_warn "Local branch $source was preserved: its commits could not be verified in the published integration."
        return "$ERR_OPERATIONAL"
    fi

    if ! worktrees=$(git worktree list --porcelain); then
        print_warn "Local branch $source was preserved: could not verify worktrees."
        return "$ERR_OPERATIONAL"
    fi
    while IFS= read -r record; do
        if [[ "$record" == "branch $source_ref" ]]; then
            print_warn "Local branch $source was preserved: it is checked out in a worktree."
            return "$ERR_OPERATIONAL"
        fi
    done <<< "$worktrees"

    original_hook=$(git rev-parse --path-format=absolute --git-path hooks/reference-transaction) || return "$ERR_OPERATIONAL"
    target_ref=$(git symbolic-ref --quiet HEAD) || return "$ERR_OPERATIONAL"
    guard_dir=$(mktemp -d "${TMPDIR:-/tmp}/git-up-ref-guard.XXXXXX") || return "$ERR_OPERATIONAL"

    # Keep branch -d's native worktree protection, and verify the expected OID
    # again in its prepared transaction, while Git holds the reference lock.
    # The hook is scoped to these commands; existing repository hooks still run.
    if ! (
        trap 'rm -f -- "$guard_dir/reference-transaction" "$guard_dir/prepared"; rmdir -- "$guard_dir"' EXIT
        export GIT_UP_GUARD_REF="$source_ref" GIT_UP_GUARD_OID="$expected_oid"
        export GIT_UP_GUARD_DIR="$guard_dir" GIT_UP_ORIGINAL_REF_HOOK="$original_hook"
        export GIT_UP_ORIGINAL_CONFIG_PARAMETERS="${GIT_CONFIG_PARAMETERS:-}"
        cat > "$guard_dir/reference-transaction" <<'GIT_UP_REF_GUARD' || exit 1
#!/usr/bin/env bash
updates=$(cat) || exit 1
if [[ -x "$GIT_UP_ORIGINAL_REF_HOOK" ]]; then
    printf '%s\n' "$updates" |
        GIT_CONFIG_PARAMETERS="$GIT_UP_ORIGINAL_CONFIG_PARAMETERS" \
        "$GIT_UP_ORIGINAL_REF_HOOK" "$@" || exit $?
fi
[[ "$1" == prepared ]] || exit 0
found=0
while read -r old_oid new_oid ref; do
    [[ "$ref" == "$GIT_UP_GUARD_REF" ]] || continue
    found=1
    # Some porcelain deletions omit old_oid. Read the ref under Git's lock
    # instead of accepting the all-zero placeholder as an expected value.
    current_oid=$(git rev-parse --verify "$ref") || exit 1
    [[ "$current_oid" == "$GIT_UP_GUARD_OID" ]] || exit 1
done <<< "$updates"
(( found )) || exit 1
worktrees=$(git worktree list --porcelain) || exit 1
while IFS= read -r record; do
    [[ "$record" != "branch $GIT_UP_GUARD_REF" ]] || exit 1
done <<< "$worktrees"
: > "$GIT_UP_GUARD_DIR/prepared"
GIT_UP_REF_GUARD
        chmod +x "$guard_dir/reference-transaction" || exit 1
        # Probe hook support using a verification-only transaction. Older Git
        # versions which do not invoke the guard must never reach deletion.
        printf 'verify %s %s\n' "$source_ref" "$expected_oid" |
            git -c "core.hooksPath=$guard_dir" update-ref --stdin || exit 1
        [[ -f "$guard_dir/prepared" ]] || exit 1
        # Use the integration destination for branch -d's ancestry check,
        # rather than the source's potentially older upstream.
        git -c "core.hooksPath=$guard_dir" \
            -c "branch.$source.remote=." -c "branch.$source.merge=$target_ref" \
            branch -d -- "$source" >/dev/null
    ); then
        print_error "Could not safely delete local branch '$source'. Its reference may have changed."
        return "$ERR_OPERATIONAL"
    fi

    FLOW_LOCAL_BRANCH_DELETED=1
    print_ok "Local branch $source deleted."
    return "$RC_SUCCESS"
}

# Delete only the remote source snapshot included in the published integration.
delete_integrated_remote_branch() {
    local source="$1" expected_oid="$2" integrated_oid="$3"
    local remote_ref="refs/heads/$source" remote_record current_oid

    if ! remote_record=$(git ls-remote --refs origin "$remote_ref"); then
        print_warn "Remote branch origin/$source was preserved: could not verify its current state."
        return "$ERR_OPERATIONAL"
    fi

    if [[ -z "$remote_record" ]]; then
        print_warn "Remote branch origin/$source does not exist."
        return "$RC_SUCCESS"
    fi

    current_oid="${remote_record%%$'\t'*}"
    if [[ -z "$expected_oid" || "$current_oid" != "$expected_oid" ]]; then
        print_warn "Remote branch origin/$source was preserved: its reference changed since integration started."
        return "$ERR_OPERATIONAL"
    fi

    if [[ -z "$integrated_oid" ]] || ! git merge-base --is-ancestor "$expected_oid" "$integrated_oid"; then
        print_warn "Remote branch origin/$source was preserved: its commits could not be verified in the published integration."
        return "$ERR_OPERATIONAL"
    fi

    # The explicit lease also rejects changes after ls-remote, even if a fetch runs.
    if ! run_git_step "Deleting remote branch origin/$source..." "Remote branch origin/$source deleted." git push --no-follow-tags --force-with-lease="$remote_ref:$expected_oid" origin ":$remote_ref"; then
        print_error "Could not safely delete remote branch 'origin/$source'. It may have changed or the deletion was rejected."
        return "$ERR_OPERATIONAL"
    fi

    FLOW_REMOTE_BRANCH_DELETED=1
    return "$RC_SUCCESS"
}

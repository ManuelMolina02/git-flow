# [MODULE TARGET: src/workflow.sh]
# Session/workflow state shared across commit and branch flows.
# Workflow return codes: 0 success, 1 operational error, 2 cancellation,
# 3 conflict, 4 push failure/rejection, 5 cleanup blocked, 6 cleanup partial.
# Internal control codes: 10 another cycle, 11 no changes to commit.
declare -A FLOW_CYCLE_DEFAULTS=(
    [FLOW_WORK_BRANCH]='' [FLOW_BRANCH_CREATED]=0
    [FLOW_SELECTED_COUNT]='' [FLOW_COMMIT_MESSAGE]='' [FLOW_COMMIT_HASH]=''
    [FLOW_INDEX_UPDATED]=0 [FLOW_COMMIT_CREATED]=0
    [FLOW_PUSH_TARGET]='' [FLOW_FINAL_ACTION]='' [FLOW_TARGET_BRANCH]=''
    [FLOW_SYNC_DONE]=0 [FLOW_MERGE_DONE]=0 [FLOW_MERGE_PUSH_DONE]=0
    [FLOW_CLEANUP]='' [FLOW_LOCAL_BRANCH_DELETED]=0
    [FLOW_REMOTE_BRANCH_DELETED]=0 [FLOW_FINAL_BRANCH]=''
)
declare -A FLOW_LAST_COMPLETED=()

reset_flow_cycle() {
    local field
    for field in "${!FLOW_CYCLE_DEFAULTS[@]}"; do
        printf -v "$field" '%s' "${FLOW_CYCLE_DEFAULTS[$field]}"
    done
}

reset_flow_session() {
    FLOW_RESULT='pending'
    FLOW_ORIGIN_BRANCH=''
    FLOW_LAST_COMPLETED=()
    last_pushed_branch=''
    reset_flow_cycle
}

remember_completed_cycle() {
    local field
    for field in "${!FLOW_CYCLE_DEFAULTS[@]}"; do
        FLOW_LAST_COMPLETED[$field]=${!field}
    done
}

restore_completed_cycle() {
    local field
    # Completed effects take priority, even when their metadata is unavailable.
    if [[ "$FLOW_INDEX_UPDATED" == 0 && "$FLOW_COMMIT_CREATED" == 0 &&
          -z "$FLOW_COMMIT_HASH" && -z "$FLOW_PUSH_TARGET" &&
          "$FLOW_SYNC_DONE" == 0 && "$FLOW_MERGE_DONE" == 0 &&
          "$FLOW_LOCAL_BRANCH_DELETED" == 0 && "$FLOW_REMOTE_BRANCH_DELETED" == 0 &&
          -n "${FLOW_LAST_COMPLETED[FLOW_COMMIT_HASH]:-}" ]]; then
        for field in "${!FLOW_LAST_COMPLETED[@]}"; do
            printf -v "$field" '%s' "${FLOW_LAST_COMPLETED[$field]}"
        done
    fi
    return 0
}

reset_flow_session

# Compatibility names used by the branch and push modules.
declare -n session_origin_branch=FLOW_ORIGIN_BRANCH

# [MODULE TARGET: src/workflow.sh]
# Commit orchestration: selected paths → stage → commit → push.
# ---------- Commit cycle ----------
collect_chosen_files() {
    local -n out_files=$1
    local -n out_stage_paths=$2
    local -n out_commit_paths=$3
    local i path original existing seen

    out_files=()
    out_stage_paths=()
    out_commit_paths=()

    for i in "${!files[@]}"; do
        if ! is_selected "$i"; then
            continue
        fi

        out_files+=("${files[$i]}")
        out_stage_paths+=("${files[$i]}")

        for path in "${files[$i]}" "${original_paths[$i]}"; do
            [[ -z "$path" ]] && continue
            seen=0

            for existing in "${out_commit_paths[@]}"; do
                if [[ "$existing" == "$path" ]]; then
                    seen=1
                    break
                fi
            done

            (( seen == 0 )) && out_commit_paths+=("$path")
        done
    done
}



# [MODULE TARGET: src/workflow.sh]
# High-level commit cycle orchestration.
run_commit_cycle() {
    local -a chosen=()
    local -a stage_paths=()
    local -a commit_paths=()
    local message confirm branch file rc index_before index_after stage_rc

    reset_flow_cycle
    FLOW_WORK_BRANCH=$(get_current_branch) || return 1
    if [[ -n "$FLOW_ORIGIN_BRANCH" && "$FLOW_WORK_BRANCH" != "$FLOW_ORIGIN_BRANCH" ]]; then
        FLOW_BRANCH_CREATED=1
    else
        FLOW_BRANCH_CREATED=0
    fi

    load_changes || return 1

    if (( ${#files[@]} == 0 )); then
        print_ok 'Working tree clean.'
        return 11
    fi

    ui_render_progress
    select_changes || return $?

    collect_chosen_files chosen stage_paths commit_paths
    FLOW_SELECTED_COUNT=${#chosen[@]}
    printf '\033[H\033[J'

    if (( ${#chosen[@]} == 0 )); then
        print_warn 'No files selected.'
        return 2
    fi

    printf '%b%d file(s) selected:%b\n\n' "$BOLD" "${#chosen[@]}" "$RESET"

    for file in "${chosen[@]}"; do
        printf '  • %s\n' "$file"
    done

    echo
    print_selected_status_summary

    echo
    ui_render_progress
    read -rp 'Commit message: ' message || return 2

    if [[ -z "$message" ]]; then
        print_error 'Commit message cannot be empty.'
        return 2
    fi

    FLOW_COMMIT_MESSAGE="$message"

    branch=$(get_current_branch) || return 1

    echo
    printf '%bBranch:%b %s\n' "$BOLD" "$RESET" "$branch"
    printf '%bCommit:%b %s\n' "$BOLD" "$RESET" "$message"
    echo
    ui_render_progress
    read -rp 'Commit and push? [Y/n] ' confirm || return 2
    confirm="${confirm:-Y}"

    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        echo 'Cancelled.'
        return 2
    fi

    echo
    if ! index_before=$(git write-tree); then
        print_error 'Could not read the index before staging.'
        return 1
    fi
    stage_rc=0
    git --literal-pathspecs add -A -- "${stage_paths[@]}" || stage_rc=$?
    if ! index_after=$(git write-tree); then
        # Staging may have persisted changes; do not restore an older snapshot
        # when its outcome cannot be verified.
        FLOW_INDEX_UPDATED=1
        print_error 'Could not verify the index after staging.'
        return 1
    fi
    [[ "$index_before" == "$index_after" ]] || FLOW_INDEX_UPDATED=1
    if (( stage_rc != 0 )); then
        print_error 'git add failed.'
        return 1
    fi

    if git --literal-pathspecs diff --cached --quiet -- "${stage_paths[@]}"; then
        print_warn 'Nothing staged after selection. No commit created.'
        return 11
    else
        rc=$?
        if (( rc != 1 )); then
            print_error 'Could not compare staged changes.'
            return 1
        fi
    fi

    if ! git --literal-pathspecs commit -m "$message" -- "${commit_paths[@]}"; then
        print_error 'git commit failed.'
        return 1
    fi

    FLOW_COMMIT_CREATED=1
    if ! FLOW_COMMIT_HASH=$(git rev-parse --short HEAD); then
        FLOW_COMMIT_HASH=''
        print_error 'The commit was created locally, but its hash could not be read. Push was not attempted.'
        return 1
    fi
    push_current_branch
    rc=$?
    if (( rc != 0 )); then
        print_error 'Could not complete the push step. The commit was preserved locally.'
        return "$rc"
    fi

    return 0
}


# [MODULE TARGET: src/workflow.sh]
# Integration workflow coordinating branch operations.
# ---------- Merge / integration ----------
print_merge_conflicts() {
    local conflict
    local -a conflicts=()

    mapfile -t conflicts < <(git diff --name-only --diff-filter=U)

    echo
    print_warn 'Merge stopped because conflicts were found.'
    printf '%bResolve the conflicts manually, then finish or abort the merge.%b\n' "$DIM" "$RESET"

    if (( ${#conflicts[@]} > 0 )); then
        echo
        printf '%bConflicted files:%b\n' "$BOLD" "$RESET"
        for conflict in "${conflicts[@]}"; do
            printf '  • %s\n' "$conflict"
        done
    fi

    echo
    printf '%bCurrent branch:%b %s\n' "$BOLD" "$RESET" "$(get_current_branch)"
}

cleanup_failed() {
    if (( FLOW_LOCAL_BRANCH_DELETED || FLOW_REMOTE_BRANCH_DELETED )); then
        FLOW_CLEANUP='partial'
        print_error 'Cleanup partially completed; pending operations were not completed.'
        return 6
    fi
    FLOW_CLEANUP='blocked'
    print_error 'Cleanup failed or was blocked; no branch deletion was completed.'
    return 5
}

cleanup_merged_branch() {
    local source="$1"
    local remote_source_oid="${2:-}" integrated_oid="${3:-}"
    local local_source_oid="${4:-}"
    local answer rc

    echo
    printf '%bCleanup %s:%b\n\n' "$BOLD" "$source" "$RESET"

    FLOW_LOCAL_BRANCH_DELETED=0
    FLOW_REMOTE_BRANCH_DELETED=0
    FLOW_CLEANUP=''

    if [[ "$source" == "$FLOW_ORIGIN_BRANCH" ]]; then
        print_warn 'This is the branch where the Git Up session started.'
        printf '[Enter] Keep branch\n'
        printf '[A]     Delete local + remote\n'
        printf '[L]     Delete local only\n'
        printf '[R]     Delete remote only\n'
        echo
        ui_render_progress
        if ! read -rp '> ' answer; then
            FLOW_CLEANUP='cancelled'
            return 2
        fi
        answer="${answer:-N}"
    else
        printf '[Enter] Delete local + remote\n'
        printf '[L]     Delete local only\n'
        printf '[R]     Delete remote only\n'
        printf '[N]     Keep branch\n'
        echo
        ui_render_progress
        if ! read -rp '> ' answer; then
            FLOW_CLEANUP='cancelled'
            return 2
        fi
        answer="${answer:-A}"
    fi

    case "$answer" in
        A|a)
            if local_branch_exists "$source"; then
                if ! delete_integrated_local_branch "$source" "$local_source_oid" "$integrated_oid"; then
                    cleanup_failed
                    return $?
                fi
            else
                rc=$?
                if (( rc != 1 )); then
                    cleanup_failed
                    return $?
                fi
            fi

            if ! delete_integrated_remote_branch "$source" "$remote_source_oid" "$integrated_oid"; then
                cleanup_failed
                return $?
            fi

            if ! git fetch --prune origin >/dev/null 2>&1; then
                print_error 'Could not refresh remote references after cleanup.'
                cleanup_failed
                return $?
            fi
            ;;

        L|l)
            if local_branch_exists "$source"; then
                if ! delete_integrated_local_branch "$source" "$local_source_oid" "$integrated_oid"; then
                    cleanup_failed
                    return $?
                fi
            else
                rc=$?
                if (( rc != 1 )); then
                    cleanup_failed
                    return $?
                fi
                print_warn "Local branch $source does not exist."
            fi
            ;;

        R|r)
            if ! delete_integrated_remote_branch "$source" "$remote_source_oid" "$integrated_oid"; then
                cleanup_failed
                return $?
            fi
            if ! git fetch --prune origin >/dev/null 2>&1; then
                print_error 'Could not refresh remote references after cleanup.'
                cleanup_failed
                return $?
            fi
            ;;

        N|n)
            print_ok "$source was preserved."
            FLOW_CLEANUP='keep'
            ;;

        *)
            print_warn 'Invalid option. Branch was preserved.'
            FLOW_CLEANUP='keep'
            return 2
            ;;
    esac

    return 0
}

integrate_current_branch() {
    local source target target_kind confirm
    local local_source_oid remote_source_oid integrated_oid published_record rc conflicts

    source=$(get_current_branch) || return 1
    FLOW_TARGET_BRANCH=''
    FLOW_SYNC_DONE=0
    FLOW_MERGE_DONE=0
    FLOW_MERGE_PUSH_DONE=0
    FLOW_CLEANUP=''
    FLOW_LOCAL_BRANCH_DELETED=0
    FLOW_REMOTE_BRANCH_DELETED=0

    if ! ensure_clean_worktree; then
        return 1
    fi

    if ! fetch_prune; then
        return 1
    fi

    # Keep this snapshot unchanged through merge, push and the cleanup prompt.
    local_source_oid=$(git rev-parse --verify "refs/heads/$source^{commit}") || return 1
    remote_source_oid=$(git rev-parse --verify "refs/remotes/origin/$source" 2>/dev/null || true)

    ui_render_progress
    select_branch "Integrate $source into:" "$source"
    rc=$?
    if (( rc != 0 )); then
        (( rc != 2 )) || echo 'Integration cancelled.'
        return "$rc"
    fi

    target="$selected_branch"
    target_kind="$selected_branch_kind"
    FLOW_TARGET_BRANCH="$target"

    echo
    printf '%bIntegration:%b\n' "$BOLD" "$RESET"
    printf '  %s\n' "$source"
    printf '      ↓\n'
    printf '  %s\n' "$target"
    echo
    ui_render_progress
    read -rp 'Confirm integration? [Y/n] ' confirm || return 2
    confirm="${confirm:-Y}"

    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        echo 'Integration cancelled.'
        return 2
    fi

    if ! switch_to_branch "$target" "$target_kind" "$selected_branch_ref"; then
        return 1
    fi

    if ! sync_current_branch; then
        print_warn "Integration was not started. Current branch: $(get_current_branch)."
        return 1
    fi

    FLOW_SYNC_DONE=1

    if ! git merge "$local_source_oid"; then
        if ! conflicts=$(git diff --name-only --diff-filter=U); then
            print_error 'Could not determine the state of the failed merge.'
            return 1
        fi
        if [[ -n "$conflicts" ]]; then
            print_merge_conflicts
            return 3
        fi

        print_error 'git merge failed.'
        return 1
    fi

    integrated_oid=$(git rev-parse --verify HEAD) || return 1
    if ! git merge-base --is-ancestor "$local_source_oid" "$integrated_oid"; then
        print_error 'The destination does not contain the selected source commit.'
        return 1
    fi
    FLOW_MERGE_DONE=1
    push_current_branch
    rc=$?
    if (( rc != 0 )); then
        echo
        print_error "Could not complete the push step for $target."
        printf '%bThe local merge was preserved. The destination may require a Pull Request or have branch protection rules.%b\n' "$DIM" "$RESET"
        print_warn 'No branch cleanup was performed.'
        return "$rc"
    fi

    if ! published_record=$(git ls-remote --refs origin "refs/heads/$target") ||
       [[ "$published_record" != "$integrated_oid"$'\t'"refs/heads/$target" ]]; then
        print_error 'Could not verify the published integration. No branch cleanup was performed.'
        return 4
    fi
    FLOW_MERGE_PUSH_DONE=1

    cleanup_merged_branch "$source" "$remote_source_oid" "$integrated_oid" "$local_source_oid"
    return $?
}

# [MODULE TARGET: src/workflow.sh]
# ---------- Post-push workflow ----------
post_push_menu() {
    local current answer more rc

    while true; do
        current=$(get_current_branch) || return 1

        echo
        printf '%bNext action:%b\n\n' "$BOLD" "$RESET"
        printf '[Enter] Stay on %s\n' "$current"
        printf '[R]     Return to %s\n' "$FLOW_ORIGIN_BRANCH"
        printf '[B]     Choose another branch\n'
        printf '[M]     Integrate %s into another branch\n' "$current"
        echo
        ui_render_progress
        read -rp '> ' answer || return 2

        case "$answer" in
            '')
                echo
                ui_render_progress
                read -rp 'Push more changes from this branch? [Y/n] ' more || return 2
                more="${more:-Y}"

                if [[ "$more" =~ ^[Yy]$ ]]; then
                    return 10
                fi

                FLOW_FINAL_ACTION='stay'
                FLOW_TARGET_BRANCH=''
                FLOW_FINAL_BRANCH=$(get_current_branch) || return 1
                return 0
                ;;

            R|r)
                return_to_origin_branch || return $?
                FLOW_FINAL_ACTION='return_origin'
                FLOW_TARGET_BRANCH="$FLOW_ORIGIN_BRANCH"
                FLOW_FINAL_BRANCH=$(get_current_branch) || return 1
                return 0
                ;;

            B|b)
                choose_and_switch_branch || return $?
                FLOW_FINAL_ACTION='switch_branch'
                FLOW_TARGET_BRANCH=$(get_current_branch) || return 1
                FLOW_FINAL_BRANCH=$FLOW_TARGET_BRANCH
                return 0
                ;;

            M|m)
                integrate_current_branch
                rc=$?

                return "$rc"
                ;;

            *)
                print_warn 'Invalid option.'
                ;;
        esac
    done
}

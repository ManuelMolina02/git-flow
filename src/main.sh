# [MODULE TARGET: src/main.sh]
# Application orchestration only.
# Preserve completed stages while returning the actual outcome to the caller.
finish_flow() {
    local rc="$1" final_branch

    if final_branch=$(get_current_branch); then
        FLOW_FINAL_BRANCH=$final_branch
    elif (( rc == 0 )); then
        rc=1
    fi

    if [[ -n "$FLOW_COMMIT_HASH" || -n "$FLOW_PUSH_TARGET" ||
          "$FLOW_SYNC_DONE" == 1 || "$FLOW_MERGE_DONE" == 1 || -n "$FLOW_CLEANUP" ]]; then
        ui_render_final_summary
    fi

    case "$rc" in
        0) FLOW_RESULT='success' ;;
        2)
            FLOW_RESULT='cancelled'
            print_warn 'Flow cancelled; completed operations were preserved.'
            ;;
        3)
            FLOW_RESULT='conflict'
            print_error 'Flow stopped: merge conflicts remain unresolved.'
            ;;
        4)
            FLOW_RESULT='push_failed'
            print_error 'Flow stopped: push failed or was rejected; local commits were preserved.'
            ;;
        5)
            FLOW_RESULT='cleanup_blocked'
            print_error 'Flow stopped: cleanup failed or was blocked.'
            ;;
        6)
            FLOW_RESULT='cleanup_partial'
            print_error 'Flow stopped: cleanup only partially completed.'
            ;;
        *)
            FLOW_RESULT='error'
            print_error 'Flow stopped because an operation failed.'
            ;;
    esac
    return "$rc"
}

# ---------- Main ----------
main() {
    local rc

    FLOW_RESULT='pending'
    FLOW_ORIGIN_BRANCH=''
    FLOW_WORK_BRANCH=''
    FLOW_BRANCH_CREATED=0
    FLOW_SELECTED_COUNT=''
    FLOW_COMMIT_MESSAGE=''
    FLOW_COMMIT_HASH=''
    FLOW_PUSH_TARGET=''
    FLOW_FINAL_ACTION=''
    FLOW_TARGET_BRANCH=''
    FLOW_SYNC_DONE=0
    FLOW_MERGE_DONE=0
    FLOW_MERGE_PUSH_DONE=0
    FLOW_CLEANUP=''
    FLOW_LOCAL_BRANCH_DELETED=0
    FLOW_REMOTE_BRANCH_DELETED=0
    FLOW_FINAL_BRANCH=''

    validate_repository
    validate_origin
    validate_git_operation_state
    validate_branch_state

    FLOW_ORIGIN_BRANCH=$(get_current_branch) || { finish_flow 1; return $?; }

    if has_worktree_changes; then
        :
    else
        rc=$?
        if (( rc == 1 )); then
            print_ok 'Working tree clean.'
            finish_flow 0
        else
            finish_flow 1
        fi
        return $?
    fi

    choose_work_branch
    rc=$?
    if (( rc != 0 )); then
        finish_flow "$rc"
        return $?
    fi

    while true; do
        run_commit_cycle
        rc=$?

        case "$rc" in
            0)
                post_push_menu
                rc=$?

                if (( rc == 10 )); then
                    continue
                fi

                break
                ;;

            11)
                rc=0
                break
                ;;

            *)
                break
                ;;
        esac
    done

    finish_flow "$rc"
}

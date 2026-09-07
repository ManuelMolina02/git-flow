# [MODULE TARGET: src/main.sh]
# Application orchestration only.
# ---------- Main ----------
main() {
    local rc flow_completed=0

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

    FLOW_ORIGIN_BRANCH=$(get_current_branch)

    if ! has_worktree_changes; then
        print_ok 'Working tree clean.'
        exit 0
    fi

    if ! choose_work_branch; then
        exit 1
    fi

    while true; do
        run_commit_cycle
        rc=$?

        case "$rc" in
            0)
                flow_completed=1
                post_push_menu
                rc=$?

                if (( rc == 10 )); then
                    continue
                fi

                break
                ;;

            2)
                break
                ;;

            3)
                # User cancelled/selected nothing/empty message.
                # Keep the repository untouched and finish cleanly.
                break
                ;;

            *)
                exit 1
                ;;
        esac
    done

    if (( flow_completed )); then
        FLOW_FINAL_BRANCH=$(get_current_branch)
        ui_render_final_summary
    fi
}

# [MODULE TARGET: src/main.sh]
# Application orchestration only.
# ---------- Main ----------
main() {
    local rc

    validate_repository
    validate_origin
    validate_branch_state
    validate_git_operation_state

    session_origin_branch=$(get_current_branch)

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
}

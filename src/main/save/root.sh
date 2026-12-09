#!/usr/bin/env bash

# [MODULE TARGET: src/main/save/root.sh]
# Application orchestration only.
# Preserve completed stages while returning the actual outcome to the caller.

finish_flow() {
    local rc="$1" final_branch rollback_rc=0

    if (( rc == ERR_CANCELLED )); then
        rollback_flow_session || rollback_rc=$?
        if (( rollback_rc != RC_SUCCESS )); then
            FLOW_RESULT='error'
            return "$rollback_rc"
        fi
        if final_branch=$(get_current_branch); then
            FLOW_FINAL_BRANCH=$final_branch
        fi
        FLOW_RESULT='cancelled'
        return "$ERR_CANCELLED"
    fi

    restore_completed_cycle
    if final_branch=$(get_current_branch); then
        FLOW_FINAL_BRANCH=$final_branch
    elif (( rc == RC_SUCCESS )); then
        rc=$ERR_OPERATIONAL
    fi

    if [[ "$FLOW_COMMIT_CREATED" == 1 || -n "$FLOW_COMMIT_HASH" || -n "$FLOW_PUSH_TARGET" ||
        "$FLOW_SYNC_DONE" == 1 || "$FLOW_MERGE_DONE" == 1 || -n "$FLOW_CLEANUP" ]]; then
        UI_STEP='done'
        ui_render_final_summary "$rc"
    fi

    case "$rc" in
        $RC_SUCCESS)
            FLOW_RESULT='success'
        ;;
        $ERR_CANCELLED)
            FLOW_RESULT='cancelled'
            print_warn 'GitFlow cancelled; completed operations were preserved.'
        ;;
        $ERR_CONFLICT)
            FLOW_RESULT='conflict'
            print_error 'GitFlow stopped: merge conflicts remain unresolved.'
        ;;
        $ERR_PUSH_FAILED)
            FLOW_RESULT='push_failed'
            print_error 'GitFlow stopped: push failed or was rejected; local commits were preserved.'
        ;;
        $ERR_CLEANUP_BLOCKED)
            FLOW_RESULT='cleanup_blocked'
            print_error 'GitFlow stopped: cleanup failed or was blocked.'
        ;;
        $ERR_CLEANUP_PARTIAL)
            FLOW_RESULT='cleanup_partial'
            print_error 'GitFlow stopped: cleanup partially completed.'
        ;;
        *)
            FLOW_RESULT='error'
            print_error 'GitFlow stopped because an operation failed.'
        ;;
    esac
    return "$rc"
}

# ---------- Main ----------
main() {
    local rc

    reset_flow_session
    ui_refresh_term_size

    validate_repository
    validate_origin
    validate_git_operation_state
    validate_branch_state

    FLOW_GUARD_BROKEN=0
    FLOW_GUARD_MODULES=0
    local _has_tsconfig=0 _tsc_cand
    if [[ -f 'tsconfig.json' ]]; then
        _has_tsconfig=1
    else
        for _tsc_cand in */tsconfig.json */*/tsconfig.json; do
            [[ -f "$_tsc_cand" && "$_tsc_cand" != node_modules/* && "$_tsc_cand" != .git/* ]] || continue
            _has_tsconfig=1
            break
        done
    fi
    if (( _has_tsconfig )); then
        local guard_json=''
        guard_json=$(node "$PACKAGE_ROOT/src/engine/dist/root/guard.js" --root "$PWD" 2>/dev/null) || guard_json=''
        if [[ "$guard_json" =~ \"broken\"[[:space:]]*:[[:space:]]*([0-9]+) ]]; then
            FLOW_GUARD_BROKEN="${BASH_REMATCH[1]}"
        fi
        if [[ "$guard_json" =~ \"modules\"[[:space:]]*:[[:space:]]*([0-9]+) ]]; then
            FLOW_GUARD_MODULES="${BASH_REMATCH[1]}"
        fi
        if (( FLOW_GUARD_BROKEN > 0 )); then
            print_warn "${FLOW_GUARD_BROKEN} broken import(s) in ${FLOW_GUARD_MODULES} module(s) — run 'gitflow revise'"
        fi
    fi

    FLOW_ORIGIN_BRANCH=$(get_current_branch) || { finish_flow $ERR_OPERATIONAL; return $?; }
    snapshot_flow_session || { finish_flow $ERR_OPERATIONAL; return $?; }
    trap flow_cancel_signal INT TERM

    if has_worktree_changes; then
        : # Proceed to workflow
    else
        rc=$?
        if (( rc == 1 )); then
            print_ok 'Working tree clean.'
            trap 'cleanup_ui; exit 130' INT TERM
            finish_flow $RC_SUCCESS
        else
            trap 'cleanup_ui; exit 130' INT TERM
            finish_flow $ERR_OPERATIONAL
        fi
        return $?
    fi

    choose_work_branch
    rc=$?
    if (( rc != RC_SUCCESS )); then
        finish_flow "$rc"
        return $?
    fi

    while true; do
        run_commit_cycle
        rc=$?

        case "$rc" in
            $RC_SUCCESS)
                remember_completed_cycle
                post_push_menu
                rc=$?

                if (( rc == RC_CONTINUE )); then
                    continue
                fi

                break
            ;;

            $RC_CLEAN_TREE)
                rc=$RC_SUCCESS
                break
            ;;

            *)
                break
            ;;
        esac
    done

    finish_flow "$rc"
    rc=$?
    trap 'cleanup_ui; exit 130' INT TERM
    return "$rc"
}

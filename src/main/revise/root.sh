#!/usr/bin/env bash

# [MODULE TARGET: src/main/revise/root.sh]
# Orchestration for `gitflow revise` and interactive `gitflow recover`.

revise_main() {
    local only_mode='' rc=0

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --recover)
                REVISE_ENTRY_MODE='recover'
                shift
                ;;
            --only)
                only_mode="${2:-}"
                shift 2 || shift
                ;;
            --only=*)
                only_mode="${1#--only=}"
                shift
                ;;
            -i|--interactive)
                shift
                ;;
            *)
                shift
                ;;
        esac
    done

    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        print_error 'Not inside a Git repository.'
        return 1
    fi

    FLOW_ORIGIN_BRANCH=$(git branch --show-current 2>/dev/null || printf 'HEAD')
    [[ -n "$FLOW_ORIGIN_BRANCH" ]] || FLOW_ORIGIN_BRANCH='detached'

    UI_TITLE_SUFFIX='Revise'
    UI_CUSTOM_STEPS=(Scan Triage Verify Summary)
    UI_CUSTOM_ACTIVE_INDEX=0
    ui_refresh_term_size

    revise_init_tmpdir || {
        print_error 'Could not create temporary workspace for Revise.'
        return 1
    }

    if ! revise_run_scan; then
        print_error 'AST scan failed.'
        return 1
    fi

    if ! revise_load_results; then
        print_error 'Could not load Revise scan results.'
        return 1
    fi

    if [[ "$REVISE_SCAN_STATUS" == 'NO_TSCONFIG' ]]; then
        print_warn 'No TypeScript configuration (tsconfig.json) found in this repository.'
        return 0
    fi

    if [[ "$REVISE_ENTRY_MODE" == 'recover' ]] && (( REVISE_COUNT_R + REVISE_COUNT_B == 0 )); then
        print_ok "No broken imports or missing symbols found (${REVISE_TSCONFIG_REL})."
        return 0
    fi

    if (( ${#revise_ids[@]} == 0 )); then
        print_ok "Project clean: 0 broken imports and 0 dead exports (${REVISE_TSCONFIG_REL})."
        return 0
    fi

    if [[ "$only_mode" == 'broken' || "$only_mode" == 'recover' ]]; then
        REVISE_ENTRY_MODE='recover'
    elif [[ "$only_mode" == 'dead' ]]; then
        revise_filter='D'
    fi

    revise_triage_loop || rc=$?
    trap 'cleanup_ui; exit 130' INT TERM
    if [[ -n "${REVISE_TMPDIR:-}" && -d "$REVISE_TMPDIR" ]]; then
        rm -rf -- "$REVISE_TMPDIR"
        REVISE_TMPDIR=''
    fi
    return "$rc"
}

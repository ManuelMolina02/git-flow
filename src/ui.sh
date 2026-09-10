
# [MODULE TARGET: src/ui.sh]
# Runtime state owned by terminal/UI lifecycle.
ui_enabled=0



# [MODULE TARGET: src/ui.sh]
# ---------- UI lifecycle ----------
start_ui() {
    [[ "$ui_enabled" == '1' ]] && return
    printf '%b' "$ALT_SCREEN_ON"
    printf '%b' "$HIDE_CURSOR"
    ui_enabled=1
}

cleanup_ui() {
    if [[ "$ui_enabled" == '1' ]]; then
        printf '%b' "$SHOW_CURSOR"
        printf '\033[?7h'
        printf '%b' "$ALT_SCREEN_OFF"
        ui_enabled=0
    fi
}

trap cleanup_ui EXIT
trap 'cleanup_ui; exit 130' INT TERM

# [MODULE TARGET: src/ui.sh]
# ---------- Output helpers ----------
ui_render_wordmark() {
    printf '%b╔═╗   ╦     ╔═╗   ╦ ╦%b\n' "$BOLD" "$RESET"
    printf '%b╠╣    ║     ║ ║   ║║║%b\n' "$BOLD" "$RESET"
    printf '%b╚     ╩═╝   ╚═╝   ╚╩╝%b\n' "$BOLD" "$RESET"
}

print_ok() {
    printf '%b✓ %s%b\n' "$GREEN" "$1" "$RESET"
}

print_warn() {
    printf '%b⚠ %s%b\n' "$YELLOW" "$1" "$RESET"
}

print_error() {
    printf '%b✗ %s%b\n' "$RED" "$1" "$RESET" >&2
}

# Recompute the viewport on every frame, including after terminal resizing.
ui_selector_viewport() {
    local -n offset=$1
    local cursor=$2 count=$3 reserved=$4
    local dimensions='' rows=${LINES:-24}
    if [[ -t 0 ]]; then
        dimensions=$(stty size 2>/dev/null) || dimensions=''
        [[ -z "$dimensions" ]] || rows=${dimensions%% *}
    fi
    [[ "$rows" =~ ^[1-9][0-9]*$ ]] || rows=24
    ui_row_end='\n'
    (( rows != 1 )) || ui_row_end='\r'
    ui_viewport_compact=0
    if (( rows <= reserved + 1 )); then
        ui_viewport_compact=1
        reserved=1
    fi
    ui_viewport_size=$((rows - reserved))
    (( ui_viewport_size > 0 )) || ui_viewport_size=1
    (( offset <= cursor )) || offset=$cursor
    (( cursor < offset + ui_viewport_size )) || offset=$((cursor - ui_viewport_size + 1))
    (( offset + ui_viewport_size <= count )) || offset=$((count - ui_viewport_size))
    (( offset >= 0 )) || offset=0
    ui_viewport_end=$((offset + ui_viewport_size))
    (( ui_viewport_end <= count )) || ui_viewport_end=$count
    return 0
}

ui_render_progress() {
    local rendered=0 detail=''

    if [[ -n "${FLOW_ORIGIN_BRANCH:-}" && -n "${FLOW_WORK_BRANCH:-}" ]]; then
        printf '%b✓%b %bBranch:%b %b' "$GREEN" "$RESET" "$BOLD" "$RESET"
        if [[ "$FLOW_ORIGIN_BRANCH" == "$FLOW_WORK_BRANCH" ]]; then
            printf '%b%s%b\n' "$DIM" "$FLOW_WORK_BRANCH" "$RESET"
        else
            printf '%b%s → %s%b\n' "$DIM" "$FLOW_ORIGIN_BRANCH" "$FLOW_WORK_BRANCH" "$RESET"
        fi
        rendered=1
    fi

    if [[ -n "${FLOW_SELECTED_COUNT:-}" ]]; then
        printf '%b✓%b %bFiles:%b %b' "$GREEN" "$RESET" "$BOLD" "$RESET"
        printf '%b%s selected%b\n' "$DIM" "$FLOW_SELECTED_COUNT" "$RESET"
        rendered=1
    fi

    if [[ -n "${FLOW_COMMIT_MESSAGE:-}" || "${FLOW_COMMIT_CREATED:-0}" == 1 || -n "${FLOW_COMMIT_HASH:-}" ]]; then
        printf '%b✓%b %bCommit:%b %b' "$GREEN" "$RESET" "$BOLD" "$RESET"
        detail=${FLOW_COMMIT_MESSAGE:-$FLOW_COMMIT_HASH}
        printf '%b%s%b\n' "$DIM" "$detail" "$RESET"
        rendered=1
    fi

    if [[ -n "${FLOW_PUSH_TARGET:-}" ]]; then
        printf '%b✓%b %bPush:%b %b' "$GREEN" "$RESET" "$BOLD" "$RESET"
        printf '%b%s%b\n' "$DIM" "$FLOW_PUSH_TARGET" "$RESET"
        rendered=1
    fi

    if [[ "${FLOW_MERGE_PUSH_DONE:-}" == '1' || "${FLOW_MERGE_DONE:-}" == '1' ]]; then
        printf '%b✓%b %bIntegration:%b %b' "$GREEN" "$RESET" "$BOLD" "$RESET"
        if [[ -n "${FLOW_TARGET_BRANCH:-}" ]]; then
            printf '%b%s%b\n' "$DIM" "$FLOW_TARGET_BRANCH" "$RESET"
        else
            printf '%bcompleted%b\n' "$DIM" "$RESET"
        fi
        rendered=1
        elif [[ "${FLOW_SYNC_DONE:-}" == '1' ]]; then
        printf '%b✓%b %bSynchronization:%b %b' "$GREEN" "$RESET" "$BOLD" "$RESET"
        printf '%b%s%b\n' "$DIM" "${FLOW_TARGET_BRANCH:-completed}" "$RESET"
        rendered=1
    fi

    if [[ "${FLOW_LOCAL_BRANCH_DELETED:-}" == '1' || "${FLOW_REMOTE_BRANCH_DELETED:-}" == '1' || -n "${FLOW_CLEANUP:-}" ]]; then
        printf '%b✓%b %bCleanup:%b %b' "$GREEN" "$RESET" "$BOLD" "$RESET"
        if [[ "${FLOW_LOCAL_BRANCH_DELETED:-}" == '1' && "${FLOW_REMOTE_BRANCH_DELETED:-}" == '1' ]]; then
            detail='local and remote branches deleted'
            elif [[ "${FLOW_LOCAL_BRANCH_DELETED:-}" == '1' ]]; then
            detail='local branch deleted'
            elif [[ "${FLOW_REMOTE_BRANCH_DELETED:-}" == '1' ]]; then
            detail='remote branch deleted'
        else
            detail=$FLOW_CLEANUP
        fi
        printf '%b%s%b\n' "$DIM" "$detail" "$RESET"
        rendered=1
    fi

    (( rendered )) && printf '\n'
}

ui_render_final_summary() {
    local branch='' commit='' integration='' synchronization='' action='' cleanup=''

    if [[ -n "${FLOW_ORIGIN_BRANCH:-}" && -n "${FLOW_WORK_BRANCH:-}" ]]; then
        branch="$FLOW_ORIGIN_BRANCH → $FLOW_WORK_BRANCH"
        elif [[ -n "${FLOW_WORK_BRANCH:-}" ]]; then
        branch=$FLOW_WORK_BRANCH
        elif [[ -n "${FLOW_ORIGIN_BRANCH:-}" ]]; then
        branch=$FLOW_ORIGIN_BRANCH
    fi

    if [[ -n "${FLOW_COMMIT_MESSAGE:-}" && -n "${FLOW_COMMIT_HASH:-}" ]]; then
        commit="$FLOW_COMMIT_MESSAGE ($FLOW_COMMIT_HASH)"
        elif [[ -n "${FLOW_COMMIT_HASH:-}" ]]; then
        commit=$FLOW_COMMIT_HASH
        elif [[ "${FLOW_COMMIT_CREATED:-0}" == 1 ]]; then
        commit="${FLOW_COMMIT_MESSAGE:-Local commit created} (hash unavailable)"
    fi

    if [[ "${FLOW_MERGE_PUSH_DONE:-}" == '1' ]]; then
        integration='merged and pushed'
        elif [[ "${FLOW_MERGE_DONE:-}" == '1' ]]; then
        integration='merged locally'
    fi
    if [[ -n "$integration" && -n "${FLOW_TARGET_BRANCH:-}" ]]; then
        integration="$integration → $FLOW_TARGET_BRANCH"
    fi

    if [[ "${FLOW_SYNC_DONE:-}" == '1' && -n "${FLOW_TARGET_BRANCH:-}" ]]; then
        synchronization=$FLOW_TARGET_BRANCH
    fi

    case "${FLOW_FINAL_ACTION:-}" in
        stay)
            action='stayed on current branch'
        ;;
        return_origin)
            action="returned to ${FLOW_TARGET_BRANCH:-$FLOW_ORIGIN_BRANCH}"
        ;;
        switch_branch)
            action="switched to ${FLOW_TARGET_BRANCH:-$FLOW_FINAL_BRANCH}"
        ;;
    esac

    if [[ "${FLOW_LOCAL_BRANCH_DELETED:-}" == '1' && "${FLOW_REMOTE_BRANCH_DELETED:-}" == '1' ]]; then
        cleanup='local and remote branches deleted'
        elif [[ "${FLOW_LOCAL_BRANCH_DELETED:-}" == '1' ]]; then
        cleanup='local branch deleted'
        elif [[ "${FLOW_REMOTE_BRANCH_DELETED:-}" == '1' ]]; then
        cleanup='remote branch deleted'
        elif [[ -n "${FLOW_CLEANUP:-}" ]]; then
        cleanup=$FLOW_CLEANUP
    fi

    [[ -n "$branch" ]] && printf '%bBranch%b\n%b%s%b\n\n' "$BOLD" "$RESET" "$DIM" "$branch" "$RESET"
    [[ -n "${FLOW_SELECTED_COUNT:-}" ]] && printf '%bChanges%b\n%b%s selected%b\n\n' "$BOLD" "$RESET" "$DIM" "$FLOW_SELECTED_COUNT" "$RESET"
    [[ -n "$commit" ]] && printf '%bCommit%b\n%b%s%b\n\n' "$BOLD" "$RESET" "$DIM" "$commit" "$RESET"
    if [[ -n "${FLOW_PUSH_TARGET:-}" ]]; then
        printf '%bPush%b\n%b%s%b\n\n' "$BOLD" "$RESET" "$DIM" "$FLOW_PUSH_TARGET" "$RESET"
        elif [[ "${FLOW_COMMIT_CREATED:-0}" == 1 ]]; then
        printf '%bPush%b\n%b%s%b\n\n' "$BOLD" "$RESET" "$DIM" 'Not completed; commit preserved locally' "$RESET"
    fi
    [[ -n "$synchronization" ]] && printf '%bSynchronization%b\n%b%s%b\n\n' "$BOLD" "$RESET" "$DIM" "$synchronization" "$RESET"
    [[ -n "$integration" ]] && printf '%bIntegration%b\n%b%s%b\n\n' "$BOLD" "$RESET" "$DIM" "$integration" "$RESET"
    [[ -n "$action" ]] && printf '%bFinal action%b\n%b%s%b\n\n' "$BOLD" "$RESET" "$DIM" "$action" "$RESET"
    [[ -n "$cleanup" ]] && printf '%bCleanup%b\n%b%s%b\n\n' "$BOLD" "$RESET" "$DIM" "$cleanup" "$RESET"
    [[ -n "${FLOW_FINAL_BRANCH:-}" ]] && printf '%bFinished on:%b %b' "$BOLD" "$RESET" "$DIM" "$FLOW_FINAL_BRANCH" "$RESET"
}

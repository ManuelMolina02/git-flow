#!/usr/bin/env bash

# ==============================================================================
# WORKFLOW MODULE
# Orchestration of commit cycles and branch integration.
# ==============================================================================

# Session/workflow state shared across commit and branch flows.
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
FLOW_INITIAL_BRANCH=''
FLOW_INITIAL_HEAD=''
FLOW_INITIAL_INDEX_TREE=''
FLOW_CREATED_BRANCH=''
FLOW_CREATED_BRANCH_OID=''
FLOW_ROLLBACK_DONE=0
FLOW_ROLLBACK_LIMITATION=''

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
    FLOW_INITIAL_BRANCH=''
    FLOW_INITIAL_HEAD=''
    FLOW_INITIAL_INDEX_TREE=''
    FLOW_CREATED_BRANCH=''
    FLOW_CREATED_BRANCH_OID=''
    FLOW_ROLLBACK_DONE=0
    FLOW_ROLLBACK_LIMITATION=''
    last_pushed_branch=''
    UI_STEP=''
    reset_flow_cycle
}

snapshot_flow_session() {
    FLOW_INITIAL_BRANCH=$(get_current_branch) || return "$ERR_OPERATIONAL"
    FLOW_INITIAL_HEAD=$(git rev-parse --verify HEAD) || return "$ERR_OPERATIONAL"
    FLOW_INITIAL_INDEX_TREE=$(git write-tree) || return "$ERR_OPERATIONAL"
    return "$RC_SUCCESS"
}

flow_command_cancelled() {
    local rc="$1"
    (( rc == 130 || rc == 143 ))
}

flow_note_rollback_limitation() {
    local message="$1"
    if [[ -z "$FLOW_ROLLBACK_LIMITATION" ]]; then
        FLOW_ROLLBACK_LIMITATION="$message"
    else
        FLOW_ROLLBACK_LIMITATION+=$'\n'"$message"
    fi
}

rollback_session_commits() {
    local branch="$1" head

    [[ -n "$branch" && -n "$FLOW_INITIAL_HEAD" ]] || return "$RC_SUCCESS"
    local_branch_exists "$branch" || return "$RC_SUCCESS"

    head=$(git rev-parse --verify "refs/heads/$branch^{commit}" 2>/dev/null) || return "$ERR_OPERATIONAL"
    [[ "$head" != "$FLOW_INITIAL_HEAD" ]] || return "$RC_SUCCESS"

    if ! git merge-base --is-ancestor "$FLOW_INITIAL_HEAD" "$head"; then
        flow_note_rollback_limitation "Local commits on $branch were preserved because they no longer match the session base."
        return "$RC_SUCCESS"
    fi

    if [[ "$(get_current_branch)" != "$branch" ]]; then
        if ! run_git_step '' '' git switch --quiet -- "$branch"; then
            flow_note_rollback_limitation "Local commits on $branch were preserved because Git could not switch back to it safely."
            return "$RC_SUCCESS"
        fi
    fi

    if ! run_git_step '' '' git reset --soft "$FLOW_INITIAL_HEAD"; then
        print_error "Could not undo local session commits on $branch."
        return "$ERR_OPERATIONAL"
    fi

    return "$RC_SUCCESS"
}

restore_flow_index() {
    [[ -n "$FLOW_INITIAL_INDEX_TREE" ]] || return "$RC_SUCCESS"
    if ! run_git_step '' '' git read-tree "$FLOW_INITIAL_INDEX_TREE"; then
        print_error 'Could not restore the initial index state.'
        return "$ERR_OPERATIONAL"
    fi
    return "$RC_SUCCESS"
}

restore_flow_branch() {
    [[ -n "$FLOW_INITIAL_BRANCH" ]] || return "$RC_SUCCESS"
    if [[ "$(get_current_branch)" == "$FLOW_INITIAL_BRANCH" ]]; then
        return "$RC_SUCCESS"
    fi
    if ! run_git_step '' '' git switch --quiet -- "$FLOW_INITIAL_BRANCH"; then
        print_error "Could not return to the original branch '$FLOW_INITIAL_BRANCH'."
        return "$ERR_OPERATIONAL"
    fi
    return "$RC_SUCCESS"
}

delete_flow_created_branch() {
    local head

    [[ -n "$FLOW_CREATED_BRANCH" ]] || return "$RC_SUCCESS"
    local_branch_exists "$FLOW_CREATED_BRANCH" || return "$RC_SUCCESS"

    head=$(git rev-parse --verify "refs/heads/$FLOW_CREATED_BRANCH^{commit}" 2>/dev/null) || return "$ERR_OPERATIONAL"
    if [[ -z "$FLOW_CREATED_BRANCH_OID" || "$head" != "$FLOW_CREATED_BRANCH_OID" ]]; then
        flow_note_rollback_limitation "Local branch $FLOW_CREATED_BRANCH was preserved because its reference changed outside the controlled session state."
        return "$RC_SUCCESS"
    fi

    if [[ "$(get_current_branch)" == "$FLOW_CREATED_BRANCH" ]]; then
        restore_flow_branch || return $?
    fi

    if ! git branch -d -- "$FLOW_CREATED_BRANCH" >/dev/null 2>&1; then
        flow_note_rollback_limitation "Local branch $FLOW_CREATED_BRANCH was preserved because Git did not confirm it could be deleted safely."
        return "$RC_SUCCESS"
    fi

    return "$RC_SUCCESS"
}

rollback_flow_session() {
    local rc=0 rollback_branch

    (( FLOW_ROLLBACK_DONE == 0 )) || return "$RC_SUCCESS"
    FLOW_ROLLBACK_DONE=1

    cleanup_ui
    printf '\n'
    print_warn 'GitFlow cancelled. Rolling back session changes...'

    [[ -z "${FLOW_PUSH_TARGET:-}" ]] || \
    flow_note_rollback_limitation "Remote updates already completed by this session were preserved; no remote history was rewritten."

    rollback_branch="${FLOW_CREATED_BRANCH:-${FLOW_WORK_BRANCH:-$FLOW_INITIAL_BRANCH}}"
    rollback_session_commits "$rollback_branch" || rc=$?
    (( rc == 0 )) || return "$rc"

    restore_flow_index || return $?
    restore_flow_branch || return $?
    delete_flow_created_branch || return $?

    if [[ -n "$FLOW_ROLLBACK_LIMITATION" ]]; then
        print_warn "$FLOW_ROLLBACK_LIMITATION"
    fi

    print_warn 'GitFlow cancelled.'
    return "$RC_SUCCESS"
}

flow_cancel_signal() {
    trap - INT TERM
    rollback_flow_session
    exit "$ERR_CANCELLED"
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
    return "$RC_SUCCESS"
}

# Compatibility names used by the branch and push modules.
declare -n session_origin_branch=FLOW_ORIGIN_BRANCH

# ---------- Commit orchestration: selected paths → stage → commit → push ----------
collect_chosen_files() {
    local -n out_files=$1
    local -n out_stage_paths=$2
    local -n out_commit_paths=$3
    local labels_var="${4:-}"
    local i path original existing seen

    out_files=()
    out_stage_paths=()
    out_commit_paths=()
    if [[ -n "$labels_var" ]]; then
        local -n out_labels="$labels_var"
        out_labels=()
    fi

    for i in "${!files[@]}"; do
        if ! is_selected "$i"; then
            continue
        fi

        out_files+=("${files[$i]}")
        out_stage_paths+=("${files[$i]}")
        [[ -z "$labels_var" ]] || out_labels+=("${file_labels[$i]:-M}")

        for path in "${files[$i]}" "${original_paths[$i]}"; do
            [[ -z "$path" ]] && continue
            seen=0
            for existing in "${out_commit_paths[@]}"; do
                [[ "$existing" == "$path" ]] && seen=1 && break
            done
            (( seen == 0 )) && out_commit_paths+=("$path")
        done
    done
}

# High-level commit cycle orchestration.
run_commit_cycle() {
    local -a chosen=()
    local -a chosen_labels=()
    local -a stage_paths=()
    local -a commit_paths=()
    local message confirm branch file rc index_before index_after stage_rc rule=''

    reset_flow_cycle
    FLOW_WORK_BRANCH=$(get_current_branch) || return "$ERR_OPERATIONAL"
    if [[ -n "$FLOW_ORIGIN_BRANCH" && "$FLOW_WORK_BRANCH" != "$FLOW_ORIGIN_BRANCH" ]]; then
        FLOW_BRANCH_CREATED=1
    else
        FLOW_BRANCH_CREATED=0
    fi

    load_changes || return "$ERR_OPERATIONAL"

    if (( ${#files[@]} == 0 )); then
        print_ok 'Working tree clean.'
        return "$RC_CLEAN_TREE"
    fi

    UI_STEP='select'
    select_changes || return "$ERR_CANCELLED"

    collect_chosen_files chosen stage_paths commit_paths chosen_labels
    FLOW_SELECTED_COUNT=${#chosen[@]}
    UI_STEP='commit'
    ui_render_step_header

    if (( ${#chosen[@]} == 0 )); then
        print_warn 'No files selected.'
        return "$ERR_CANCELLED"
    fi

    ui_render_selected_files_summary chosen 5 chosen_labels

    printf '\n'
    ui_rule_into rule
    printf '%s\n\n' "$rule"

    ui_prompt message 'Commit message:' || return "$ERR_CANCELLED"

    if [[ -z "$message" ]]; then
        print_error 'Commit message cannot be empty.'
        return "$ERR_CANCELLED"
    fi

    FLOW_COMMIT_MESSAGE="$message"
    branch=$(get_current_branch) || return "$ERR_OPERATIONAL"

    printf '\n'
    ui_prompt confirm 'Commit and push?' '[Y/n]' || return "$ERR_CANCELLED"
    confirm="${confirm:-Y}"

    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        print_warn 'Cancelled.'
        return "$ERR_CANCELLED"
    fi

    printf '\n'
    if ! index_before=$(git write-tree); then
        print_error 'Could not read the index before staging.'
        return "$ERR_OPERATIONAL"
    fi
    stage_rc=0
    run_git_step 'Staging selected files...' '' git --literal-pathspecs add -A -- "${stage_paths[@]}" || stage_rc=$?
    if flow_command_cancelled "$stage_rc"; then
        return "$ERR_CANCELLED"
    fi
    if ! index_after=$(git write-tree); then
        FLOW_INDEX_UPDATED=1
        print_error 'Could not verify the index after staging.'
        return "$ERR_OPERATIONAL"
    fi
    [[ "$index_before" == "$index_after" ]] || FLOW_INDEX_UPDATED=1
    if (( stage_rc != 0 )); then
        print_error 'git add failed.'
        return "$ERR_OPERATIONAL"
    fi

    if git --literal-pathspecs diff --cached --quiet -- "${stage_paths[@]}"; then
        print_warn 'Nothing staged after selection. No commit created.'
        return "$RC_CLEAN_TREE"
    else
        rc=$?
        if (( rc != 1 )); then
            print_error 'Could not compare staged changes.'
            return "$ERR_OPERATIONAL"
        fi
    fi

    run_git_step 'Creating commit...' '' git --literal-pathspecs commit -m "$message" -- "${commit_paths[@]}"
    rc=$?
    if flow_command_cancelled "$rc"; then
        return "$ERR_CANCELLED"
    fi
    if (( rc != 0 )); then
        print_error 'git commit failed.'
        return "$ERR_OPERATIONAL"
    fi

    FLOW_COMMIT_CREATED=1
    if ! FLOW_COMMIT_HASH=$(git rev-parse --short HEAD); then
        FLOW_COMMIT_HASH=''
        print_error 'The commit was created locally, but its hash could not be read.'
        return "$ERR_OPERATIONAL"
    fi
    print_ok "Committed ${C_ACCENT_SOFT}${FLOW_COMMIT_HASH}${RESET} ${C_CHROME}—${RESET} ${message}"

    UI_STEP='push'
    push_current_branch
    rc=$?
    if (( rc != RC_SUCCESS )); then
        print_error 'Could not complete the push step. The commit was preserved locally.'
        return "$rc" # Pass through the specific push error
    fi

    return "$RC_SUCCESS"
}

# ---------- Merge / integration ----------
print_merge_conflicts() {
    local conflict
    local -a conflicts=()
    mapfile -t conflicts < <(git diff --name-only --diff-filter=U)

    printf '\n'
    print_warn 'Merge stopped because conflicts were found.'
    printf '%s%sResolve the conflicts manually, then finish or abort the merge.%s\n' "$UI_GUTTER" "$C_MUTED" "$RESET"

    if (( ${#conflicts[@]} > 0 )); then
        printf '\n'
        printf '%s%sConflicted files:%s\n' "$UI_GUTTER" "$BOLD$C_TEXT" "$RESET"
        for conflict in "${conflicts[@]}"; do
            printf '%s  %s%s%s %s\n' "$UI_GUTTER" "$C_ERROR" "$ICON_BULLET" "$RESET" "$conflict"
        done
    fi

    printf '\n'
    printf '%s%sCurrent branch:%s %s%s%s\n' "$UI_GUTTER" "$C_MUTED" "$RESET" "$C_ACCENT_SOFT" "$(get_current_branch)" "$RESET"
}

cleanup_failed() {
    if (( FLOW_LOCAL_BRANCH_DELETED || FLOW_REMOTE_BRANCH_DELETED )); then
        FLOW_CLEANUP='partial'
        print_error 'Cleanup partially completed; pending operations were not completed.'
        return "$ERR_CLEANUP_PARTIAL"
    fi
    FLOW_CLEANUP='blocked'
    print_error 'Cleanup failed or was blocked; no branch deletion was completed.'
    return "$ERR_CLEANUP_BLOCKED"
}

cleanup_merged_branch() {
    local source="$1" remote_source_oid="${2:-}" integrated_oid="${3:-}" local_source_oid="${4:-}"
    local answer rc

    UI_STEP='cleanup'
    ui_render_step_header
    ui_render_section "Cleanup ${source}:" 'Choose how to handle the merged branch'
    printf '\n'

    FLOW_LOCAL_BRANCH_DELETED=0
    FLOW_REMOTE_BRANCH_DELETED=0
    FLOW_CLEANUP=''

    if [[ "$source" == "$FLOW_ORIGIN_BRANCH" ]]; then
        print_warn 'This is the branch where the GitFlow session started.'
        printf '\n'
        ui_render_menu_item 'Enter' "${C_TEXT}Keep branch${RESET}  ${C_MUTED}(recommended)${RESET}"
        ui_render_menu_item 'A' "${C_SUBTLE}Delete local + remote${RESET}"
        ui_render_menu_item 'L' "${C_SUBTLE}Delete local only${RESET}"
        ui_render_menu_item 'R' "${C_SUBTLE}Delete remote only${RESET}"
        printf '\n'
        if ! ui_choice_prompt answer; then FLOW_CLEANUP='cancelled'; return "$ERR_CANCELLED"; fi
        answer="${answer:-N}"
    else
        ui_render_menu_item 'Enter' "${C_TEXT}Delete local + remote${RESET}"
        ui_render_menu_item 'L' "${C_SUBTLE}Delete local only${RESET}"
        ui_render_menu_item 'R' "${C_SUBTLE}Delete remote only${RESET}"
        ui_render_menu_item 'N' "${C_SUBTLE}Keep branch${RESET}"
        printf '\n'
        if ! ui_choice_prompt answer; then FLOW_CLEANUP='cancelled'; return "$ERR_CANCELLED"; fi
        answer="${answer:-A}"
    fi

    case "$answer" in
        A|a)
            if local_branch_exists "$source"; then
                if ! delete_integrated_local_branch "$source" "$local_source_oid" "$integrated_oid"; then
                    cleanup_failed
                    return $?
                fi
            fi
            if ! delete_integrated_remote_branch "$source" "$remote_source_oid" "$integrated_oid"; then
                cleanup_failed
                return $?
            fi
            git fetch --prune origin >/dev/null 2>&1 || true
        ;;
        L|l)
            if local_branch_exists "$source"; then
                if ! delete_integrated_local_branch "$source" "$local_source_oid" "$integrated_oid"; then
                    cleanup_failed
                    return $?
                fi
            fi
        ;;
        R|r)
            if ! delete_integrated_remote_branch "$source" "$remote_source_oid" "$integrated_oid"; then
                cleanup_failed
                return $?
            fi
            git fetch --prune origin >/dev/null 2>&1 || true
        ;;
        N|n)
            print_ok "$source was preserved."
            FLOW_CLEANUP='keep'
        ;;
        *)
            print_warn 'Invalid option. Branch was preserved.'
            FLOW_CLEANUP='keep'
            return "$ERR_CANCELLED"
        ;;
    esac
    return "$RC_SUCCESS"
}

integrate_current_branch() {
    local source target target_kind confirm
    local local_source_oid remote_source_oid integrated_oid published_record rc conflicts

    source=$(get_current_branch) || return "$ERR_OPERATIONAL"
    FLOW_TARGET_BRANCH=''; FLOW_SYNC_DONE=0; FLOW_MERGE_DONE=0; FLOW_MERGE_PUSH_DONE=0
    FLOW_CLEANUP=''; FLOW_LOCAL_BRANCH_DELETED=0; FLOW_REMOTE_BRANCH_DELETED=0

    if ! ensure_clean_worktree; then return "$ERR_OPERATIONAL"; fi
    if ! fetch_prune; then return "$ERR_OPERATIONAL"; fi

    # Keep this snapshot unchanged through merge, push and the cleanup prompt.
    local_source_oid=$(git rev-parse --verify "refs/heads/$source^{commit}") || return "$ERR_OPERATIONAL"
    remote_source_oid=$(git rev-parse --verify "refs/remotes/origin/$source" 2>/dev/null || true)

    UI_STEP='integrate'
    select_branch "Integrate $source into:" "$source"
    rc=$?
    if (( rc != RC_SUCCESS )); then
        (( rc != ERR_CANCELLED )) || print_warn 'Integration cancelled.'
        return "$rc"
    fi

    target="$selected_branch"
    target_kind="$selected_branch_kind"
    FLOW_TARGET_BRANCH="$target"

    ui_render_step_header
    ui_render_section 'Integration:' 'Merge source branch into destination'
    printf '\n%s  %s%s%s  %s%s%s  %s%s%s\n\n' \
        "$UI_GUTTER" "$C_ACCENT_SOFT$BOLD" "$source" "$RESET" \
        "$C_MUTED" "$ICON_ARROW" "$RESET" \
        "$C_TEXT$BOLD" "$target" "$RESET"
    ui_prompt confirm 'Confirm integration?' '[Y/n]' || return "$ERR_CANCELLED"
    confirm="${confirm:-Y}"

    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        print_warn 'Integration cancelled.'
        return "$ERR_CANCELLED"
    fi

    printf '\n'
    if ! switch_to_branch "$target" "$target_kind" "$selected_branch_ref"; then
        return "$ERR_OPERATIONAL"
    fi

    if ! sync_current_branch; then
        print_warn "Integration was not started. Current branch: $(get_current_branch)."
        return "$ERR_OPERATIONAL"
    fi

    FLOW_SYNC_DONE=1

    if ! run_git_step "Merging $source into $target..." "Merged $source into $target." git merge "$local_source_oid"; then
        if ! conflicts=$(git diff --name-only --diff-filter=U); then
            print_error 'Could not determine the state of the failed merge.'
            return "$ERR_OPERATIONAL"
        fi
        if [[ -n "$conflicts" ]]; then
            print_merge_conflicts
            return "$ERR_CONFLICT"
        fi
        print_error 'git merge failed.'
        return "$ERR_OPERATIONAL"
    fi

    integrated_oid=$(git rev-parse --verify HEAD) || return "$ERR_OPERATIONAL"
    if ! git merge-base --is-ancestor "$local_source_oid" "$integrated_oid"; then
        print_error 'The destination does not contain the selected source commit.'
        return "$ERR_OPERATIONAL"
    fi
    FLOW_MERGE_DONE=1
    push_current_branch
    rc=$?
    if (( rc != RC_SUCCESS )); then
        printf '\n'
        print_error "Could not complete the push step for $target."
        printf '%s%sThe local merge was preserved. The destination may require a Pull Request or have branch protection rules.%s\n' "$UI_GUTTER" "$C_MUTED" "$RESET"
        print_warn 'No branch cleanup was performed.'
        return "$ERR_PUSH_FAILED"
    fi

    if ! published_record=$(git ls-remote --refs origin "refs/heads/$target") ||
    [[ "$published_record" != "$integrated_oid"$'\t'"refs/heads/$target" ]]; then
        print_error 'Could not verify the published integration. No branch cleanup was performed.'
        return "$ERR_PUSH_FAILED"
    fi
    FLOW_MERGE_PUSH_DONE=1

    cleanup_merged_branch "$source" "$remote_source_oid" "$integrated_oid" "$local_source_oid"
    return $?
}

# ---------- Post-push workflow ----------
post_push_menu() {
    local current answer more rc

    while true; do
        current=$(get_current_branch) || return "$ERR_OPERATIONAL"

        UI_STEP='done'
        ui_render_step_header
        ui_render_section 'Next action:' 'Select your next workflow step'
        printf '\n'
        ui_render_menu_item 'Enter' "Stay on ${C_ACCENT_SOFT}${current}${RESET}"
        ui_render_menu_item 'R' "Return to ${C_SUBTLE}${FLOW_ORIGIN_BRANCH}${RESET}"
        ui_render_menu_item 'B' 'Choose another branch'
        ui_render_menu_item 'M' "Integrate ${C_ACCENT_SOFT}${current}${RESET} into another branch"
        printf '\n'
        ui_choice_prompt answer || return "$ERR_CANCELLED"

        case "$answer" in
            '')
                printf '\n'
                ui_prompt more 'Push more changes from this branch?' '[Y/n]' || return "$ERR_CANCELLED"
                more="${more:-Y}"
                if [[ "$more" =~ ^[Yy]$ ]]; then
                    return "$RC_CONTINUE"
                fi
                FLOW_FINAL_ACTION='stay'
                FLOW_TARGET_BRANCH=''
                FLOW_FINAL_BRANCH=$(get_current_branch) || return "$ERR_OPERATIONAL"
                return "$RC_SUCCESS"
            ;;
            R|r)
                return_to_origin_branch || return $?
                FLOW_FINAL_ACTION='return_origin'
                FLOW_TARGET_BRANCH="$FLOW_ORIGIN_BRANCH"
                FLOW_FINAL_BRANCH=$(get_current_branch) || return "$ERR_OPERATIONAL"
                return "$RC_SUCCESS"
            ;;
            B|b)
                choose_and_switch_branch || return $?
                FLOW_FINAL_ACTION='switch_branch'
                FLOW_TARGET_BRANCH=$(get_current_branch) || return "$ERR_OPERATIONAL"
                FLOW_FINAL_BRANCH=$FLOW_TARGET_BRANCH
                return "$RC_SUCCESS"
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

# [MODULE TARGET: src/workflow.sh]
# Session/workflow state shared across commit and branch flows.
session_origin_branch=''
last_pushed_branch=''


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
    local message confirm branch file

    load_changes

    if (( ${#files[@]} == 0 )); then
        print_ok 'Working tree clean.'
        return 2
    fi

    if ! select_changes; then
        return 3
    fi

    collect_chosen_files chosen stage_paths commit_paths
    printf '\033[H\033[J'

    if (( ${#chosen[@]} == 0 )); then
        print_warn 'No files selected.'
        return 3
    fi

    printf '%b%d file(s) selected:%b\n\n' "$BOLD" "${#chosen[@]}" "$RESET"

    for file in "${chosen[@]}"; do
        printf '  • %s\n' "$file"
    done

    echo
    print_selected_status_summary

    echo
    read -rp 'Commit message: ' message

    if [[ -z "$message" ]]; then
        print_error 'Commit message cannot be empty.'
        return 3
    fi

    branch=$(get_current_branch)

    echo
    printf '%bBranch:%b %s\n' "$BOLD" "$RESET" "$branch"
    printf '%bCommit:%b %s\n' "$BOLD" "$RESET" "$message"
    echo
    read -rp 'Commit and push? [Y/n] ' confirm
    confirm="${confirm:-Y}"

    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        echo 'Cancelled.'
        return 3
    fi

    echo
    echo 'Staging selected files...'
    if ! git add -A -- "${stage_paths[@]}"; then
        print_error 'git add failed.'
        return 1
    fi

    if git diff --cached --quiet -- "${stage_paths[@]}"; then
        print_warn 'Nothing staged after selection. No commit created.'
        return 3
    fi

    echo 'Creating commit...'
    if ! git commit -m "$message" -- "${commit_paths[@]}"; then
        print_error 'git commit failed.'
        return 1
    fi

    if ! push_current_branch; then
        print_error 'git push failed. The commit was preserved locally.'
        return 1
    fi

    echo
    printf '%b%b✓ Done.%b\n' "$GREEN" "$BOLD" "$RESET"
    print_ok "Commit $(git rev-parse --short HEAD) created."
    print_ok "Pushed → origin/$branch"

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

cleanup_merged_branch() {
    local source="$1"
    local answer

    echo
    printf '%bCleanup %s:%b\n\n' "$BOLD" "$source" "$RESET"

    if [[ "$source" == "$session_origin_branch" ]]; then
        print_warn 'This is the branch where the Git Up session started.'
        printf '[Enter] Keep branch\n'
        printf '[A]     Delete local + remote\n'
        printf '[L]     Delete local only\n'
        printf '[R]     Delete remote only\n'
        echo
        read -rp '> ' answer
        answer="${answer:-N}"
    else
        printf '[Enter] Delete local + remote\n'
        printf '[L]     Delete local only\n'
        printf '[R]     Delete remote only\n'
        printf '[N]     Keep branch\n'
        echo
        read -rp '> ' answer
        answer="${answer:-A}"
    fi

    case "$answer" in
        A|a)
            if local_branch_exists "$source"; then
                if ! git branch -d "$source"; then
                    print_error "Could not delete local branch '$source'."
                    return 1
                fi
                print_ok "Local branch $source deleted."
            fi

            if remote_branch_exists "$source"; then
                if ! git push origin --delete "$source"; then
                    print_error "Could not delete remote branch 'origin/$source'."
                    return 1
                fi
                print_ok "Remote branch origin/$source deleted."
            else
                print_warn "Remote branch origin/$source does not exist."
            fi

            git fetch --prune origin >/dev/null 2>&1 || true
            ;;

        L|l)
            if local_branch_exists "$source"; then
                if ! git branch -d "$source"; then
                    print_error "Could not delete local branch '$source'."
                    return 1
                fi
                print_ok "Local branch $source deleted."
            else
                print_warn "Local branch $source does not exist."
            fi
            ;;

        R|r)
            if remote_branch_exists "$source"; then
                if ! git push origin --delete "$source"; then
                    print_error "Could not delete remote branch 'origin/$source'."
                    return 1
                fi
                print_ok "Remote branch origin/$source deleted."
                git fetch --prune origin >/dev/null 2>&1 || true
            else
                print_warn "Remote branch origin/$source does not exist."
            fi
            ;;

        N|n)
            print_ok "$source was preserved."
            ;;

        *)
            print_warn 'Invalid option. Branch was preserved.'
            ;;
    esac

    return 0
}

integrate_current_branch() {
    local source target target_kind confirm

    source=$(get_current_branch)

    if ! ensure_clean_worktree; then
        return 1
    fi

    if ! fetch_prune; then
        return 1
    fi

    if ! select_branch "Integrate $source into:" "$source"; then
        echo 'Integration cancelled.'
        return 1
    fi

    target="$selected_branch"
    target_kind="$selected_branch_kind"

    echo
    printf '%bIntegration:%b\n' "$BOLD" "$RESET"
    printf '  %s\n' "$source"
    printf '      ↓\n'
    printf '  %s\n' "$target"
    echo
    read -rp 'Confirm integration? [Y/n] ' confirm
    confirm="${confirm:-Y}"

    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        echo 'Integration cancelled.'
        return 1
    fi

    if ! switch_to_branch "$target" "$target_kind"; then
        return 1
    fi

    if ! sync_current_branch; then
        print_warn "Integration was not started. Current branch: $(get_current_branch)."
        return 2
    fi

    echo
    printf 'Merging %s into %s...\n' "$source" "$target"

    if ! git merge "$source"; then
        if [[ -n "$(git diff --name-only --diff-filter=U)" ]]; then
            print_merge_conflicts
            return 3
        fi

        print_error 'git merge failed.'
        return 2
    fi

    print_ok "$source integrated into $target locally."

    if ! push_current_branch; then
        echo
        print_error "Remote rejected the push to $target."
        printf '%bThe local merge was preserved. The destination may require a Pull Request or have branch protection rules.%b\n' "$DIM" "$RESET"
        print_warn 'No branch cleanup was performed.'
        return 4
    fi

    echo
    print_ok "$source → $target"
    print_ok "Pushed → origin/$target"

    cleanup_merged_branch "$source"
    return 0
}

# [MODULE TARGET: src/workflow.sh]
# ---------- Post-push workflow ----------
post_push_menu() {
    local current answer more rc

    while true; do
        current=$(get_current_branch)

        echo
        printf '%bNext action:%b\n\n' "$BOLD" "$RESET"
        printf '[Enter] Stay on %s\n' "$current"
        printf '[R]     Return to %s\n' "$session_origin_branch"
        printf '[B]     Choose another branch\n'
        printf '[M]     Integrate %s into another branch\n' "$current"
        echo
        read -rp '> ' answer

        case "$answer" in
            '')
                echo
                read -rp 'Push more changes from this branch? [Y/n] ' more
                more="${more:-Y}"

                if [[ "$more" =~ ^[Yy]$ ]]; then
                    return 10
                fi

                print_ok "Finished on $(get_current_branch)."
                return 0
                ;;

            R|r)
                if return_to_origin_branch; then
                    print_ok "Finished on $(get_current_branch)."
                    return 0
                fi
                ;;

            B|b)
                if choose_and_switch_branch; then
                    print_ok "Finished on $(get_current_branch)."
                    return 0
                fi
                ;;

            M|m)
                integrate_current_branch
                rc=$?

                case "$rc" in
                    0)
                        print_ok "Finished on $(get_current_branch)."
                        return 0
                        ;;
                    2|3|4)
                        return 0
                        ;;
                    *)
                        ;;
                esac
                ;;

            *)
                print_warn 'Invalid option.'
                ;;
        esac
    done
}

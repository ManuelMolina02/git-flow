#!/usr/bin/env bash

# ==============================================================================
# GITFLOW REVISE INITIALIZATION ENGINE
# Centralized loading order and global state declaration for Revise / Recover.
# ==============================================================================

PACKAGE_ROOT="${PACKAGE_ROOT:-$ROOT_DIR}"

GITFLOW_VERSION=''
if [[ -r "$PACKAGE_ROOT/package.json" ]]; then
    while IFS= read -r _gf_line || [[ -n "$_gf_line" ]]; do
        if [[ "$_gf_line" =~ \"version\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
            GITFLOW_VERSION="${BASH_REMATCH[1]}"
            break
        fi
    done < "$PACKAGE_ROOT/package.json"
    unset _gf_line
fi
: "${GITFLOW_VERSION:=0.0.0}"

REVISE_ENTRY_MODE="${REVISE_ENTRY_MODE:-revise}"
REVISE_TMPDIR=''
REVISE_TMPDIR_NODE=''
REVISE_SCAN_STATUS=''
REVISE_TSCONFIG_REL=''
REVISE_FILES_COUNT=0
REVISE_EXPORTS_COUNT=0
REVISE_COUNT_R=0
REVISE_COUNT_B=0
REVISE_COUNT_D=0

# Parsed findings arrays (parallel by index)
declare -a revise_ids=()
declare -a revise_kinds=()
declare -a revise_badges=()
declare -a revise_files=()
declare -a revise_lines=()
declare -a revise_symbols=()
declare -a revise_meta=()
declare -a revise_targets=()
declare -a revise_recoverable=()
declare -a revise_origins=()
declare -a revise_previews=()
declare -a revise_details=()
declare -a revise_states=()

# Collapsible tree state
declare -a revise_dirs=()
declare -A revise_expanded=()
declare -A revise_dir_total_counts=()
declare -a revise_vis_types=()
declare -a revise_vis_vals=()
declare -a revise_vis_idxs=()
declare -a revise_vis_prefixes=()

# Session action counters
revise_cnt_restored=0
revise_cnt_imports_removed=0
revise_cnt_exports_removed=0
revise_cnt_safelisted=0
revise_cnt_ignored=0

# Transactional verification & rollback state
REVISE_VERIFY_STATUS='SKIPPED'
REVISE_VERIFY_BASELINE=0
REVISE_VERIFY_AFTER=0
REVISE_VERIFY_NEW_ERRORS=0
REVISE_VERIFY_JOURNAL_COUNT=0
REVISE_VERIFY_OUTCOME='skipped'
REVISE_JOURNAL_SAVED=0
declare -a revise_err_files=()
declare -a revise_err_lines=()
declare -a revise_err_codes=()
declare -a revise_err_msgs=()

REVISE_MODULES=(
    "src/config/defaults.sh"
    "src/components/ui.sh"
    "src/components/change-stats.sh"
    "src/components/selector.sh"
    "src/main/revise/pipeline.sh"
    "src/main/revise/tui.sh"
    "src/main/revise/root.sh"
)

for MODULE in "${REVISE_MODULES[@]}"; do
    MODULE_PATH="$ROOT_DIR/$MODULE"
    if [[ -f "$MODULE_PATH" && -r "$MODULE_PATH" ]]; then
        if [[ "${GITFLOW_DEV_CHECK:-0}" == '1' ]]; then
            if ! "$BASH" -n "$MODULE_PATH"; then
                printf '\033[31mGitFlow Error: Syntax error in module %s\033[0m\n' "$MODULE" >&2
                exit 1
            fi
        fi
        if ! source "$MODULE_PATH"; then
            printf '\033[31mGitFlow Error: Could not load module: %s\033[0m\n' "$MODULE" >&2
            exit 1
        fi
    else
        printf '\033[31mGitFlow Error: Missing or unreadable module: %s\033[0m\n' "$MODULE" >&2
        exit 1
    fi
done

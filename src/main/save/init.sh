#!/usr/bin/env bash

# ==============================================================================
# GITFLOW INITIALIZATION ENGINE
# Centralized loading order and global state declaration.
# ==============================================================================

# --- 1. GLOBAL STATE DECLARATIONS ---
# Declarando todos os arrays e estados globais aqui para evitar redundância nos módulos.

# UI & Session State
PACKAGE_ROOT="${PACKAGE_ROOT:-$ROOT_DIR}"

# Resolve package version once at startup from package.json (single source of truth)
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

ui_enabled=0
selector_mode='normal'
selector_notice=''
FLOW_GUARD_BROKEN=0
FLOW_GUARD_MODULES=0

# Change Selector State
declare -a files=()
declare -a original_paths=()
declare -a statuses=()
declare -a selected=()
declare -a dirs=()
declare -A expanded=()
declare -a visible_types=()
declare -a visible_values=()
declare -a visible_file_indexes=()
selector_cursor=0
selector_offset=0

# Branch Selector State
declare -a branch_names=()
declare -a branch_kinds=()
declare -a branch_refs=()
branch_cursor=0
branch_offset=0
selected_branch=''
selected_branch_kind=''
selected_branch_ref=''

# Workflow State (Sincronizado com o fluxo de commit/merge)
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
FLOW_ORIGIN_BRANCH=''
FLOW_INITIAL_BRANCH=''
FLOW_INITIAL_HEAD=''
FLOW_INITIAL_INDEX_TREE=''
FLOW_CREATED_BRANCH=''
FLOW_CREATED_BRANCH_OID=''
FLOW_ROLLBACK_DONE=0
FLOW_ROLLBACK_LIMITATION=''

# ==============================================================================
# 2. MODULE LOADING ORDER (The Dependency Graph)
# ==============================================================================
# A ordem aqui é crítica. Módulos de base primeiro, orquestração por último.

# Ordem de carregamento:
# Defaults -> UI -> Git Core -> Branches -> Selector -> Stats -> Workflow -> Main
MODULES=(
    "src/config/defaults.sh"
    "src/components/ui.sh"
    "src/main/save/git.sh"
    "src/main/save/branches.sh"
    "src/components/selector.sh"
    "src/components/change-stats.sh"
    "src/main/save/workflow.sh"
    "src/main/save/root.sh"
)

for MODULE in "${MODULES[@]}"; do
    # Resolve o caminho absoluto usando o ROOT_DIR definido no entrypoint
    MODULE_PATH="$ROOT_DIR/$MODULE"

    if [[ -f "$MODULE_PATH" && -r "$MODULE_PATH" ]]; then
        # Validação de sintaxe opcional em modo de desenvolvimento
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

#!/usr/bin/env bash

# Focused transactional cancellation coverage for GitFlow.

set -u
source "$(cd "$(dirname "$0")" && pwd)/test-lib.sh"

readonly RC_SUCCESS=0
readonly ERR_CANCELLED=2

pty_output=''
pty_rc=0

run_pty() {
    local repo=$1 label=$2 actions=$3 timeout=${4:-15} result
    result=$(pty_run "$repo" "$label" "$actions" "$timeout")
    pty_rc=${result%%$'\t'*}
    pty_output=${result#*$'\t'}
}

assert_main_branch() {
    local repo=$1
    [[ "$(git -C "$repo" branch --show-current)" == 'main' ]]
}

assert_head() {
    local repo=$1 expected=$2
    [[ "$(git -C "$repo" rev-parse HEAD)" == "$expected" ]]
}

assert_cached_only() {
    local repo=$1 expected=$2 actual
    actual=$(git -C "$repo" diff --cached --name-only | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')
    [[ "$actual" == "$expected" ]]
}

assert_file_content() {
    local repo=$1 path=$2 expected=$3
    [[ -f "$repo/$path" && "$(cat "$repo/$path")" == "$expected" ]]
}

install_cancel_hook() {
    local repo=$1 hook=$2
    mkdir -p "$repo/.git/hooks"
    printf '#!/usr/bin/env bash\nsleep 3\n' >"$repo/.git/hooks/$hook"
    chmod +x "$repo/.git/hooks/$hook"
}

repo=$(new_fixture cancel-ctrl-c-first)
printf 'work\n' >"$repo/work.txt"
before=$(git -C "$repo" rev-parse HEAD)
run_pty "$repo" cancel-ctrl-c-first "$(action 0.5 $'\003')" 5
if [[ "$pty_rc" == "$ERR_CANCELLED" ]] && assert_head "$repo" "$before" && assert_main_branch "$repo" && assert_file_content "$repo" work.txt work; then
    record_pass 'cancel: Ctrl+C no primeiro estágio'
else
    record_fail CRITICAL 'cancel: Ctrl+C no primeiro estágio' 'estado divergente após Ctrl+C' "$(git -C "$repo" status --short)" 'HEAD/main/arquivo preservados' "$repo" "$pty_output"
fi

repo=$(new_fixture cancel-esc-first)
printf 'work\n' >"$repo/work.txt"
before=$(git -C "$repo" rev-parse HEAD)
run_pty "$repo" cancel-esc-first "$(action 0.4 $'n\n'),$(action 0.4 $'\033')" 5
if [[ "$pty_rc" == "$ERR_CANCELLED" ]] && assert_contains "$pty_output" 'GitFlow cancelled.' && assert_head "$repo" "$before" && assert_main_branch "$repo" && assert_file_content "$repo" work.txt work; then
    record_pass 'cancel: ESC no primeiro estágio'
else
    record_fail CRITICAL 'cancel: ESC no primeiro estágio' 'estado divergente após ESC' "$(git -C "$repo" status --short)" 'cancelamento transacional sem perda' "$repo" "$pty_output"
fi

repo=$(new_fixture cancel-created-branch)
printf 'work\n' >"$repo/work.txt"
before=$(git -C "$repo" rev-parse HEAD)
run_pty "$repo" cancel-created-branch "$(action 0.4 $'y\n'),$(action 0.3 $'flow-cancel-branch\n'),$(action 0.4 $'\033')" 8
if [[ "$pty_rc" == "$ERR_CANCELLED" ]] && assert_head "$repo" "$before" && assert_main_branch "$repo" && ! git -C "$repo" show-ref --verify --quiet refs/heads/flow-cancel-branch && assert_file_content "$repo" work.txt work; then
    record_pass 'cancel: após criação de nova branch'
else
    record_fail CRITICAL 'cancel: após criação de nova branch' 'branch criada não foi revertida com segurança' "$(git -C "$repo" status --short --branch)" 'main restaurada e branch criada ausente' "$repo" "$pty_output"
fi

repo=$(new_fixture cancel-selector)
printf 'work\n' >"$repo/work.txt"
before=$(git -C "$repo" rev-parse HEAD)
run_pty "$repo" cancel-selector "$(action 0.4 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\033')" 5
if [[ "$pty_rc" == "$ERR_CANCELLED" ]] && assert_head "$repo" "$before" && assert_main_branch "$repo" && assert_file_content "$repo" work.txt work; then
    record_pass 'cancel: no seletor'
else
    record_fail CRITICAL 'cancel: no seletor' 'estado divergente após cancelar seletor' "$(git -C "$repo" status --short)" 'HEAD/main/arquivo preservados' "$repo" "$pty_output"
fi

repo=$(new_fixture cancel-after-staging)
printf 'selected base\n' >"$repo/selected.txt"
git -C "$repo" add selected.txt
git -C "$repo" commit -qm 'selected base'
git -C "$repo" push -q
printf 'pre-staged\n' >"$repo/pre-staged.txt"
git -C "$repo" add pre-staged.txt
printf 'selected changed\n' >"$repo/selected.txt"
printf 'unstaged\n' >"$repo/unstaged.txt"
before=$(git -C "$repo" rev-parse HEAD)
install_cancel_hook "$repo" pre-commit
run_pty "$repo" cancel-after-staging "$(action 0.4 $'n\n'),$(action 0.3 'sm'),$(action 0.3 $'\n'),$(action 0.3 $'staging cancel\n'),$(action 0.3 $'y\n'),$(expect_output 5 'Creating commit...'),$(action 0.2 $'\003')" 10
if [[ "$pty_rc" == "$ERR_CANCELLED" ]] && assert_head "$repo" "$before" && assert_cached_only "$repo" 'pre-staged.txt' && assert_file_content "$repo" selected.txt 'selected changed' && assert_file_content "$repo" unstaged.txt unstaged; then
    record_pass 'cancel: após staging feito pelo flow'
else
    record_fail CRITICAL 'cancel: após staging feito pelo flow' 'index ou arquivos divergiram' "$(git -C "$repo" status --short)" 'somente pre-staged staged; arquivos preservados' "$repo" "$pty_output"
fi

repo=$(new_fixture cancel-after-local-commit)
printf 'selected base\n' >"$repo/selected.txt"
git -C "$repo" add selected.txt
git -C "$repo" commit -qm 'selected base'
git -C "$repo" push -q
printf 'pre-staged\n' >"$repo/pre-staged.txt"
git -C "$repo" add pre-staged.txt
printf 'selected changed\n' >"$repo/selected.txt"
printf 'unstaged\n' >"$repo/unstaged.txt"
before=$(git -C "$repo" rev-parse HEAD)
install_cancel_hook "$repo" pre-push
run_pty "$repo" cancel-after-local-commit "$(action 0.4 $'n\n'),$(action 0.3 'sm'),$(action 0.3 $'\n'),$(action 0.3 $'local commit cancel\n'),$(action 0.3 $'y\n'),$(expect_output 5 'Pushing to origin/main...'),$(action 0.2 $'\003')" 12
if [[ "$pty_rc" == "$ERR_CANCELLED" ]] && assert_head "$repo" "$before" && assert_cached_only "$repo" 'pre-staged.txt' && assert_file_content "$repo" selected.txt 'selected changed' && assert_file_content "$repo" unstaged.txt unstaged; then
    record_pass 'cancel: após commit local'
else
    record_fail CRITICAL 'cancel: após commit local' 'commit local ou index não foram revertidos' "$(git -C "$repo" status --short --branch)" 'HEAD inicial, staging inicial e arquivos preservados' "$repo" "$pty_output"
fi

repo=$(new_fixture cancel-preserve-unstaged)
printf 'tracked\n' >"$repo/tracked.txt"
git -C "$repo" add tracked.txt
git -C "$repo" commit -qm 'tracked base'
git -C "$repo" push -q
printf 'tracked edited\n' >"$repo/tracked.txt"
printf 'pre-staged\n' >"$repo/pre-staged.txt"
git -C "$repo" add pre-staged.txt
printf 'selected\n' >"$repo/selected.txt"
before=$(git -C "$repo" rev-parse HEAD)
run_pty "$repo" cancel-preserve-unstaged "$(action 0.4 $'n\n'),$(action 0.3 $'\033')" 5
if [[ "$pty_rc" == "$ERR_CANCELLED" ]] && assert_head "$repo" "$before" && assert_cached_only "$repo" 'pre-staged.txt' && assert_file_content "$repo" tracked.txt 'tracked edited' && assert_file_content "$repo" selected.txt selected; then
    record_pass 'cancel: staging preexistente e unstaged preservados'
else
    record_fail CRITICAL 'cancel: staging preexistente e unstaged preservados' 'estado inicial não foi preservado' "$(git -C "$repo" status --short)" 'staging/unstaged/arquivos originais preservados' "$repo" "$pty_output"
fi

repo=$(new_fixture cancel-unsafe-branch-delete)
printf 'work\n' >"$repo/work.txt"
run_pty "$repo" cancel-unsafe-branch-delete "$(action 0.4 $'y\n'),$(action 0.3 $'flow-unsafe-delete\n'),$(action 0.4 $'\033')" 8
if git -C "$repo" show-ref --verify --quiet refs/heads/flow-unsafe-delete; then
    record_fail CRITICAL 'cancel: nenhuma exclusão insegura de branch' 'branch controlada deveria ter sido removida' "$(git -C "$repo" status --short --branch)" 'branch criada removida quando ainda controlada' "$repo" "$pty_output"
else
    record_pass 'cancel: nenhuma exclusão insegura de branch'
fi

repo=$(new_fixture normal-after-cancel-feature)
printf 'selected\n' >"$repo/selected.txt"
actions="$(action 0.4 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'normal commit\n'),$(action 0.3 $'y\n'),$(action 0.8 $'\n'),$(action 0.3 $'n\n')"
run_pty "$repo" normal-after-cancel-feature "$actions" 20
if [[ "$pty_rc" == "$RC_SUCCESS" ]] && [[ "$(git -C "$repo" diff-tree --no-commit-id --name-only -r HEAD)" == 'selected.txt' ]] && git -C "$RUN_ROOT/normal-after-cancel-feature-origin.git" rev-parse refs/heads/main | grep -Fxq "$(git -C "$repo" rev-parse HEAD)"; then
    record_pass 'cancel: comportamento normal sem cancelamento'
else
    record_fail CRITICAL 'cancel: comportamento normal sem cancelamento' 'fluxo normal regrediu' "$(git -C "$repo" status --short --branch)" 'commit/push normal com exit 0' "$repo" "$pty_output"
fi

finish_suite

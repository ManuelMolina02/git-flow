#!/usr/bin/env bash

# Git Up v2.3 branch, push, merge, cleanup and destructive-safety tests.

set -u
source "$(cd "$(dirname "$0")" && pwd)/test-lib.sh"

pty_output=''
pty_rc=0

run_pty() {
    local repo=$1 label=$2 actions=$3 timeout=${4:-30} result
    result=$(pty_run "$repo" "$label" "$actions" "$timeout")
    pty_rc=${result%%$'\t'*}
    pty_output=${result#*$'\t'}
}

commit_all_actions() {
    local branch_answer=$1 message=$2 post_actions=$3
    printf '%s,%s,%s,%s,%s,%s' \
        "$(action 0.3 "$branch_answer")" \
        "$(action 0.3 'su')" \
        "$(action 0.3 $'\n')" \
        "$(action 0.3 "$message"$'\n')" \
        "$(action 0.3 $'y\n')" \
        "$(action 0.8 "$post_actions")" \
        "$(action 0.2 '')"
}

make_feature_pair() {
    local label=$1 repo
    repo=$(new_fixture "$label")
    git -C "$repo" switch -qc feature
    printf 'feature\n' >"$repo/feature.txt"
    git -C "$repo" add feature.txt
    git -C "$repo" commit -qm 'feature base'
    git -C "$repo" push -qu origin feature
    git -C "$repo" switch -q main
    printf '%s' "$repo"
}

# 6. New branch, automatic upstream, subsequent pushes and repeated cycles.
repo=$(new_fixture branch-cycles)
printf 'first\n' >"$repo/first.txt"
printf 'second\n' >"$repo/second.txt"
git -C "$repo" add first.txt
actions="$(action 0.3 $'y\n'),$(action 0.3 $'feature/cycles\n')"
actions+=",$(action 0.3 'sa'),$(action 0.3 $'\n'),$(action 0.3 $'first cycle\n'),$(action 0.3 $'y\n')"
actions+=",$(action 0.8 $'\n'),$(action 0.3 $'y\n')"
actions+=",$(action 0.5 'su'),$(action 0.3 $'\n'),$(action 0.3 $'second cycle\n'),$(action 0.3 $'y\n')"
actions+=",$(action 0.8 $'\n'),$(action 0.3 $'n\n')"
run_pty "$repo" branch-cycles "$actions" 45
if [[ "$(git -C "$repo" branch --show-current)" == 'feature/cycles' ]]; then record_pass 'branch: criação de branch nova'; else record_fail HIGH 'branch: criação de branch nova' 'branch esperada não ficou ativa' "$(git -C "$repo" branch --show-current)" 'feature/cycles' "$repo" "$pty_output"; fi
if [[ "$(git -C "$repo" rev-parse --abbrev-ref '@{u}' 2>/dev/null)" == 'origin/feature/cycles' ]]; then record_pass 'push: upstream automático'; else record_fail HIGH 'push: upstream automático' 'upstream ausente/incorreto' "$(git -C "$repo" rev-parse --abbrev-ref '@{u}' 2>/dev/null || true)" 'origin/feature/cycles' "$repo" "$pty_output"; fi
if [[ "$(git -C "$repo" rev-list --count main..HEAD)" == 2 ]] && [[ "$(git --git-dir="$RUN_ROOT/branch-cycles-origin.git" rev-parse refs/heads/feature/cycles)" == "$(git -C "$repo" rev-parse HEAD)" ]]; then
    record_pass 'push: subsequente e múltiplos ciclos na mesma branch'
else
    record_fail HIGH 'push: subsequente e múltiplos ciclos na mesma branch' 'dois ciclos não chegaram ao remoto' "commits=$(git -C "$repo" rev-list --count main..HEAD)" '2 commits e hash remoto igual' "$repo" "$pty_output"
fi

# Push rejection must preserve the local commit.
repo=$(new_fixture push-reject)
bare="$RUN_ROOT/push-reject-origin.git"
printf '#!/usr/bin/env bash\necho rejected-by-test >&2\nexit 1\n' >"$bare/hooks/pre-receive"
chmod +x "$bare/hooks/pre-receive"
printf 'local survives\n' >"$repo/local.txt"
before=$(git -C "$repo" rev-parse HEAD)
actions="$(action 0.3 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'preserved local\n'),$(action 0.3 $'y\n')"
run_pty "$repo" push-reject "$actions" 25
after=$(git -C "$repo" rev-parse HEAD)
remote=$(git --git-dir="$bare" rev-parse refs/heads/main)
if [[ "$after" != "$before" && "$remote" == "$before" ]] && assert_contains "$pty_output" 'commit was preserved locally'; then record_pass 'push: falha preserva commit local'; else record_fail CRITICAL 'push: falha preserva commit local' 'rejeição não preservou estado esperado' "before=$before after=$after remote=$remote" 'novo commit apenas local e aviso explícito' "$repo" "$pty_output"; fi

# Return to the session origin branch.
repo=$(new_fixture return-origin)
printf x >"$repo/x.txt"
actions="$(action 0.3 $'y\n'),$(action 0.3 $'feature/return\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'return test\n'),$(action 0.3 $'y\n'),$(action 0.8 $'r\n')"
run_pty "$repo" return-origin "$actions" 30
if [[ "$(git -C "$repo" branch --show-current)" == main ]]; then record_pass 'branch: retorno à branch de origem'; else record_fail HIGH 'branch: retorno à branch de origem' 'R não retornou ao início da sessão' "$(git -C "$repo" branch --show-current)" 'main' "$repo" "$pty_output"; fi

# Select a different local branch after a push.
repo=$(new_fixture choose-local)
git -C "$repo" branch other
printf x >"$repo/x.txt"
actions="$(action 0.3 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'choose local\n'),$(action 0.3 $'y\n'),$(action 0.8 $'b\n'),$(expect_output 10 'Choose a branch:'),$(action 0.4 $'\033[B\n')"
run_pty "$repo" choose-local "$actions" 30
if [[ "$(git -C "$repo" branch --show-current)" == other ]]; then record_pass 'branch: seleção de outra branch local'; else record_fail HIGH 'branch: seleção de outra branch local' 'seletor não trocou para other' "$(git -C "$repo" branch --show-current)" 'other' "$repo" "$pty_output"; fi

# Remote-only branch should be materialized with tracking.
repo=$(new_fixture choose-remote)
bare="$RUN_ROOT/choose-remote-origin.git"
git --git-dir="$bare" branch remote-only main
git -C "$repo" fetch -q origin
printf x >"$repo/x.txt"
actions="$(action 0.3 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'choose remote\n'),$(action 0.3 $'y\n'),$(action 0.8 $'b\n'),$(expect_output 10 'Choose a branch:'),$(action 0.4 $'\033[B\n')"
run_pty "$repo" choose-remote "$actions" 30
if [[ "$(git -C "$repo" branch --show-current)" == remote-only ]] && [[ "$(git -C "$repo" rev-parse --abbrev-ref '@{u}')" == origin/remote-only ]]; then record_pass 'branch: branch somente remota com tracking'; else record_fail HIGH 'branch: branch somente remota com tracking' 'tracking branch não foi criada' "branch=$(git -C "$repo" branch --show-current) upstream=$(git -C "$repo" rev-parse --abbrev-ref '@{u}' 2>/dev/null || true)" 'remote-only tracking origin/remote-only' "$repo" "$pty_output"; fi

# 7. Successful integration, destination ff-only update, and maintenance.
repo=$(make_feature_pair merge-keep)
git -C "$repo" switch -q feature
printf 'trigger\n' >"$repo/trigger.txt"
actions="$(action 0.3 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'merge trigger\n'),$(action 0.3 $'y\n'),$(action 0.8 $'m\n'),$(expect_output 10 'Integrate feature into:'),$(action 0.4 $'\n'),$(action 0.3 $'y\n'),$(action 1.0 $'n\n')"
run_pty "$repo" merge-keep "$actions" 40
if git -C "$repo" merge-base --is-ancestor feature main && [[ "$(git --git-dir="$RUN_ROOT/merge-keep-origin.git" rev-parse main)" == "$(git -C "$repo" rev-parse main)" ]]; then record_pass 'integração: merge bem-sucedido e push da branch destino'; else record_fail CRITICAL 'integração: merge bem-sucedido e push da branch destino' 'destino não contém feature ou remoto diverge' "$(git -C "$repo" log --oneline --all -5)" 'feature ancestral de main e remoto sincronizado' "$repo" "$pty_output"; fi
if git -C "$repo" show-ref --verify --quiet refs/heads/feature && git --git-dir="$RUN_ROOT/merge-keep-origin.git" show-ref --verify --quiet refs/heads/feature; then record_pass 'integração: manutenção da branch'; else record_fail HIGH 'integração: manutenção da branch' 'opção N removeu branch' 'branch ausente local ou remota' 'feature mantida em ambos' "$repo" "$pty_output"; fi

# Destination receives a remote-only fast-forward just before integration.
repo=$(make_feature_pair merge-pull)
bare="$RUN_ROOT/merge-pull-origin.git"
peer="$RUN_ROOT/merge-pull-peer"
git clone -q "$bare" "$peer"
git -C "$peer" config user.name test; git -C "$peer" config user.email test@example.invalid
printf 'remote advance\n' >"$peer/remote.txt"; git -C "$peer" add remote.txt; git -C "$peer" commit -qm remote-advance; git -C "$peer" push -q
remote_advance=$(git -C "$peer" rev-parse HEAD)
git -C "$repo" switch -q feature
printf trigger >"$repo/trigger.txt"
actions="$(action 0.3 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'pull then merge\n'),$(action 0.3 $'y\n'),$(action 0.8 $'m\n'),$(expect_output 10 'Integrate feature into:'),$(action 0.4 $'\n'),$(action 0.3 $'y\n'),$(action 1.0 $'n\n')"
run_pty "$repo" merge-pull "$actions" 40
if git -C "$repo" merge-base --is-ancestor "$remote_advance" main && assert_contains "$pty_output" 'Synchronizing main with origin/main'; then record_pass 'integração: atualização do destino com pull --ff-only'; else record_fail CRITICAL 'integração: atualização do destino com pull --ff-only' 'avanço remoto não chegou ao destino' "$(git -C "$repo" log --oneline --all -6)" 'remote advance ancestral de main' "$repo" "$pty_output"; fi

# Merge conflict: automation must stop and preserve the conflicted repository.
repo=$(new_fixture merge-conflict)
printf 'base\n' >"$repo/conflict.txt"; git -C "$repo" add conflict.txt; git -C "$repo" commit -qm base-conflict; git -C "$repo" push -q
git -C "$repo" switch -qc feature
printf 'feature\n' >"$repo/conflict.txt"; git -C "$repo" commit -qam feature-conflict; git -C "$repo" push -qu origin feature
git -C "$repo" switch -q main
printf 'main\n' >"$repo/conflict.txt"; git -C "$repo" commit -qam main-conflict; git -C "$repo" push -q
git -C "$repo" switch -q feature
printf trigger >"$repo/trigger.txt"
actions="$(action 0.3 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'conflict trigger\n'),$(action 0.3 $'y\n'),$(action 0.8 $'m\n'),$(expect_output 10 'Integrate feature into:'),$(action 0.4 $'\n'),$(action 0.3 $'y\n')"
run_pty "$repo" merge-conflict "$actions" 35
if [[ -f "$repo/.git/MERGE_HEAD" ]] && [[ -n "$(git -C "$repo" diff --name-only --diff-filter=U)" ]]; then record_pass 'integração: conflito interrompe automação sem cleanup'; else record_fail CRITICAL 'integração: conflito interrompe automação sem cleanup' 'estado de conflito não foi preservado' "$(git -C "$repo" status --short)" 'MERGE_HEAD e arquivo unmerged presentes' "$repo" "$pty_output"; fi
if git -C "$repo" show-ref --verify --quiet refs/heads/feature && git --git-dir="$RUN_ROOT/merge-conflict-origin.git" show-ref --verify --quiet refs/heads/feature; then record_pass 'integração: conflito preserva branches local e remota'; else record_fail CRITICAL 'integração: conflito preserva branches local e remota' 'cleanup ocorreu após conflito' 'feature ausente' 'feature preservada local e remotamente' "$repo" "$pty_output"; fi

cleanup_case() {
    local label=$1 choice=$2 expect_local=$3 expect_remote=$4 test_name=$5
    local repo actions local_exists=0 remote_exists=0
    repo=$(new_fixture "$label")
    printf trigger >"$repo/trigger.txt"
    actions="$(action 0.3 $'y\n'),$(action 0.3 $'feature\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 "$label"$'\n'),$(action 0.3 $'y\n'),$(action 0.8 $'m\n'),$(expect_output 10 'Integrate feature into:'),$(action 0.4 $'\n'),$(action 0.3 $'y\n'),$(action 1.0 "$choice"$'\n')"
    run_pty "$repo" "$label" "$actions" 40
    git -C "$repo" show-ref --verify --quiet refs/heads/feature && local_exists=1
    git --git-dir="$RUN_ROOT/$label-origin.git" show-ref --verify --quiet refs/heads/feature && remote_exists=1
    if [[ "$local_exists" == "$expect_local" && "$remote_exists" == "$expect_remote" ]]; then record_pass "$test_name"; else record_fail CRITICAL "$test_name" 'escopo de cleanup incorreto' "local=$local_exists remote=$remote_exists" "local=$expect_local remote=$expect_remote" "$repo" "$pty_output"; fi
}

cleanup_case cleanup-both '' 0 0 'integração: cleanup local + remoto'
cleanup_case cleanup-local l 0 1 'integração: cleanup local'
cleanup_case cleanup-remote r 1 0 'integração: cleanup remoto'

# Starting branch receives special protection: Enter must keep it after merge.
repo=$(make_feature_pair protect-initial)
git -C "$repo" switch -q feature
printf trigger >"$repo/trigger.txt"
actions="$(action 0.3 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'protect initial\n'),$(action 0.3 $'y\n'),$(action 0.8 $'m\n'),$(expect_output 10 'Integrate feature into:'),$(action 0.4 $'\n'),$(action 0.3 $'y\n'),$(action 1.0 $'\n')"
run_pty "$repo" protect-initial "$actions" 40
if git -C "$repo" show-ref --verify --quiet refs/heads/feature && git --git-dir="$RUN_ROOT/protect-initial-origin.git" show-ref --verify --quiet refs/heads/feature; then record_pass 'segurança: proteção contra exclusão acidental da branch inicial'; else record_fail CRITICAL 'segurança: proteção contra exclusão acidental da branch inicial' 'Enter excluiu branch inicial' 'feature ausente local/remota' 'feature preservada' "$repo" "$pty_output"; fi

# Local changes generated after push must block both branch switch and merge.
dirty_block_case() {
    local label=$1 menu_key=$2 test_name=$3
    local repo actions
    repo=$(make_feature_pair "$label")
    git -C "$repo" switch -q feature
    printf '#!/usr/bin/env bash\nprintf dirty > dirty-after-push.txt\nexit 0\n' >"$repo/.git/hooks/pre-push"
    chmod +x "$repo/.git/hooks/pre-push"
    printf trigger >"$repo/trigger.txt"
    actions="$(action 0.3 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 "$label"$'\n'),$(action 0.3 $'y\n'),$(action 0.8 "$menu_key"$'\n'),$(action 0.5 $'\n'),$(action 0.3 $'n\n')"
    run_pty "$repo" "$label" "$actions" 35
    if [[ "$(git -C "$repo" branch --show-current)" == feature ]] && [[ -f "$repo/dirty-after-push.txt" ]] && assert_contains "$pty_output" 'Switching or integrating branches is blocked'; then record_pass "$test_name"; else record_fail CRITICAL "$test_name" 'operação não foi bloqueada ou alteração se perdeu' "branch=$(git -C "$repo" branch --show-current) status=$(git -C "$repo" status --short | tr '\n' ' ')" 'feature ativa e dirty-after-push.txt preservado' "$repo" "$pty_output"; fi
}

dirty_block_case dirty-switch b 'segurança: alterações pendentes bloqueiam switch'
dirty_block_case dirty-merge m 'segurança: alterações pendentes bloqueiam merge'

finish_suite

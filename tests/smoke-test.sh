#!/usr/bin/env bash

# GitFlow smoke, selector, filter, preview and commit safety tests.
# Every Git fixture is created below TEST_DIR/.tmp and never uses the caller's
# repository as test data.

set -u
source "$(cd "$(dirname "$0")" && pwd)/test-lib.sh"

plain_output=''
pty_output=''
pty_rc=0

run_plain() {
    local cwd=$1 label=$2
    plain_output="$RUN_ROOT/$label.log"
    (cd "$cwd" && "$GITFLOW_BIN") >"$plain_output" 2>&1
    return $?
}

run_pty() {
    local repo=$1 label=$2 actions=$3 timeout=${4:-15} result
    result=$(pty_run "$repo" "$label" "$actions" "$timeout")
    pty_rc=${result%%$'\t'*}
    pty_output=${result#*$'\t'}
}

preflight_expect() {
    local name=$1 repo=$2 expected=$3 severity=${4:-HIGH}
    if run_plain "$repo" "$name"; then
        record_fail "$severity" "$name" 'preflight permitiu execução' 'exit 0' "exit não zero e mensagem: $expected" "$repo" "$plain_output"
    elif assert_contains "$plain_output" "$expected"; then
        record_pass "$name"
    else
        record_fail "$severity" "$name" 'mensagem de bloqueio ausente' "$(tail -5 "$plain_output" | tr '\n' ' ')" "$expected" "$repo" "$plain_output"
    fi
}

make_conflict_history() {
    local repo=$1
    printf 'common\n' >"$repo/conflict.txt"
    git -C "$repo" add conflict.txt
    git -C "$repo" commit -qm 'conflict base'
    git -C "$repo" switch -qc side
    printf 'side\n' >"$repo/conflict.txt"
    git -C "$repo" commit -qam 'side change'
    git -C "$repo" switch -q main
    printf 'main\n' >"$repo/conflict.txt"
    git -C "$repo" commit -qam 'main change'
}

make_change_fixture() {
    local label=$1 repo
    repo=$(new_fixture "$label")
    mkdir -p "$repo/src/nested" "$repo/docs"
    printf 'delete me\n' >"$repo/delete.txt"
    printf 'rename me\n' >"$repo/old-name.txt"
    printf 'nested base\n' >"$repo/src/nested/tracked.txt"
    printf 'docs base\n' >"$repo/docs/guide.md"
    git -C "$repo" add .
    git -C "$repo" commit -qm 'fixture files'
    git -C "$repo" push -q

    printf 'staged add\n' >"$repo/added.txt"
    git -C "$repo" add added.txt
    printf 'modified\n' >>"$repo/base.txt"
    rm "$repo/delete.txt"
    git -C "$repo" mv old-name.txt 'renamed file [v2].txt'
    printf 'nested modified\n' >>"$repo/src/nested/tracked.txt"
    printf 'untracked special\n' >"$repo/src/nested/space [x] #?.txt"
    printf 'search path\n' >"$repo/docs/find-by-path.txt"
    printf '%s' "$repo"
}

# 1. Syntax and preflight
if "$BASH_EXE_WIN" -n "$GITFLOW_BIN_WIN"; then
    record_pass 'syntax: bash -n'
else
    record_fail CRITICAL 'syntax: bash -n' 'parser rejeitou o script' 'erro de sintaxe' 'bash -n deve retornar 0' '' ''
fi

outside="$RUN_ROOT/outside"
mkdir -p "$outside"
preflight_expect 'preflight: fora de repositório' "$outside" 'Not inside a Git repository.' CRITICAL

repo=$(new_fixture detached)
git -C "$repo" checkout -q --detach
preflight_expect 'preflight: detached HEAD' "$repo" 'Detached HEAD.' HIGH

repo=$(new_fixture no-origin)
git -C "$repo" remote remove origin
preflight_expect 'preflight: ausência de origin' "$repo" "Remote 'origin' is not configured." HIGH

repo=$(new_fixture merge-state)
make_conflict_history "$repo"
git -C "$repo" merge side >/dev/null 2>&1 || true
preflight_expect 'preflight: merge em andamento' "$repo" 'A merge is already in progress.' CRITICAL

repo=$(new_fixture rebase-state)
make_conflict_history "$repo"
git -C "$repo" rebase side >/dev/null 2>&1 || true
preflight_expect 'preflight: rebase em andamento' "$repo" 'A rebase is already in progress.' MEDIUM

repo=$(new_fixture cherry-state)
make_conflict_history "$repo"
side_commit=$(git -C "$repo" rev-parse side)
git -C "$repo" cherry-pick "$side_commit" >/dev/null 2>&1 || true
preflight_expect 'preflight: cherry-pick em andamento' "$repo" 'A cherry-pick is already in progress.' CRITICAL

repo=$(new_fixture revert-state)
printf 'original\n' >"$repo/revert.txt"
git -C "$repo" add revert.txt
git -C "$repo" commit -qm 'revert base'
target=$(git -C "$repo" rev-parse HEAD)
printf 'later\n' >"$repo/revert.txt"
git -C "$repo" commit -qam 'later conflicting change'
git -C "$repo" revert "$target" >/dev/null 2>&1 || true
preflight_expect 'preflight: revert em andamento' "$repo" 'A revert is already in progress.' CRITICAL

# 2. Change selector and 3. filters/search
repo=$(make_change_fixture selector)
actions="$(action 0.4 $'n\n'),$(action 0.5 $'\033')"
run_pty "$repo" selector-inventory "$actions"

for spec in 'Added|A 1' 'Modified|M 2' 'Deleted|D 1' 'Renamed|R 1' 'Untracked|? 2'; do
    name=${spec%%|*}; expected=${spec#*|}
    if assert_contains "$pty_output" "$expected"; then
        record_pass "change selector: $name"
    else
        record_fail HIGH "change selector: $name" 'contagem/status não apareceu' 'item ausente no inventário da TUI' "$expected" "$repo" "$pty_output"
    fi
done
special_actions="$(action 0.3 $'n\n'),$(action 0.3 '/'),$(action 0.3 $'space [x] #?.txt\n'),$(action 0.3 $'\033')"
run_pty "$repo" selector-special-path "$special_actions"
if assert_contains "$pty_output" 'space [x] #?.txt'; then
    record_pass 'change selector: espaço e caracteres especiais'
else
    record_fail HIGH 'change selector: espaço e caracteres especiais' 'path não foi exibido integralmente' 'nome ausente/truncado' 'space [x] #?.txt visível' "$repo" "$pty_output"
fi

# Exercise every filter, clear, searches, combined view, zero results, selection
# preservation and Ctrl+A/Ctrl+D in one stateful selector session.
actions="$(action 0.4 $'n\n')"
for key in a m d r c u x; do actions+=",$(action 0.25 "f$key")"; done
actions+=",$(action 0.25 '/'),$(action 0.25 $'find-by-path\n'),$(action 0.25 '/'),$(action 0.25 $'docs/find-by-path\n'),$(action 0.25 'fu'),$(action 0.25 '/'),$(action 0.25 $'docs\n'),$(action 0.25 '/'),$(action 0.25 $'definitely-no-result\n'),$(action 0.25 '/'),$(action 0.25 $'\n'),$(action 0.25 'fx'),$(action 0.25 $'\001'),$(action 0.25 $'\004'),$(action 0.25 $'\033')"
run_pty "$repo" filters-search "$actions" 20

for spec in 'A|Filter: A' 'M|Filter: M' 'D|Filter: D' 'R|Filter: R' 'C|Filter: C'; do
    label=${spec%%|*}; expected=${spec#*|}
    if assert_contains "$pty_output" "$expected"; then record_pass "filtro: $label"; else record_fail MEDIUM "filtro: $label" 'filtro não foi refletido na TUI' 'indicador ausente' "$expected" "$repo" "$pty_output"; fi
done
if assert_contains "$pty_output" 'Status filter cleared.'; then record_pass 'filtro: limpeza'; else record_fail MEDIUM 'filtro: limpeza' 'X não limpou o filtro' 'aviso ausente' 'Status filter cleared.' "$repo" "$pty_output"; fi
actions="$(action 0.3 $'n\n'),$(action 0.3 'fu'),$(action 0.3 $'\033')"
run_pty "$repo" filter-u "$actions"
if assert_contains "$pty_output" 'Filter: ?'; then record_pass 'filtro: U'; else record_fail MEDIUM 'filtro: U' 'filtro não foi refletido na TUI' 'indicador ausente' 'Filter: ?' "$repo" "$pty_output"; fi

actions="$(action 0.3 $'n\n'),$(action 0.3 '/'),$(action 0.3 $'find-by-path\n')"
run_pty "$repo" search-name "$actions" 3
if assert_contains "$pty_output" 'Search: find-by-path'; then record_pass 'busca: por nome'; else record_fail MEDIUM 'busca: por nome' 'busca não aplicada' 'indicador ausente' 'Search: find-by-path' "$repo" "$pty_output"; fi
actions="$(action 0.3 $'n\n'),$(action 0.3 '/'),$(action 0.3 $'docs/find-by-path\n')"
run_pty "$repo" search-path "$actions" 3
if assert_contains "$pty_output" 'Search: docs/find-by-path'; then record_pass 'busca: por caminho'; else record_fail MEDIUM 'busca: por caminho' 'path não encontrado' 'indicador ausente' 'Search: docs/find-by-path' "$repo" "$pty_output"; fi
actions="$(action 0.3 $'n\n'),$(action 0.3 'fu'),$(action 0.3 '/'),$(action 0.3 $'docs\n')"
run_pty "$repo" filter-search-combined "$actions" 3
if grep -Fq 'Filter: ?   Search: docs' "$pty_output"; then record_pass 'busca: filtro + busca combinados'; else record_fail MEDIUM 'busca: filtro + busca combinados' 'estado combinado não observado' 'indicadores não coexistiram' 'filtro U e busca docs simultâneos' "$repo" "$pty_output"; fi
actions="$(action 0.3 $'n\n'),$(action 0.3 '/'),$(action 0.3 $'definitely-no-result\n')"
run_pty "$repo" search-zero "$actions" 3
if assert_contains "$pty_output" 'No changes match the current filter/search.'; then record_pass 'busca: zero resultados'; else record_fail MEDIUM 'busca: zero resultados' 'estado vazio não foi exibido' 'mensagem ausente' 'mensagem explícita de zero resultados' "$repo" "$pty_output"; fi

actions="$(action 0.3 $'n\n'),$(action 0.3 $'\001'),$(action 0.3 $'\004'),$(action 0.3 $'\033')"
run_pty "$repo" ctrl-a-d "$actions" 3
if assert_contains "$pty_output" 'All changes selected.' && assert_contains "$pty_output" 'Selection cleared.'; then
    record_pass 'change selector: Ctrl+A / Ctrl+D'
else
    record_fail HIGH 'change selector: Ctrl+A / Ctrl+D' 'atalhos não produziram confirmação' 'estado esperado ausente' 'selecionar todos e limpar seleção' "$repo" "$pty_output"
fi

# Individual selection, status selection, and directory scoping are asserted by
# the confirmation summary without allowing a commit (empty message).
repo=$(make_change_fixture individual)
actions="$(action 0.4 $'n\n'),$(action 0.3 'sa'),$(action 0.3 $'\n'),$(action 0.4 $'\n')"
run_pty "$repo" select-individual "$actions"
if assert_contains "$pty_output" '1 file(s) selected:' && assert_contains "$pty_output" 'added.txt'; then record_pass 'change selector: seleção individual'; else record_fail HIGH 'change selector: seleção individual' 'seleção filtrada não confirmou um único arquivo' 'resumo divergente' 'somente added.txt selecionado' "$repo" "$pty_output"; fi

repo=$(make_change_fixture status-select)
actions="$(action 0.4 $'n\n'),$(action 0.4 'sm'),$(action 0.3 $'\n'),$(action 0.3 $'\n')"
run_pty "$repo" select-status "$actions"
if assert_contains "$pty_output" 'M 2' && assert_contains "$pty_output" '2 file(s) selected:'; then record_pass 'change selector: seleção por status'; else record_fail HIGH 'change selector: seleção por status' 'S+M não selecionou o grupo esperado' 'resumo M divergente' 'M 2 e dois arquivos selecionados' "$repo" "$pty_output"; fi

repo=$(make_change_fixture directory-select)
actions="$(action 0.4 $'n\n'),$(action 0.3 ' '),$(action 0.3 $'\n'),$(action 0.3 $'\n')"
run_pty "$repo" select-directory "$actions"
if assert_contains "$pty_output" '2 file(s) selected:'; then record_pass 'change selector: seleção por diretório'; else record_fail HIGH 'change selector: seleção por diretório' 'pasta não selecionou seus arquivos' 'resumo divergente' 'dois arquivos da pasta selecionados' "$repo" "$pty_output"; fi

repo=$(make_change_fixture filtered-directory)
actions="$(action 0.4 $'n\n'),$(action 0.4 'fm'),$(action 0.4 ' '),$(action 0.4 'fx'),$(expect_output 5 'Status filter cleared.'),$(action 0.2 $'\n'),$(expect_output 5 'Commit message:'),$(action 0.2 $'\n')"
run_pty "$repo" filtered-directory "$actions"
if assert_contains "$pty_output" '1 file(s) selected:' && ! grep -Fq 'space [x] #?.txt' <(sed -n '/file(s) selected:/,$p' "$pty_output"); then
    record_pass 'segurança: seleção em pasta filtrada afeta somente visíveis'
else
    record_fail CRITICAL 'segurança: seleção em pasta filtrada afeta somente visíveis' 'seleção de diretório vazou do filtro' 'resumo inclui quantidade/path inesperado' 'somente tracked.txt visível deve ser selecionado' "$repo" "$pty_output"
fi

# Selection must survive filter/search changes.
repo=$(make_change_fixture preserve-selection)
actions="$(action 0.4 $'n\n'),$(action 0.3 'sa'),$(action 0.3 'fm'),$(action 0.3 'fx'),$(action 0.3 '/'),$(action 0.3 $'base.txt\n')"
run_pty "$repo" preserve-selection "$actions"
if assert_contains "$pty_output" 'Selected: 1' && assert_contains "$pty_output" 'Search: base.txt'; then record_pass 'segurança: seleção preservada ao mudar filtro/busca'; else record_fail CRITICAL 'segurança: seleção preservada ao mudar filtro/busca' 'seleção existente foi alterada silenciosamente' 'contador final divergente' 'uma seleção deve sobreviver a filtro e busca' "$repo" "$pty_output"; fi

# 4. Preview and Help: one rich file contains both staged and unstaged hunks.
repo=$(new_fixture preview)
printf 'one\ntwo\nthree\n' >"$repo/mixed.txt"
printf 'delete\n' >"$repo/gone.txt"
printf 'rename\n' >"$repo/before.txt"
git -C "$repo" add . && git -C "$repo" commit -qm 'preview base' && git -C "$repo" push -q
printf 'ONE staged\ntwo\nthree\n' >"$repo/mixed.txt" && git -C "$repo" add mixed.txt
printf 'ONE staged\nTWO unstaged\nthree\n' >"$repo/mixed.txt"
rm "$repo/gone.txt"
git -C "$repo" mv before.txt after.txt
printf 'new untracked\n' >"$repo/untracked.txt"

preview_case() {
    local label=$1 moves=$2 expected1=$3 expected2=${4:-}
    local actions
    actions="$(action 0.4 $'n\n')"
    local i
    for ((i=0; i<moves; i++)); do actions+=",$(action 0.2 $'\033[B')"; done
    actions+=",$(action 0.3 'v'),$(action 0.5 'q'),$(action 0.3 $'\033')"
    run_pty "$repo" "$label" "$actions"
    if assert_contains "$pty_output" "$expected1" && { [[ -z "$expected2" ]] || assert_contains "$pty_output" "$expected2"; }; then
        record_pass "preview: $label"
    else
        record_fail HIGH "preview: $label" 'conteúdo esperado não apareceu' "$(grep -E 'File:|Staged changes|Unstaged changes|Untracked file|Original:' "$pty_output" | tr '\n' ' ')" "$expected1 $expected2" "$repo" "$pty_output"
    fi
}

preview_case 'renamed' 0 'Original:'
preview_case 'unstaged-delete' 1 'Unstaged changes'
preview_case 'staged + unstaged' 2 'Staged changes' 'Unstaged changes'
preview_case 'untracked' 3 'Untracked file'

actions="$(action 0.4 $'n\n'),$(action 0.3 'sm'),$(action 0.3 '?'),$(action 0.4 'h'),$(action 0.3 'v'),$(action 0.5 $'\033'),$(action 0.3 $'\n'),$(action 0.3 $'\n')"
run_pty "$repo" help-preview-state-enter "$actions"
if assert_contains "$pty_output" 'GitFlow Help' && assert_contains "$pty_output" '1 file(s) selected:'; then record_pass 'help: menu e retorno por Enter'; else record_fail MEDIUM 'help: menu e retorno por Enter' 'help/retorno não preservou estado' 'menu ou resumo ausente' 'menu exibido e seleção preservada' "$repo" "$pty_output"; fi
if assert_contains "$pty_output" 'DIFF PREVIEW' && assert_contains "$pty_output" 'Selected: 1' && assert_contains "$pty_output" 'Showing all changes'; then record_pass 'preview/help: read-only e retorno preserva seleção/filtro/cursor'; else record_fail CRITICAL 'preview/help: read-only e retorno preserva seleção/filtro/cursor' 'estado da TUI mudou após tela read-only' 'estado esperado não reapareceu' 'seleção, filtro e cursor preservados' "$repo" "$pty_output"; fi

actions="$(action 0.4 $'n\n'),$(action 0.4 '?'),$(action 0.4 'h'),$(action 0.3 $'\033')"
run_pty "$repo" help-escape "$actions"
if assert_contains "$pty_output" 'GitFlow Help' && [[ "$(grep -c 'Select changes:' "$pty_output")" -ge 3 ]]; then record_pass 'help: retorno por ESC'; else record_fail MEDIUM 'help: retorno por ESC' 'ESC não retornou corretamente' 'seletor não foi redesenhado' 'retorno ao selector após o help' "$repo" "$pty_output"; fi

# 5. Commit behavior
repo=$(new_fixture commit-selected)
printf 'selected\n' >"$repo/selected.txt"
printf 'pre-staged\n' >"$repo/not-selected.txt"
git -C "$repo" add not-selected.txt
actions="$(action 0.4 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'selected only\n'),$(action 0.3 $'y\n'),$(action 1.0 $'\n'),$(action 0.3 $'n\n')"
run_pty "$repo" commit-selected "$actions" 25
changed=$(git -C "$repo" diff-tree --no-commit-id --name-only -r HEAD)
if [[ "$changed" == 'selected.txt' ]]; then record_pass 'commit: somente arquivos selecionados'; else record_fail CRITICAL 'commit: somente arquivos selecionados' 'commit incluiu conjunto incorreto' "$changed" 'apenas selected.txt' "$repo" "$pty_output"; fi
if git -C "$repo" diff --cached --name-only | grep -Fxq 'not-selected.txt'; then record_pass 'commit: staged prévio não selecionado fica fora'; else record_fail CRITICAL 'commit: staged prévio não selecionado fica fora' 'arquivo staged foi consumido ou perdido' "$(git -C "$repo" status --short)" 'not-selected.txt permanece staged' "$repo" "$pty_output"; fi
if git -C "$repo" rev-parse HEAD | grep -Eq '^[0-9a-f]{40}$' && git -C "$RUN_ROOT/commit-selected-origin.git" rev-parse refs/heads/main | grep -Fxq "$(git -C "$repo" rev-parse HEAD)"; then record_pass 'commit: hash final e push'; else record_fail HIGH 'commit: hash final e push' 'hash local/remoto divergente' "local $(git -C "$repo" rev-parse HEAD)" 'hash local válido igual ao remoto' "$repo" "$pty_output"; fi

repo=$(new_fixture commit-rename-delete)
printf 'old\n' >"$repo/old.txt"; printf 'gone\n' >"$repo/gone.txt"; git -C "$repo" add .; git -C "$repo" commit -qm setup; git -C "$repo" push -q
git -C "$repo" mv old.txt new.txt; rm "$repo/gone.txt"
actions="$(action 0.4 $'n\n'),$(action 0.3 'sr'),$(action 0.3 'sd'),$(action 0.3 $'\n'),$(action 0.3 $'rename delete\n'),$(action 0.3 $'y\n'),$(action 1.0 $'\n'),$(action 0.3 $'n\n')"
run_pty "$repo" commit-rename-delete "$actions" 25
tree=$(git -C "$repo" ls-tree -r --name-only HEAD)
if grep -Fxq new.txt <<<"$tree" && ! grep -Eq '^(old|gone)\.txt$' <<<"$tree"; then record_pass 'commit: rename/delete corretos'; else record_fail CRITICAL 'commit: rename/delete corretos' 'árvore final incorreta' "$tree" 'new.txt presente; old.txt/gone.txt ausentes' "$repo" "$pty_output"; fi

repo=$(new_fixture empty-message); printf x >"$repo/x.txt"; before=$(git -C "$repo" rev-parse HEAD)
actions="$(action 0.4 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'\n')"
run_pty "$repo" empty-message "$actions"
if assert_contains "$pty_output" 'Commit message cannot be empty.' && [[ "$(git -C "$repo" rev-parse HEAD)" == "$before" ]]; then record_pass 'commit: mensagem vazia'; else record_fail HIGH 'commit: mensagem vazia' 'mensagem vazia alterou estado ou não foi rejeitada' "$(git -C "$repo" status --short)" 'nenhum commit e erro explícito' "$repo" "$pty_output"; fi

repo=$(new_fixture cancel); printf x >"$repo/x.txt"; before=$(git -C "$repo" rev-parse HEAD)
actions="$(action 0.4 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'cancel me\n'),$(action 0.3 $'n\n')"
run_pty "$repo" cancel "$actions"
if assert_contains "$pty_output" 'Cancelled.' && [[ "$(git -C "$repo" rev-parse HEAD)" == "$before" ]] && [[ -f "$repo/x.txt" ]]; then record_pass 'commit: cancelamento sem perda'; else record_fail CRITICAL 'commit: cancelamento sem perda' 'cancelamento modificou estado' "$(git -C "$repo" status --short)" 'HEAD e alteração local preservados' "$repo" "$pty_output"; fi

finish_suite

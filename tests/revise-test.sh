#!/usr/bin/env bash

# GitFlow Revise, Recover, smart tsconfig discovery, and AST mutation tests.

set -u
source "$(cd "$(dirname "$0")" && pwd)/test-lib.sh"

pty_output=''
pty_rc=0

to_win_path() {
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -m "$1" 2>/dev/null || printf '%s' "$1"
    else
        printf '%s' "$1"
    fi
}

run_pty_cmd() {
    local repo=$1 label=$2 subcmd=$3 actions=$4 timeout=${5:-30} result
    result=$(pty_run_cmd "$repo" "$label" "$subcmd" "$actions" "$timeout")
    pty_rc=${result%%$'\t'*}
    pty_output=${result#*$'\t'}
}

# 1. Syntax check across all modular shell scripts
if "$BASH_EXE_WIN" -n "$GITFLOW_BIN_WIN" &&
    "$BASH_EXE_WIN" -n "$PROJECT_DIR"/src/config/*.sh &&
    "$BASH_EXE_WIN" -n "$PROJECT_DIR"/src/components/*.sh &&
    "$BASH_EXE_WIN" -n "$PROJECT_DIR"/src/main/save/*.sh &&
    "$BASH_EXE_WIN" -n "$PROJECT_DIR"/src/main/revise/*.sh; then
    record_pass 'syntax: modular bash -n across bin, config, components, save, revise'
else
    record_fail CRITICAL 'syntax: modular bash -n' 'syntax error in shell modules' 'non-zero exit' 'exit 0' '' ''
fi

# 2. `gitflow save` parity with `gitflow`
repo=$(new_fixture save-subcmd)
printf 'hello\n' >"$repo/hello.txt"
actions="$(action 0.4 $'n\n'),$(action 0.3 'su'),$(action 0.3 $'\n'),$(action 0.3 $'save subcmd\n'),$(action 0.3 $'y\n'),$(action 1.0 $'\n'),$(action 0.3 $'n\n')"
run_pty_cmd "$repo" save-subcmd save "$actions" 25
if [[ "$(git -C "$repo" diff-tree --no-commit-id --name-only -r HEAD)" == 'hello.txt' ]]; then
    record_pass 'save: subcomando gitflow save executa fluxo padrão'
else
    record_fail HIGH 'save: subcomando gitflow save' 'commit não foi criado via gitflow save' "$(git -C "$repo" status --short)" 'hello.txt commitado' "$repo" "$pty_output"
fi

# 3. Non-TS repository graceful skips (`context`, `audit`, `recover --headless`, `revise`)
non_ts_repo=$(new_fixture non-ts)
printf 'print("ok")\n' >"$non_ts_repo/app.py"
git -C "$non_ts_repo" add app.py
git -C "$non_ts_repo" commit -qm 'add python'
non_ts_log="$RUN_ROOT/non-ts.log"
if (cd "$non_ts_repo" && "$GITFLOW_BIN" context && "$GITFLOW_BIN" audit && "$GITFLOW_BIN" recover --headless && "$GITFLOW_BIN" revise) >"$non_ts_log" 2>&1; then
    if assert_contains "$non_ts_log" 'repositório não-TS' && assert_contains "$non_ts_log" 'No TypeScript configuration'; then
        record_pass 'tsconfig: repositório não-TS ignora auditoria e revise graciosamente'
    else
        record_fail MEDIUM 'tsconfig: repositório não-TS' 'mensagens de skip esperadas ausentes' "$(cat "$non_ts_log")" 'skip gracioso sem erro' "$non_ts_repo" "$non_ts_log"
    fi
else
    record_fail HIGH 'tsconfig: repositório não-TS' 'comando retornou erro em repo sem tsconfig.json' "$(cat "$non_ts_log")" 'exit 0' "$non_ts_repo" "$non_ts_log"
fi

# 4. Nested tsconfig.json discovery (depth 2) + EXCLUDED_DIRS (`flow/` and `docs/`)
nested_repo=$(new_fixture nested-tsconfig)
mkdir -p "$nested_repo/packages/app/src" "$nested_repo/flow/mapping" "$nested_repo/docs/samples"
cat >"$nested_repo/packages/app/tsconfig.json" <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "CommonJS",
    "strict": true
  },
  "include": ["src"]
}
EOF
cat >"$nested_repo/packages/app/src/index.ts" <<'EOF'
export const appReady = true;
EOF
cat >"$nested_repo/flow/ignored-flow.ts" <<'EOF'
export const shouldIgnoreFlow = 1;
EOF
cat >"$nested_repo/docs/ignored-docs.ts" <<'EOF'
export const shouldIgnoreDocs = 1;
EOF
git -C "$nested_repo" add .
git -C "$nested_repo" commit -qm 'nested ts'
nested_log="$RUN_ROOT/nested.log"
if (cd "$nested_repo" && "$GITFLOW_BIN" context --skip-recovery) >"$nested_log" 2>&1; then
    idx_file="$nested_repo/flow/mapping/symbol-index.json"
    if [[ -f "$idx_file" ]] && assert_contains "$idx_file" 'appReady' && ! assert_contains "$idx_file" 'shouldIgnoreFlow' && ! assert_contains "$idx_file" 'shouldIgnoreDocs'; then
        record_pass 'tsconfig: descoberta aninhada (depth 2) e exclusão de flow/ e docs/'
    else
        record_fail HIGH 'tsconfig: descoberta aninhada' 'symbol-index incluiu pastas ignoradas ou falhou' "$(cat "$nested_log")" 'appReady presente; flow/ e docs/ ausentes' "$nested_repo" "$nested_log"
    fi
else
    record_fail HIGH 'tsconfig: descoberta aninhada' 'gitflow context falhou' "$(cat "$nested_log")" 'exit 0' "$nested_repo" "$nested_log"
fi

# 5. Fixture for headless recover, TTY recover, and interactive Revise AST mutations
ts_repo=$(new_fixture revise-ast)
mkdir -p "$ts_repo/src"
cat >"$ts_repo/tsconfig.json" <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "CommonJS",
    "strict": true,
    "noEmit": true
  },
  "include": ["src"]
}
EOF
cat >"$ts_repo/src/math.ts" <<'EOF'
export function validAdd(a: number, b: number): number {
  return a + b;
}

export function recoverMe(x: number): number {
  return x * 2;
}
EOF
cat >"$ts_repo/src/dead.ts" <<'EOF'
export function unusedPublicFn(): string {
  return "keep-via-safelist";
}

export function trulyUnusedFn(): string {
  return "delete-me";
}

export function internallyCalledExport(): string {
  return "internal-only";
}

void internallyCalledExport();
EOF
cat >"$ts_repo/src/main.ts" <<'EOF'
import { recoverMe, validAdd, ghostSym } from "./math";
import { missingThing } from "./does-not-exist";

export function runApp(): string {
  return `${validAdd(1, 2)}:${recoverMe(3)}:${String(ghostSym)}:${String(missingThing)}`;
}
EOF
git -C "$ts_repo" add .
git -C "$ts_repo" commit -qm 'initial complete ts project'

# Remove `recoverMe` from src/math.ts so it exists only in Git history
cat >"$ts_repo/src/math.ts" <<'EOF'
export function validAdd(a: number, b: number): number {
  return a + b;
}
EOF
git -C "$ts_repo" add src/math.ts
git -C "$ts_repo" commit -qm 'accidentally drop recoverMe'

# 5a. Headless recover (`--headless` and non-TTY pipe)
headless_log="$RUN_ROOT/recover-headless.log"
if (cd "$ts_repo" && "$GITFLOW_BIN" recover --headless) >"$headless_log" 2>&1; then
    if [[ -f "$ts_repo/flow/reports/recovery/recoverMe.ts" ]] && assert_contains "$ts_repo/flow/reports/recovery/recoverMe.ts" 'function recoverMe'; then
        record_pass 'recover: --headless extrai símbolo do Git para flow/reports/recovery/'
    else
        record_fail HIGH 'recover: --headless' 'recoverMe.ts não foi gerado' "$(cat "$headless_log")" 'flow/reports/recovery/recoverMe.ts' "$ts_repo" "$headless_log"
    fi
else
    record_fail HIGH 'recover: --headless' 'comando retornou erro' "$(cat "$headless_log")" 'exit 0' "$ts_repo" "$headless_log"
fi

# Clean generated flow/ before interactive tests
rm -rf "$ts_repo/flow"

# 5b. Default `gitflow recover` inside ConPTY opens Revise TUI pre-filtered to recovery/imports
recover_tui_actions="$(expect_output 15 'Inspect & act:'),$(action 0.3 $'\033')"
run_pty_cmd "$ts_repo" recover-tui recover "$recover_tui_actions" 25
if assert_contains "$pty_output" 'Revise' && assert_contains "$pty_output" 'Recovery & Broken Imports'; then
    record_pass 'recover: TTY padrão abre TUI Revise pré-filtrada para recuperação'
else
    record_fail HIGH 'recover: TTY padrão' 'TUI Revise pré-filtrada não apareceu' "$(tail -20 "$pty_output" | tr '\n' ' ')" 'GITFLOW · Revise + Recovery & Broken Imports' "$ts_repo" "$pty_output"
fi

# 5c. Interactive `gitflow revise` ConPTY actions: [V] Preview, [R] Restore to module, [D] Remove partial & full broken import, [S] SafeList, [D] Remove/Unexport dead code, [I] Ignore
actions="$(expect_output 15 'Inspect & act:')"
# Preview + Restore recoverMe directly into src/math.ts
actions+=",$(action 0.3 '/'),$(action 0.3 $'recoverMe\n'),$(expect_output 8 'Search: recoverMe')"
actions+=",$(action 0.3 'v'),$(expect_output 8 'REVISE PREVIEW'),$(action 0.3 ' '),$(expect_output 8 'Inspect & act:')"
actions+=",$(action 0.3 'r'),$(expect_output 8 'Select destination:'),$(action 0.3 'm'),$(expect_output 8 'Inspect & act:')"
# Remove only ghostSym from `import { recoverMe, validAdd, ghostSym } from "./math"`
actions+=",$(action 0.3 '/'),$(action 0.3 $'ghostSym\n'),$(expect_output 8 'Search: ghostSym')"
actions+=",$(action 0.3 'd'),$(expect_output 8 'Apply this AST edit?'),$(action 0.3 'y'),$(expect_output 8 'Inspect & act:')"
# Remove entire missing module import `./does-not-exist`
actions+=",$(action 0.3 '/'),$(action 0.3 $'missingThing\n'),$(expect_output 8 'Search: missingThing')"
actions+=",$(action 0.3 'd'),$(expect_output 8 'Apply this AST edit?'),$(action 0.3 'y'),$(expect_output 8 'Inspect & act:')"
# Add unusedPublicFn to context.config.json safeList
actions+=",$(action 0.3 '/'),$(action 0.3 $'unusedPublicFn\n'),$(expect_output 8 'Search: unusedPublicFn')"
actions+=",$(action 0.3 's'),$(expect_output 8 'SafeListed')"
# Delete trulyUnusedFn (0 references)
actions+=",$(action 0.3 '/'),$(action 0.3 $'trulyUnusedFn\n'),$(expect_output 8 'Search: trulyUnusedFn')"
actions+=",$(action 0.3 'd'),$(expect_output 8 'Apply this AST edit?'),$(action 0.3 'y'),$(expect_output 8 'Inspect & act:')"
# Unexport internallyCalledExport (>0 same-file references)
actions+=",$(action 0.3 '/'),$(action 0.3 $'internallyCalledExport\n'),$(expect_output 8 'Search: internallyCalledExport')"
actions+=",$(action 0.3 'd'),$(expect_output 8 'Apply this AST edit?'),$(action 0.3 'y'),$(expect_output 8 'Inspect & act:')"
# Clear search & test Ignore on remaining runApp item, then Finish with Enter -> Verify alert -> [K] Keep anyway -> Summary
actions+=",$(action 0.3 '/'),$(action 0.3 $'\n'),$(expect_output 8 'Search cleared.')"
actions+=",$(action 0.3 '/'),$(action 0.3 $'runApp\n'),$(expect_output 8 'Search: runApp')"
actions+=",$(action 0.3 'i'),$(expect_output 8 'Ignored')"
actions+=",$(action 0.3 $'\n'),$(expect_output 12 'Choose action [U/P/K]:'),$(action 0.3 'k'),$(expect_output 10 'GitFlow Revise Summary')"

run_pty_cmd "$ts_repo" revise-actions revise "$actions" 50

if assert_contains "$pty_output" 'REVISE PREVIEW'; then
    record_pass 'revise: [V] preview em tela cheia preservou sessão'
else
    record_fail HIGH 'revise: [V] preview' 'REVISE PREVIEW não apareceu' 'preview ausente' 'REVISE PREVIEW' "$ts_repo" "$pty_output"
fi

if assert_contains "$ts_repo/src/math.ts" 'export function recoverMe'; then
    record_pass 'revise: [R] restaurou símbolo diretamente para módulo local'
else
    record_fail CRITICAL 'revise: [R] restauração' 'recoverMe não foi restaurado em src/math.ts' "$(cat "$ts_repo/src/math.ts")" 'export function recoverMe' "$ts_repo" "$pty_output"
fi

if assert_contains "$ts_repo/src/main.ts" 'import { recoverMe, validAdd } from "./math"' && ! assert_contains "$ts_repo/src/main.ts" 'does-not-exist'; then
    record_pass 'revise: [D] removeu specifier quebrado preservando irmãos e removeu módulo ausente'
else
    record_fail CRITICAL 'revise: [D] broken imports' 'edição AST de imports incorreta' "$(cat "$ts_repo/src/main.ts")" 'import { recoverMe, validAdd } from "./math" e sem ./does-not-exist' "$ts_repo" "$pty_output"
fi

if [[ -f "$ts_repo/context.config.json" ]] && assert_contains "$ts_repo/context.config.json" './src/dead.ts::unusedPublicFn'; then
    record_pass 'revise: [S] adicionou símbolo ao deadCode.safeList em context.config.json'
else
    record_fail HIGH 'revise: [S] safeList' 'context.config.json não contém safeList esperada' "$(cat "$ts_repo/context.config.json" 2>/dev/null || true)" './src/dead.ts::unusedPublicFn' "$ts_repo" "$pty_output"
fi

if ! assert_contains "$ts_repo/src/dead.ts" 'trulyUnusedFn' && assert_contains "$ts_repo/src/dead.ts" 'function internallyCalledExport()' && ! assert_contains "$ts_repo/src/dead.ts" 'export function internallyCalledExport'; then
    record_pass 'revise: [D] deletou dead code órfão e removeu apenas export onde há referência local'
else
    record_fail CRITICAL 'revise: [D] dead code' 'mutação AST de dead code incorreta' "$(cat "$ts_repo/src/dead.ts")" 'trulyUnusedFn removido; internallyCalledExport sem export' "$ts_repo" "$pty_output"
fi

if assert_contains "$pty_output" 'GitFlow Revise Summary' && assert_contains "$pty_output" 'Ignored' && [[ -f "$ts_repo/flow/reports/revise-journal.json" ]]; then
    record_pass 'revise: [I] ignore, Verify alert [K], resumo final e flow/reports/revise-journal.json'
else
    record_fail MEDIUM 'revise: [I] e resumo' 'resumo final, ignore ou revise-journal.json ausente' 'texto/arquivo ausente' 'GitFlow Revise Summary + revise-journal.json' "$ts_repo" "$pty_output"
fi

# 6. `symbol-usages.json` & `.md` + top-level / re-export reference graph accuracy
usages_repo=$(new_fixture symbol-usages)
mkdir -p "$usages_repo/src"
cat >"$usages_repo/tsconfig.json" <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "CommonJS",
    "strict": true,
    "noEmit": true
  },
  "include": ["src"]
}
EOF
cat >"$usages_repo/src/helpers.ts" <<'EOF'
export function usedInFn(): number {
  return 1;
}

export function usedTopLevel(): number {
  return 2;
}

export function reexportedFn(): number {
  return 3;
}

export function staleImportedFn(): number {
  return 4;
}

export function trulyDeadFn(): number {
  return 5;
}
EOF
cat >"$usages_repo/src/barrel.ts" <<'EOF'
export { reexportedFn } from "./helpers";
EOF
cat >"$usages_repo/src/consumer.ts" <<'EOF'
import { usedInFn, usedTopLevel, staleImportedFn } from "./helpers";

export function runConsumer(): number {
  return usedInFn();
}

void usedTopLevel();
EOF
git -C "$usages_repo" add .
git -C "$usages_repo" commit -qm 'symbol usages fixture'

usages_log="$RUN_ROOT/symbol-usages.log"
if (cd "$usages_repo" && "$GITFLOW_BIN" context --skip-recovery --analyze-dead-code) >"$usages_log" 2>&1; then
    usages_json_win=$(to_win_path "$usages_repo/flow/mapping/symbol-usages.json")
    usages_md_win=$(to_win_path "$usages_repo/flow/mapping/symbol-usages.md")
    dead_md_win=$(to_win_path "$usages_repo/flow/reports/dead-code.md")
    if node -e '
      const fs = require("fs");
      const map = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
      const md = fs.readFileSync(process.argv[2], "utf8");
      const deadMd = fs.readFileSync(process.argv[3], "utf8");
      const byName = new Map(map.exports.map((e) => [e.name, e]));
      const usedInFn = byName.get("usedInFn");
      const usedTopLevel = byName.get("usedTopLevel");
      const reexportedFn = byName.get("reexportedFn");
      const stale = byName.get("staleImportedFn");
      if (!usedInFn || !usedInFn.importedBy.some((i) => i.file.endsWith("consumer.ts") && i.kind === "named")) process.exit(11);
      if (!usedInFn.usedBy.some((u) => u.containerName === "runConsumer")) process.exit(12);
      if (!usedTopLevel || !usedTopLevel.usedBy.some((u) => u.containerKind === "top-level" && u.containerName === "<top-level>")) process.exit(13);
      if (!reexportedFn || !reexportedFn.importedBy.some((i) => i.file.endsWith("barrel.ts") && i.kind === "reexport")) process.exit(14);
      if (!reexportedFn.usedBy.some((u) => u.containerKind === "reexport")) process.exit(15);
      if (!stale || stale.importedBy.length !== 1 || stale.usedBy.length !== 0) process.exit(16);
      if (map.stats.staleImportOnly < 1) process.exit(17);
      if (!md.includes("Stale Imports") || !md.includes("staleImportedFn")) process.exit(18);
      if (deadMd.includes("usedTopLevel") || deadMd.includes("reexportedFn")) process.exit(19);
      if (!deadMd.includes("trulyDeadFn") || !deadMd.includes("staleImportedFn")) process.exit(20);
    ' "$usages_json_win" "$usages_md_win" "$dead_md_win"; then
        record_pass 'symbol-usages: captura importedBy/usedBy (incl. top-level e re-export) e evita falsos positivos em dead-code'
    else
        record_fail CRITICAL 'symbol-usages: validação JSON/MD' 'conteúdo de symbol-usages ou dead-code divergiu do esperado' "$(cat "$usages_repo/flow/mapping/symbol-usages.md" 2>/dev/null || true)" 'top-level, re-export e staleImportOnly corretos' "$usages_repo" "$usages_log"
    fi
else
    record_fail HIGH 'symbol-usages: gitflow context' 'gitflow context falhou' "$(cat "$usages_log")" 'exit 0' "$usages_repo" "$usages_log"
fi

# 7. Co-cleanup of stale imports (reproducing the context.ts TS2305 scenario with 0 TS errors afterward)
co_repo=$(new_fixture co-cleanup)
mkdir -p "$co_repo/src"
cat >"$co_repo/tsconfig.json" <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "CommonJS",
    "strict": true,
    "noEmit": true
  },
  "include": ["src"]
}
EOF
cat >"$co_repo/src/slicer.ts" <<'EOF'
export function sliceSymbol(id: string): string {
  return id;
}

export function sliceSymbols(ids: string[]): string[] {
  return ids;
}

export function sliceSymbolsMap(ids: string[]): Record<string, string> {
  const out: Record<string, string> = {};
  for (const id of ids) out[id] = id;
  return out;
}
EOF
cat >"$co_repo/src/context.ts" <<'EOF'
import {
  sliceSymbol,
  sliceSymbols,
  sliceSymbolsMap,
} from "./slicer";

export function runContext(): string[] {
  return sliceSymbols(["a"]);
}
EOF
git -C "$co_repo" add .
git -C "$co_repo" commit -qm 'co-cleanup fixture'

co_tmp="$RUN_ROOT/co-tmp"
mkdir -p "$co_tmp"
co_repo_win=$(to_win_path "$co_repo")
co_tmp_win=$(to_win_path "$co_tmp")
revise_js_win=$(to_win_path "$PROJECT_DIR/src/engine/dist/root/revise.js")
action_js_win=$(to_win_path "$PROJECT_DIR/src/engine/dist/root/revise-action.js")
verify_js_win=$(to_win_path "$PROJECT_DIR/src/engine/dist/root/revise-verify.js")

co_diff_log="$RUN_ROOT/co-dryrun.diff"
if node "$revise_js_win" --root "$co_repo_win" --out-dir "$co_tmp_win" &&
    node "$action_js_win" --root "$co_repo_win" --mode remove-export --file src/slicer.ts --symbol sliceSymbol --usages "$co_tmp_win/symbol-usages.json" --dry-run >"$co_diff_log" &&
    node "$action_js_win" --root "$co_repo_win" --mode remove-export --file src/slicer.ts --symbol sliceSymbol --usages "$co_tmp_win/symbol-usages.json" --journal "$co_tmp_win/journal.json" --apply >/dev/null &&
    node "$action_js_win" --root "$co_repo_win" --mode remove-export --file src/slicer.ts --symbol sliceSymbolsMap --usages "$co_tmp_win/symbol-usages.json" --journal "$co_tmp_win/journal.json" --apply >/dev/null &&
    node "$verify_js_win" --root "$co_repo_win" --verify --journal "$co_tmp_win/journal.json" --baseline "$co_tmp_win/baseline-diagnostics.json" --out-dir "$co_tmp_win"; then
    co_status=$(cat "$co_tmp/verify-status.tsv")
    if assert_contains "$co_diff_log" 'src/context.ts' &&
        assert_contains "$co_repo/src/context.ts" 'import { sliceSymbols } from "./slicer";' &&
        ! assert_contains "$co_repo/src/context.ts" 'sliceSymbol,' &&
        ! assert_contains "$co_repo/src/context.ts" 'sliceSymbolsMap' &&
        [[ "$co_status" == OK$'\t'0$'\t'0$'\t'0$'\t'2 ]]; then
        record_pass 'co-cleanup: remove-export limpou imports obsoletos em src/context.ts com 0 erros TS'
    else
        record_fail CRITICAL 'co-cleanup: resultado' 'imports obsoletos ou status de verify incorreto' "status=$co_status context=$(cat "$co_repo/src/context.ts")" 'OK 0 0 0 2 e import { sliceSymbols }' "$co_repo" "$co_diff_log"
    fi
else
    record_fail CRITICAL 'co-cleanup: execução' 'pipeline de co-cleanup falhou' "$(cat "$co_diff_log" 2>/dev/null || true)" 'exit 0' "$co_repo" "$co_diff_log"
fi

# 8. Journal recording, --verify catching new TS error, and --rollback restoring exact original file
rb_repo=$(new_fixture verify-rollback)
mkdir -p "$rb_repo/src"
cat >"$rb_repo/tsconfig.json" <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "CommonJS",
    "strict": true,
    "noEmit": true
  },
  "include": ["src"]
}
EOF
cat >"$rb_repo/src/lib.ts" <<'EOF'
export function keepMe(): string {
  return "ok";
}
EOF
cat >"$rb_repo/src/app.ts" <<'EOF'
import { keepMe } from "./lib";

export function boot(): string {
  return keepMe();
}
EOF
git -C "$rb_repo" add .
git -C "$rb_repo" commit -qm 'verify rollback fixture'

rb_orig_app=$(cat "$rb_repo/src/app.ts")
rb_tmp="$RUN_ROOT/rb-tmp"
mkdir -p "$rb_tmp"
rb_repo_win=$(to_win_path "$rb_repo")
rb_tmp_win=$(to_win_path "$rb_tmp")

if node "$revise_js_win" --root "$rb_repo_win" --out-dir "$rb_tmp_win" &&
    node "$action_js_win" --root "$rb_repo_win" --mode remove-import --file src/app.ts --line 1 --module ./lib --symbol keepMe --journal "$rb_tmp_win/journal.json" --apply >/dev/null &&
    node "$verify_js_win" --root "$rb_repo_win" --verify --journal "$rb_tmp_win/journal.json" --baseline "$rb_tmp_win/baseline-diagnostics.json" --out-dir "$rb_tmp_win"; then
    rb_err_status=$(cat "$rb_tmp/verify-status.tsv")
    rb_err_lines=$(cat "$rb_tmp/verify-errors.tsv")
    if [[ "$rb_err_status" == ERRORS$'\t'0$'\t'1$'\t'1$'\t'1 ]] && [[ "$rb_err_lines" == *'src/app.ts'*'TS2304'* ]]; then
        if node "$verify_js_win" --root "$rb_repo_win" --rollback --journal "$rb_tmp_win/journal.json" >/dev/null &&
            node "$verify_js_win" --root "$rb_repo_win" --verify --journal "$rb_tmp_win/journal.json" --baseline "$rb_tmp_win/baseline-diagnostics.json" --out-dir "$rb_tmp_win"; then
            rb_after_app=$(cat "$rb_repo/src/app.ts")
            rb_clean_status=$(cat "$rb_tmp/verify-status.tsv")
            if [[ "$rb_after_app" == "$rb_orig_app" ]] && [[ "$rb_clean_status" == OK$'\t'0$'\t'0$'\t'0$'\t'0 ]]; then
                record_pass 'verify+rollback: detectou erro TS2304 novo e --rollback restaurou arquivo exato (0 erros)'
            else
                record_fail CRITICAL 'verify+rollback: restauração' 'arquivo ou status após rollback divergiu' "status=$rb_clean_status" 'arquivo idêntico e OK 0 0 0 0' "$rb_repo" "$rb_tmp/verify-status.tsv"
            fi
        else
            record_fail CRITICAL 'verify+rollback: --rollback' 'comando --rollback falhou' 'non-zero exit' 'exit 0' "$rb_repo" "$rb_tmp/verify-status.tsv"
        fi
    else
        record_fail CRITICAL 'verify+rollback: --verify' 'verify não detectou TS2304 novo' "status=$rb_err_status errors=$rb_err_lines" 'ERRORS 0 1 1 1 com TS2304' "$rb_repo" "$rb_tmp/verify-errors.tsv"
    fi
else
    record_fail CRITICAL 'verify+rollback: execução' 'fluxo verify/rollback falhou' 'non-zero exit' 'exit 0' "$rb_repo" ''
fi

# 9. Root-cause cascade resolution on [R] -> [M] across 3 importing files
cascade_repo=$(new_fixture cascade-restore)
mkdir -p "$cascade_repo/src/utils" "$cascade_repo/src/sub"
cat >"$cascade_repo/tsconfig.json" <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "CommonJS",
    "strict": true,
    "noEmit": true
  },
  "include": ["src"]
}
EOF
cat >"$cascade_repo/src/utils/math.ts" <<'EOF'
export function stableFn(x: number): number {
  return x + 1;
}

export function sharedHelper(x: number): number {
  return x * 10;
}
EOF
cat >"$cascade_repo/src/alpha.ts" <<'EOF'
import { sharedHelper, stableFn } from "./utils/math";

export function runAlpha(): number {
  return sharedHelper(1) + stableFn(1);
}
EOF
cat >"$cascade_repo/src/beta.ts" <<'EOF'
import { sharedHelper } from "./utils/math";

export function runBeta(): number {
  return sharedHelper(2);
}
EOF
cat >"$cascade_repo/src/sub/gamma.ts" <<'EOF'
import { sharedHelper } from "../utils/math";

export function runGamma(): number {
  return sharedHelper(3);
}
EOF
git -C "$cascade_repo" add .
git -C "$cascade_repo" commit -qm 'initial cascade fixture'

# Drop sharedHelper from src/utils/math.ts so all 3 files break on the same root cause
cat >"$cascade_repo/src/utils/math.ts" <<'EOF'
export function stableFn(x: number): number {
  return x + 1;
}
EOF
git -C "$cascade_repo" add src/utils/math.ts
git -C "$cascade_repo" commit -qm 'drop sharedHelper'

cascade_tmp="$RUN_ROOT/cascade-tmp"
mkdir -p "$cascade_tmp"
cascade_repo_win=$(to_win_path "$cascade_repo")
cascade_tmp_win=$(to_win_path "$cascade_tmp")
if node "$revise_js_win" --root "$cascade_repo_win" --out-dir "$cascade_tmp_win"; then
    if node -e '
      const fs = require("fs");
      const lines = fs.readFileSync(process.argv[1], "utf8").trim().split(/\r?\n/);
      const recRows = lines.map((l) => l.split("\t")).filter((c) => c[1] === "RECOVERABLE");
      if (recRows.length !== 3) process.exit(11);
      const keys = new Set(recRows.map((c) => c[12]));
      if (keys.size !== 1 || !keys.has("./src/utils/math.ts::sharedHelper")) process.exit(12);
    ' "$cascade_tmp_win/items.tsv"; then
        record_pass 'root-key: 3 ocorrências RECOVERABLE em pastas distintas compartilham root_key idêntico'
    else
        record_fail CRITICAL 'root-key: items.tsv' 'root_key divergiu entre arquivos vinculados' "$(cat "$cascade_tmp/items.tsv")" '3 linhas RECOVERABLE com ./src/utils/math.ts::sharedHelper' "$cascade_repo" "$cascade_tmp/items.tsv"
    fi
else
    record_fail CRITICAL 'root-key: scan' 'revise.js falhou na fixture cascade-restore' 'non-zero exit' 'exit 0' "$cascade_repo" ''
fi

cascade_actions="$(expect_output 15 'Inspect & act:')"
cascade_actions+=",$(action 0.3 '/'),$(action 0.3 $'sharedHelper\n'),$(expect_output 8 'Search: sharedHelper')"
cascade_actions+=",$(action 0.3 'r'),$(expect_output 8 'Select destination:'),$(action 0.3 'm'),$(expect_output 8 'Inspect & act:')"
cascade_actions+=",$(action 0.3 $'\n'),$(expect_output 12 'GitFlow Revise Summary')"
run_pty_cmd "$cascade_repo" cascade-restore revise "$cascade_actions" 40

cascade_journal_win=$(to_win_path "$cascade_repo/flow/reports/revise-journal.json")
if assert_contains "$cascade_repo/src/utils/math.ts" 'export function sharedHelper' &&
    assert_contains "$pty_output" '3 files' &&
    assert_contains "$pty_output" '+ 2 linked occurrences resolved' &&
    assert_contains "$pty_output" 'Restored via root' &&
    [[ -f "$cascade_repo/flow/reports/revise-journal.json" ]] &&
    node -e '
      const fs = require("fs");
      const j = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
      if (j.totalMutations !== 1) process.exit(21);
      if (!j.verification || j.verification.status !== "OK") process.exit(22);
      if (j.verification.afterErrors !== 0 || j.verification.newErrors !== 0) process.exit(23);
    ' "$cascade_journal_win"; then
    record_pass 'cascade-restore: [R]->[M] resolveu automaticamente as 3 ocorrências vinculadas e passou --verify com 0 erros'
else
    record_fail CRITICAL 'cascade-restore: TUI e verify' 'cascade resolution ou verificação com 0 erros falhou' "$(cat "$cascade_repo/flow/reports/revise-journal.json" 2>/dev/null || true)" '3 files, + 2 linked occurrences resolved, Restored via root e verify OK (0 errors)' "$cascade_repo" "$pty_output"
fi

# 10. Batch [D] removal across 3 linked files in 1 atomic journal entry + clean --rollback
batch_repo=$(new_fixture batch-remove)
mkdir -p "$batch_repo/src/utils" "$batch_repo/src/nested"
cat >"$batch_repo/tsconfig.json" <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "CommonJS",
    "strict": true,
    "noEmit": true
  },
  "include": ["src"]
}
EOF
cat >"$batch_repo/src/utils/math.ts" <<'EOF'
export function validFn(x: number): number {
  return x + 1;
}
EOF
cat >"$batch_repo/src/one.ts" <<'EOF'
import { validFn, brokenGhost } from "./utils/math";

export function f1(): number {
  return validFn(1);
}
EOF
cat >"$batch_repo/src/two.ts" <<'EOF'
import { brokenGhost } from "./utils/math";

export function f2(): number {
  return 2;
}
EOF
cat >"$batch_repo/src/nested/three.ts" <<'EOF'
import { brokenGhost } from "../utils/math";

export function f3(): number {
  return 3;
}
EOF
git -C "$batch_repo" add .
git -C "$batch_repo" commit -qm 'batch remove fixture'

orig_one=$(cat "$batch_repo/src/one.ts")
orig_two=$(cat "$batch_repo/src/two.ts")
orig_three=$(cat "$batch_repo/src/nested/three.ts")

batch_tmp="$RUN_ROOT/batch-tmp"
mkdir -p "$batch_tmp"
batch_repo_win=$(to_win_path "$batch_repo")
batch_tmp_win=$(to_win_path "$batch_tmp")
batch_diff_log="$RUN_ROOT/batch-dryrun.diff"

if node "$revise_js_win" --root "$batch_repo_win" --out-dir "$batch_tmp_win" &&
    node "$action_js_win" --root "$batch_repo_win" --mode remove-import \
        --items 'src/one.ts:1,src/two.ts:1,src/nested/three.ts:1' \
        --module ./utils/math --symbol brokenGhost --dry-run >"$batch_diff_log" &&
    node "$action_js_win" --root "$batch_repo_win" --mode remove-import \
        --items 'src/one.ts:1,src/two.ts:1,src/nested/three.ts:1' \
        --module ./utils/math --symbol brokenGhost \
        --journal "$batch_tmp_win/journal.json" --apply >/dev/null &&
    node "$verify_js_win" --root "$batch_repo_win" --verify \
        --journal "$batch_tmp_win/journal.json" \
        --baseline "$batch_tmp_win/baseline-diagnostics.json" \
        --out-dir "$batch_tmp_win"; then
    batch_status=$(cat "$batch_tmp/verify-status.tsv")
    if assert_contains "$batch_diff_log" 'src/one.ts' &&
        assert_contains "$batch_diff_log" 'src/two.ts' &&
        assert_contains "$batch_diff_log" 'src/nested/three.ts' &&
        assert_contains "$batch_repo/src/one.ts" 'import { validFn } from "./utils/math";' &&
        ! assert_contains "$batch_repo/src/one.ts" 'brokenGhost' &&
        ! assert_contains "$batch_repo/src/two.ts" 'brokenGhost' &&
        ! assert_contains "$batch_repo/src/nested/three.ts" 'brokenGhost' &&
        [[ "$batch_status" == OK$'\t'3$'\t'0$'\t'0$'\t'1 ]] &&
        node -e '
          const fs = require("fs");
          const j = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
          if (j.entries.length !== 1) process.exit(31);
          if (j.entries[0].relatedFiles.length !== 2) process.exit(32);
        ' "$batch_tmp_win/journal.json"; then
        if node "$verify_js_win" --root "$batch_repo_win" --rollback --journal "$batch_tmp_win/journal.json" >/dev/null; then
            if [[ "$(cat "$batch_repo/src/one.ts")" == "$orig_one" ]] &&
                [[ "$(cat "$batch_repo/src/two.ts")" == "$orig_two" ]] &&
                [[ "$(cat "$batch_repo/src/nested/three.ts")" == "$orig_three" ]]; then
                record_pass 'batch-remove: removeu 3 imports vinculados em 1 entrada atômica de journal e --rollback restaurou os 3 arquivos'
            else
                record_fail CRITICAL 'batch-remove: rollback' 'arquivos após --rollback divergiram dos originais' 'conteúdo divergente' 'todos os 3 arquivos restaurados exatamente' "$batch_repo" "$batch_diff_log"
            fi
        else
            record_fail CRITICAL 'batch-remove: --rollback' 'comando --rollback falhou' 'non-zero exit' 'exit 0' "$batch_repo" "$batch_diff_log"
        fi
    else
        record_fail CRITICAL 'batch-remove: resultado' 'diff, mutação AST ou journal atômico incorreto' "status=$batch_status" 'OK 3 0 0 1, 1 entrada journal com 2 relatedFiles e 3 arquivos limpos' "$batch_repo" "$batch_diff_log"
    fi
else
    record_fail CRITICAL 'batch-remove: execução' 'fluxo CLI de batch remove-import falhou' "$(cat "$batch_diff_log" 2>/dev/null || true)" 'exit 0' "$batch_repo" "$batch_diff_log"
fi

# 10b. Interactive ConPTY TUI [I] batch prompt + [D] -> [A] across all 3 linked files (on freshly rolled-back repo)
batch_tui_actions="$(expect_output 15 'Inspect & act:')"
batch_tui_actions+=",$(action 0.3 '/'),$(action 0.3 $'brokenGhost\n'),$(expect_output 8 'Search: brokenGhost')"
batch_tui_actions+=",$(action 0.3 'i'),$(expect_output 8 'Ignore all 3 linked occurrences'),$(action 0.3 $'\033'),$(expect_output 8 'Inspect & act:')"
batch_tui_actions+=",$(action 0.3 'd'),$(expect_output 8 'Apply to all 3 linked files'),$(action 0.3 'a'),$(expect_output 8 'Inspect & act:')"
batch_tui_actions+=",$(action 0.3 $'\n'),$(expect_output 12 'GitFlow Revise Summary')"
run_pty_cmd "$batch_repo" batch-remove-tui revise "$batch_tui_actions" 45

batch_tui_journal_win=$(to_win_path "$batch_repo/flow/reports/revise-journal.json")
if assert_contains "$pty_output" 'Ignore all 3 linked occurrences' &&
    assert_contains "$pty_output" 'Apply to all 3 linked files' &&
    assert_contains "$pty_output" 'GitFlow Revise Summary' &&
    assert_contains "$batch_repo/src/one.ts" 'import { validFn } from "./utils/math";' &&
    ! assert_contains "$batch_repo/src/two.ts" 'brokenGhost' &&
    ! assert_contains "$batch_repo/src/nested/three.ts" 'brokenGhost' &&
    [[ -f "$batch_repo/flow/reports/revise-journal.json" ]] &&
    node -e '
      const fs = require("fs");
      const j = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
      if (j.totalMutations !== 1) process.exit(41);
      if (j.entries[0].relatedFiles.length !== 2) process.exit(42);
      if (!j.verification || j.verification.status !== "OK" || j.verification.afterErrors !== 0) process.exit(43);
    ' "$batch_tui_journal_win"; then
    record_pass 'batch-remove-tui: [I] batch prompt e [D]->[A] aplicou remoção em lote nos 3 arquivos vinculados em 1 transação e passou verify'
else
    record_fail CRITICAL 'batch-remove-tui: TUI [D]->[A]' 'remoção em lote na TUI falhou' "$(cat "$batch_repo/flow/reports/revise-journal.json" 2>/dev/null || true)" 'Ignore all 3 linked occurrences + Apply to all 3 linked files + 1 entrada journal + 0 erros TS' "$batch_repo" "$pty_output"
fi

finish_suite

#!/usr/bin/env bash

set -u

TEST_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PROJECT_DIR=$(cd "$TEST_DIR/.." && pwd)
GITFLOW_BIN="$PROJECT_DIR/bin/git-flow"
GITFLOW_BIN_WIN=$(cygpath -w "$GITFLOW_BIN")
PYTHON_EXE=${PYTHON_EXE:-python}
if ! "$PYTHON_EXE" -c 'import sys' >/dev/null 2>&1; then
    _gf_local_app=''
    if [[ -n "${LOCALAPPDATA:-}" ]] && command -v cygpath >/dev/null 2>&1; then
        _gf_local_app=$(cygpath -u "$LOCALAPPDATA" 2>/dev/null || true)
    fi
    for _gf_py_cand in \
        "${_gf_local_app:+$_gf_local_app/Python/bin/python.exe}" \
        python3; do
        [[ -n "$_gf_py_cand" ]] || continue
        if "$_gf_py_cand" -c 'import sys' >/dev/null 2>&1; then
            PYTHON_EXE="$_gf_py_cand"
            break
        fi
    done
    unset _gf_local_app _gf_py_cand
fi
BASH_EXE_WIN=${BASH_EXE_WIN:-C:/Program Files/Git/bin/bash.exe}
RUN_ROOT=${RUN_ROOT:-$(mktemp -d "${TMPDIR:-/tmp}/git-flow-v23-tests.XXXXXX")}
ARTIFACT_ROOT=${ARTIFACT_ROOT:-$TEST_DIR/artifacts/$(basename "$RUN_ROOT")}
RESULTS_FILE=${RESULTS_FILE:-$RUN_ROOT/results.tsv}

mkdir -p "$RUN_ROOT" "$ARTIFACT_ROOT"
: >"$RESULTS_FILE"

pass_count=0
fail_count=0
skip_count=0

record_pass() {
    local name=$1
    printf 'PASS\t%s\n' "$name" | tee -a "$RESULTS_FILE"
    ((pass_count++)) || true
}

record_skip() {
    local name=$1 reason=$2
    printf 'SKIP\t%s\t%s\n' "$name" "$reason" | tee -a "$RESULTS_FILE"
    ((skip_count++)) || true
}

preserve_failure() {
    local name=$1 repo=${2:-} transcript=${3:-}
    local safe_name destination
    safe_name=$(printf '%s' "$name" | tr -cs '[:alnum:]_.-' '_')
    destination="$ARTIFACT_ROOT/$safe_name"
    mkdir -p "$destination"
    if [[ -n "$transcript" && -f "$transcript" ]]; then
        cp "$transcript" "$destination/transcript.log"
    fi
    if [[ -n "$repo" && -d "$repo/.git" ]]; then
        git -C "$repo" status --porcelain=v2 --branch >"$destination/status.txt" 2>&1 || true
        git -C "$repo" log --graph --decorate --oneline --all -20 >"$destination/log.txt" 2>&1 || true
        git -C "$repo" diff --binary >"$destination/worktree.patch" 2>&1 || true
        git -C "$repo" diff --cached --binary >"$destination/index.patch" 2>&1 || true
        git -C "$repo" bundle create "$destination/repository.bundle" --all >/dev/null 2>&1 || true
        cp -R "$repo" "$destination/repository" 2>/dev/null || true
    fi
    printf '%s' "$destination"
}

record_fail() {
    local severity=$1 name=$2 reason=$3 observed=$4 expected=$5 repo=${6:-} transcript=${7:-}
    local artifact
    artifact=$(preserve_failure "$name" "$repo" "$transcript")
    printf 'FAIL\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$severity" "$name" "$reason" "$observed" "$expected" "$artifact" | tee -a "$RESULTS_FILE"
    ((fail_count++)) || true
}

new_fixture() {
    local label=$1
    local bare="$RUN_ROOT/$label-origin.git"
    local repo="$RUN_ROOT/$label-repo"
    case "$repo/" in
        "$PROJECT_DIR"/*|'/'|'.'/)
            printf 'unsafe fixture path refused: %s\n' "$repo" >&2
            return 97
            ;;
    esac
    git init --bare -q "$bare"
    git init -q -b main "$repo"
    git -C "$repo" config user.name 'GitFlow Tests'
    git -C "$repo" config user.email 'git-flow-tests@example.invalid'
    printf 'base\n' >"$repo/base.txt"
    git -C "$repo" add base.txt
    git -C "$repo" commit -qm 'base'
    git -C "$repo" remote add origin "$bare"
    git -C "$repo" push -qu origin main
    git --git-dir="$bare" symbolic-ref HEAD refs/heads/main
    git -C "$repo" branch --set-upstream-to=origin/main main >/dev/null
    printf '%s' "$repo"
}

hex_text() {
    MSYS2_ARG_CONV_EXCL='*' "$PYTHON_EXE" -c 'import sys; print(sys.argv[1].encode().hex())' "$1"
}

pty_run() {
    local repo=$1 name=$2 actions=$3 timeout=${4:-20}
    if [[ -z "$repo" || ! -d "$repo/.git" ]]; then
        printf 'invalid fixture repository refused: %s\n' "$repo" >&2
        return 97
    fi
    local safe_name
    safe_name=$(printf '%s' "$name" | tr -cs '[:alnum:]_.-' '_')
    local output="$RUN_ROOT/$safe_name.pty.log"
    "$PYTHON_EXE" "$TEST_DIR/pty_driver.py" \
        --cwd "$(cygpath -w "$repo")" \
        --bash "$BASH_EXE_WIN" \
        --script "$GITFLOW_BIN_WIN" \
        --actions "$actions" \
        --timeout "$timeout" \
        --output "$(cygpath -w "$output")"
    local rc=$?
    printf '%s\t%s' "$rc" "$output"
}

pty_run_cmd() {
    local repo=$1 name=$2 subcmd=$3 actions=$4 timeout=${5:-25}
    if [[ -z "$repo" || ! -d "$repo/.git" ]]; then
        printf 'invalid fixture repository refused: %s\n' "$repo" >&2
        return 97
    fi
    local safe_name
    safe_name=$(printf '%s' "$name" | tr -cs '[:alnum:]_.-' '_')
    local output="$RUN_ROOT/$safe_name.pty.log"
    "$PYTHON_EXE" "$TEST_DIR/pty_driver.py" \
        --cwd "$(cygpath -w "$repo")" \
        --bash "$BASH_EXE_WIN" \
        --script "$GITFLOW_BIN_WIN" \
        --arg "$subcmd" \
        --actions "$actions" \
        --timeout "$timeout" \
        --output "$(cygpath -w "$output")"
    local rc=$?
    printf '%s\t%s' "$rc" "$output"
}

action() {
    local delay=$1 payload=$2
    printf '%s:%s' "$delay" "$(hex_text "$payload")"
}

expect_output() {
    local timeout=$1 pattern=$2
    printf 'expect:%s:%s' "$timeout" "$(hex_text "$pattern")"
}

assert_contains() {
    local file=$1 pattern=$2
    grep -Fq -- "$pattern" "$file"
}

finish_suite() {
    printf 'SUMMARY\t%d\t%d\t%d\t%d\n' \
        "$((pass_count + fail_count + skip_count))" "$pass_count" "$fail_count" "$skip_count" | tee -a "$RESULTS_FILE"
    printf 'RESULTS_FILE=%s\nARTIFACT_ROOT=%s\n' "$RESULTS_FILE" "$ARTIFACT_ROOT"
    ((fail_count == 0))
}

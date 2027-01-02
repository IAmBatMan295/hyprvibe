#!/usr/bin/env bash
# Fast parallel verification runner for HyprVibe (runs ALL tiers by default, target < 15s).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TMP_SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/hyprvibe-tests.XXXXXX")"
trap 'rm -rf "$TMP_SANDBOX"' EXIT

VERBOSE=0
SANITIZERS=0
FILTER=""
JOBS="$(nproc 2>/dev/null || echo 8)"

usage() {
  cat <<'EOF'
Usage: tests/run.sh [OPTIONS]

Runs all static, C++ (CTest), JS (node --test), and sandboxed Python/QML tests in parallel.

Options:
  --sanitizers    Also build & run C++ CTest targets with ASan + UBSan
  --filter TEXT   Run only Python test files whose filename contains TEXT
  --jobs N        Max parallel workers (default: nproc)
  -v, --verbose   Show output for passing suites too
  -h, --help      Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sanitizers|--full) SANITIZERS=1; shift ;;
    --filter) FILTER="${2:-}"; shift 2 ;;
    --jobs) JOBS="${2:-8}"; shift 2 ;;
    -v|--verbose) VERBOSE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

PASS=0
FAIL=0
SKIP=0
T_START="$(date +%s%N)"

ok()   { PASS=$((PASS + 1)); printf '\033[1;32m[PASS]\033[0m %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '\033[1;31m[FAIL]\033[0m %s\n' "$1"; }
skip() { SKIP=$((SKIP + 1)); printf '\033[1;33m[SKIP]\033[0m %s\n' "$1"; }

BEFORE_STATUS="$(git -C "$REPO_ROOT" status --porcelain=v1)"

# ---------------------------------------------------------------------------
# Tier 1: Static syntax & lint checks (all in parallel)
# ---------------------------------------------------------------------------
SHELL_SCAN_ROOTS=("$REPO_ROOT/boot.sh" "$REPO_ROOT/bin" "$REPO_ROOT/dotfiles/hypr/.config/hypr/scripts" "$REPO_ROOT/plugins")
shopt -s nullglob
for _dot_bin in "$REPO_ROOT"/dotfiles/*/.local/bin; do
  [[ -d "$_dot_bin" ]] && SHELL_SCAN_ROOTS+=("$_dot_bin")
done
shopt -u nullglob

(
  shell_fail=0
  py_fail=0
  export PYTHONPYCACHEPREFIX="$TMP_SANDBOX/pycache"
  while IFS= read -r -d '' f; do
    first_line="$(head -n 1 "$f" 2>/dev/null || true)"
    if [[ "$first_line" == *python* || "$f" == *.py ]]; then
      python3 -B -m py_compile "$f" || py_fail=1
    elif [[ "$first_line" == *bash* || "$first_line" == *sh* || "$f" == *.sh ]]; then
      bash -n "$f" || shell_fail=1
    fi
  done < <(find "${SHELL_SCAN_ROOTS[@]}" "$REPO_ROOT/tests" -type f ! -name '*.txt' ! -name '*.toml' ! -name '*.qml' ! -name '*.mjs' -print0 2>/dev/null)
  exit $(( shell_fail || py_fail ))
) >"$TMP_SANDBOX/check_syntax.log" 2>&1 &
pid_syntax=$!

(
  command -v shellcheck >/dev/null 2>&1 || exit 42
  mapfile -d '' shfiles < <(
    while IFS= read -r -d '' f; do
      first_line="$(head -n 1 "$f" 2>/dev/null || true)"
      [[ "$first_line" == *python* ]] && continue
      [[ "$first_line" == *bash* || "$first_line" == *sh* || "$f" == *.sh ]] || continue
      printf '%s\0' "$f"
    done < <(find "${SHELL_SCAN_ROOTS[@]}" -type f -print0 2>/dev/null)
  )
  (( ${#shfiles[@]} == 0 )) || shellcheck -S error "${shfiles[@]}"
) >"$TMP_SANDBOX/check_sc.log" 2>&1 &
pid_sc=$!

(
  command -v luac >/dev/null 2>&1 || exit 42
  while IFS= read -r -d '' luafile; do
    luac -p "$luafile" || exit 1
  done < <(find "$REPO_ROOT/dotfiles" -type f -name '*.lua' -print0)
) >"$TMP_SANDBOX/check_lua.log" 2>&1 &
pid_lua=$!

(
  command -v zsh >/dev/null 2>&1 || exit 42
  zsh -n "$REPO_ROOT/dotfiles/shell-config/.zshrc"
  zsh -n "$REPO_ROOT/dotfiles/shell-config/.config/zsh/cmake-helpers.zsh"
) >"$TMP_SANDBOX/check_zsh.log" 2>&1 &
pid_zsh=$!

(
  command -v node >/dev/null 2>&1 || exit 42
  node --test "$SCRIPT_DIR/test_js_models.mjs"
) >"$TMP_SANDBOX/check_js.log" 2>&1 &
pid_js=$!

# ---------------------------------------------------------------------------
# Tier 2: Cached incremental C++ CTest (Release + optional ASan/UBSan)
# ---------------------------------------------------------------------------
(
  command -v cmake >/dev/null 2>&1 || exit 42
  engine_src="$REPO_ROOT/dotfiles/quickshell/.config/quickshell/Launcher/engine"
  cache_root="${XDG_CACHE_HOME:-$HOME/.cache}/hyprvibe/test-build-rel"
  gen_args=()
  command -v ninja >/dev/null 2>&1 && gen_args=(-G Ninja)
  cmake -S "$engine_src" -B "$cache_root" "${gen_args[@]}" -DCMAKE_BUILD_TYPE=Release >/dev/null
  cmake --build "$cache_root" --target hyprvibe-core-tests hyprvibe-dmenu --parallel "$JOBS"
  ctest --test-dir "$cache_root" --output-on-failure -j "$JOBS"
) >"$TMP_SANDBOX/check_cpp.log" 2>&1 &
pid_cpp=$!

pid_asan=""
if (( SANITIZERS == 1 )); then
  (
    command -v cmake >/dev/null 2>&1 || exit 42
    engine_src="$REPO_ROOT/dotfiles/quickshell/.config/quickshell/Launcher/engine"
    cache_asan="${XDG_CACHE_HOME:-$HOME/.cache}/hyprvibe/test-build-asan"
    gen_args=()
    command -v ninja >/dev/null 2>&1 && gen_args=(-G Ninja)
    cmake -S "$engine_src" -B "$cache_asan" "${gen_args[@]}" -DCMAKE_BUILD_TYPE=RelWithDebInfo -DHYPRVIBE_SANITIZERS=ON >/dev/null
    cmake --build "$cache_asan" --target hyprvibe-core-tests hyprvibe-dmenu --parallel "$JOBS"
    ASAN_OPTIONS=detect_leaks=0 ctest --test-dir "$cache_asan" --output-on-failure -j "$JOBS"
  ) >"$TMP_SANDBOX/check_asan.log" 2>&1 &
  pid_asan=$!
fi

# ---------------------------------------------------------------------------
# Tier 3: Sandboxed Python E2E / QML / Security / Theme / Doctor suites in parallel
# ---------------------------------------------------------------------------
run_one_py() {
  local pytest="$1"
  local name log_file t0 t1 dt rc=0
  name="$(basename "$pytest")"
  log_file="$TMP_SANDBOX/${name}.log"
  t0="$(date +%s%N)"
  PYTHONPATH="$SCRIPT_DIR" python3 -B "$pytest" >"$log_file" 2>&1 || rc=$?
  t1="$(date +%s%N)"
  dt="$(awk -v a="$t0" -v b="$t1" 'BEGIN { printf "%.1fs", (b-a)/1e9 }')"
  printf '%d\n' "$rc" >"$TMP_SANDBOX/${name}.rc"
  printf '%s\n' "$dt" >"$TMP_SANDBOX/${name}.time"
}

py_list=()
for pytest in "$SCRIPT_DIR"/test_*.py; do
  [[ -f "$pytest" ]] || continue
  name="$(basename "$pytest")"
  if [[ -n "$FILTER" && "$name" != *"$FILTER"* ]]; then
    continue
  fi
  py_list+=("$pytest")
done

active=0
for pytest in "${py_list[@]}"; do
  run_one_py "$pytest" &
  active=$((active + 1))
  if (( active >= JOBS )); then
    wait -n || true
    active=$((active - 1))
  fi
done

collect_check() {
  local pid="$1" log="$2" pass_msg="$3" fail_msg="$4" skip_msg="$5" rc=0
  wait "$pid" || rc=$?
  if (( rc == 0 )); then
    (( VERBOSE == 1 )) && [[ -s "$log" ]] && cat "$log"
    ok "$pass_msg"
  elif (( rc == 42 )); then
    skip "$skip_msg"
  else
    [[ -s "$log" ]] && cat "$log" >&2
    fail "$fail_msg"
  fi
}

collect_check "$pid_syntax" "$TMP_SANDBOX/check_syntax.log" "bash -n & py_compile across repo" "script syntax errors" ""
collect_check "$pid_sc"     "$TMP_SANDBOX/check_sc.log"     "shellcheck clean" "shellcheck reported errors" "shellcheck missing"
collect_check "$pid_lua"    "$TMP_SANDBOX/check_lua.log"    "luac -p across all dotfiles Lua" "luac -p failed" "luac missing"
collect_check "$pid_zsh"    "$TMP_SANDBOX/check_zsh.log"    "zsh -n syntax check on .zshrc & cmake-helpers.zsh" "zsh -n failed" "zsh missing"
collect_check "$pid_js"     "$TMP_SANDBOX/check_js.log"     "node --test Backend JS models" "JS model tests failed" "node missing"
collect_check "$pid_cpp"    "$TMP_SANDBOX/check_cpp.log"    "C++ CTest (Release incremental)" "C++ CTest failed" "cmake missing"
if [[ -n "$pid_asan" ]]; then
  collect_check "$pid_asan" "$TMP_SANDBOX/check_asan.log"   "C++ CTest (ASan + UBSan)" "C++ ASan/UBSan failed" "cmake missing"
fi

wait

for pytest in "${py_list[@]}"; do
  name="$(basename "$pytest")"
  rc="$(cat "$TMP_SANDBOX/${name}.rc")"
  dt="$(cat "$TMP_SANDBOX/${name}.time")"
  log_file="$TMP_SANDBOX/${name}.log"
  if (( VERBOSE == 1 || rc != 0 )); then
    cat "$log_file"
  fi
  if (( rc == 0 )); then
    ok "${name} (${dt})"
  else
    fail "${name} (${dt})"
  fi
done

AFTER_STATUS="$(git -C "$REPO_ROOT" status --porcelain=v1)"
if [[ "$BEFORE_STATUS" == "$AFTER_STATUS" ]]; then
  ok "non-destructive invariant: git working tree unchanged"
else
  fail "test run mutated repository state!"
fi

T_END="$(date +%s%N)"
TOTAL_S="$(awk -v a="$T_START" -v b="$T_END" 'BEGIN { printf "%.2fs", (b-a)/1e9 }')"
echo ""
echo "Summary: PASS=$PASS FAIL=$FAIL SKIP=$SKIP (total ${TOTAL_S})"
(( FAIL == 0 ))

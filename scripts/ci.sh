#!/usr/bin/env bash
# Every check CI runs, runnable the same way on a workstation.
#
#   scripts/ci.sh format          Prettier, whitespace hygiene (scripts/check-format.py)
#   scripts/ci.sh lint            ESLint, ruff, shellcheck, qmllint (syntax), yamllint
#   scripts/ci.sh syntax          JSON, YAML, bash -n / sh -n, Python, JavaScript (node + QML engine)
#   scripts/ci.sh test            unit and integration tests (node + python)
#   scripts/ci.sh build [VERSION] release tarball + .sha256 in dist/
#   scripts/ci.sh smoke [TARBALL] @smoke tests against the unpacked tarball
#   scripts/ci.sh all             everything above, in that order
#
# Tools come pinned from package-lock.json and requirements-dev.txt:
#   npm ci
#   python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
#   PATH="$PWD/.venv/bin:$PATH" scripts/ci.sh all
set -euo pipefail

cd "$(dirname "$0")/.."
export PYTHONDONTWRITEBYTECODE=1

section() { printf '\n== %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 not found (pip install -r requirements-dev.txt)"; }
need_npm() { [[ -x node_modules/.bin/$1 ]] || die "$1 not installed (npm ci)"; }

# Tracked files by kind. Helpers have no extension, so the shebang decides.
files_with_shebang() {
  local pattern="$1" f
  while IFS= read -r -d '' f; do
    [[ -f $f && ! $f =~ \.[A-Za-z0-9]+$ ]] || continue
    if [[ $(head -n1 "$f") =~ $pattern ]]; then printf '%s\n' "$f"; fi
  done < <(git ls-files -z)
}
python_files() { { git ls-files '*.py'; files_with_shebang '^#!.*python'; } | sort -u; }
shell_files() { { git ls-files '*.sh'; files_with_shebang '^#!.*/(env )?(ba)?sh$'; } | sort -u; }

run_format() {
  need_npm prettier
  section "prettier"
  npx --no-install prettier --check .
  section "whitespace"
  python3 scripts/check-format.py
}

run_lint() {
  need_npm eslint; need ruff; need shellcheck; need yamllint
  local qmllint
  qmllint=$(command -v pyside6-qmllint || command -v qmllint || true)
  [[ -n $qmllint ]] || die "qmllint not found (pip install -r requirements-dev.txt)"

  section "eslint"
  npx --no-install eslint .
  echo "eslint ok"

  section "ruff"
  mapfile -t py < <(python_files)
  ruff check --no-cache "${py[@]}"

  section "shellcheck"
  mapfile -t sh < <(shell_files)
  shellcheck --severity=warning "${sh[@]}"
  echo "shellcheck ok (${#sh[@]} files)"

  # The DMS/Quickshell modules (qs.*, Quickshell) are not installed here, so
  # import and type warnings are expected; a parse error exits non-zero.
  section "qmllint (syntax)"
  local f out failed=0 count=0
  while IFS= read -r f; do
    count=$((count + 1))
    if ! out=$("$qmllint" "$f" 2>&1); then
      failed=1
      printf '%s\n' "$out" | grep -E '\[syntax\]|rror' || printf '%s\n' "$out"
    fi
  done < <(git ls-files '*.qml')
  [[ $failed == 0 ]] || die "qmllint found parse errors"
  echo "qml ok ($count files)"

  section "yamllint"
  mapfile -t yml < <(git ls-files '*.yml' '*.yaml')
  yamllint --strict "${yml[@]}"
  echo "yaml ok (${#yml[@]} files)"
}

run_syntax() {
  section "json"
  git ls-files -z '*.json' | xargs -0 python3 -c '
import json, sys
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as fh:
        json.load(fh)
print("json ok (%d files)" % (len(sys.argv) - 1))'

  section "yaml"
  git ls-files -z '*.yml' '*.yaml' | xargs -0 python3 -c '
import sys, yaml
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as fh:
        yaml.safe_load(fh)
print("yaml ok (%d files)" % (len(sys.argv) - 1))'

  section "shell (-n)"
  local f
  while IFS= read -r f; do
    if [[ $(head -n1 "$f") =~ ^#!.*/(env\ )?sh$ ]]; then sh -n "$f"; else bash -n "$f"; fi
  done < <(shell_files)
  echo "shell ok"

  section "python (compile)"
  python_files | xargs python3 -c '
import sys
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as fh:
        compile(fh.read(), path, "exec")
print("python ok (%d files)" % (len(sys.argv) - 1))'

  section "javascript (QML engine)"
  python3 scripts/check-qml-js.py

  section "javascript (parse)"
  git ls-files -z '*.js' | xargs -0 node -e '
const fs = require("node:fs"), vm = require("node:vm")
const files = process.argv.slice(1)
for (const f of files) {
  // ".pragma library" is QML syntax, not JavaScript
  new vm.Script(fs.readFileSync(f, "utf8").replace(/^\.pragma library\s*$/m, ""), { filename: f })
}
console.log(`javascript ok (${files.length} files)`)'
}

run_test() {
  section "node:test (plugins + repo)"
  mapfile -t js < <(git ls-files '*.test.js')
  node --test "${js[@]}"

  section "scribe"
  node scribe/tests/model-test.js
  local t
  for t in cli-test contract-test mock-server-test; do
    [[ -f scribe/tests/$t.py ]] && python3 -B "scribe/tests/$t.py"
  done

  section "warthemahl"
  (cd warthemahl && python3 -B -m unittest discover -s tests)
}

run_build() {
  section "build"
  scripts/build.sh "$@"
}

run_smoke() {
  section "smoke"
  local tarball="${1:-}"
  if [[ -z $tarball ]]; then
    tarball=$(find dist -maxdepth 1 -name 'dms-plugins-*.tar.gz' -print | sort | tail -n1)
  fi
  [[ -f $tarball ]] || die "no tarball (run scripts/ci.sh build first)"
  if [[ -f $tarball.sha256 ]]; then
    (cd "$(dirname "$tarball")" && sha256sum -c "$(basename "$tarball").sha256")
  fi
  local dir
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' RETURN
  tar -xzf "$tarball" -C "$dir"
  local root
  root=$(find "$dir" -mindepth 1 -maxdepth 1 -type d | head -n1)
  echo "artifact: $tarball -> $root"
  local -a suites
  mapfile -t suites < <(git ls-files 'tests/*.test.js')
  [[ ${#suites[@]} -gt 0 ]] || die "no test suites under tests/"
  PLUGINS_ROOT="$root" node --test --test-name-pattern='@smoke' "${suites[@]}"
}

case "${1:-all}" in
  format) run_format ;;
  lint) run_lint ;;
  syntax) run_syntax ;;
  test) run_test ;;
  build) shift; run_build "$@" ;;
  smoke) shift; run_smoke "$@" ;;
  all) run_format; run_lint; run_syntax; run_test; run_build; run_smoke ;;
  *) die "unknown task '$1' (format|lint|syntax|test|build|smoke|all)" ;;
esac

#!/usr/bin/env bash
# MPLIB 対照試験: 適格例は ConTeXt/MPLIB で PDF が生成されエラーがなく、
# 不適格例は MPLIB でもエラーになることを確認する。
# 使い方: nix-shell --pure --run 'bash scripts/test-mplib-contrast.sh'
set -euo pipefail

project_root="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
temp_root="${MPCHECK_TMPDIR:-${TMPDIR:-/tmp}}"
work_dir="$(mktemp -d "$temp_root/mpcheck-mplib.XXXXXX")"

run_case() {
  local name="$1"
  local case_dir="$work_dir/$name"
  mkdir -p "$case_dir"
  {
    printf '\\starttext\n\\startMPcode\n'
    cat "$project_root/tests/fixtures/$name.mp"
    printf '\\stopMPcode\n\\stoptext\n'
  } >"$case_dir/t.tex"
  (cd "$case_dir" && context --nonstopmode t.tex >context.out 2>&1)
  if grep -q "log > error" "$case_dir/t.log"; then
    echo "mplib-error"
  elif [ -s "$case_dir/t.pdf" ]; then
    echo "mplib-ok"
  else
    echo "mplib-no-output"
  fi
}

valid_result="$(run_case valid)"
if [ "$valid_result" != "mplib-ok" ]; then
  echo "error: valid.mp expected mplib-ok, got $valid_result" >&2
  echo "artifacts=$work_dir" >&2
  exit 1
fi

macro_result="$(run_case macro-valid)"
if [ "$macro_result" != "mplib-ok" ]; then
  echo "error: macro-valid.mp expected mplib-ok, got $macro_result" >&2
  echo "artifacts=$work_dir" >&2
  exit 1
fi

fragment_result="$(run_case fragment-valid)"
if [ "$fragment_result" != "mplib-ok" ]; then
  echo "error: fragment-valid.mp expected mplib-ok, got $fragment_result" >&2
  echo "artifacts=$work_dir" >&2
  exit 1
fi

state_result="$(run_case state-valid)"
if [ "$state_result" != "mplib-ok" ]; then
  echo "error: state-valid.mp expected mplib-ok, got $state_result" >&2
  echo "artifacts=$work_dir" >&2
  exit 1
fi

branch_result="$(run_case branch-valid)"
if [ "$branch_result" != "mplib-ok" ]; then
  echo "error: branch-valid.mp expected mplib-ok, got $branch_result" >&2
  echo "artifacts=$work_dir" >&2
  exit 1
fi

bindings_result="$(run_case bindings-valid)"
if [ "$bindings_result" != "mplib-ok" ]; then
  echo "error: bindings-valid.mp expected mplib-ok, got $bindings_result" >&2
  echo "artifacts=$work_dir" >&2
  exit 1
fi

# show の出力まで照合する（別名は旧定義を使い、save した記号だけが復元される）
actual_shows="$(grep -o '>> .*' "$work_dir/bindings-valid/t.log" || true)"
expected_shows='>> (2,3)
>> 25
>> 7
>> 2
>> 1
>> 3
>> 7'
if [ "$actual_shows" != "$expected_shows" ]; then
  echo "error: bindings-valid.mp show output mismatch" >&2
  echo "expected:" >&2
  echo "$expected_shows" >&2
  echo "actual:" >&2
  echo "$actual_shows" >&2
  echo "artifacts=$work_dir" >&2
  exit 1
fi

invalid_result="$(run_case invalid)"
if [ "$invalid_result" != "mplib-error" ]; then
  echo "error: invalid.mp expected mplib-error, got $invalid_result" >&2
  echo "artifacts=$work_dir" >&2
  exit 1
fi

echo "ok: MPLIB contrast test passed"
echo "artifacts=$work_dir"

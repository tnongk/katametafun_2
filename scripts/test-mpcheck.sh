#!/usr/bin/env bash
set -euo pipefail

project_root="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$project_root"

# 日本語識別子を使うため、実行系は LuaMetaTeX に限る（LUA で上書き可）。
lua_bin="${LUA:-luametatex --luaonly}"
if [ "$#" -gt 0 ]; then
  lua_bin="$1"
fi

# shellcheck disable=SC2086
$lua_bin tests/test-mpcheck.lua

# CLI: 適格は終了コード 0
# shellcheck disable=SC2086
$lua_bin scripts/mpcheck.lua tests/fixtures/valid.mp >/dev/null

# CLI: plain.mp の冒頭行が通る
# shellcheck disable=SC2086
$lua_bin scripts/mpcheck.lua tests/fixtures/plain_head.mp >/dev/null

# CLI: input 文を追従する
# shellcheck disable=SC2086
$lua_bin scripts/mpcheck.lua tests/fixtures/input_main.mp >/dev/null

# CLI: 精密型モードは --precise のときだけ適格になる
# shellcheck disable=SC2086
$lua_bin scripts/mpcheck.lua --precise tests/fixtures/precise-valid.mp >/dev/null
set +e
# shellcheck disable=SC2086
$lua_bin scripts/mpcheck.lua tests/fixtures/precise-valid.mp >/dev/null 2>&1
code_precise_off=$?
set -e
if [ "$code_precise_off" -ne 2 ]; then
  echo "error: precise-valid.mp without --precise exit code $code_precise_off, expected 2" >&2
  exit 1
fi

# CLI: 不適格は終了コード 1
temp_root="${MPCHECK_TMPDIR:-${TMPDIR:-/tmp}}"
work_dir="$(mktemp -d "$temp_root/mpcheck-cli.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT
set +e
# shellcheck disable=SC2086
$lua_bin scripts/mpcheck.lua tests/fixtures/invalid.mp >"$work_dir/invalid.out" 2>&1
code_invalid=$?
# shellcheck disable=SC2086
$lua_bin scripts/mpcheck.lua tests/fixtures/unknown.mp >"$work_dir/unknown.out" 2>&1
code_unknown=$?
set -e

if [ "$code_invalid" -ne 1 ]; then
  echo "error: invalid.mp exit code $code_invalid, expected 1" >&2
  exit 1
fi
if [ "$code_unknown" -ne 2 ]; then
  echo "error: unknown.mp exit code $code_unknown, expected 2" >&2
  exit 1
fi

echo "ok: MetaPost checker CLI test passed"

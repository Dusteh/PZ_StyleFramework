#!/usr/bin/env bash
# Unit tests for tools/art_check.sh and tools/hitl_regression.sh (bead gm-9oi.19).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

pass=0
fail=0

ok() {
    pass=$((pass + 1))
    echo "PASS: $1"
}

ng() {
    fail=$((fail + 1))
    echo "FAIL: $1" >&2
}

# 1. tools/art_check.sh pins Pillow with ==<version>
if rg -q 'pillow==[0-9]+\.[0-9]+\.[0-9]+' tools/art_check.sh || rg -q 'pillow==\$\{?PILLOW_VERSION' tools/art_check.sh; then
    ok "art_check.sh pins Pillow version"
else
    ng "art_check.sh does not pin Pillow version (expected pillow==<X.Y.Z>)"
fi

# 2. tools/art_check.sh updates/uses pz_modtools at base
if rg -q 'checkout.*base|branch base' tools/art_check.sh; then
    ok "art_check.sh ensures pz_modtools is at base"
else
    ng "art_check.sh does not ensure pz_modtools is at base"
fi

# 3. tools/art_check.sh fails (never skips) when uv is unavailable
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
no_uv_bin="$tmpdir/bin"
mkdir -p "$no_uv_bin"
for cmd in bash sh dirname pwd cd env; do
    if p="$(command -v "$cmd" 2>/dev/null)"; then
        ln -sf "$p" "$no_uv_bin/$cmd"
    fi
done
set +e
out="$(PATH="$no_uv_bin" bash "$root/tools/art_check.sh" 2>&1)"
rc=$?
set -e
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'ART CHECK: FAIL'; then
    ok "art_check.sh fails (never skips) when uv is missing"
else
    ng "art_check.sh did not fail cleanly when uv is missing (rc=$rc, out=$out)"
fi

# 4. tools/hitl_regression.sh has no agent-runnable steps (lint, tests, art/PIL)
if ! rg -n -i 'pillow|\bPIL\b|mise run|tests/offline\.lua|devkit_testall|luacheck' tools/hitl_regression.sh >/dev/null; then
    ok "hitl_regression.sh contains no agent-runnable checks"
else
    ng "hitl_regression.sh still contains agent-runnable checks"
fi

# 5. shellcheck passes on both scripts
if shellcheck tools/art_check.sh tools/hitl_regression.sh >/dev/null 2>&1; then
    ok "shellcheck passes on art_check.sh and hitl_regression.sh"
else
    ng "shellcheck failed on art_check.sh or hitl_regression.sh"
fi

# 6. tools/hitl_regression.sh --parse-log success, fail, and malformed edge cases
set +e
pass_out="$(tools/hitl_regression.sh --parse-log tests/fixtures/regression_pass.log 2>&1)"
pass_rc=$?
fail_out="$(tools/hitl_regression.sh --parse-log tests/fixtures/regression_fail.log 2>&1)"
fail_rc=$?
miss_out="$(tools/hitl_regression.sh --parse-log "$tmpdir/does_not_exist.log" 2>&1)"
miss_rc=$?
printf 'REGRESSION: 1 checks, 0 failed\n' > "$tmpdir/malformed.log"
mal_out="$(tools/hitl_regression.sh --parse-log "$tmpdir/malformed.log" 2>&1)"
mal_rc=$?
set -e

if [ "$pass_rc" -eq 0 ] && printf '%s\n' "$pass_out" | grep -q 'HITL REGRESSION: PASS'; then
    ok "--parse-log exits 0 on pass fixture"
else
    ng "--parse-log failed on pass fixture (rc=$pass_rc, out=$pass_out)"
fi

if [ "$fail_rc" -eq 1 ] && printf '%s\n' "$fail_out" | grep -q 'HITL REGRESSION: FAIL'; then
    ok "--parse-log exits 1 on fail fixture"
else
    ng "--parse-log unexpected result on fail fixture (rc=$fail_rc, out=$fail_out)"
fi

if [ "$miss_rc" -eq 2 ] && printf '%s\n' "$miss_out" | grep -q 'HITL REGRESSION: MALFORMED'; then
    ok "--parse-log exits 2 on missing file"
else
    ng "--parse-log unexpected result on missing file (rc=$miss_rc, out=$miss_out)"
fi

if [ "$mal_rc" -eq 2 ] && printf '%s\n' "$mal_out" | grep -q 'HITL REGRESSION: MALFORMED'; then
    ok "--parse-log exits 2 on malformed file"
else
    ng "--parse-log unexpected result on malformed file (rc=$mal_rc, out=$mal_out)"
fi

# 7. tools/art_check.sh passes on clean repo
set +e
art_out="$(mise exec -- bash "$root/tools/art_check.sh" 2>&1)"
art_rc=$?
set -e
if [ "$art_rc" -eq 0 ] && printf '%s\n' "$art_out" | grep -q 'ART CHECK: PASS'; then
    ok "art_check.sh passes on clean repo"
else
    ng "art_check.sh failed on clean repo (rc=$art_rc, out=$art_out)"
fi

echo "Summary: $pass passed, $fail failed"
[ "$fail" -eq 0 ]

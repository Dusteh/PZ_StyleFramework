#!/usr/bin/env bash
# Unit tests for tools/art_check.sh (bead gm-9oi.19).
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
if [ "$rc" -ne 0 ] && grep -q 'ART CHECK: FAIL' <<< "$out"; then
    ok "art_check.sh fails (never skips) when uv is missing"
else
    ng "art_check.sh did not fail cleanly when uv is missing (rc=$rc, out=$out)"
fi

# 4. shellcheck passes on tools/art_check.sh
if shellcheck tools/art_check.sh >/dev/null 2>&1; then
    ok "shellcheck passes on art_check.sh"
else
    ng "shellcheck failed on art_check.sh"
fi

# 5. Obsolete HITL regression harness and fixtures are removed
obsolete_found=0
for f in tools/hitl_regression.sh tests/fixtures/regression_pass.log tests/fixtures/regression_fail.log; do
    if [ -e "$f" ]; then
        ng "obsolete file still exists: $f"
        obsolete_found=1
    fi
done
if [ "$obsolete_found" -eq 0 ]; then
    ok "obsolete hitl_regression.sh and regression log fixtures are removed"
fi

# 6. tools/art_check.sh passes on clean repo
set +e
art_out="$(mise exec -- bash "$root/tools/art_check.sh" 2>&1)"
art_rc=$?
set -e
if [ "$art_rc" -eq 0 ] && grep -q 'ART CHECK: PASS' <<< "$art_out"; then
    ok "art_check.sh passes on clean repo"
else
    ng "art_check.sh failed on clean repo (rc=$art_rc, out=$art_out)"
fi

# 7. A stale image fails every time, and is left as it was
image="StyleFramework/preview.png"
cp "$image" "$tmpdir/preview.png"
trap 'cp "$tmpdir/preview.png" "$root/$image"; rm -rf "$tmpdir"' EXIT
printf 'stale' >> "$image"
stale="$(sha256sum "$image")"
for run in first second; do
    set +e
    stale_out="$(mise exec -- bash "$root/tools/art_check.sh" 2>&1)"
    stale_rc=$?
    set -e
    if [ "$stale_rc" -ne 0 ] && grep -q "$image" <<< "$stale_out" && [ "$(sha256sum "$image")" = "$stale" ]; then
        ok "a stale image fails the $run run and isn't written over"
    else
        ng "a stale image wasn't reported on the $run run, or was written over (rc=$stale_rc, out=$stale_out)"
    fi
done
cp "$tmpdir/preview.png" "$image"

echo "Summary: $pass passed, $fail failed"
[ "$fail" -eq 0 ]

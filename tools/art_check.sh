#!/usr/bin/env bash
# Automated check (mise run art-check): the generated art and move library match git.
#
# Regenerates the art (tools/gen_art.py, with pinned Pillow via `uv run --with pillow==<ver>`) and
# the move library (tools/gen_move_library.py), then fails if that changed the working tree. Never
# skips: a missing tool, a missing/stale tools/common (pz_modtools) or a generator error fails.
#
# tools/common links to the sibling checkout ../pz_modtools/common; this script ensures the sibling
# is at base (fetching/pulling if present, or cloning from PZ_MODTOOLS_URL if absent).
set -euo pipefail

PILLOW_VERSION="${PILLOW_VERSION:-13.0.0}"

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

fail() {
    echo "ART CHECK: FAIL ($*)" >&2
    exit 1
}

command -v uv >/dev/null 2>&1 || fail "uv not found; run 'mise install'"

sibling="$(cd "$root/.." && pwd)/pz_modtools"
if [ ! -e "$sibling" ]; then
    url="${PZ_MODTOOLS_URL:-$(git remote get-url origin | sed -E 's#/[^/]+(\.git)?$#/pz_modtools.git#')}"
    echo "pz_modtools not found; cloning base into $sibling"
    git clone --quiet --branch base --single-branch --depth 1 "$url" "$sibling" || fail "cannot clone pz_modtools"
elif [ -d "$sibling/.git" ]; then
    remote="origin"
    if ! git -C "$sibling" remote get-url origin >/dev/null 2>&1; then
        remote="$(git -C "$sibling" remote | head -n 1)"
    fi
    [ -n "$remote" ] || fail "pz_modtools has no git remote"
    git -C "$sibling" fetch --quiet "$remote" base || fail "cannot fetch pz_modtools $remote/base"
    git -C "$sibling" checkout --quiet base || fail "cannot checkout pz_modtools base"
    git -C "$sibling" pull --quiet --ff-only "$remote" base || fail "cannot fast-forward pz_modtools to $remote/base"
fi
[ -d tools/common ] || fail "tools/common does not resolve after updating pz_modtools"

# The tree state before regenerating, so local uncommitted work does not count as a diff.
snapshot() {
    git status --porcelain=v1 --untracked-files=all
    git diff HEAD --binary
}
before="$(snapshot)"

uv run --quiet --no-project --with "pillow==${PILLOW_VERSION}" python -I tools/gen_art.py || fail "tools/gen_art.py failed"
python3 -I tools/gen_move_library.py || fail "tools/gen_move_library.py failed"

after="$(snapshot)"
if [ "$before" != "$after" ]; then
    echo "Changed or untracked files after regeneration:" >&2
    git status --porcelain=v1 --untracked-files=all >&2
    fail "generated files differ from git"
fi
echo "ART CHECK: PASS (generated art and move library match git; pillow==${PILLOW_VERSION})"

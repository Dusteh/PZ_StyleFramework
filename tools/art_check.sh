#!/usr/bin/env bash
# Automated check (mise run art-check): the generated art and move library match git.
#
# Regenerates the art (tools/gen_art.py, with Pillow via `uv run --with pillow`) and the move
# library (tools/gen_move_library.py), then fails if that changed the working tree. Never skips:
# a missing tool, a missing tools/common (pz_modtools) or a generator error is a failure.
#
# tools/common links to the sibling checkout ../pz_modtools/common; when it does not resolve, the
# sibling is cloned from PZ_MODTOOLS_URL (default: origin's URL with the repo name pz_modtools).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

fail() {
    echo "ART CHECK: FAIL ($*)" >&2
    exit 1
}

command -v uv >/dev/null 2>&1 || fail "uv not found; run 'mise install'"

if [ ! -d tools/common ]; then
    sibling="$(cd "$root/.." && pwd)/pz_modtools"
    url="${PZ_MODTOOLS_URL:-$(git remote get-url origin | sed -E 's#/[^/]+(\.git)?$#/pz_modtools.git#')}"
    [ -e "$sibling" ] && fail "tools/common does not resolve and $sibling exists without common/"
    echo "tools/common does not resolve; cloning pz_modtools into $sibling"
    git clone --quiet --depth 1 "$url" "$sibling" || fail "cannot clone pz_modtools"
    [ -d tools/common ] || fail "tools/common still does not resolve after cloning pz_modtools"
fi

# The tree state before regenerating, so local uncommitted work does not count as a diff.
snapshot() {
    git status --porcelain=v1 --untracked-files=all
    git diff HEAD --binary
}
before="$(snapshot)"

uv run --quiet --no-project --with pillow python -I tools/gen_art.py || fail "tools/gen_art.py failed"
python3 -I tools/gen_move_library.py || fail "tools/gen_move_library.py failed"

after="$(snapshot)"
if [ "$before" != "$after" ]; then
    echo "Changed or untracked files after regeneration:" >&2
    git status --porcelain=v1 --untracked-files=all >&2
    fail "generated files differ from git"
fi
echo "ART CHECK: PASS (generated art and move library match git)"

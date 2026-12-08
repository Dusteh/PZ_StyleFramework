#!/usr/bin/env bash
# Deterministic repo-scoped linter driven by git ls-files (obeys .gitignore, never traverses symlinks).
set -euo pipefail

target="${1:-.}"
cd "$target"
repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"

lua_files=()
py_files=()
sh_files=()

while IFS= read -r -d '' f; do
    if [ ! -f "$f" ] || [ -L "$f" ]; then continue; fi
    case "$f" in
        *.lua) lua_files+=("$f") ;;
        *.py)  py_files+=("$f") ;;
        *.sh)  sh_files+=("$f") ;;
    esac
done < <(git ls-files -z --cached --others --exclude-standard)

status=0

if [ "${#lua_files[@]}" -gt 0 ]; then
    luacheck --no-global --no-unused-args "${lua_files[@]}" || status=1
fi

if [ "${#py_files[@]}" -gt 0 ]; then
    ruff check "${py_files[@]}" || status=1
fi

if [ "${#sh_files[@]}" -gt 0 ]; then
    shellcheck "${sh_files[@]}" || status=1
fi

exit "$status"

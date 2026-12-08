#!/usr/bin/env bash
# Unit tests for tools/lint.sh (bead gm-9oi.c.68).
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

run_lint() {
    local target="$1"
    mise exec -- bash "$root/tools/lint.sh" "$target"
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

init_clean_repo() {
    local dir="$1"
    mkdir -p "$dir"
    git -C "$dir" init -q
    git -C "$dir" config user.email "test@example.com"
    git -C "$dir" config user.name "Test"
    printf 'local x = 1\nreturn x\n' > "$dir/clean.lua"
    printf 'x = 1\n' > "$dir/clean.py"
    printf '#!/usr/bin/env bash\nset -euo pipefail\necho "ok"\n' > "$dir/clean.sh"
    git -C "$dir" add clean.lua clean.py clean.sh
    git -C "$dir" commit -q -m "init"
}

write_bad_files() {
    local dir="$1"
    mkdir -p "$dir"
    printf 'local unused_var = 1\n' > "$dir/bad.lua"
    printf 'import os\n' > "$dir/bad.py"
    cat <<'EOF' > "$dir/bad.sh"
#!/usr/bin/env bash
foo=$1
echo $foo
EOF
}

# 0. tools/lint.sh exists and is executable (mode 0755)
if [ -x "$root/tools/lint.sh" ]; then
    ok "tools/lint.sh exists and is executable"
else
    ng "tools/lint.sh is missing or not executable"
fi

# 1. Symlinked directory pointing to external .lua/.py/.sh files with lint warnings is ignored
repo_sym="$tmpdir/repo_symlink"
ext_dir="$tmpdir/external_bad"
init_clean_repo "$repo_sym"
write_bad_files "$ext_dir"
ln -s "$ext_dir" "$repo_sym/linked_external"
set +e
sym_out="$(run_lint "$repo_sym" 2>&1)"
sym_rc=$?
set -e
if [ "$sym_rc" -eq 0 ]; then
    ok "symlinked directory to external files with lint warnings is ignored"
else
    ng "symlinked directory caused lint failure (rc=$sym_rc, out=$sym_out)"
fi

# 2. .gitignore-d .lua/.py/.sh files with lint warnings are ignored
repo_ign="$tmpdir/repo_ignored"
init_clean_repo "$repo_ign"
printf 'ignored_dir/\n' > "$repo_ign/.gitignore"
git -C "$repo_ign" add .gitignore
git -C "$repo_ign" commit -q -m "add gitignore"
write_bad_files "$repo_ign/ignored_dir"
set +e
ign_out="$(run_lint "$repo_ign" 2>&1)"
ign_rc=$?
set -e
if [ "$ign_rc" -eq 0 ]; then
    ok ".gitignore-d .lua/.py/.sh files with lint warnings are ignored"
else
    ng ".gitignore-d files caused lint failure (rc=$ign_rc, out=$ign_out)"
fi

# 3. Untracked, non-ignored .lua/.py/.sh files with lint warnings fail lint (non-zero exit)
repo_bad_lua="$tmpdir/repo_bad_lua"
init_clean_repo "$repo_bad_lua"
printf 'local unused_var = 1\n' > "$repo_bad_lua/untracked_bad.lua"
set +e
bad_lua_out="$(run_lint "$repo_bad_lua" 2>&1)"
bad_lua_rc=$?
set -e
if [ "$bad_lua_rc" -ne 0 ] && printf '%s\n' "$bad_lua_out" | grep -q 'untracked_bad\.lua'; then
    ok "untracked non-ignored .lua with lint warning fails lint"
else
    ng "untracked non-ignored .lua with lint warning did not fail as expected (rc=$bad_lua_rc, out=$bad_lua_out)"
fi

repo_bad_py="$tmpdir/repo_bad_py"
init_clean_repo "$repo_bad_py"
printf 'import os\n' > "$repo_bad_py/untracked_bad.py"
set +e
bad_py_out="$(run_lint "$repo_bad_py" 2>&1)"
bad_py_rc=$?
set -e
if [ "$bad_py_rc" -ne 0 ] && printf '%s\n' "$bad_py_out" | grep -q 'untracked_bad\.py'; then
    ok "untracked non-ignored .py with lint warning fails lint"
else
    ng "untracked non-ignored .py with lint warning did not fail as expected (rc=$bad_py_rc, out=$bad_py_out)"
fi

repo_bad_sh="$tmpdir/repo_bad_sh"
init_clean_repo "$repo_bad_sh"
cat <<'EOF' > "$repo_bad_sh/untracked_bad.sh"
#!/usr/bin/env bash
foo=$1
echo $foo
EOF
set +e
bad_sh_out="$(run_lint "$repo_bad_sh" 2>&1)"
bad_sh_rc=$?
set -e
if [ "$bad_sh_rc" -ne 0 ] && printf '%s\n' "$bad_sh_out" | grep -q 'untracked_bad\.sh'; then
    ok "untracked non-ignored .sh with lint warning fails lint"
else
    ng "untracked non-ignored .sh with lint warning did not fail as expected (rc=$bad_sh_rc, out=$bad_sh_out)"
fi

# 4. Clean repo passes tools/lint.sh (exit 0)
set +e
clean_out="$(run_lint "$root" 2>&1)"
clean_rc=$?
set -e
if [ "$clean_rc" -eq 0 ]; then
    ok "clean repo passes tools/lint.sh"
else
    ng "clean repo failed tools/lint.sh (rc=$clean_rc, out=$clean_out)"
fi

# 5. Symlinked file pointing to external .sh file with lint warnings is ignored
repo_sym_file="$tmpdir/repo_symlink_file"
ext_file_dir="$tmpdir/external_bad_file"
init_clean_repo "$repo_sym_file"
write_bad_files "$ext_file_dir"
ln -s "$ext_file_dir/bad.sh" "$repo_sym_file/linked_bad.sh"
set +e
sym_file_out="$(run_lint "$repo_sym_file" 2>&1)"
sym_file_rc=$?
set -e
if [ "$sym_file_rc" -eq 0 ]; then
    ok "symlinked file to external file with lint warnings is ignored"
else
    ng "symlinked file caused lint failure (rc=$sym_file_rc, out=$sym_file_out)"
fi

# 6. tools/lint.sh itself passes shellcheck at info severity (e.g. no SC2015)
set +e
sc_out="$(mise exec -- shellcheck -S info "$root/tools/lint.sh" 2>&1)"
sc_rc=$?
set -e
if [ "$sc_rc" -eq 0 ]; then
    ok "shellcheck -S info tools/lint.sh exits 0"
else
    ng "shellcheck -S info tools/lint.sh failed (rc=$sc_rc, out=$sc_out)"
fi

if [ -x /usr/bin/shellcheck ]; then
    set +e
    sys_sc_out="$(/usr/bin/shellcheck -S info "$root/tools/lint.sh" 2>&1)"
    sys_sc_rc=$?
    set -e
    if [ "$sys_sc_rc" -eq 0 ]; then
        ok "/usr/bin/shellcheck -S info tools/lint.sh exits 0"
    else
        ng "/usr/bin/shellcheck -S info tools/lint.sh failed (rc=$sys_sc_rc, out=$sys_sc_out)"
    fi
fi

echo "Summary: $pass passed, $fail failed"
[ "$fail" -eq 0 ]

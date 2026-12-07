#!/usr/bin/env bash
# Tests tools/hitl_regression.sh --check-branch-only (step 1) against throwaway git repos in a temp dir.
# Exits 0 when every case behaves as expected, 1 otherwise.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/tools/hitl_regression.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1 HOME="$tmp"
unset HITL_FORGEJO_HOST

commit() {
    echo "$1" > "$1.txt"
    git add "$1.txt"
    git commit -q -m "$1"
}

# Builds a bare origin under $1 and a clone at $tmp/<name>; leaves the clone on epic/gm-9oi, pushed.
make_repo() {
    local origin_dir="$1" name="$2"
    mkdir -p "$origin_dir"
    git init -q --bare "$origin_dir"
    git clone -q "$origin_dir" "$tmp/$name" 2>/dev/null
    cd "$tmp/$name"
    git checkout -q -b base
    commit base
    git push -q -u origin base
    git checkout -q -b epic/gm-9oi
    commit epic
    git push -q -u origin epic/gm-9oi
}

# expect <ok|fail> <description> [env assignments...]: runs the check in the current directory;
# 'fail' means exit 1 with a 'FAIL (step 1: ...)' message (not a usage error).
expect() {
    local want="$1" desc="$2" rc=0 out
    shift 2
    out="$(env "$@" "$script" --check-branch-only 2>&1)" || rc=$?
    if { [ "$want" = ok ] && [ "$rc" -eq 0 ]; } \
        || { [ "$want" = fail ] && [ "$rc" -eq 1 ] && [[ "$out" == *"FAIL (step 1:"* ]]; }; then
        echo "PASS: $desc (rc=$rc)"
    else
        echo "FAIL: $desc: expected $want, got rc=$rc" >&2
        printf '    %s\n' "$out" >&2
        failures=$((failures + 1))
    fi
}

make_repo "$tmp/forgejo/origin.git" main
expect ok "on epic/gm-9oi, up to date"
expect ok "on epic/gm-9oi, matching HITL_FORGEJO_HOST" HITL_FORGEJO_HOST=forgejo
expect fail "on epic/gm-9oi, HITL_FORGEJO_HOST not in origin URL" HITL_FORGEJO_HOST=git.example.org

git checkout -q -b bead/feature
commit feature
git push -q -u origin bead/feature
expect ok "feature branch containing epic, pushed with upstream"

git checkout -q -b bead/no-upstream
commit no_upstream
git push -q origin bead/no-upstream
expect ok "feature branch containing epic, pushed without upstream (compared with origin/<branch>)"

git checkout -q -b bead/local-only
commit local_only
expect fail "feature branch never pushed"

git checkout -q bead/feature
commit unpushed
expect fail "feature branch with an unpushed commit"

git checkout -q -b bead/old base
commit old
git push -q -u origin bead/old
expect fail "feature branch not containing origin/epic/gm-9oi"

git checkout -q epic/gm-9oi
git reset -q --hard HEAD~1
expect fail "epic/gm-9oi behind origin (unpulled commit)"

make_repo "$tmp/github.com/mirror.git" gh
expect fail "origin URL on github.com"

if [ "$failures" -ne 0 ]; then
    echo "hitl_branch_check: $failures case(s) failed" >&2
    exit 1
fi
echo "hitl_branch_check: all cases passed"

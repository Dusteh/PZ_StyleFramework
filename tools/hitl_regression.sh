#!/usr/bin/env bash
# One command for the full HITL regression pass of the Style Framework (bead gm-9oi.i.3).
#
#   tools/hitl_regression.sh                  the full pass (steps 1-5 below)
#   tools/hitl_regression.sh --parse-log FILE only step 5's parsing of FILE
#                                             (exit 0 pass, 1 fail, 2 malformed/missing)
#   tools/hitl_regression.sh --check-branch-only
#                                             only step 1, on the git repo of the current directory
#                                             (exit 0 ok, 1 fail)
#
# Steps: (1) the branch is epic/gm-9oi or a branch containing origin/epic/gm-9oi (e.g. a bead branch
# before merge), origin is the Forgejo remote (not github.com), and HEAD equals its upstream after a fetch
# (origin/<branch> when no upstream is set);
# (2) lint + offline tests; (3) the generated art/move library are unchanged; (4) deploy + autorun marker;
# (5) wait for the in-game regression (dev/SF_DevKitRegression.lua) to write its log, then PASS/FAIL.
#
# Environment: HITL_TIMEOUT_MIN (default 30) and HITL_POLL_SEC (default 5) for step 5;
# HITL_FORGEJO_HOST (optional) must then appear in the origin URL; ZOMBOID_DIR (default ~/Zomboid).
set -euo pipefail

EPIC_BRANCH="epic/gm-9oi"
LOG_NAME="StyleFrameworkRegression.log"
MARKER_NAME="regression.autorun"
ZOMBOID_DIR="${ZOMBOID_DIR:-$HOME/Zomboid}"
STORAGE_DIR="$ZOMBOID_DIR/mod_storage/StyleFramework"
FALLBACK_DIR="$ZOMBOID_DIR/Lua"

die() {
    echo "HITL REGRESSION: FAIL ($*)" >&2
    exit 1
}

# Step 5's parsing ------------------------------------------------------------------------------------------------

# Prints the log's FAIL lines and the verdict; returns 0 pass, 1 fail, 2 malformed.
parse_log() {
    local file="$1" summary checks failed
    if [ ! -r "$file" ]; then
        echo "HITL REGRESSION: MALFORMED (cannot read $file)" >&2
        return 2
    fi
    if ! grep -qx 'REGRESSION DONE' "$file"; then
        echo "HITL REGRESSION: MALFORMED (no 'REGRESSION DONE' line in $file)" >&2
        return 2
    fi
    summary="$(grep -E '^REGRESSION: [0-9]+ checks, [0-9]+ failed$' "$file" | tail -n 1 || true)"
    if [ -z "$summary" ]; then
        echo "HITL REGRESSION: MALFORMED (no 'REGRESSION: N checks, F failed' line in $file)" >&2
        return 2
    fi
    [[ "$summary" =~ ^REGRESSION:\ ([0-9]+)\ checks,\ ([0-9]+)\ failed$ ]]
    checks="${BASH_REMATCH[1]}"
    failed="${BASH_REMATCH[2]}"
    grep -E '^FAIL ' "$file" || true
    if [ "$failed" -eq 0 ]; then
        echo "HITL REGRESSION: PASS ($checks checks, 0 failed)"
        return 0
    fi
    echo "HITL REGRESSION: FAIL ($checks checks, $failed failed)"
    return 1
}

# Step 1: branch, remote, up to date --------------------------------------------------------------------------------

check_branch() {
    local branch upstream url target local_rev target_rev counts
    branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || die "step 1: not inside a git repository"
    [ "$branch" != HEAD ] \
        || die "step 1: detached HEAD; check out $EPIC_BRANCH or a branch containing origin/$EPIC_BRANCH"
    url="$(git remote get-url origin 2>/dev/null)" || die "step 1: no 'origin' remote configured"
    case "$url" in
        *github.com*) die "step 1: origin is the github.com mirror ($url); use the Forgejo clone" ;;
    esac
    if [ -n "${HITL_FORGEJO_HOST:-}" ] && [[ "$url" != *"$HITL_FORGEJO_HOST"* ]]; then
        die "step 1: origin ($url) is not on the Forgejo host $HITL_FORGEJO_HOST"
    fi
    git fetch -q origin || die "step 1: git fetch origin failed"
    git rev-parse -q --verify "origin/$EPIC_BRANCH^{commit}" >/dev/null \
        || die "step 1: origin/$EPIC_BRANCH does not exist on $url"
    if [ "$branch" = "$EPIC_BRANCH" ]; then
        target="origin/$EPIC_BRANCH"
    else
        upstream="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
        target="${upstream:-origin/$branch}"
    fi
    git rev-parse -q --verify "$target^{commit}" >/dev/null \
        || die "step 1: '$branch' has no upstream and $target does not exist (git push -u origin $branch)"
    local_rev="$(git rev-parse HEAD)"
    target_rev="$(git rev-parse "$target^{commit}")"
    if [ "$local_rev" != "$target_rev" ]; then
        counts="$(git rev-list --left-right --count "HEAD...$target")"
        die "step 1: '$branch' is not up to date with $target (${counts%%[[:space:]]*} unpushed," \
            "${counts##*[[:space:]]} unpulled commit(s); git pull / push first)"
    fi
    git merge-base --is-ancestor "origin/$EPIC_BRANCH" HEAD \
        || die "step 1: '$branch' does not contain origin/$EPIC_BRANCH (git merge origin/$EPIC_BRANCH, then push)"
    echo "OK: step 1: $branch from $url, up to date with $target, contains origin/$EPIC_BRANCH"
}

if [ "${1:-}" = "--check-branch-only" ]; then
    if [ $# -ne 1 ]; then
        echo "Usage: $0 --check-branch-only" >&2
        exit 2
    fi
    check_branch
    exit 0
fi
if [ "${1:-}" = "--parse-log" ]; then
    if [ $# -ne 2 ]; then
        echo "Usage: $0 --parse-log <file>" >&2
        exit 2
    fi
    rc=0
    parse_log "$2" || rc=$?
    exit "$rc"
fi
if [ $# -ne 0 ]; then
    echo "Usage: $0 [--parse-log <file> | --check-branch-only]" >&2
    exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

# Step 2: lint and offline tests ------------------------------------------------------------------------------------

run_step() {
    local name="$1"
    shift
    echo "== $name: $*"
    "$@" || die "step 2: '$name' failed ($*)"
}

# Step 3: generated files unchanged ---------------------------------------------------------------------------------

check_art() {
    local changed
    if python3 -c 'import PIL' >/dev/null 2>&1; then
        python3 -I tools/gen_art.py || die "step 3: tools/gen_art.py failed"
    else
        echo "SKIP: art regeneration (Python PIL not installed)"
    fi
    python3 -I tools/gen_move_library.py || die "step 3: tools/gen_move_library.py failed"
    changed="$(git status --porcelain --untracked-files=all)"
    if ! git diff --exit-code --quiet || [ -n "$changed" ]; then
        echo "Changed or untracked files after regeneration:" >&2
        echo "$changed" >&2
        die "step 3: generated files differ from git"
    fi
    echo "OK: step 3: generated files unchanged"
}

# Step 4: deploy and arm the autorun --------------------------------------------------------------------------------

deploy_and_arm() {
    ./deploy.sh || die "step 4: ./deploy.sh failed"
    rm -f "$STORAGE_DIR/$LOG_NAME" "$FALLBACK_DIR/$LOG_NAME"
    mkdir -p "$STORAGE_DIR"
    : > "$STORAGE_DIR/$MARKER_NAME"
    echo "OK: step 4: deployed; autorun marker $STORAGE_DIR/$MARKER_NAME"
}

# Step 5: wait for the in-game regression ---------------------------------------------------------------------------

wait_for_log() {
    local timeout_min="${HITL_TIMEOUT_MIN:-30}" poll="${HITL_POLL_SEC:-5}" deadline file rc
    deadline=$(( $(date +%s) + timeout_min * 60 ))
    echo "Start Project Zomboid with -debug and load any single-player save"
    echo "(waiting up to $timeout_min min for $LOG_NAME in $STORAGE_DIR or $FALLBACK_DIR)"
    while [ "$(date +%s)" -lt "$deadline" ]; do
        for file in "$STORAGE_DIR/$LOG_NAME" "$FALLBACK_DIR/$LOG_NAME"; do
            if [ -f "$file" ] && grep -qx 'REGRESSION DONE' "$file"; then
                echo "Log: $file"
                rc=0
                parse_log "$file" || rc=$?
                [ "$rc" -eq 2 ] && die "step 5: malformed log $file"
                exit "$rc"
            fi
        done
        sleep "$poll"
    done
    die "step 5: timed out after $timeout_min min waiting for 'REGRESSION DONE'"
}

check_branch
run_step lint mise run lint
run_step offline lua5.1 tests/offline.lua
run_step devkit_testall lua5.1 tests/devkit_testall.lua
check_art
deploy_and_arm
wait_for_log

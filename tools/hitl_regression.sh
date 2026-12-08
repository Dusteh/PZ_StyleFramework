#!/usr/bin/env bash
# One command for the full HITL regression pass of the Style Framework (bead gm-9oi.i.3).
#
#   tools/hitl_regression.sh                  the full pass (steps 1-3 below)
#   tools/hitl_regression.sh --parse-log FILE only step 3's parsing of FILE
#                                             (exit 0 pass, 1 fail, 2 malformed/missing)
#
# Runs on whatever is checked out (any branch, any remote name, or a detached HEAD such as
# `git checkout forgejo/bead/<id>`); it does not fetch or inspect remotes/branches.
#
# Steps: (1) the generated art/move library are unchanged; (2) deploy + autorun marker;
# (3) wait for the in-game regression (dev/SF_DevKitRegression.lua) to write its log, then PASS/FAIL.
# Lint and the offline test suites are not run here: they run automatically in the agent environment.
#
# Environment: HITL_TIMEOUT_MIN (default 30) and HITL_POLL_SEC (default 5) for step 3;
# ZOMBOID_DIR (default ~/Zomboid).
set -euo pipefail

LOG_NAME="StyleFrameworkRegression.log"
MARKER_NAME="regression.autorun"
ZOMBOID_DIR="${ZOMBOID_DIR:-$HOME/Zomboid}"
STORAGE_DIR="$ZOMBOID_DIR/mod_storage/StyleFramework"
FALLBACK_DIR="$ZOMBOID_DIR/Lua"

die() {
    echo "HITL REGRESSION: FAIL ($*)" >&2
    exit 1
}

# Step 3's parsing ------------------------------------------------------------------------------------------------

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
    echo "Usage: $0 [--parse-log <file>]" >&2
    exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

# Step 1: generated files unchanged ---------------------------------------------------------------------------------

check_art() {
    local changed
    if python3 -c 'import PIL' >/dev/null 2>&1; then
        python3 -I tools/gen_art.py || die "step 1: tools/gen_art.py failed"
    else
        echo "SKIP: art regeneration (Python PIL not installed)"
    fi
    python3 -I tools/gen_move_library.py || die "step 1: tools/gen_move_library.py failed"
    changed="$(git status --porcelain --untracked-files=all)"
    if ! git diff --exit-code --quiet || [ -n "$changed" ]; then
        echo "Changed or untracked files after regeneration:" >&2
        echo "$changed" >&2
        die "step 1: generated files differ from git"
    fi
    echo "OK: step 1: generated files unchanged"
}

# Step 2: deploy and arm the autorun --------------------------------------------------------------------------------

deploy_and_arm() {
    ./deploy.sh || die "step 2: ./deploy.sh failed"
    rm -f "$STORAGE_DIR/$LOG_NAME" "$FALLBACK_DIR/$LOG_NAME"
    mkdir -p "$STORAGE_DIR" "$FALLBACK_DIR"
    # Both places the Lua side reads (mod storage, and ~/Zomboid/Lua via getFileReader); non-empty, since an
    # emptied ~/Zomboid/Lua marker means already used.
    echo autorun > "$STORAGE_DIR/$MARKER_NAME"
    echo autorun > "$FALLBACK_DIR/$MARKER_NAME"
    echo "OK: step 2: deployed; autorun markers $STORAGE_DIR/$MARKER_NAME and $FALLBACK_DIR/$MARKER_NAME"
    echo "(console.txt shows '[SFTest] autorun marker: found at ...' or '... not found (checked ...)')"
}

# Step 3: wait for the in-game regression ---------------------------------------------------------------------------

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
                [ "$rc" -eq 2 ] && die "step 3: malformed log $file"
                exit "$rc"
            fi
        done
        sleep "$poll"
    done
    die "step 3: timed out after $timeout_min min waiting for 'REGRESSION DONE'"
}

check_art
deploy_and_arm
wait_for_log

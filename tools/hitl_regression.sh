#!/usr/bin/env bash
# One command for the in-game HITL regression pass of the Style Framework (bead gm-9oi.i.3).
#
#   tools/hitl_regression.sh                  deploy, arm autorun, and wait for the in-game pass (steps 1-2)
#   tools/hitl_regression.sh --parse-log FILE only step 2's parsing of FILE
#                                             (exit 0 pass, 1 fail, 2 malformed/missing)
#
# Runs on whatever is checked out (any branch, any remote name, or a detached HEAD such as
# `git checkout forgejo/bead/<id>`); it does not fetch or inspect remotes/branches.
#
# Steps: (1) deploy + autorun marker; (2) wait for the in-game regression
# (dev/SF_DevKitRegression.lua) to write its log, then PASS/FAIL.
# Lint, offline tests, and generated art/move-library checks are not run here: they run
# automatically in the agent environment.
#
# Environment: HITL_TIMEOUT_MIN (default 30) and HITL_POLL_SEC (default 5) for step 2;
# ZOMBOID_DIR (default ~/Zomboid).
set -euo pipefail

LOG_NAME="StyleFrameworkRegression.log"
MARKER_NAME="regression.autorun"
ZOMBOID_DIR="${ZOMBOID_DIR:-$HOME/Zomboid}"
STORAGE_DIR="$ZOMBOID_DIR/mod_storage/StyleFramework"
FALLBACK_DIR="$ZOMBOID_DIR/Lua"
CONSOLE_LOG="$ZOMBOID_DIR/console.txt"

die() {
    echo "HITL REGRESSION: FAIL ($*)" >&2
    exit 1
}

# Step 2's parsing ------------------------------------------------------------------------------------------------

# Strips CR and optional PZ console.txt Lua log prefixes; keeps only the latest REGRESSION START block if present.
normalize_log() {
    local file="$1"
    tr -d '\r' < "$file" \
        | sed -E 's/^LOG[[:space:]]*:[[:space:]]*Lua[[:space:]]+f:[0-9]+>[[:space:]]*//' \
        | awk '
            $0 == "REGRESSION START" { buf = $0 ORS; seen = 1; next }
            seen { buf = buf $0 ORS; next }
            { all = all $0 ORS }
            END { printf "%s", (seen ? buf : all) }
        '
}

# Prints the log's FAIL lines and the verdict; returns 0 pass, 1 fail, 2 malformed.
parse_log() {
    local file="$1" content summary checks failed
    if [ ! -r "$file" ]; then
        echo "HITL REGRESSION: MALFORMED (cannot read $file)" >&2
        return 2
    fi
    content="$(normalize_log "$file")"
    if ! printf '%s\n' "$content" | grep -qx 'REGRESSION DONE'; then
        echo "HITL REGRESSION: MALFORMED (no 'REGRESSION DONE' line in $file)" >&2
        return 2
    fi
    summary="$(printf '%s\n' "$content" | grep -E '^REGRESSION: [0-9]+ checks, [0-9]+ failed$' | tail -n 1 || true)"
    if [ -z "$summary" ]; then
        echo "HITL REGRESSION: MALFORMED (no 'REGRESSION: N checks, F failed' line in $file)" >&2
        return 2
    fi
    [[ "$summary" =~ ^REGRESSION:\ ([0-9]+)\ checks,\ ([0-9]+)\ failed$ ]]
    checks="${BASH_REMATCH[1]}"
    failed="${BASH_REMATCH[2]}"
    printf '%s\n' "$content" | grep -E '^(FAIL |\[SFTest\]   - )' || true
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

# Step 1: deploy and arm the autorun --------------------------------------------------------------------------------

deploy_and_arm() {
    ./deploy.sh || die "step 1: ./deploy.sh failed"
    rm -f "$STORAGE_DIR/$LOG_NAME" "$FALLBACK_DIR/$LOG_NAME"
    mkdir -p "$STORAGE_DIR" "$FALLBACK_DIR"
    # Both places the Lua side reads (mod storage, and ~/Zomboid/Lua via getFileReader); non-empty, since an
    # emptied ~/Zomboid/Lua marker means already used.
    echo autorun > "$STORAGE_DIR/$MARKER_NAME"
    echo autorun > "$FALLBACK_DIR/$MARKER_NAME"
    echo "OK: step 1: deployed; autorun markers $STORAGE_DIR/$MARKER_NAME and $FALLBACK_DIR/$MARKER_NAME"
    echo "(console.txt shows '[SFTest] autorun marker: found at ...' or '... not found (checked ...)')"
}

# Step 2: wait for the in-game regression ---------------------------------------------------------------------------

check_dedicated_logs() {
    local file rc
    for file in "$STORAGE_DIR/$LOG_NAME" "$FALLBACK_DIR/$LOG_NAME"; do
        if [ -f "$file" ] && grep -qE '^REGRESSION DONE[[:space:]]*$' "$file"; then
            echo "Log: $file"
            rc=0
            parse_log "$file" || rc=$?
            [ "$rc" -eq 2 ] && die "step 2: malformed log $file"
            exit "$rc"
        fi
    done
}

wait_for_log() {
    local timeout_min="${HITL_TIMEOUT_MIN:-30}" poll="${HITL_POLL_SEC:-5}" deadline console_start_line cur_lines rc
    deadline=$(( $(date +%s) + timeout_min * 60 ))
    console_start_line=0
    if [ -r "$CONSOLE_LOG" ]; then
        console_start_line="$(wc -l < "$CONSOLE_LOG")"
    fi
    echo "Start Project Zomboid with -debug and load any single-player save"
    echo "(waiting up to $timeout_min min for $LOG_NAME in $STORAGE_DIR or $FALLBACK_DIR; fallback: $CONSOLE_LOG)"
    while [ "$(date +%s)" -lt "$deadline" ]; do
        check_dedicated_logs
        if [ -r "$CONSOLE_LOG" ]; then
            cur_lines="$(wc -l < "$CONSOLE_LOG")"
            if [ "$cur_lines" -lt "$console_start_line" ]; then
                console_start_line=0
            fi
            if tail -n +"$((console_start_line + 1))" "$CONSOLE_LOG" \
                | tr -d '\r' \
                | grep -qE '^(LOG[[:space:]]*:[[:space:]]*Lua[[:space:]]+f:[0-9]+>[[:space:]]*)?REGRESSION DONE$'; then
                sleep 2
                check_dedicated_logs
                echo "Log: $CONSOLE_LOG (fallback; dedicated $LOG_NAME not found in $STORAGE_DIR or $FALLBACK_DIR)"
                rc=0
                parse_log "$CONSOLE_LOG" || rc=$?
                [ "$rc" -eq 2 ] && die "step 2: malformed log $CONSOLE_LOG"
                exit "$rc"
            fi
        fi
        sleep "$poll"
    done
    die "step 2: timed out after $timeout_min min waiting for 'REGRESSION DONE'"
}

deploy_and_arm
wait_for_log

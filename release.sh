#!/usr/bin/env bash
# Builds this repo's Steam Workshop releases (./release.sh [MOD...], ./release.sh --sync-ids): see
# tools/common/release.sh, vendored from pz_modtools.
root="$(cd "$(dirname "$0")" && pwd)"
source "$root/tools/common/release.sh" "$@"

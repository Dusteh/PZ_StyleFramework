#!/usr/bin/env bash
# Builds this repo's Steam Workshop releases (./release.sh [MOD...], ./release.sh --sync-ids): see
# tools/common/release.sh, from pz_modtools (tools/common links there).
root="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$root/tools/common/release.sh" "$@"

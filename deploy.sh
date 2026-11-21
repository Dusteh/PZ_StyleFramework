#!/usr/bin/env bash
# Copies this repo's mods (modtools.conf) into ~/Zomboid/mods for local testing; --release leaves the dev kit out.
# The shared steps are pz_modtools' tools/common/lib.sh (vendored by pz_modtools/sync.py).
root="$(cd "$(dirname "$0")" && pwd)"
source "$root/tools/common/lib.sh" "$@"

for mod in "${MODS[@]}"; do
    clear_copies "$mod"
done

deploy StyleFramework
echo "Deployed to $HOME/Zomboid/mods/StyleFramework"
warn_if_running

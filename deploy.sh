#!/usr/bin/env bash
# Copies this repo's mods (modtools.conf) into ~/Zomboid/mods for local testing; --release leaves the dev kit out.
# The shared steps are pz_modtools' tools/common/lib.sh (vendored by pz_modtools/sync.py).
root="$(cd "$(dirname "$0")" && pwd)"
source "$root/tools/common/lib.sh" "$@"

for mod in "${MODS[@]}"; do
    clear_copies "$mod"
done

deploy StyleFramework
# The dev kit is client Lua: it registers sample styles for the local player.
devkit StyleFramework --side client SF_DevKit.lua SF_DevKitTest.lua
# ...and its AnimSet nodes (the dev katana's moves), which reference the game's own swing and clips.
if [ "$release" = 0 ]; then
    cp -r "$root/dev/AnimSets" "$HOME/Zomboid/mods/StyleFramework/42/media/"
fi
deployed StyleFramework
warn_if_running

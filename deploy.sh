#!/usr/bin/env bash
# Copies this repo's mods (modtools.conf) into ~/Zomboid/mods for local testing; --release leaves the dev kit out.
# The shared steps are pz_modtools' tools/common/lib.sh (vendored by pz_modtools/sync.py).
root="$(cd "$(dirname "$0")" && pwd)"
source "$root/tools/common/lib.sh" "$@"

# The preview companion's ZombieBuddy-style Java (StyleFrameworkPreview/java), built first, against Faded Java
# Loader's ZombieBuddy API (tools/build_java_fjl.sh): no ZombieBuddy jar is needed to build.
"$root/tools/build_java_fjl.sh" >/dev/null || { echo "Not deployed: the Java build failed (see above)." >&2; exit 1; }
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

# The Photon Sword patch. Testing it also needs PhotonSword installed: photon_sword's deploy.sh does that,
# and its PSDevKit.give() hands over an ignited sword.
deploy StyleFrameworkPhotonSword
deployed StyleFrameworkPhotonSword "no dev kit of its own"

# The preview companion (needs ZombieBuddy): dresses the chain editor's preview as the player.
deploy StyleFrameworkPreview
deployed StyleFrameworkPreview "no dev kit of its own"
warn_if_running

#!/usr/bin/env bash
# Copies this repo's mods (modtools.conf) into ~/Zomboid/mods for local testing; --release leaves the dev kit out.
# The shared steps are pz_modtools' tools/common/lib.sh (tools/common links to pz_modtools/common).
root="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$root/tools/common/lib.sh" "$@"

# The preview companion's ZombieBuddy-style Java (StyleFrameworkPreview/java), built first, against Faded Java
# Loader's ZombieBuddy API (tools/build_java_fjl.sh): no ZombieBuddy jar is needed to build.
"$root/tools/build_java_fjl.sh" >/dev/null || { echo "Not deployed: the Java build failed (see above)." >&2; exit 1; }
for mod in "${MODS[@]}"; do
    clear_copies "$mod"
done

deploy StyleFramework
# The dev kit is client Lua: it registers sample styles for the local player. SF_DevKit.lua comes before
# SF_DevKitRuns.lua, which extends its SFDevKit, and SF_DevKitTest.lua before the test files that extend its SFTest
# (the game loads them by name, and each sorts first). SF_DevKitRegression.lua (SFTest.regression) sorts before both
# and looks SFTest/SFDevKit up only when it runs.
devkit StyleFramework --side client SF_DevKit.lua SF_DevKitRegression.lua SF_DevKitRuns.lua SF_DevKitTest.lua SF_DevKitTestCombat.lua SF_DevKitTestWorld.lua
# ...and the NPC probe (shared: it logs and test-blocks each way an NPC mod hurts a player; NPCProbe.run()), its
# runner and its tests (SF_NpcProbeTest.lua requires the runner, which reads the tests only when run).
devkit StyleFramework --side shared SF_NpcProbe.lua SF_NpcProbeRunner.lua SF_NpcProbeTest.lua
# ...and its AnimSet nodes (the dev katana's moves), which reference the game's own swing and clips.
# shellcheck disable=SC2154  # release is set by tools/common/lib.sh
if [ "$release" = 0 ]; then
    cp -r "$root/dev/AnimSets" "$HOME/Zomboid/mods/StyleFramework/42/media/"
fi
deployed StyleFramework

# The preview companion (needs ZombieBuddy): dresses the chain editor's preview as the player.
deploy StyleFrameworkPreview
deployed StyleFrameworkPreview "no dev kit of its own"
warn_if_running

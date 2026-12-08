#!/usr/bin/env bash
# Builds this repo's ZombieBuddy-style Java mods (mod.info names a javaJarFile=) against Faded Java Loader instead of
# ZombieBuddy: FJL runs such mods itself and provides ZombieBuddy's public API (me.zed_0xff.zombie_buddy: Exposer,
# the annotations) from the zombiebuddy-api.jar inside its agent jar. The source is unchanged and keeps calling
# ZombieBuddy's API; only the classpath differs, so no ZombieBuddy.jar is needed to build.
#
# Writes the same jar to the same place as tools/common/build_java.sh (javaJarFile=), after the same advice check.
# Needs a JDK 25 (JAVA25_HOME, or sdkman's 25.0.5.0+8-tem) and FJL installed in the game folder (PZ_GAME: the game's
# projectzomboid folder, if not Steam's usual place). tools/common/build_java.sh stays the shared builder (in
# pz_modtools); this is the repo's own.
set -euo pipefail
jdk="${JAVA25_HOME:-$HOME/.sdkman/candidates/java/25.0.5.0+8-tem}"
export PATH="$jdk/bin:$PATH"
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
game="${PZ_GAME:-$HOME/.local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid}"
agent="$game/FadedJavaLoader/FadedJavaLoader-Agent.jar"
[ -f "$agent" ] || { echo "No Faded Java Loader at $agent (set PZ_GAME)" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# FJL's ZombieBuddy API, as FJL itself loads it.
unzip -q -o "$agent" META-INF/fjl/zombiebuddy-api.jar -d "$work" ||
    { echo "FJL's agent has no META-INF/fjl/zombiebuddy-api.jar (its ZombieBuddy shim)" >&2; exit 1; }
api="$work/META-INF/fjl/zombiebuddy-api.jar"

while read -r kind mod folder _; do
    [ "$kind" = "mod" ] || continue
    dir="$root/${folder:-$mod}"
    src="$dir/java"
    info="$dir/Contents/mods/$mod/42/mod.info"
    [ -d "$src" ] || continue
    jarfile="$(grep -m1 '^javaJarFile=' "$info" | cut -d= -f2- || true)"
    [ -n "$jarfile" ] || continue # an FJL plugin of its own: tools/common/build_java.sh builds those
    build="$work/$mod"
    mkdir -p "$build"
    mapfile -d '' -t java_files < <(find "$src/src" -name '*.java' -print0)
    javac --release 25 -Xlint:all -Xlint:-processing -cp "$game/projectzomboid.jar:$agent:$api" \
        -d "$build" "${java_files[@]}"
    cp -r "$src/resources/." "$build/"
    # On stderr: deploy.sh drops this script's stdout, and a failed check must still say why.
    python3 -I "$root/tools/common/check_advice.py" "$build" | tail -n 20 >&2 || { echo "Not built: $mod" >&2; exit 1; }
    out="$dir/Contents/mods/$mod/42/$jarfile"
    mkdir -p "$(dirname "$out")"
    rm -f "$out"
    (cd "$build" && jar --create --file "$out" .)
    echo "Built ${out#"$root"/} against FJL's ZombieBuddy API"
done < <(sed 's/#.*//' "$root/modtools.conf")

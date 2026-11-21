#!/usr/bin/env bash
# Builds each mod's Java (its Workshop folder's java/: src/ and resources/) against the game's jar. Vendored from
# pz_modtools by sync.py: edit it there, not here.
#
# The loader is the mod's own choice, read from its mod.info:
#   - ZombieBuddy (mod.info names a javaJarFile=): built into that jar against ZombieBuddy.jar, with every warning on,
#     and its advice checked (check_advice.py) before the jar is written.
#   - Faded Java Loader (no javaJarFile=): built into 42/java/MOD-<modversion>.jar against FJL's agent jar (its API
#     and Sponge Mixin).
#
# Needs a JDK 25 (the game's classes are Java 25): JAVA25_HOME, or sdkman's 25.0.5.0+8-tem. PZ_GAME: the game's
# projectzomboid folder, if not Steam's usual place.
set -euo pipefail
jdk="${JAVA25_HOME:-$HOME/.sdkman/candidates/java/25.0.5.0+8-tem}"
export PATH="$jdk/bin:$PATH"
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
game="${PZ_GAME:-$HOME/.local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid}"

build=""
trap '[ -z "$build" ] || rm -rf "$build"' EXIT

while read -r kind mod folder _; do
    [ "$kind" = "mod" ] || continue
    dir="$root/${folder:-$mod}"
    src="$dir/java"
    [ -d "$src" ] || continue
    info="$dir/Contents/mods/$mod/42/mod.info"
    jarfile="$(grep -m1 '^javaJarFile=' "$info" | cut -d= -f2- || true)"
    build="$(mktemp -d)"
    if [ -n "$jarfile" ]; then
        javac --release 25 -Xlint:all -Xlint:-processing -cp "$game/projectzomboid.jar:$game/ZombieBuddy.jar" \
            -d "$build" $(find "$src/src" -name '*.java')
        cp -r "$src/resources/." "$build/"
        # Advice copied into a game class can only reach what's public of ours (check_advice.py says why).
        # On stderr: deploy.sh drops this script's stdout, and a failed check must still say why.
        python3 -I "$here/check_advice.py" "$build" | tail -n 20 >&2 || { echo "Not built: $mod" >&2; exit 1; }
        out="$dir/Contents/mods/$mod/42/$jarfile"
        mkdir -p "$(dirname "$out")"
        rm -f "$out"
    else
        version="$(grep -m1 '^modversion=' "$info" | cut -d= -f2-)"
        javac --release 25 -nowarn -cp "$game/projectzomboid.jar:$game/FadedJavaLoader/FadedJavaLoader-Agent.jar" \
            -d "$build" $(find "$src/src" -name '*.java')
        cp -r "$src/resources/." "$build/"
        mkdir -p "$dir/Contents/mods/$mod/42/java"
        rm -f "$dir/Contents/mods/$mod/42/java/"*.jar
        out="$dir/Contents/mods/$mod/42/java/$mod-$version.jar"
    fi
    (cd "$build" && jar --create --file "$out" .)
    rm -rf "$build"
    build=""
    echo "Built ${out#"$root"/}"
done < <(sed 's/#.*//' "$root/modtools.conf")

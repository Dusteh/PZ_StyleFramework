#!/usr/bin/env bash
# Builds a repo's Steam Workshop releases. Vendored from pz_modtools by sync.py: edit it there, not here. Each repo's
# release.sh runs it:
#
#   ./release.sh [MOD...]     check every mod in modtools.conf (or just the ones named) and build it into releases/
#                             and ~/Zomboid/Workshop/
#   ./release.sh --sync-ids   after uploading, copy each item's new id= back into the repo
#
# Each mod's Workshop folder (workshop.txt, preview.png, Contents/) is checked (check_mods.py --release) and copied
# to releases/<MOD>, then to ~/Zomboid/Workshop/<MOD>, the only place the in-game uploader looks. Only those files
# go: tools/, dev/ (the dev kits), docs/ and the generators never leave the repo. A ZombieBuddy mod (mod.info names a
# javaJarFile=) also ships its Java source beside the jar in 42/src/, with the repo's LICENSE as 42/LICENSE.txt. Set
# WORKSHOP_DIR to build somewhere else, and UPLOAD_DIR to copy somewhere other than ~/Zomboid/Workshop (empty to
# skip the copy).
set -euo pipefail

: "${root:?run this through the release.sh at the top of a mod repo}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$here/lib.sh"
out="${WORKSHOP_DIR:-$root/releases}"
upload="${UPLOAD_DIR-$HOME/Zomboid/Workshop}"
[ "$upload" != "$out" ] || upload=""
errors=0

fail() {
    echo "  ERROR: $*" >&2
    errors=$((errors + 1))
}

# built_id MOD: the id= a build of MOD holds, in releases/ or the upload copy (where the uploader writes it). Fails
# if the two disagree, since only one can be the real item.
built_id() {
    local mod="$1" id upload_id
    id="$(item_id "$out/$mod/workshop.txt")"
    [ -n "$upload" ] || { echo "$id"; return 0; }
    upload_id="$(item_id "$upload/$mod/workshop.txt")"
    if [ -n "$id" ] && [ -n "$upload_id" ] && [ "$id" != "$upload_id" ]; then
        echo "  ERROR: $mod has id=$id in $out but id=$upload_id in $upload; fix one by hand" >&2
        return 1
    fi
    echo "${id:-$upload_id}"
}

# --sync-ids: the uploader writes the new item's id= into the uploaded workshop.txt. Keep it in the repo, so the next
# upload updates that item instead of creating another.
if [ "${1:-}" = "--sync-ids" ]; then
    for mod in "${MODS[@]}"; do
        id="$(built_id "$mod")" || { errors=$((errors + 1)); continue; }
        txt="$(mod_dir "$mod")/workshop.txt"
        repo_id="$(item_id "$txt")"
        if [ -z "$id" ]; then
            echo "$mod: not uploaded yet (no id= in its built workshop.txt)"
        elif [ "$id" = "$repo_id" ]; then
            echo "$mod: id=$id (already in the repo)"
        elif [ -n "$repo_id" ]; then
            fail "$mod: the build has id=$id but the repo has id=$repo_id; fix one by hand"
        else
            sed -i "s/^version=\(.*\)$/version=\1\nid=$id/" "$txt"
            echo "$mod: id=$id written to ${txt#"$root"/}"
        fi
    done
    [ "$errors" -eq 0 ] || exit 1
    echo "Commit the workshop.txt changes."
    exit 0
fi

mods=("$@")
if [ "${#mods[@]}" -eq 0 ]; then
    mods=("${MODS[@]}")
fi

if [ -n "$(git -C "$root" status --porcelain 2>/dev/null)" ]; then
    echo "WARNING: uncommitted changes; the release won't match a commit." >&2
fi

# Java mods ship their jar, built fresh.
"$here/build_java.sh" >/dev/null
python3 -I "$here/check_mods.py" --release "${mods[@]}" || { echo "Nothing built." >&2; exit 1; }

for mod in "${mods[@]}"; do
    dir="$(mod_dir "$mod")"
    dest="$out/$mod"
    # An id= in releases/ or the upload copy that the repo doesn't have yet (uploaded, not synced) is kept, so the
    # next upload updates that item instead of creating a duplicate.
    kept_id="$(built_id "$mod")" || exit 1
    mkdir -p "$dest/Contents"
    rsync -a --delete --exclude='.gitkeep' "$dir/Contents/" "$dest/Contents/"
    cp "$dir/preview.png" "$dest/preview.png"
    cp "$dir/workshop.txt" "$dest/workshop.txt"
    info="$dir/Contents/mods/$mod/42/mod.info"
    if [ -d "$dir/java" ] && grep -q '^javaJarFile=' "$info"; then
        rsync -a "$dir/java/src/" "$dir/java/resources/" "$dest/Contents/mods/$mod/42/src/"
        cp "$root/LICENSE" "$dest/Contents/mods/$mod/42/LICENSE.txt"
    fi
    if [ -n "$kept_id" ] && [ -z "$(item_id "$dir/workshop.txt")" ]; then
        sed -i "s/^version=\(.*\)$/version=\1\nid=$kept_id/" "$dest/workshop.txt"
        echo "NOTE: $mod keeps id=$kept_id; run ./release.sh --sync-ids" >&2
    fi
    where="$dest"
    if [ -n "$upload" ]; then
        mkdir -p "$upload/$mod"
        rsync -a --delete "$dest/" "$upload/$mod/"
        where="$where and $upload/$mod"
    fi
    version="$(grep -m1 '^modversion=' "$info" | cut -d= -f2-)"
    id="$(item_id "$dest/workshop.txt")"
    if [ -n "$id" ]; then
        echo "Built $mod $version to $where (updates Workshop item $id)"
    else
        echo "Built $mod $version to $where (new Workshop item)"
    fi
done
echo "Upload each mod from the game's Workshop menu. Then run ./release.sh --sync-ids."

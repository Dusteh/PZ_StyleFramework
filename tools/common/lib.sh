# Shared shell functions for a mod repo's deploy.sh (and release.sh). Vendored from pz_modtools into each repo's
# tools/common/ by pz_modtools/sync.py: edit it there, not here.
#
#   root="$(cd "$(dirname "$0")" && pwd)"
#   source "$root/tools/common/lib.sh" "$@"
#
# Reads the repo's modtools.conf (lines "mod ID [FOLDER]": FOLDER is the mod's Workshop folder, the one holding
# workshop.txt, preview.png and Contents/, relative to the repo; default ID). Sets release=1 when run with --release.
set -euo pipefail

: "${root:?set root to the repo folder before sourcing lib.sh}"

release=0
if [ "${1:-}" = "--release" ]; then
    release=1
fi

# The repo's mods, in modtools.conf's order, and each one's Workshop folder.
MODS=()
declare -A MOD_DIR=()
while read -r kind id folder _; do
    [ "$kind" = "mod" ] || continue
    MODS+=("$id")
    MOD_DIR[$id]="$root/${folder:-$id}"
done < <(sed 's/#.*//' "$root/modtools.conf")

# mod_dir MOD: MOD's Workshop folder.
mod_dir() {
    [ -n "${MOD_DIR[$1]:-}" ] || { echo "ERROR: $1 isn't in modtools.conf" >&2; exit 1; }
    echo "${MOD_DIR[$1]}"
}

# The game also loads mods from ~/Zomboid/Workshop/*/Contents/mods (upload copies) and from Steam's downloads of
# subscribed items, and with two copies of one mod id it may load the stale one (clear_copies).
workshop="$HOME/Zomboid/Workshop"
steam_content=""
for dir in "$HOME/.local/share/Steam" "$HOME/.steam/steam"; do
    if [ -d "$dir/steamapps/workshop/content/108600" ]; then
        steam_content="$dir/steamapps/workshop/content/108600"
        break
    fi
done

# The id= line of a workshop.txt, if it has one.
item_id() {
    [ -f "$1" ] && grep -m1 '^id=' "$1" | cut -d= -f2- || true
}

# clear_copies MOD: deletes MOD's upload copy (~/Zomboid/Workshop/MOD; ./release.sh builds a fresh one) and Steam's
# download of its Workshop item (the id= in its workshop.txt). An upload copy whose id= the repo lacks is the only
# record of that item, so it stops the deploy instead. Steam downloads a subscribed item again when it updates or the
# game is verified; unsubscribe to keep it gone.
clear_copies() {
    local mod="$1" repo_id upload_id item
    repo_id="$(item_id "$(mod_dir "$mod")/workshop.txt")"
    if [ -d "$workshop/$mod" ]; then
        upload_id="$(item_id "$workshop/$mod/workshop.txt")"
        if [ -n "$upload_id" ] && [ "$upload_id" != "$repo_id" ]; then
            echo "ERROR: $workshop/$mod has id=$upload_id, which $mod's workshop.txt lacks; record it" \
                "(./release.sh --sync-ids), then re-run" >&2
            exit 1
        fi
        rm -rf "$workshop/$mod"
        echo "Removed the upload copy $workshop/$mod"
    fi
    [ -n "$steam_content" ] && [ -n "$repo_id" ] || return 0
    item="$steam_content/$repo_id"
    [ -d "$item" ] || return 0
    if [ "$(ls -A "$item/mods" 2>/dev/null)" != "$mod" ]; then
        echo "WARNING: Steam item $repo_id ($item) doesn't hold just $mod; left alone" >&2
        return 0
    fi
    rm -rf "$item"
    echo "Removed Steam's download of item $repo_id ($item)"
}

# build_java: builds every mod's Java (tools/common/build_java.sh). Its stdout (what it built) is dropped; errors and
# failed checks come on stderr. A failed build stops the deploy before anything is copied, so the old jar is never
# deployed as if it were new. ZombieBuddy and FJL load Java mods when the game starts, so a changed jar needs a restart.
build_java() {
    "$root/tools/common/build_java.sh" >/dev/null || { echo "Not deployed: the Java build failed (see above)." >&2; exit 1; }
}

# deploy MOD: copies MOD's Contents/mods/MOD to ~/Zomboid/mods/MOD. PZ mangles script paths when the mod folder is a
# symlink, so this copies instead of linking.
deploy() {
    local dest="$HOME/Zomboid/mods/$1"
    # Replace a leftover symlink from earlier setups with a real directory.
    if [ -L "$dest" ]; then
        rm "$dest"
    fi
    mkdir -p "$dest"
    rsync -a --delete --exclude='.gitkeep' "$(mod_dir "$1")/Contents/mods/$1/" "$dest/"
}

# devkit MOD [--side SIDE] FILE...: copies each dev/FILE (a glob, such as '*.lua', is expanded in dev/) into the
# deployed MOD's Lua (media/lua/SIDE/MOD, SIDE server unless given), unless --release.
devkit() {
    local mod="$1" side=server pattern file
    shift
    if [ "${1:-}" = "--side" ]; then
        side="$2"
        shift 2
    fi
    [ "$release" = 0 ] || return 0
    local into="$HOME/Zomboid/mods/$mod/42/media/lua/$side/$mod"
    mkdir -p "$into"
    for pattern in "$@"; do
        for file in "$root"/dev/$pattern; do
            [ -e "$file" ] || { echo "ERROR: no dev/$pattern" >&2; exit 1; }
            cp "$file" "$into/"
        done
    done
}

# deployed MOD [WHAT]: reports MOD deployed, "(with WHAT)" unless --release (WHAT: what was added, default dev kit).
deployed() {
    if [ "$release" = 1 ]; then
        echo "Deployed to $HOME/Zomboid/mods/$1"
    else
        echo "Deployed to $HOME/Zomboid/mods/$1 (with ${2:-dev kit})"
    fi
}

# warn_if_running: the game reads mods when it starts. Matches the game binary itself; the launcher script's name also
# turns up in shells that merely mention it. The pattern can't match its own text, so the shell running this doesn't
# count.
warn_if_running() {
    if pgrep -f '(^|/)ProjectZomboid64( |$)' >/dev/null 2>&1; then
        echo "WARNING: the game is running; quit and relaunch it to load these changes." >&2
    fi
}

# Shared conventions for our Project Zomboid mods

Instructions for any coding agent (or person) working in these repos. Several agents often work here at the same
time, so follow these rather than your own defaults: the point is that the work comes out the same whoever does it.

This file is vendored from pz_modtools into every mod repo's `tools/common/AGENTS.md` by `sync.py`: change it in
pz_modtools, never in a repo's copy. Each repo's own `AGENTS.md` adds what's particular to it; where they disagree,
the repo's file wins.

## Working together

- Commit only when asked. Each mod repo is its own git repo (`geospatial/tile_topology`, `photon_sword`, ...); the
  parent `game_mods` folder is never committed to. Stay on the branch that's checked out.
- Expect others' uncommitted work in the tree. Don't revert, reformat or tidy files you weren't asked to touch, and
  don't fold someone else's changes into your commit: keep a commit to one subject.
- Don't deploy a repo you didn't change: `deploy.sh` overwrites the installed mod with whatever the working tree
  holds, someone's half-done work included.
- Ask before anything outward-facing: uploading to the Workshop, pushing, publishing.
- When unsure what the game does, read its code rather than guess: decompile the class from `projectzomboid.jar`
  (the game is at `~/.local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid`), and read its Lua and
  scripts under `media/`. Say what you found and where.
- Report results as they are: a failing check, a step skipped, something you couldn't confirm.

## Layout (Build 42)

```
<Mod>/                          the Workshop folder (modtools.conf says where: usually <Mod>/, sometimes the repo root)
├── workshop.txt                the Workshop page
├── preview.png                 exactly 256x256 (the uploader refuses any other size), at most 1,024,000 bytes
├── java/                       a Java mod's src/ and resources/
└── Contents/mods/<Mod>/
    ├── common/                 required by B42, even if empty (.gitkeep); animations go in common/media/anims_X
    └── 42/
        ├── mod.info
        ├── poster.png          256x256
        ├── icon.png
        └── media/lua/{client,server,shared}/<Mod>/<Prefix>_<Name>.lua
```

- `dev/`: dev kits and in-game tests (`<Prefix>_DevKit.lua`, `<Prefix>_DevKitTest.lua`). `deploy.sh` copies them
  into the installed mod; they never ship.
- `tools/`: generators (art, animations, tiles) and checks. What they generate is committed, and a generator must
  reproduce the committed files exactly: regenerate and compare before and after changing one.
- `releases/`: built by `release.sh`, ignored by git.

## mod.info

`name`, `id` (= the folder name), `description`, `author`, `modversion`, `versionMin=42.22.0`, `poster=poster.png`,
`icon=icon.png`; then as needed `require=` and `loadModAfter=` (`\ModId`, comma separated), `pack=` and `tiledef=`
for tiles, `javaJarFile=` for a ZombieBuddy mod. Copy the author and credit wording from a sibling mod's `mod.info`.

A `tiledef=` number must be unique among every mod a player might load: pick a random one between 1000 and 8150
that nothing installed uses (`check_mods.py` warns on clashes). Never change it once released: saves store tiles by
sprite ids built from it.

## workshop.txt

- `version=1`; `id=` once uploaded (written back by `./release.sh --sync-ids`, never `id=0`); `title=`;
  `description=` lines; `tags=Build 42;...`; `visibility=`.
- The page: `[h1]Title[/h1]`, what it does for a player, `[h2]` sections (features, options, known limits,
  multiplayer), requirements ("Build 42.22 or later"), license (MIT), the credit line the other pages carry, and the
  thanks to The Indie Stone with their terms link. Follow a sibling page's shape.
- No change log. At most 8000 bytes (`check_mods.py` counts it the way Steam does).
- Multiplayer we haven't tested is "Prepared for multiplayer but [b]untested[/b]".

## Lua

- Every file sits in a folder named for its mod; never replace a vanilla file's path.
- Globals carry the mod's prefix (`TT`, `TTA`, `TTH`, `PS`, `ZDA`, ...); everything else is `local`. Timed actions
  are global classes by necessity.
- `client/` for UI, input and the local player; `server/` for world changes and loot, with no client-only calls;
  `shared/` for both. World edits made in Lua are sent to clients (`transmit*`).
- Wrapping the game's or another mod's function: check it exists (print a "not found; not patched" line if not),
  keep the original, pass every argument and return value through, and re-raise errors. Install patches on
  `OnGameStart` (and `OnServerStarted`) so the target has loaded.
- Per-frame handlers (`OnTick`, `OnPlayerUpdate`, `OnZombieUpdate`) return early, throttle, or loop only over the
  few characters involved.
- Debug output goes through a trace switch (Tile Topology's `TileTopology.trace`) or the dev kit. Only one-off load
  messages and real failures print unconditionally.
- Player-facing text uses `getText` with keys in `media/lua/shared/Translate/EN/*.json`.
- Settings a player tunes are sandbox options (`media/sandbox-options.txt`) or mod options (`PZAPI.ModOptions`).

## Java

- ZombieBuddy mods (`javaJarFile=` in mod.info): `@Patch` advice is inlined into the game's classes, so everything
  of ours that advice touches must be public (`check_advice.py` refuses to build otherwise), and only the game's
  public methods can be hooked.
- Faded Java Loader plugins (the Echoes of Humanity patches) use mixins and build to `42/java/<Mod>-<version>.jar`.
- `tools/common/build_java.sh` builds both (JDK 25: `JAVA25_HOME`). Jars aren't committed. The game loads Java at
  startup: a changed jar needs a restart.

## Art

- Each repo's `tools/gen_art.py` draws its own emblem and writes the three images through `pzart` (titled preview,
  poster, icon). The Tile Topology family uses `tools/common/tile_topology_art.py`.
- Draw our own art: no other mod's or company's logo, art or branding. No "placeholder" labels on shipped images.

## Animations

- Clips are `.x` text files built by Python tools on `tools/common/pzanim` (reading clips, rotations and quaternion
  keys, two-bone IK, AnimationSets written in the game's S, R, T key order). Nothing is copied from the game's own
  clips.
- After changing a tool, regenerate every clip and compare with the committed ones (identical, or the same keys
  within 1e-6).

## Behavior rules

- Water on terrain acts exactly like vanilla water (not walkable, nothing extra), so water mods keep working.
- Mods in a family stay optional where they can: a mod that works without another degrades to the game's own
  behavior rather than failing.

## Checking a change

- `luac5.1 -p` on changed Lua; `python3 tools/common/check_mods.py` (uploader and loader rules, translation keys,
  requires, tiledefs); the repo's own tests (see its AGENTS.md).
- `./deploy.sh` installs it (`--release`: without dev files); then it's tested in game with `-debug`, the log in
  `~/Zomboid/console.txt`. The game reads mods at startup, so relaunch after deploying.
- Run Python tools with `python3 -I` unless they import their neighbours.

## Releasing

Bump `modversion=`; `./release.sh [MOD...]` checks and builds into `releases/` and `~/Zomboid/Workshop/`; the user
uploads from the game's Workshop menu; then `./release.sh --sync-ids` and commit the `workshop.txt` ids.

## Writing

- Comments say why, in plain sentences. READMEs document each file, the dev kit commands and how to test: keep
  them current with the code, in the same change.
- Commit messages: a short summary line, then what changed and why. Add your tool's usual attribution trailer.
- Keep the credit lines the mods already carry; don't remove or reword another contributor's.

## Shared tooling

`tools/common/` is vendored from pz_modtools (`/home/dustin/projects/pz_modtools`). Never edit it in a repo:
change it in pz_modtools, run `python3 sync.py` there (`--check` reports drift), and commit pz_modtools and the
synced repos.

#!/usr/bin/env python3
"""Checks a repo's mods against the game uploader's and loader's rules and our own conventions. Vendored from
pz_modtools by sync.py: edit it there, not here.

    python3 tools/common/check_mods.py [--release] [MOD...]

Every mod in the repo's modtools.conf, or just the ones named. Errors stop a release (release.sh runs this with
--release); warnings are worth a look. Exits 1 on any error.

  - workshop.txt: there, titled, no id=0 (the uploader takes it for a real item), description within Steam's 8000.
  - preview.png: a 256x256 PNG of at most 1,024,000 bytes (the uploader's UI_WorkshopError_Preview* rules).
  - Contents/ holds only mods/MOD, with 42/ and common/ (Build 42 needs both, common/ even empty).
  - mod.info: id= matches, name= and modversion= set, versionMin= set; its poster= and icon= exist.
  - Nothing generative or dev-only ships (Python, Blender files, dev kits, dotfiles).
  - Every Lua file compiles (luac5.1, if installed) and every JSON file parses.
  - Every getText key is in the mod's translations, the game's, or a required mod's; every require resolves.
  - Its tiledef= number isn't another installed mod's.
  - With --release: Java mods have their jar.
"""
import argparse
import glob
import json
import os
import re
import shutil
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
GAME = os.environ.get("PZ_GAME", os.path.expanduser("~/.local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid"))
STEAM = os.path.expanduser("~/.local/share/Steam/steamapps/workshop/content/108600")
LOCAL = os.path.expanduser("~/Zomboid/mods")
STRAY = re.compile(r"(\.py|\.pyc|\.blend\d?)$|^__pycache__$|DevKit")


class Report:
    def __init__(self):
        self.errors = self.warnings = 0

    def error(self, msg):
        print("  ERROR: " + msg, file=sys.stderr)
        self.errors += 1

    def warn(self, msg):
        print("  WARNING: " + msg, file=sys.stderr)
        self.warnings += 1


def read_conf(root):
    mods = []
    for line in open(os.path.join(root, "modtools.conf")):
        parts = line.split("#", 1)[0].split()
        if len(parts) >= 2 and parts[0] == "mod":
            mods.append((parts[1], os.path.join(root, parts[2] if len(parts) > 2 else parts[1])))
    return mods


def info_fields(path):
    """mod.info's key=value lines; repeated keys (description) keep the first."""
    fields = {}
    for line in open(path, encoding="utf-8", errors="replace"):
        if "=" in line:
            key, value = line.rstrip("\n").split("=", 1)
            fields.setdefault(key.strip(), value.strip())
    return fields


def installed_mods():
    """{mod id: its version folder (42 or common's parent)} for every mod installed: Steam's, ~/Zomboid/mods."""
    out = {}
    for info in glob.glob(STEAM + "/*/mods/*/42*/mod.info") + glob.glob(LOCAL + "/*/42*/mod.info"):
        mid = info_fields(info).get("id")
        if mid:
            out.setdefault(mid, os.path.dirname(os.path.dirname(info)))
    return out


def lua_names(base):
    """Lua module names (paths under client/server/shared, no extension) of a mod folder's 42 and common media."""
    names = set()
    for media in glob.glob(base + "/42*/media/lua") + glob.glob(base + "/common/media/lua"):
        for f in glob.glob(media + "/*/**/*.lua", recursive=True):
            names.add(os.path.relpath(f, media).split("/", 1)[1][:-4])
    return names


def translation_keys(base):
    keys = set()
    for t in glob.glob(base + "/**/Translate/EN/*.json", recursive=True):
        try:
            keys |= set(json.load(open(t, encoding="utf-8")).keys())
        except (ValueError, OSError):
            pass
    return keys


def check_png(rep, path):
    if not os.path.isfile(path):
        return rep.error(f"{path} is missing")
    head = open(path, "rb").read(24)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        return rep.error(f"{path} isn't a PNG")
    w, h = struct.unpack(">II", head[16:24])
    if (w, h) != (256, 256):
        rep.error(f"{path} is {w}x{h}; the uploader takes 256x256")
    if os.path.getsize(path) > 1024000:
        rep.error(f"{path} is over 1,024,000 bytes")


def check_workshop(rep, mod, folder):
    txt = os.path.join(folder, "workshop.txt")
    if not os.path.isfile(txt):
        return rep.error(f"{mod}'s workshop.txt is missing")
    lines = open(txt, encoding="utf-8").read().splitlines()
    if not any(l.startswith("title=") for l in lines):
        rep.error(f"{mod}'s workshop.txt has no title=")
    if "id=0" in lines:
        rep.error(f"{mod}'s workshop.txt has id=0, which the uploader takes for a real item; delete the line")
    # Steam's limit is 8000 (k_cchPublishedDocumentDescriptionMax); counted the strict way, UTF-8 bytes with CRLF.
    desc = [l[len("description="):] for l in lines if l.startswith("description=")]
    size = len("".join(d + "\r\n" for d in desc).encode())
    if size > 8000:
        rep.error(f"{mod}'s workshop.txt description is {size} bytes; Steam's limit is 8000")
    elif size > 7000:
        rep.warn(f"{mod}'s workshop.txt description is {size} bytes, close to Steam's 8000")


def check_mod(rep, mod, folder, release, game_keys, game_lua, installed):
    print(f"Checking {mod}")
    contents = os.path.join(folder, "Contents")
    moddir = os.path.join(contents, "mods", mod)
    v42 = os.path.join(moddir, "42")
    if not os.path.isdir(contents):
        return rep.error(f"{mod} has no Contents/ in {os.path.relpath(folder, ROOT)}")
    check_png(rep, os.path.join(folder, "preview.png"))

    if sorted(os.listdir(contents)) != ["mods"]:
        rep.error(f"{mod}'s Contents/ must hold only mods/")
    if sorted(os.listdir(os.path.join(contents, "mods"))) != [mod]:
        rep.error(f"{mod}'s Contents/mods/ must hold only {mod}/")
    if not os.path.isdir(v42):
        return rep.error(f"{mod} has no 42/ folder")
    if not os.path.isdir(os.path.join(moddir, "common")):
        rep.error(f"{mod} has no common/ folder (Build 42 needs it, even empty)")

    info_path = os.path.join(v42, "mod.info")
    if not os.path.isfile(info_path):
        return rep.error(f"{mod} has no 42/mod.info")
    info = info_fields(info_path)
    if info.get("id") != mod:
        rep.error(f"{mod}'s mod.info id= is {info.get('id')!r}")
    for key in ("name", "modversion"):
        if not info.get(key):
            rep.error(f"{mod}'s mod.info has no {key}=")
    if not info.get("versionMin"):
        rep.warn(f"{mod}'s mod.info has no versionMin=")
    for key in ("poster", "icon"):
        if not info.get(key):
            rep.warn(f"{mod}'s mod.info names no {key}=")
        elif not os.path.isfile(os.path.join(v42, info[key])):
            rep.error(f"{mod}'s mod.info {key}={info[key]} is missing")
    check_workshop(rep, mod, folder)

    stray = [os.path.relpath(os.path.join(d, n), folder) for d, dirs, files in os.walk(contents) for n in dirs + files
             if STRAY.search(n) or (n.startswith(".") and n != ".gitkeep")]
    if stray:
        rep.error(f"{mod} ships files that belong outside the mod: {', '.join(stray)}")

    luac = shutil.which("luac5.1") or shutil.which("luac")
    lua_files = glob.glob(moddir + "/**/*.lua", recursive=True)
    for f in lua_files:
        if luac and subprocess.run([luac, "-p", f], capture_output=True).returncode:
            rep.error(f"Lua syntax: {os.path.relpath(f, ROOT)}")
    if lua_files and not luac:
        rep.warn("no luac5.1: Lua syntax not checked")
    for f in glob.glob(moddir + "/**/*.json", recursive=True):
        try:
            json.load(open(f, encoding="utf-8"))
        except ValueError as e:
            rep.error(f"JSON syntax: {os.path.relpath(f, ROOT)}: {e}")

    # What this mod can see: its own, the game's, and its requirements'.
    keys, names = translation_keys(moddir) | game_keys, lua_names(moddir) | game_lua
    for req in re.findall(r"[^,\\\s]+", info.get("require", "")):
        if req in installed:
            keys |= translation_keys(installed[req])
            names |= lua_names(installed[req])
        else:
            rep.warn(f"{mod} requires {req}, which isn't installed here: its keys and modules aren't checked")
    for f in lua_files:
        text = open(f, encoding="utf-8", errors="replace").read()
        rel = os.path.relpath(f, moddir)
        for key, joined in sorted(set(re.findall(r'getText(?:OrNull)?\(\s*"([^"]+)"\s*(\.\.)?', text))):
            # A key built at run time ("Prefix_" .. name) needs one key with that prefix.
            if not (any(k.startswith(key) for k in keys) if joined else key in keys):
                rep.warn(f"{rel}: no translation for {key}{'...' if joined else ''}")
        for name in sorted(set(re.findall(r'^\s*require\s*\(?\s*["\']([^"\']+)["\']', text, re.M))):
            if name.replace(".", "/") not in names:
                rep.warn(f"{rel}: require \"{name}\" isn't in the mod, the game or a required mod")

    if release:
        jar = info.get("javaJarFile")
        if os.path.isdir(os.path.join(folder, "java")):
            if jar and not os.path.isfile(os.path.join(v42, jar)):
                rep.error(f"{mod} has java/ but no built jar at 42/{jar}")
            elif not jar and not glob.glob(v42 + "/java/*.jar"):
                rep.error(f"{mod} has java/ but no built jar in 42/java/")
    return info


def tiledefs(info_path):
    return [int(n) for n in re.findall(r"^tiledef\s*=\s*\S+\s+(\d+)", open(info_path, errors="replace").read(), re.M)]


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--release", action="store_true", help="also the checks a release needs")
    parser.add_argument("mods", nargs="*", help="mod ids (default: every mod in modtools.conf)")
    args = parser.parse_args()
    rep = Report()
    conf = read_conf(ROOT)
    wanted = args.mods or [m for m, _ in conf]
    known = dict(conf)
    game_keys = translation_keys(os.path.join(GAME, "media", "lua", "shared"))
    game_lua = {os.path.relpath(f, GAME + "/media/lua").split("/", 1)[1][:-4]
                for f in glob.glob(GAME + "/media/lua/*/**/*.lua", recursive=True)}
    installed = installed_mods()
    others = {}  # tiledef number -> installed mod ids
    for mid, base in installed.items():
        for info in glob.glob(base + "/42*/mod.info"):
            for n in tiledefs(info):
                others.setdefault(n, set()).add(mid)
    for mod in wanted:
        if mod not in known:
            rep.error(f"no mod named {mod} in modtools.conf")
            continue
        info = check_mod(rep, mod, known[mod], args.release, game_keys, game_lua, installed)
        path = os.path.join(known[mod], "Contents", "mods", mod, "42", "mod.info")
        for n in tiledefs(path) if info else []:
            clash = others.get(n, set()) - {mod}
            if clash:
                rep.warn(f"{mod}'s tiledef number {n} is also {', '.join(sorted(clash))}'s")
    print(f"{rep.errors} error(s), {rep.warnings} warning(s)", file=sys.stderr)
    sys.exit(1 if rep.errors else 0)


if __name__ == "__main__":
    main()

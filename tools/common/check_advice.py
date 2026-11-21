#!/usr/bin/env python3
"""Checks that ZombieBuddy advice only reaches public classes and members of ours.

ZombieBuddy copies an advice method's body (@Patch.OnEnter / @Patch.OnExit) into the game method it patches whenever
that game class is already loaded when patched ("retransformed" in the log): PZ Optimization's own versions of
classes (IsoWorld, IsoGridSquare's neighbours, ...) load first, and so do others. The copied body runs as the game's
class, which sees only what's public in our package; a package-private class or member there is an
IllegalAccessError the first time the patch runs. Advice that calls a public helper is fine: the helper runs in our
package. A lambda or method reference in advice is a call too (to a lambda's private method). Usage:
check_advice.py CLASSES_DIR (the compiled classes); exits 1 on a problem.
"""
import glob
import os
import re
import subprocess
import sys

ADVICE = ("zombie_buddy.Patch$OnEnter", "zombie_buddy.Patch$OnExit")
cache = {}


def javap(cls):
    return subprocess.run(["javap", "-v", "-p", cls + ".class"], capture_output=True, text=True, check=True).stdout


def access(cls):
    """Whether the class is public (a nested class by its InnerClasses entry), and its members' publicness."""
    if cls not in cache:
        out = javap(cls)
        public = "ACC_PUBLIC" in re.search(r"^  flags: \([^)]*\) ?(.*)$", out, re.M).group(1)
        for m in re.finditer(r"^\s+(public |private |protected )?[\w ]*#\d+(?:= #\d+ of #\d+)?;\s+// (?:\w+=)?class (\S+)",
                             out, re.M):
            if m.group(2) == cls:
                public = m.group(1) == "public "
        members = {}
        for m in re.finditer(r"^  ([^\n]*?);\n    descriptor: (\S+)\n    flags: \([^)]*\) ?([^\n]*)", out, re.M):
            decl = m.group(1)
            name = re.search(r"([\w$]+)\(", decl).group(1) if "(" in decl else decl.split()[-1]
            members[(name, m.group(2))] = "ACC_PUBLIC" in m.group(3)
        cache[cls] = (public, members, out)
    return cache[cls]


def bootstrap(out, index):
    """The text of the class's bootstrap method entry index (javap -v's BootstrapMethods section)."""
    section = out.split("\nBootstrapMethods:\n", 1)[-1]
    m = re.search(r"^  %d: (.*?)(?=^  \d+: |^\S|\Z)" % index, section, re.M | re.S)
    if not m:
        return ""
    # Constant pool references in it, resolved to their text.
    pool = dict(re.findall(r"^\s+#(\d+) = MethodHandle\s+\S+\s+// (.*)$", out, re.M))
    return "\n".join(pool.get(n, "") for n in re.findall(r"#(\d+)", m.group(1)))


def main(root):
    os.chdir(root)
    own = {p[:-6].split("/")[0] for p in glob.glob("*/**/*.class", recursive=True)}
    problems, checked = set(), 0
    for path in glob.glob("**/*.class", recursive=True):
        cls = path[:-6]
        _, _, out = access(cls)
        for m in re.finditer(r"\n  (public[^\n]*\);)\n    descriptor:[^\n]*\n    flags:[^\n]*\n    Code:\n(.*?)(?=\n  \S|\n\})",
                             out, re.S):
            body = m.group(2)
            if not any(a in body for a in ADVICE):
                continue
            checked += 1
            code = body.split("RuntimeVisible")[0]
            # A lambda or method reference: invokedynamic, whose bootstrap names the method it really calls (a
            # lambda's is a private method of the advice's class).
            for r in re.finditer(r"// InvokeDynamic #(\d+):", code):
                for t in re.finditer(r"REF_\w+ ([\w/$]+)\.([\w$<>]+):(\S+)", bootstrap(out, int(r.group(1)))):
                    code += f"\n// Method {t.group(1)}.{t.group(2)}:{t.group(3)}"
            for r in re.finditer(r"// (?:Method|Field|InterfaceMethod|class) ([\w/$]+)(?:\.([\w$<>]+):(\S+))?", code):
                owner, name, desc = r.groups()
                if owner.split("/")[0] not in own:
                    continue
                public, members, _ = access(owner)
                where = cls.replace("/", ".")
                if not public:
                    problems.add(f"{where}: reaches {owner.replace('/', '.')}, which isn't public")
                if name and name != "<init>" and members.get((name, desc)) is False:
                    problems.add(f"{where}: reaches {owner.replace('/', '.')}.{name}, which isn't public")
    for p in sorted(problems):
        print("advice: " + p)
    print(f"advice: {checked} methods checked, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))

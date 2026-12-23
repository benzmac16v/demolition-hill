#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes the one-line files that bring outside sources into the Unreal module.

Unreal's build tool only compiles files inside a module's folder. Rather than
copy native/core, unreal/Sim and Jolt in there, each of their sources gets a
small file that includes it. Run this after adding or removing a source file;
with --check it only says whether that's needed (exit code 1).
"""

import argparse
import sys
from pathlib import Path

UNREAL = Path(__file__).resolve().parent.parent
SHIMS = UNREAL / "Source" / "DemoHill" / "Private" / "Native"
JOLT = UNREAL / "ThirdParty" / "JoltPhysics"
# The parts of Jolt the game doesn't use and Unreal can't build.
JOLT_SKIPPED = {"Compute", "Renderer", "Shaders"}
HEADER = "// SPDX-License-Identifier: GPL-3.0-or-later\n// Written by unreal/Scripts/make-shims.py.\n"


def sources(root: Path) -> list[Path]:
    return sorted(p.relative_to(root) for p in root.rglob("*.cpp"))


def wanted() -> dict[str, str]:
    """File name -> contents. Unreal wants file names unique in a module."""
    shims = {}
    for prefix, root in (("Core", UNREAL.parent / "native" / "core" / "src"), ("Sim", UNREAL / "Sim" / "src")):
        base = "../../../../../native/core/src" if prefix == "Core" else "../../../../Sim/src"
        for path in sources(root):
            name = "_".join((prefix, *path.with_suffix("").parts)) + ".cpp"
            shims[name] = f'{HEADER}#include "{base}/{path.as_posix()}"\n'
    for path in sources(JOLT / "Jolt"):
        if path.parts[0] not in JOLT_SKIPPED:
            name = "_".join(("Jolt", *path.with_suffix("").parts)) + ".cpp"
            shims[name] = f"{HEADER}#include <Jolt/Jolt.h>\n#include <Jolt/{path.as_posix()}>\n"
    return shims


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="change nothing, just compare")
    args = parser.parse_args()
    if not (JOLT / "Jolt").is_dir():
        print("Jolt isn't here yet: run unreal/Scripts/fetch-jolt.sh first", file=sys.stderr)
        return 2
    shims = wanted()
    present = {p.name: p.read_text(encoding="utf-8") for p in SHIMS.glob("*.cpp")}
    if present == shims:
        print(f"{len(shims)} shims are up to date")
        return 0
    if args.check:
        changed = sorted(name for name in present.keys() | shims.keys() if present.get(name) != shims.get(name))
        print("out of date, run unreal/Scripts/make-shims.py:", *changed, sep="\n  ", file=sys.stderr)
        return 1
    SHIMS.mkdir(parents=True, exist_ok=True)
    for name in present.keys() - shims.keys():
        (SHIMS / name).unlink()
    for name, text in shims.items():
        if present.get(name) != text:
            (SHIMS / name).write_text(text, encoding="utf-8", newline="\n")
    print(f"wrote {len(shims)} shims to {SHIMS}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

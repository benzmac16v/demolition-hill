#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Prints the names and license texts of the Rust libraries in the downloads.

usage: scripts/rust-licenses.py > THIRD-PARTY-RUST.txt
"""
import json
import os
import pathlib
import shutil
import subprocess
import sys

LINK = pathlib.Path(__file__).resolve().parent.parent / "native" / "link"
CARGO = pathlib.Path(os.environ.get("CARGO_HOME", pathlib.Path.home() / ".cargo")) / "bin" / "cargo"
if not CARGO.exists():  # rustup from a package manager
    CARGO = shutil.which("cargo")
TARGETS = ["x86_64-unknown-linux-gnu", "x86_64-pc-windows-gnu"]
if sys.platform == "darwin":  # the Mac download is built there, by itself
    TARGETS = ["aarch64-apple-darwin"]


def cargo(*args):
    return subprocess.run([CARGO, *args, "--locked"], cwd=LINK, check=True, capture_output=True, text=True).stdout


def main():
    used = set()
    for target in TARGETS:
        tree = cargo("tree", "--edges", "normal", "--prefix", "none", "--format", "{p}", "--target", target)
        used |= {tuple(line.split()[:2]) for line in tree.splitlines() if line.strip()}
    texts = {}
    print("Demo Hill's internet link uses these Rust libraries.\n")
    for package in json.loads(cargo("metadata", "--format-version", "1"))["packages"]:
        name = f"{package['name']} {package['version']}"
        if (package["name"], "v" + package["version"]) not in used or package["name"] == "demohill-link":
            continue
        print(f"{name}: {package['license'] or 'see below'}  {package['repository'] or ''}")
        for path in sorted(pathlib.Path(package["manifest_path"]).parent.iterdir()):
            if path.is_file() and path.name.upper().startswith(("LICEN", "COPYING", "NOTICE", "COPYRIGHT")):
                texts.setdefault(path.read_text(errors="replace").strip(), []).append(name)
    for text, names in texts.items():
        print("\n" + "=" * 78 + "\n" + ", ".join(dict.fromkeys(names)) + "\n" + "-" * 78 + "\n" + text)


if __name__ == "__main__":
    main()

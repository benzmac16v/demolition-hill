#!/usr/bin/env bash
# Installs the pinned Rust toolchain (for native/link) into ~/.cargo, checking
# the installer's SHA-256. Does nothing if that version is already there.
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

RUST_VERSION="$(sed -n 's/^channel = "\(.*\)"/\1/p' "$(dirname "$0")/../native/link/rust-toolchain.toml")"
BASE="https://static.rust-lang.org/rustup/dist/x86_64-unknown-linux-gnu"
export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"

if ! command -v rustup >/dev/null; then
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT
    curl -fsSL -o "$work/rustup-init" "$BASE/rustup-init"
    curl -fsSL -o "$work/rustup-init.sha256" "$BASE/rustup-init.sha256"
    echo "$(cut -d' ' -f1 "$work/rustup-init.sha256")  $work/rustup-init" | sha256sum -c - >&2
    chmod +x "$work/rustup-init"
    "$work/rustup-init" -y -q --no-modify-path --profile minimal --default-toolchain "$RUST_VERSION" >&2
fi
rustup -q toolchain install "$RUST_VERSION" --profile minimal --target x86_64-pc-windows-gnu >&2

# SPDX-License-Identifier: GPL-3.0-or-later
# Tools for building release downloads (see release.sh). Debian 12's older C
# library keeps the Linux build running on SteamOS and older distros.
FROM docker.io/library/debian:bookworm
RUN apt-get update && apt-get install -y --no-install-recommends cmake ninja-build g++ mingw-w64 \
        binutils-mingw-w64-x86-64 curl unzip zip ca-certificates git python3 \
    && update-alternatives --set x86_64-w64-mingw32-gcc /usr/bin/x86_64-w64-mingw32-gcc-posix \
    && update-alternatives --set x86_64-w64-mingw32-g++ /usr/bin/x86_64-w64-mingw32-g++-posix \
    && rm -rf /var/lib/apt/lists/*

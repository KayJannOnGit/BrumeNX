#!/bin/sh
# Build Brume in WSL (archlinux, as root), then check every import resolves
# against the installed loader + shared libs (a missing one = black screen).
#   wsl -d archlinux -u root -- sh <checkout>/scripts/build.sh      (the checkout as WSL sees it, e.g. /mnt/c/...)
#   sh scripts/build.sh                                               (macOS: deps in ~/Dev/brume-deps, docs/DEVELOPPEMENT.md)
set -eu
export DEVKITPRO=${DEVKITPRO:-/opt/devkitpro}
SRC=${SRC:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}   # (env: another checkout, e.g. a worktree)
if [ "$(uname -s)" = Darwin ]; then
    DEPS=${DEPS:-$HOME/Dev/brume-deps}; JOBS=$(sysctl -n hw.ncpu)
else
    DEPS=${DEPS:-/root}; JOBS=$(nproc)
fi
BUILD=${BUILD:-$DEPS/brume-build}
QEXT=${QEXT:-$DEPS/qlaunch-ext}
LIBNX=${LIBNX:-$DEPS/libnx-master-install/opt/devkitpro/libnx}
NM=$DEVKITPRO/devkitA64/bin/aarch64-none-elf-nm
cd "$SRC"
# v65: the languages - the table is made and every French text of the menu must have its English (else: stop)
python3 tools/lang/build.py --check
make -j"$JOBS" BUILD="$BUILD" QEXT_DIR="$QEXT" LIBNX="$LIBNX"

# Import check: what we import vs what the loader and sdmc:/lib modules export.
# The loader's loader.elf comes from scripts/build-loader.sh (WSL). Without it the check cannot run: stop, unless
# SANS_VERIF_IMPORTS=1 (then the .dnro is made but NOT checked - a missing import = black screen on the console).
if [ ! -f "$QEXT/loader/loader.elf" ]; then
    if [ "${SANS_VERIF_IMPORTS:-}" = 1 ]; then
        echo "ATTENTION : $QEXT/loader/loader.elf manquant, imports NON vérifiés" >&2
    else
        echo "ERREUR : $QEXT/loader/loader.elf manquant (copie-le depuis le build du loader, /root/qlaunch-ext/loader/" >&2
        echo "         dans WSL), ou relance avec SANS_VERIF_IMPORTS=1 pour compiler sans la vérification." >&2
        exit 1
    fi
else
{ "$NM" -D --defined-only "$QEXT/loader/loader.elf" | awk '{print $NF}'
  cat "$QEXT/extern/SDL-dlink/extern/neko3d/neko3d-module/neko3d.def" "$QEXT"/lib/*-module/*.def
} | tr -d '\r' | sort -u > "$BUILD/have.txt"
MISSING=$(comm -23 "$BUILD/brume.undef" "$BUILD/have.txt" || true)
if [ -n "$MISSING" ]; then
    echo "ERREUR : imports introuvables :" >&2
    echo "$MISSING" >&2
    exit 1
fi
echo "imports OK ($(wc -l < "$BUILD/brume.undef") symboles)"
fi
ls -la "$BUILD/brume.dnro"
mkdir -p "$SRC/../builds/brume"
OUTNAME=${OUTNAME:-brume.dnro}
cp "$BUILD/brume.dnro" "$SRC/../builds/brume/$OUTNAME"
echo "copie : builds/brume/$OUTNAME"

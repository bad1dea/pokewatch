#!/bin/bash
# Xcode build phase of the Live Activity extension: makes the sprite fonts (Scripts/IslandFonts) into a cache under
# build/ and copies them into the extension's bundle. Only changed sheets are redone.
set -euo pipefail
ROOT="${PROJECT_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
CACHE="$ROOT/build/island-fonts"
TOOL="$ROOT/build/island-fonts-tool"
SRC=("$ROOT/Scripts/IslandFonts/main.swift" "$ROOT/PokeWatch/LiveActivity/SpriteFont.swift")
mkdir -p "$CACHE"
stale=0
[ -x "$TOOL" ] || stale=1
for f in "${SRC[@]}"; do [ "$f" -nt "$TOOL" ] && stale=1; done
if [ $stale = 1 ]; then
  # A Mac tool, built outside the iOS build's environment; fonts from an older tool are redone
  env -i PATH=/usr/bin:/bin HOME="$HOME" DEVELOPER_DIR="${DEVELOPER_DIR:-}" \
    xcrun --sdk macosx swiftc -O "${SRC[@]}" -o "$TOOL.tmp"
  mv "$TOOL.tmp" "$TOOL"
  rm -rf "$CACHE"; mkdir -p "$CACHE"
fi
"$TOOL" "$ROOT/PokeWatch/Resources/Phone/ImportedSprites" "$CACHE"
if [ -n "${TARGET_BUILD_DIR:-}" ]; then
  DEST="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/IslandFonts"
  mkdir -p "$DEST"
  rsync -a --delete "$CACHE/" "$DEST/"
fi

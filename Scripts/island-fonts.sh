#!/bin/bash
# Xcode build phase of the Live Activity extension: makes the sprite fonts (Scripts/IslandFonts) into a cache under
# build/ and copies them into the extension's bundle. Only changed sheets are redone.
set -euo pipefail
ROOT="${PROJECT_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
CACHE="$ROOT/build/island-fonts"
TOOL="$ROOT/build/island-fonts-tool"
SRC=("$ROOT/Scripts/IslandFonts/main.swift" "$ROOT/PokeWatch/LiveActivity/SpriteFont.swift")
mkdir -p "$CACHE"
# Rebuilt (and every font redone) when the tool's source changes; by content, since copies don't keep file times
HASH=$(cat "${SRC[@]}" | shasum | cut -c1-16)
if [ ! -x "$TOOL" ] || [ "$(cat "$TOOL.hash" 2>/dev/null)" != "$HASH" ]; then
  # A Mac tool, built outside the iOS build's environment; fonts from an older tool are redone
  env -i PATH=/usr/bin:/bin HOME="$HOME" DEVELOPER_DIR="${DEVELOPER_DIR:-}" \
    xcrun --sdk macosx swiftc -O "${SRC[@]}" -o "$TOOL.tmp"
  mv "$TOOL.tmp" "$TOOL"
  echo "$HASH" > "$TOOL.hash"
  rm -rf "$CACHE"; mkdir -p "$CACHE"
fi
"$TOOL" "$ROOT/PokeWatch/Resources/Phone/ImportedSprites" "$CACHE"
if [ -n "${TARGET_BUILD_DIR:-}" ]; then
  DEST="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/IslandFonts"
  mkdir -p "$DEST"
  rsync -a --delete "$CACHE/" "$DEST/"
fi

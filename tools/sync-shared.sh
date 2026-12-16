#!/usr/bin/env bash
# Copies the files shared by the three clients from their single source
# (api/fixtures, api/test-vectors, design/fonts, design/tokens.json) into each
# client, or checks that the committed copies are up to date.
#
#   tools/sync-shared.sh          copy
#   tools/sync-shared.sh --check  fail if any copy differs from its source (CI)
#
# Android reads fixtures and test vectors straight from api/ at build time, so
# only its fonts are copied. Android colours and the Flutter token constants
# are generated or compared by each platform's own tests.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-sync}"
status=0

# mirror <source dir> <target dir>: target becomes an exact copy of the files in source.
mirror() {
  local src="$1" dst="$2"
  if [ "$MODE" = "--check" ]; then
    diff -rq "$src" "$dst" || status=1
  else
    mkdir -p "$dst"
    find "$dst" -maxdepth 1 -type f -delete
    cp "$src"/* "$dst"/
  fi
}

# copy_file <source> <target>
copy_file() {
  local src="$1" dst="$2"
  if [ "$MODE" = "--check" ]; then
    cmp -s "$src" "$dst" || { echo "Files differ: $src $dst"; status=1; }
  else
    mkdir -p "$(dirname "$dst")"
    cp "$src" "$dst"
  fi
}

# Flutter
mirror "$REPO/api/fixtures" "$REPO/flutter/assets/fixtures"
mirror "$REPO/design/fonts" "$REPO/flutter/assets/fonts"

# Android (resource names must be lower-case with underscores)
ANDROID_FONTS="$REPO/android/core/designsystem/src/main/res/font"
copy_file "$REPO/design/fonts/Manrope-Medium.ttf" "$ANDROID_FONTS/manrope_medium.ttf"
copy_file "$REPO/design/fonts/Manrope-SemiBold.ttf" "$ANDROID_FONTS/manrope_semibold.ttf"
copy_file "$REPO/design/fonts/Manrope-Bold.ttf" "$ANDROID_FONTS/manrope_bold.ttf"
copy_file "$REPO/design/fonts/OFL.txt" "$REPO/android/core/designsystem/MANROPE-OFL.txt"

# iOS
if [ "$MODE" = "--check" ]; then
  "$REPO/ios/Scripts/sync-fixtures.sh" --check || status=1
else
  "$REPO/ios/Scripts/sync-fixtures.sh"
fi

if [ "$MODE" = "--check" ]; then
  if [ "$status" -ne 0 ]; then
    echo "Shared files are out of date. Run tools/sync-shared.sh" >&2
  else
    echo "Shared files are in sync."
  fi
  exit "$status"
fi

# The Flutter token constants are generated from design/tokens.json.
if command -v dart >/dev/null 2>&1; then
  (cd "$REPO/flutter" && dart run tool/sync_shared_assets.dart)
else
  echo "dart not found: run 'dart run tool/sync_shared_assets.dart' in flutter/ to regenerate the token constants." >&2
fi
echo "Synced shared files."

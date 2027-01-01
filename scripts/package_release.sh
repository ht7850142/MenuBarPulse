#!/bin/zsh
# Build, verify, and archive a versioned release zip with SHA-256 checksum.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
"$ROOT_DIR/scripts/build_app.sh"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/dist/MenuBarPulse.app/Contents/Info.plist")"
ARCHIVE="$ROOT_DIR/dist/MenuBarPulse-${VERSION}-macos.zip"
rm -f "$ARCHIVE"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$ROOT_DIR/dist/MenuBarPulse.app" "$ARCHIVE"
/usr/bin/unzip -tqq "$ARCHIVE"
/usr/bin/shasum -a 256 "$ARCHIVE"
ls -lh "$ARCHIVE"

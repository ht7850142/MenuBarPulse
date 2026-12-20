#!/bin/zsh
# 在项目内组装、校验独立的 Release 包。脚本和测试均不会打包进应用。
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
APP="MenuBarPulse"
DEST="$ROOT_DIR/dist/$APP.app"
if [[ ! -v DEVELOPER_DIR && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
xcrun swift build -c release -Xswiftc -Osize -Xswiftc -gnone \
    -Xswiftc -Xfrontend -Xswiftc -disable-reflection-metadata -Xlinker -dead_strip
BIN="$(xcrun swift build -c release --show-bin-path)/$APP"
[[ -x "$BIN" ]]
if [[ ! -f Resources/AppIcon.icns ]]; then
    xcrun swift "$ROOT_DIR/scripts/build_icns.swift" "$ROOT_DIR/Resources/AppIconSource.png"
fi
mkdir -p "$ROOT_DIR/dist"
STAGE="$(mktemp -d "$ROOT_DIR/dist/.build.XXXXXX")"
trap '/usr/bin/find "$STAGE" -depth -delete' EXIT
BUNDLE="$STAGE/$APP.app"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN" "$BUNDLE/Contents/MacOS/$APP"
cp Resources/Info.plist "$BUNDLE/Contents/"
cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/"
for lproj in "$ROOT_DIR"/Resources/*.lproj; do
    [[ -d "$lproj" ]] && cp -R "$lproj" "$BUNDLE/Contents/Resources/"
done
xcrun strip -x "$BUNDLE/Contents/MacOS/$APP"
/usr/bin/codesign --force --sign - "$BUNDLE"
/usr/bin/codesign --verify --strict "$BUNDLE"
if [[ -e "$DEST" || -L "$DEST" ]]; then
    OLD_ID="$(plutil -extract CFBundleIdentifier raw "$DEST/Contents/Info.plist" 2>/dev/null || true)"
    [[ ! -L "$DEST" && ( "$OLD_ID" == "io.github.ht7850142.menubar-pulse" || "$OLD_ID" == "com.local.menubar-pulse" ) ]] || exit 1
    mv "$DEST" "$STAGE/old.app"
fi
if ! mv "$BUNDLE" "$DEST"; then
    if [[ -d "$STAGE/old.app" ]]; then mv "$STAGE/old.app" "$DEST"; fi
    exit 1
fi
du -sh "$DEST"

#!/bin/zsh
# Builds Fortress.app and packages it for release into ~/Developer/Builds/Fortress/dist/
set -euo pipefail

cd "$(dirname "$0")"
VERSION="${1:-0.2}"
NAME="Fortress-v${VERSION}-macOS-arm64"
BUILD_DIR="${FORTRESS_BUILD_DIR:-$HOME/Developer/Builds/Fortress}"
DIST="$BUILD_DIR/dist"
APP="$BUILD_DIR/Fortress.app"

./bundle_app.sh
python3 docs/guide/build_guide.py
GUIDE="Fortress_UserGuide.pdf"

mkdir -p "$DIST"
rm -f "$DIST/${NAME}.zip" "$DIST/${NAME}.dmg" "$DIST/SHA256SUMS-v${VERSION}.txt"

STAGE="$(mktemp -d)"
mkdir -p "$STAGE/$NAME"
ditto --norsrc --noextattr "$APP" "$STAGE/$NAME/Fortress.app"
cp "$GUIDE" "$STAGE/$NAME/"
(cd "$STAGE" && ditto -c -k --norsrc --noextattr --keepParent "$NAME" "$DIST/${NAME}.zip")
ln -s /Applications "$STAGE/$NAME/Applications"
hdiutil create -volname "Fortress ${VERSION}" -srcfolder "$STAGE/$NAME" -ov -format UDZO -fs HFS+ "$DIST/${NAME}.dmg" >/dev/null
rm -rf "$STAGE"

(cd "$DIST" && shasum -a 256 "${NAME}.dmg" "${NAME}.zip" > "SHA256SUMS-v${VERSION}.txt")
ls -l "$DIST"
cat "$DIST/SHA256SUMS-v${VERSION}.txt"

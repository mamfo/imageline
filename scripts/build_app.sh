#!/bin/bash
# Builds the release binary and assembles a signed, double-clickable .app.
#
#   ./scripts/build_app.sh               native architecture (fast local build)
#   UNIVERSAL=1 ./scripts/build_app.sh   universal binary (arm64 + x86_64)
#
# Outputs:
#   dist/Imageline.app
#   dist/Imageline.zip
#   dist/Imageline-<versão>-macOS-<arch>.zip
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP_NAME="Imageline"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

ARCH_FLAGS=()
ASSET_ARCH="$(uname -m)"
if [ "${UNIVERSAL:-0}" = "1" ]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
    ASSET_ARCH="universal"
fi

echo "▸ A compilar a versão release (${ASSET_ARCH})…"
swift build -c release "${ARCH_FLAGS[@]}" --product "$APP_NAME"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")"

echo "▸ A montar ${APP}…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
chmod +x "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "▸ A assinar localmente (ad-hoc)…"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
if codesign --verify --deep --strict "$APP" >/dev/null 2>&1; then
    echo "  assinatura válida"
else
    echo "  aviso: não foi possível verificar a assinatura"
fi

echo "▸ A criar os arquivos ZIP…"
mkdir -p "$DIST"
rm -f "$DIST/$APP_NAME.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/$APP_NAME.zip"

ASSET="$DIST/${APP_NAME}-${VERSION}-macOS-${ASSET_ARCH}.zip"
rm -f "$ASSET"
cp "$DIST/$APP_NAME.zip" "$ASSET"

echo ""
echo "Pronto: $APP"
echo "ZIP genérico: $DIST/$APP_NAME.zip"
echo "ZIP versionado: $ASSET"
echo "Abra com: open \"$APP\""

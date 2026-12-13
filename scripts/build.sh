#!/bin/sh
# Builds build/DriveSync.app. Pass --install to copy it to /Applications.
#
# Environment:
#   UNIVERSAL=1      build for Apple silicon and Intel (release builds do this)
#   VERSION=1.2.0    set the version shown in Finder (default: the one in Info.plist)
#   BUILD_NUMBER=42  set the build number
#   SIGN_IDENTITY    certificate to sign with (default: your "Apple Development" certificate)
set -eu
cd "$(dirname "$0")/.."

sh scripts/check-tokens.sh

if [ "${UNIVERSAL:-0}" = "1" ]; then
    ARCH_FLAGS="--arch arm64 --arch x86_64"
else
    ARCH_FLAGS=""
fi
# shellcheck disable=SC2086
swift build -c release $ARCH_FLAGS
# shellcheck disable=SC2086
BIN_DIR=$(swift build -c release $ARCH_FLAGS --show-bin-path)

APP=build/DriveSync.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/DriveSync" "$APP/Contents/MacOS/DriveSync"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
if [ -n "${BUILD_NUMBER:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
fi
# Sign with a stable identity, so the Keychain keeps trusting the app after a rebuild.
# An ad hoc signature changes with every build, and macOS then asks for Keychain access again.
# Set SIGN_IDENTITY to choose another certificate.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')}"
if [ -n "$IDENTITY" ]; then
    # Hardened runtime is required for notarization. A secure timestamp is required for Developer ID.
    case "$IDENTITY" in
        "Developer ID Application"*) codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP" ;;
        *) codesign --force --options runtime --sign "$IDENTITY" "$APP" ;;
    esac
    echo "Signed with: $IDENTITY"
else
    codesign --force --sign - "$APP"
    echo "No signing certificate found: signed ad hoc. Keychain prompts come back after each rebuild." >&2
fi

echo "Built $APP ($(du -sh "$APP" | cut -f1))"

if [ "${1:-}" = "--install" ]; then
    pkill -x DriveSync 2>/dev/null || true
    rm -rf /Applications/DriveSync.app
    cp -R "$APP" /Applications/
    echo "Installed /Applications/DriveSync.app"
fi

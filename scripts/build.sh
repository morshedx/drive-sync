#!/bin/sh
# Builds build/DriveSync.app. Pass --install to copy it to /Applications.
set -eu
cd "$(dirname "$0")/.."

sh scripts/check-tokens.sh
swift build -c release

APP=build/DriveSync.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/DriveSync "$APP/Contents/MacOS/DriveSync"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Sign with a stable identity, so the Keychain keeps trusting the app after a rebuild.
# An ad hoc signature changes with every build, and macOS then asks for Keychain access again.
# Set SIGN_IDENTITY to choose another certificate.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')}"
if [ -n "$IDENTITY" ]; then
    codesign --force --sign "$IDENTITY" "$APP"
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

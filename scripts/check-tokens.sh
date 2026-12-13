#!/bin/sh
# Fails when a colour, font, size, space or symbol literal appears outside Tokens.swift.
set -eu
cd "$(dirname "$0")/.."

pattern='NSColor[.(]|NSFont[.(]|ofSize: *[0-9]|#[0-9A-Fa-f]{6}|systemSymbolName: *"|(spacing|width|height|constant|top|left|bottom|right) *[:=] *[0-9]'

hits=$(grep -rnE "$pattern" Sources --include='*.swift' | grep -v '^Sources/DriveSync/Tokens.swift:' || true)
if [ -n "$hits" ]; then
    echo "Literal UI values outside Tokens.swift:" >&2
    echo "$hits" >&2
    exit 1
fi
echo "Token check passed."

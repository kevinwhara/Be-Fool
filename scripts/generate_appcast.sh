#!/bin/bash
set -euo pipefail

# Script to generate or update appcast.xml for Sparkle 2 updates
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$REPO_ROOT/dist"
UPDATES_DIR="$DIST_DIR/sparkle_updates"
KEY_FILE="$REPO_ROOT/.sparkle_priv.key"
SPARKLE_BIN="$REPO_ROOT/.build/artifacts/sparkle/Sparkle/bin"

if [ ! -f "$KEY_FILE" ]; then
    echo "ERROR: Private key $KEY_FILE not found."
    echo "Run generate_keys first or restore your .sparkle_priv.key."
    exit 1
fi

if [ ! -d "$SPARKLE_BIN" ]; then
    echo "Building Sparkle tools..."
    swift build -c release
fi

echo "==> Preparing Sparkle updates directory..."
mkdir -p "$UPDATES_DIR"

# Copy all .zip releases into updates directory
cp -f "$DIST_DIR"/*.zip "$UPDATES_DIR/" 2>/dev/null || true

# Extract version from AppInfo or binary
VERSION=$(grep 'public static let version' "$REPO_ROOT/Sources/CBTAssistant/Core/Configuration/AppInfo.swift" | head -n 1 | cut -d '"' -f 2)
DOWNLOAD_PREFIX="https://github.com/kevinwhara/Be-Fool/releases/download/v$VERSION/"

echo "==> Generating appcast.xml for version v$VERSION..."
"$SPARKLE_BIN/generate_appcast" "$UPDATES_DIR" \
    --download-url-prefix "$DOWNLOAD_PREFIX" \
    --ed-key-file "$KEY_FILE"

# Copy the generated appcast.xml to the repository root for GitHub hosting
cp "$UPDATES_DIR/appcast.xml" "$REPO_ROOT/appcast.xml"

echo "==> Appcast successfully generated at $REPO_ROOT/appcast.xml!"
cat "$REPO_ROOT/appcast.xml"

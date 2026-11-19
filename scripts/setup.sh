#!/bin/bash
set -euo pipefail

echo "==> Inspecting environment for CBT Assistant..."
SWIFT_VERSION=$(swift --version | head -n 1)
MACOS_VERSION=$(sw_vers -productVersion)
SDK_PATH=$(xcrun --show-sdk-path)

echo "    macOS Version:    $MACOS_VERSION"
echo "    Swift Version:    $SWIFT_VERSION"
echo "    Active SDK:       $SDK_PATH"

echo "==> Resolving Swift package dependencies..."
swift package resolve

echo "==> Describing package..."
swift package describe

echo "==> Setup completed successfully."

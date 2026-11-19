#!/bin/bash
set -euo pipefail

CONFIGURATION="${1:-debug}"

echo "==> Building CBT Assistant ($CONFIGURATION)..."
if [ "$CONFIGURATION" = "release" ]; then
    swift build -c release
else
    swift build
fi

echo "==> Build finished successfully."

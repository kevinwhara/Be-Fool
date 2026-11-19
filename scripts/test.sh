#!/bin/bash
set -euo pipefail

echo "==> Running CBT Assistant test suite..."
swift test "$@"
echo "==> Tests passed successfully."

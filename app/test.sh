#!/bin/bash
# Test the menu bar app's pure Swift parts (language choice, first-launch guide).
#   ./app/test.sh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$root/target"
swiftc -o "$root/target/ccbar-app-tests" "$root/app/Localization.swift" "$root/app/tests/main.swift"
"$root/target/ccbar-app-tests"

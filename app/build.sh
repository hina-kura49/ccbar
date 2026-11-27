#!/bin/bash
# Build CCBar.app and optionally install it.
#   ./app/build.sh            build target/CCBar.app
#   ./app/build.sh --install  build, copy to /Applications/CCBar.app and launch it
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/target/CCBar.app"

cargo build --release --manifest-path "$root/Cargo.toml"
rm -rf "$out"
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
cp "$root/app/AppIcon.icns" "$out/Contents/Resources/AppIcon.icns"  # regenerate with: swift app/make-icon.swift icon.png
cp "$root/app/Info.plist" "$out/Contents/Info.plist"
cp "$root/LICENSE" "$root/THIRD_PARTY_NOTICES.md" "$out/Contents/Resources/"
swiftc -O -o "$out/Contents/MacOS/CCBar" "$root/app/main.swift"
# "ccbar" would clash with "CCBar" on a case-insensitive filesystem, so use ccbar-cli
cp "$root/target/release/ccbar" "$out/Contents/MacOS/ccbar-cli"
codesign --force --deep --sign - "$out" >/dev/null
echo "Built: $out"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x CCBar 2>/dev/null && sleep 1 || true  # opening before it has quit fails with -600
  rm -rf /Applications/CCBar.app
  cp -R "$out" /Applications/CCBar.app
  open /Applications/CCBar.app
  echo "Installed and launched: /Applications/CCBar.app"
fi

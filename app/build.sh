#!/bin/bash
# Build CCBar.app and optionally install it.
#   ./app/build.sh              build target/CCBar.app for this Mac
#   ./app/build.sh --universal  build a universal (Apple Silicon + Intel) target/CCBar.app
#   ./app/build.sh --install    build, copy to /Applications/CCBar.app and launch it
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/target/CCBar.app"
mode="${1:-}"

rm -rf "$out"
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
cp "$root/app/AppIcon.icns" "$out/Contents/Resources/AppIcon.icns"  # regenerate with: swift app/make-icon.swift icon.png
cp "$root/app/Info.plist" "$out/Contents/Info.plist"
cp "$root/LICENSE" "$root/THIRD_PARTY_NOTICES.md" "$out/Contents/Resources/"

# "ccbar" would clash with "CCBar" on a case-insensitive filesystem, so use ccbar-cli
if [[ "$mode" == "--universal" ]]; then
  for t in aarch64-apple-darwin x86_64-apple-darwin; do
    cargo build --release --target "$t" --manifest-path "$root/Cargo.toml"
  done
  mkdir -p "$root/target/universal"
  lipo -create -output "$root/target/universal/ccbar" \
    "$root/target/aarch64-apple-darwin/release/ccbar" \
    "$root/target/x86_64-apple-darwin/release/ccbar"
  codesign --force --sign - "$root/target/universal/ccbar"
  cp "$root/target/universal/ccbar" "$out/Contents/MacOS/ccbar-cli"
  swiftc -O -target arm64-apple-macos13 -o "$root/target/CCBar-arm64" "$root/app/main.swift"
  swiftc -O -target x86_64-apple-macos13 -o "$root/target/CCBar-x86_64" "$root/app/main.swift"
  lipo -create -output "$out/Contents/MacOS/CCBar" "$root/target/CCBar-arm64" "$root/target/CCBar-x86_64"
else
  cargo build --release --manifest-path "$root/Cargo.toml"
  cp "$root/target/release/ccbar" "$out/Contents/MacOS/ccbar-cli"
  swiftc -O -o "$out/Contents/MacOS/CCBar" "$root/app/main.swift"
fi
codesign --force --deep --sign - "$out" >/dev/null
echo "Built: $out"

if [[ "$mode" == "--install" ]]; then
  pkill -x CCBar 2>/dev/null && sleep 1 || true  # opening before it has quit fails with -600
  rm -rf /Applications/CCBar.app
  cp -R "$out" /Applications/CCBar.app
  open /Applications/CCBar.app
  echo "Installed and launched: /Applications/CCBar.app"
fi

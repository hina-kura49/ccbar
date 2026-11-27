#!/bin/bash
# CCBar.app を作り、/Applications に入れる。
#   ./app/build.sh            … target/CCBar.app を作る
#   ./app/build.sh --install  … 作って /Applications/CCBar.app に入れ、起動する
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/target/CCBar.app"

cargo build --release --manifest-path "$root/Cargo.toml"
rm -rf "$out"
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
cp "$root/app/AppIcon.icns" "$out/Contents/Resources/AppIcon.icns"  # 作り直すときは swift app/make-icon.swift で PNG を描く
cp "$root/app/Info.plist" "$out/Contents/Info.plist"
swiftc -O -o "$out/Contents/MacOS/CCBar" "$root/app/main.swift"
# 本体 CCBar と大文字小文字だけ違う名前は上書きになるので ccbar-cli にする
cp "$root/target/release/ccbar" "$out/Contents/MacOS/ccbar-cli"
codesign --force --deep --sign - "$out" >/dev/null
echo "作成: $out"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x CCBar 2>/dev/null && sleep 1 || true  # 終わりきる前に開くと -600 で失敗する
  rm -rf /Applications/CCBar.app
  cp -R "$out" /Applications/CCBar.app
  open /Applications/CCBar.app
  echo "インストールして起動: /Applications/CCBar.app"
fi

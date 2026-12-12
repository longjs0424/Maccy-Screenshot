#!/bin/bash
# 把集成版 Maccy 打包成可分发的 DMG + ZIP。
#   ./scripts/make-release.sh
# 产物在 Maccy/dist/ 下。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XCODE="/Applications/Xcode.app"
VERSION="2.8.0-screenshot.2"
DIST="$ROOT/dist"
SRC_APP="$ROOT/build/DerivedData/Build/Products/Release/Maccy.app"
STAGE="$DIST/stage"
APP="$STAGE/Maccy.app"

[ -d "$SRC_APP" ] || { echo "✗ 先跑 ./scripts/build-with-xcode.sh --release"; exit 1; }

rm -rf "$DIST"
mkdir -p "$STAGE"

echo "==> 复制 App"
cp -R "$SRC_APP" "$APP"

# 这是 fork：必须关掉自带的 Sparkle 更新源，否则它会把自己更新回官方版，
# 截图功能会被覆盖掉。
echo "==> 关闭自动更新（fork 必做）"
/usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$APP/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Delete :SUEnableDownloaderService" "$APP/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Delete :SUEnableInstallerLauncherService" "$APP/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool false" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :SUEnableAutomaticChecks false" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 2.8.0" "$APP/Contents/Info.plist" 2>/dev/null || true

echo "==> 重签（ad-hoc + 沙盒 entitlements，内嵌 Sparkle 一起签）"
codesign --force --deep --sign - "$APP" 2>&1 | tail -1
cat > "$DIST/entitlements.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.app-sandbox</key><true/>
	<key>com.apple.security.files.user-selected.read-only</key><true/>
	<key>com.apple.security.files.user-selected.read-write</key><true/>
	<key>com.apple.security.temporary-exception.mach-lookup.global-name</key>
	<array>
		<string>org.p0deje.Maccy-spks</string>
		<string>org.p0deje.Maccy-spki</string>
	</array>
</dict>
</plist>
PLIST
codesign --force --sign - --entitlements "$DIST/entitlements.plist" "$APP" 2>&1 | tail -1
codesign --verify --deep --strict "$APP" && echo "    签名校验通过"

echo "==> 安装说明"
cat > "$STAGE/安装说明.txt" <<'TXT'
Maccy 截图版（Screenshot Edition）
====================================

这是什么
  官方 Maccy 的分支：保留全部剪贴板历史功能，另加「框选截图 + 标注 + OCR + 钉图」。
  截图后按 ↩ 复制，会直接进入 Maccy 的剪贴板历史。

安装
  1. 把 Maccy.app 拖到「应用程序」文件夹
  2. 首次打开：在 Finder 里右键 Maccy.app → 打开 → 再点「打开」
     （本 App 是免费签名 ad-hoc，没有 Apple 公证；右键打开可以绕过 Gatekeeper）
     如果系统提示「已损坏」，在终端执行：
       xattr -dr com.apple.quarantine /Applications/Maccy.app
  3. 首次截图前授予「屏幕录制」权限：
     系统设置 → 隐私与安全性 → 屏幕录制 → 勾选 Maccy
  4. 系统可能提示需要允许 Maccy 的辅助功能（用于自动粘贴）

快捷键
  ⇧⌘C   打开剪贴板历史（Maccy 原功能）
  ⌥⌘S   截图（可在 设置 → 通用 → 截图 修改）
  ↩ 复制 · ⌘S 存 PNG · ⌘T 钉在屏幕上 · ⌘O 识别文字 · Esc 取消

说明
  - 本构建已关闭自动更新，避免被官方版本覆盖而丢掉截图功能。
  - 升级请手动下载新的 DMG。
  - 基于 Maccy（MIT），原作者 Alexey Rodionov；截图模块为本分支新增。
TXT

ln -sf /Applications "$STAGE/Applications"

echo "==> 生成 DMG"
hdiutil create -volname "Maccy 截图版" \
  -srcfolder "$STAGE" \
  -fs HFS+ \
  -format UDZO \
  -ov \
  "$DIST/Maccy-$VERSION.dmg" >/dev/null

echo "==> 生成 ZIP"
ditto -c -k --keepParent "$APP" "$DIST/Maccy-$VERSION.zip"

echo "==> 校验和"
( cd "$DIST" && shasum -a 256 "Maccy-$VERSION.dmg" "Maccy-$VERSION.zip" | tee SHA256SUMS.txt )

rm -rf "$STAGE"
echo ""
echo "==> 完成"
ls -lh "$DIST" | sed 's/^/    /'

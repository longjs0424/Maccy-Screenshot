#!/bin/bash
# 用 Xcode 构建集成了截图功能的 Maccy。
#   ./scripts/build-with-xcode.sh        构建
#   ./scripts/build-with-xcode.sh --run  构建并启动
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build"
CONFIG="Debug"
[[ "${1:-}" == "--release" ]] && CONFIG="Release"
APP="$OUT/DerivedData/Build/Products/$CONFIG/Maccy.app"
XCODE="/Applications/Xcode.app"

if [ ! -d "$XCODE" ]; then
  echo "✗ 没找到 $XCODE"
  echo "  请先在 App Store 安装 Xcode（约 7GB），再运行本脚本。"
  exit 1
fi

# 不依赖 xcode-select 的全局设置，也不需要 sudo：
# 直接用 DEVELOPER_DIR 指向 Xcode，只影响本次构建
DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
case "$DEV_DIR" in
  *Xcode.app*) ;;
  *) export DEVELOPER_DIR="$XCODE/Contents/Developer" ;;
esac

if ! "$XCODE/Contents/Developer/usr/bin/xcodebuild" -version >/dev/null 2>&1; then
  echo "✗ Xcode 还不能用（常见原因：还没双击打开过、许可协议没同意、组件未安装）"
  echo "  请打开一次 Xcode，按提示点 Agree 并等组件装完，然后重跑本脚本。"
  exit 2
fi

echo "==> $(xcodebuild -version | tr '\n' ' ')"

mkdir -p "$OUT"

echo "==> 解析依赖（会复用 ~/Library/Caches/org.swift.swiftpm 缓存）"
xcodebuild -project "$ROOT/Maccy.xcodeproj" \
  -scheme Maccy \
  -clonedSourcePackagesDirPath "$OUT/SourcePackages" \
  -resolvePackageDependencies 2>&1 | tail -3

echo "==> 构建（${CONFIG}，ad-hoc 签名，保留沙盒 entitlements）"
set +e
xcodebuild -project "$ROOT/Maccy.xcodeproj" \
  -scheme Maccy \
  -configuration "$CONFIG" \
  -derivedDataPath "$OUT/DerivedData" \
  -clonedSourcePackagesDirPath "$OUT/SourcePackages" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY=- \
  DEVELOPMENT_TEAM="" \
  CODE_SIGNING_REQUIRED=YES \
  CODE_SIGNING_ALLOWED=YES \
  build 2>&1 | tee "$OUT/build.log" | grep -E "error:|warning:|BUILD SUCCEEDED|BUILD FAILED" | head -40
STATUS=${PIPESTATUS[0]}
set -e

if [ ! -d "$APP" ] || [ "$STATUS" -ne 0 ]; then
  echo ""
  echo "✗ 构建失败，完整日志：$OUT/build.log"
  echo "  把下面这些贴给我，我直接改："
  grep -E "error:" "$OUT/build.log" | head -20 || true
  exit 3
fi

# ad-hoc 签名必须把内嵌的 Sparkle.framework / XPC 一起重签，
# 否则 dyld 会因为「Team ID 不一致」拒绝加载（Library not loaded: Sparkle）
echo "==> 重签内嵌代码（Sparkle framework / XPC）"
codesign --force --deep --sign - "$APP" 2>&1 | tail -1

cat > "$OUT/entitlements.resolved.plist" <<PLIST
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
codesign --force --sign - --entitlements "$OUT/entitlements.resolved.plist" "$APP" 2>&1 | tail -1
codesign --verify --deep --strict "$APP" 2>&1 | tail -2

echo "==> 完成：$APP"
codesign -dv "$APP" 2>&1 | grep -E "Identifier|Signature" | sed 's/^/    /'

if [[ "${1:-}" == "--run" || "${2:-}" == "--run" ]]; then
  echo "==> 启动"
  open "$APP"
fi

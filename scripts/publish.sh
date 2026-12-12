#!/bin/bash
# 一键发布：建仓库 → 推送源码 → 创建 Release 并上传安装包
# 前提：先登录一次  ~/.local/bin/gh auth login
set -euo pipefail

GH="${GH:-$HOME/.local/bin/gh}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="${REPO:-Maccy-Screenshot}"
VISIBILITY="${VISIBILITY:---public}"
VERSION="2.8.0-screenshot.2"
TAG="v$VERSION"

cd "$ROOT"

if ! "$GH" auth status >/dev/null 2>&1; then
  echo "✗ 还没登录 GitHub，先执行一次："
  echo "    $GH auth login"
  exit 1
fi

echo "==> 已登录：$("$GH" api user -q .login)"

if git remote get-url origin >/dev/null 2>&1; then
  echo "==> 已有 origin：$(git remote get-url origin)"
else
  echo "==> 创建仓库 ${REPO}（${VISIBILITY}）并推送"
  "$GH" repo create "$REPO" "$VISIBILITY" --source=. --remote=origin --push
fi

if ! git remote get-url origin >/dev/null 2>&1; then
  echo "✗ 没有 origin"; exit 1
fi

echo "==> 推送 main"
git push -u origin main

echo "==> 创建 Release $TAG"
if "$GH" release view "$TAG" >/dev/null 2>&1; then
  echo "    Release 已存在，改为上传/替换资源"
  "$GH" release upload "$TAG" dist/Maccy-$VERSION.dmg dist/Maccy-$VERSION.zip dist/SHA256SUMS.txt --clobber
else
  "$GH" release create "$TAG" \
    "dist/Maccy-$VERSION.dmg" \
    "dist/Maccy-$VERSION.zip" \
    "dist/SHA256SUMS.txt" \
    --title "Maccy 截图版 $VERSION" \
    --notes-file docs/RELEASE_NOTES.md
fi

echo ""
echo "==> 完成"
"$GH" release view "$TAG" --json url -q .url

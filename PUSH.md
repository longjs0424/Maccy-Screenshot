# 推送到 GitHub

准备工作都做完了（本地仓库、Release 包、`gh` CLI、发布说明），只剩**一次登录**。

## 1. 登录（只需一次）

```bash
~/.local/bin/gh auth login
```

按提示选：`GitHub.com` → `HTTPS` → `Y`（用 git 凭证）→ `Login with a web browser`，
复制终端里显示的 8 位码，在浏览器里粘贴授权即可。

## 2. 建仓库并推送

```bash
cd "/Users/daniel/Desktop/交易/Maccy"
~/.local/bin/gh repo create Maccy-Screenshot --public --source=. --remote=origin --push
```

（想要私有就换 `--private`；想推到已有的空仓库，改用：）

```bash
git remote add origin git@github.com:<你的用户名>/<仓库名>.git
git push -u origin main
```

## 3. 发布安装包

```bash
cd "/Users/daniel/Desktop/交易/Maccy"
~/.local/bin/gh release create v2.8.0-screenshot.1 \
  dist/Maccy-2.8.0-screenshot.1.dmg \
  dist/Maccy-2.8.0-screenshot.1.zip \
  dist/SHA256SUMS.txt \
  --title "Maccy 截图版 2.8.0-screenshot.1" \
  --notes-file docs/RELEASE_NOTES.md
```

## 4. 校验

```bash
~/.local/bin/gh release view v2.8.0-screenshot.1
```

## 提交身份

当前提交作者是占位值，想改成你自己的：

```bash
git config user.name "你的名字"
git config user.email "你的邮箱"
git commit --amend --reset-author --no-edit
```

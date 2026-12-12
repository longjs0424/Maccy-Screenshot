# Maccy · 截图版（分支）

> 基于 [Maccy](https://github.com/p0deje/Maccy)：保留全部剪贴板历史功能，新增
> **框选截图 → 标注 → 复制 / 保存 / 钉图 / OCR**。截图复制后直接进入 Maccy 的剪贴板历史。

<p align="center">
  <img src="docs/images/icon.png" width="88" alt="icon"><br>
  <img src="docs/images/overlay.png" width="620" alt="screenshot overlay">
</p>

## 下载 / 安装

**→ [Releases](../../releases)** 下载 `Maccy-<version>.dmg`（Apple Silicon，macOS 14 及以上）

1. 打开 DMG，把 **Maccy.app** 拖到「应用程序」文件夹
2. 首次打开：在 Finder 里**右键 Maccy.app → 打开 → 再点一次「打开」**
   本 App 使用免费 ad-hoc 签名，没有 Apple 公证，所以需要这样绕过 Gatekeeper；
   若系统提示「已损坏」，在终端执行：`xattr -dr com.apple.quarantine /Applications/Maccy.app`
3. 系统设置 → 隐私与安全性 → **屏幕录制** → 勾选 Maccy（否则截图会失败）

## 新增功能

| 功能 | 说明 |
| --- | --- |
| 框选截图 | `⌥⌘S` 触发，全屏冻结画面 + 压暗，八向控制点调整，实时显示像素尺寸 |
| 标注 | 画笔 / 矩形 / 箭头，6 色调色板；**画完还能回选**：拖箭头两端拉长、拖矩形四角缩放、拖本体移动 |
| 复制即入历史 | `↩` 复制后直接进入 Maccy 剪贴板历史，随时 `⌘V` |
| 保存 | `⌘S` 存为 PNG |
| 钉图 | `⌘T` 钉在屏幕最上层，滚轮缩放，双击关闭 |
| OCR | `⌘O` 本地 Vision 识别，中英混排；表格可还原为 Markdown / TSV |
| **截图翻译** | `⌘Y` 识别后按段落翻译，**译文直接原地盖在选区里**（和微信截图翻译一样，不另开窗口），下方工具条可切换原文/译文、复制译文、存图 |

快捷键可在 **设置 → 通用 → 截图** 中修改。

### 截图翻译（⌘Y）

框选一块英文内容，按 **⌘Y**（或点工具栏「译」），识别按段落进行，译文**直接盖在选区里**，
不另开窗口 —— 和微信截图翻译一样，整块对照着看；工具条变成「原文 / 译文切换 · 复制 · 保存 · 关闭」。

![截图翻译](docs/images/translate.png)

翻译用 macOS 内置的 Translation 框架，**设备端完成，不上传**；首次使用某个语言对会提示下载语言包。

## 常见问题

| 症状 | 原因 | 解决 |
| --- | --- | --- |
| Dock 里没有图标 | Maccy 是**菜单栏应用**（`LSUIElement`），设计上不进 Dock 和 ⌘Tab | 图标在屏幕右上角菜单栏；若开了「自动隐藏菜单栏」，鼠标移到屏幕最顶端即可看到 |
| 聚焦（⌘Space）/启动台搜不到 | 下载来的 App 带 `com.apple.quarantine` 隔离标记，系统会把它在 `/private/var/folders/.../AppTranslocation/` 临时路径下运行，导致没进索引 | `xattr -dr com.apple.quarantine /Applications/Maccy.app`，再 `mdimport /Applications/Maccy.app`，然后重开 App |
| 打开提示「已损坏」/「无法验证开发者」 | 免费 ad-hoc 签名，没有 Apple 公证 | Finder 里右键 Maccy.app → 打开 → 再点「打开」；或执行上面的 `xattr` 命令 |
| 按 ⌥⌘S 没反应 | 没有屏幕录制权限，或快捷键被别的软件占用 | 系统设置 → 隐私与安全性 → 屏幕录制 → 勾选 Maccy；快捷键可在 设置 → 通用 → 截图 改 |
| 启动台里出现多个 Maccy | 同一 Bundle ID 有多份副本（构建目录、安装目录） | 只保留 `/Applications/Maccy.app`，删掉其它副本 |

## 实现与构建

- 截图是独立模块 `Maccy/Screenshot/`（13 个文件），不改动任何原有剪贴板逻辑
- 详细实现、与 Windows 版 sniplite 的 API 映射、验证记录：[SCREENSHOT.md](SCREENSHOT.md)
- 构建需要 Xcode：

```bash
./scripts/build-with-xcode.sh --release   # 构建
./scripts/make-release.sh                 # 打包成 DMG / ZIP
./scripts/publish.sh                      # 推送并发布 Release
```

## 说明

- 仅支持 Apple Silicon（arm64）；如需 Intel 版需自行用 Xcode 改架构重编
- 已关闭自动更新，避免被官方版本覆盖
- 基于 Maccy，遵循 MIT 许可，原作者 Alexey Rodionov；截图模块为本分支新增

---

## 关于上游 Maccy

以下为 [Maccy](https://github.com/p0deje/Maccy) 原版说明。

> [!WARNING]
> **警惕仿冒 Maccy 的虚假网站。** 恶意网站（例如 `maccyapp.net` 和 `maccyapp.com`）会分发伪装成 Maccy 的恶意软件。[**maccy.app**](https://maccy.app) 是**唯一**官方网站。

<img width="128px" src="https://maccy.app/img/maccy/Logo.png" alt="Logo" />

# [Maccy](https://maccy.app)

[English](./README.md) | 简体中文

[![Downloads](https://img.shields.io/github/downloads/p0deje/Maccy/total.svg)](https://github.com/p0deje/Maccy/releases/latest)
[![Build Status](https://img.shields.io/bitrise/716921b669780314/master?token=3pMiCb5dpFzlO-7jTYtO3Q)](https://app.bitrise.io/app/716921b669780314)

Maccy 是一款轻量级的 macOS 剪贴板管理器。它会保存你的复制历史，让你快速浏览、搜索并再次使用之前复制过的内容。

Maccy 支持 macOS Sonoma 14 及更高版本。

<!-- vim-markdown-toc GFM -->

* [功能特性](#功能特性)
* [安装](#安装)
* [使用方法](#使用方法)
* [进阶用法](#进阶用法)
  * [忽略复制内容](#忽略复制内容)
  * [忽略自定义复制类型](#忽略自定义复制类型)
  * [加快剪贴板检查间隔](#加快剪贴板检查间隔)
* [常见问题](#常见问题)
  * [在历史记录中选择项目后为什么没有自动粘贴？](#在历史记录中选择项目后为什么没有自动粘贴)
  * [设置打开 Maccy 的快捷键时，提示该快捷键已被某项系统设置占用怎么办？](#设置打开-maccy-的快捷键时提示该快捷键已被某项系统设置占用怎么办)
  * [如何恢复被隐藏的底部菜单？](#如何恢复被隐藏的底部菜单)
  * [如何忽略来自通用剪贴板的复制内容？](#如何忽略来自通用剪贴板的复制内容)
  * [快捷键在密码输入框中失效了，该如何解决？](#快捷键在密码输入框中失效了该如何解决)
* [多语言翻译](#多语言翻译)
* [开发初衷](#开发初衷)
* [许可证](#许可证)

<!-- vim-markdown-toc -->

## 功能特性

* 轻量且快速
* 键盘优先
* 安全与隐私
* 原生界面
* 开源免费

## 安装

从 [releases](https://github.com/p0deje/Maccy/releases/latest) 页面下载最新版本，或使用 [Homebrew](https://brew.sh/) 安装：

```sh
brew install maccy
```

## 使用方法

1. 按下 <kbd>SHIFT (⇧)</kbd> + <kbd>COMMAND (⌘)</kbd> + <kbd>C</kbd> 弹出 Maccy，或点击菜单栏中的图标。
2. 输入你想查找的内容。
3. 要选中并复制历史记录中的某个项目，按 <kbd>ENTER</kbd>、点击该项目，或使用 <kbd>COMMAND (⌘)</kbd> + `n` 快捷键。
4. 要选中历史记录项目并直接粘贴，按 <kbd>OPTION (⌥)</kbd> + <kbd>ENTER</kbd>、<kbd>OPTION (⌥)</kbd> + <kbd>CLICK</kbd> 点击该项目，或使用 <kbd>OPTION (⌥)</kbd> + `n` 快捷键。
5. 要选中历史记录项目并以纯文本（无格式）粘贴，按 <kbd>OPTION (⌥)</kbd> + <kbd>SHIFT (⇧)</kbd> + <kbd>ENTER</kbd>、<kbd>OPTION (⌥)</kbd> + <kbd>SHIFT (⇧)</kbd> + <kbd>CLICK</kbd> 点击该项目，或使用 <kbd>OPTION (⌥)</kbd> + <kbd>SHIFT (⇧)</kbd> + `n` 快捷键。
6. 要删除某条历史记录，按 <kbd>OPTION (⌥)</kbd> + <kbd>DELETE (⌫)</kbd>。
7. 要查看历史记录项的完整文本，将鼠标悬停等待几秒即可显示提示框。
8. 要将历史记录项置顶（固定在列表顶部），按 <kbd>OPTION (⌥)</kbd> + <kbd>P</kbd>。该项目会移至顶部，并分配一个随机但永久的快捷键。再次按 <kbd>OPTION (⌥)</kbd> + <kbd>P</kbd> 可取消置顶。
9. 要清除所有未置顶的项目，在菜单中选择 _清除_（_Clear_），或按 <kbd>OPTION (⌥)</kbd> + <kbd>COMMAND (⌘)</kbd> + <kbd>DELETE (⌫)</kbd>。要清除包括已置顶在内的全部项目，按住 <kbd>OPTION (⌥)</kbd> 并在菜单中选择 _清除_，或按 <kbd>SHIFT (⇧)</kbd> + <kbd>OPTION (⌥)</kbd> + <kbd>COMMAND (⌘)</kbd> + <kbd>DELETE (⌫)</kbd>。
10. 要暂停 Maccy 并忽略新复制的内容，按住 <kbd>OPTION (⌥)</kbd> 点击菜单栏图标。
11. 要仅忽略下一次复制，按住 <kbd>OPTION (⌥)</kbd> + <kbd>SHIFT (⇧)</kbd> 点击菜单栏图标。
12. 要自定义行为，打开“偏好设置…”（Preferences…）窗口，或按 <kbd>COMMAND (⌘)</kbd> + <kbd>,</kbd>。

## 进阶用法

### 忽略复制内容

你可以让 Maccy 忽略所有新复制的项目：

```sh
defaults write org.p0deje.Maccy ignoreEvents true # 默认为 false
```

这在你需要走流程复制敏感数据时非常有用。可以先将 `ignoreEvents` 设为 `true`，复制完数据后再改回 `false`。

你也可以按住 <kbd>OPTION (⌥)</kbd> 点击菜单栏图标。若只想忽略下一次复制，按住 <kbd>OPTION (⌥)</kbd> + <kbd>SHIFT (⇧)</kbd> 点击即可。

### 忽略自定义复制类型

默认情况下，Maccy 会忽略被视为机密或临时性的特定复制类型。默认列表始终包含以下类型：

* `org.nspasteboard.TransientType`
* `org.nspasteboard.ConcealedType`
* `org.nspasteboard.AutoGeneratedType`

此外，默认配置还包含以下类型，但你可以删除或覆盖它们：

* `com.agilebits.onepassword`
* `com.typeit4me.clipping`
* `de.petermaurer.TransientPasteboardType`
* `Pasteboard generator type`
* `net.antelle.keeweb`

你可以在设置中添加其他自定义类型。要查看某个应用使用了哪些自定义类型，可以使用免费工具 [Pasteboard-Viewer](https://github.com/sindresorhus/Pasteboard-Viewer)。下载并打开该应用后，在你想忽略的应用中复制一些内容，然后在左侧边栏查看对应的自定义类型。[这里有一个用该方法忽略 Adobe InDesign 的示例](https://github.com/p0deje/Maccy/issues/125)。

### 加快剪贴板检查间隔

默认情况下，Maccy 每 500 毫秒检查一次剪贴板，这对大多数用户来说已经足够。如果你想加快检查频率，可以通过 `defaults` 命令修改：

```sh
defaults write org.p0deje.Maccy clipboardCheckInterval 0.1 # 100 毫秒
```

## 常见问题

### 在历史记录中选择项目后为什么没有自动粘贴？

1. 请确保已在“偏好设置”中开启“自动粘贴”（Paste automatically）。
2. 请确保已将“Maccy”添加到“系统设置” -> “隐私与安全性” -> “辅助功能”中。

### 设置打开 Maccy 的快捷键时，提示该快捷键已被某项系统设置占用怎么办？

1. 打开“系统设置” -> “键盘” -> “键盘快捷键”。
2. 找到占用该快捷键的位置。例如，“转换文本为简体中文”（Convert text to simplified Chinese）位于“服务” -> “文本”下。
3. 停用该快捷键或移除已分配的组合键（[截图参考](https://github.com/p0deje/Maccy/assets/576152/446719e6-c3e5-4eb0-95fb-5a811066487f)）。
4. 重启 Maccy。
5. 在 Maccy 设置中重新分配快捷键。

### 如何恢复被隐藏的底部菜单？

1. 打开 Maccy 窗口。
2. 按 <kbd>COMMAND (⌘)</kbd> + <kbd>,</kbd> 打开偏好设置。
3. 在“外观”（Appearance）部分启用“显示底部菜单”。

如果由于某种原因无法生效，请在“终端”中运行以下命令：

```sh
defaults write org.p0deje.Maccy showFooter 1
```

### 如何忽略来自[通用剪贴板](https://support.apple.com/en-us/102430)的复制内容？

1. 打开“偏好设置” -> “忽略” -> “忽略剪贴板类型”。
2. 添加 `com.apple.is-remote-clipboard`。

### 快捷键在密码输入框中失效了，该如何解决？

如果你的快捷键会输入字符（例如 `Option+C` → “ç”），macOS 的安全机制可能会在密码框中拦截它。可以使用 [Karabiner-Elements](https://karabiner-elements.pqrs.org/) 将快捷键重新映射为其他组合，如 `Cmd+Shift+C`。[查看详细解决方案](docs/keyboard-shortcut-password-fields.md)。

## 多语言翻译

应用内界面的翻译托管在 [Weblate](https://hosted.weblate.org/engage/maccy/)。
你可以通过它为现有翻译提交改进建议，或为应用添加新的语言本地化。

[![Translation status](https://hosted.weblate.org/widget/maccy/multi-auto.svg)](https://hosted.weblate.org/engage/maccy/)

## 开发初衷

市面上已经有几十款类似的剪贴板应用，为什么还要再造一个？
多年前从 Linux 迁移到 macOS 后，我一直想找一款像 [Parcellite](http://parcellite.sourceforge.net) 一样免费又简单的剪贴板管理器，但始终没找到。于是我决定自己写一个。

同时，我也希望借此学习 Swift 并熟悉 macOS 应用开发。

## 许可证

[MIT](./LICENSE)

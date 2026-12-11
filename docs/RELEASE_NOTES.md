# Maccy 截图版 2.8.0-screenshot.1

在 [Maccy](https://github.com/p0deje/Maccy) 原版剪贴板历史上，增加了完整的截图能力。

## 新增

- **框选截图**：`⌥⌘S` 触发，全屏冻结画面 + 压暗 + 八向控制点 + 像素尺寸
- **标注**：画笔 / 矩形 / 箭头，6 色调色板，⌘Z 撤销，方向键微调
- **复制即入历史**：截图 `↩` 复制后直接进入 Maccy 剪贴板历史，随时 ⌘V
- **保存 PNG**：`⌘S`
- **钉图**：`⌘T` 钉在屏幕最上层，滚轮缩放，双击关闭
- **OCR**：`⌘O` 本地 Vision 识别，中英混排，表格可还原为 Markdown / TSV
- 快捷键可在 设置 → 通用 → 截图 中修改

## 与原版的关系

- 剪贴板历史、界面、数据格式全部保持原样，未改动任何原有逻辑
- 新增部分是独立的 `Screenshot` 模块（10 个文件），通过 3 处小挂接接入
- 已关闭自动更新，避免被官方版本覆盖而丢失截图功能

## 安装

1. 下载 `Maccy-2.8.0-screenshot.1.dmg`，把 Maccy.app 拖进「应用程序」
2. 首次打开：Finder 里**右键 → 打开**（ad-hoc 签名，未经 Apple 公证）
   若提示「已损坏」：`xattr -dr com.apple.quarantine /Applications/Maccy.app`
3. 系统设置 → 隐私与安全性 → **屏幕录制** → 勾选 Maccy

## 说明

- 仅支持 Apple Silicon（arm64），macOS 14+
- 基于 Maccy（MIT License，© Alexey Rodionov）；截图模块为本分支新增
- 校验和见 `SHA256SUMS.txt`

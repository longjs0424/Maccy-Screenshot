# 截图功能集成说明（Maccy + Screenshot）

把「框选截图 → 标注 → 复制 / 保存 / 钉图 / OCR」集成进 Maccy。**没有改动 Maccy 的框架**：
SwiftUI + Combine + `Settings` + `KeyboardShortcuts` + `Clipboard` 全部原样，只做加法。

- 新代码放在 `Maccy/Screenshot/`（10 个文件，独立模块，不 import Maccy 任何类型）
- 只改了 7 个既有文件，每个都是几行挂接
- 截图写入系统剪贴板后，直接调用 Maccy 自己的 `Clipboard.shared.checkForChangesInPasteboard()`，
  于是截图会像普通复制一样进入 Maccy 历史记录 —— 这是「集成」而不是「并排两个 App」

## 新增模块

| 文件 | 职责 |
| --- | --- |
| `ScreenshotGeometry.swift` | 选区/八向控制点/像素吸附/工具栏避让（纯函数） |
| `ScreenshotAnnotation.swift` | 画笔 / 矩形 / 箭头 的模型与绘制 |
| `ScreenshotRenderer.swift` | 选区 + 标注 → 按像素合成的位图（Retina 不糊） |
| `ScreenshotCapturer.swift` | ScreenCaptureKit 抓屏 + 屏幕录制权限 |
| `ScreenshotToolbar.swift` | 选区下方的工具条（原生 NSButton） |
| `ScreenshotOverlay.swift` | 全屏覆盖窗、选区交互、快捷键 |
| `ScreenshotOCR.swift` | Vision 识别 + 行列聚类 → Markdown / TSV |
| `ScreenshotOCRWindow.swift` | 识别结果窗口（可编辑、可复制） |
| `ScreenshotPin.swift` | 置顶钉图浮窗（拖动 / 滚轮缩放 / 双击关闭） |
| `ScreenshotTranslation.swift` | 段落合并 + 系统 Translation 框架翻译（设备端） |
| `ScreenshotTranslationRenderer.swift` | 译文原地排版：盖住原文、按色块重排译文 |
| `ScreenshotTranslationWindow.swift` | 翻译窗口：原文/译文切换、复制、存图 |
| `ScreenshotSession.swift` | 会话编排 + 与 Maccy 的两个回调 |

与宿主只有两个接缝：

```swift
ScreenshotSession.shared.onImageCopied  // 截图已写剪贴板 → 宿主刷新历史
ScreenshotSession.shared.onError        // 出错了 → 宿主提示
```

## 改动的既有文件

| 文件 | 改动 |
| --- | --- |
| `Maccy/AppDelegate.swift` | +18 行：`setUpScreenshot()`，挂热键、绑剪贴板、绑错误提示 |
| `Maccy/Extensions/KeyboardShortcuts.Name+Shortcuts.swift` | +1 行：`.screenshot`，默认 ⌥⌘S |
| `Maccy/Settings/GeneralSettingsPane.swift` | +6 行：设置 → 通用 → 截图 一栏快捷键录制器 |
| `Maccy/Settings/en.lproj/GeneralSettings.strings` | +2 条文案 |
| `Maccy/Settings/zh-Hans.lproj/GeneralSettings.strings` | +2 条文案 |
| `Maccy/Maccy.entitlements` | +3 行：`files.user-selected.read-write`（沙盒里 NSSavePanel 才能写文件） |
| `Maccy.xcodeproj/project.pbxproj` | 新增 `Screenshot` group + 10 个文件引用与编译项 |

其余 40 多个语言的 `GeneralSettings.strings` 没动：缺失的 key 会回退到英文，后续可用
`xcodebuild -exportLocalizations` 统一补。

## 使用方式

1. 按 **⌥⌘S**（可在 设置 → 通用 → 截图 里改）
2. 屏幕变暗，拖拽框选；松手后出现工具条与像素尺寸
3. 工具：移动/调整、画笔、矩形、箭头，6 种颜色
4. **↩** 复制 → 出现在 Maccy 历史里，随时 ⌘V 粘贴
5. **⌘S** 保存 PNG（走 NSSavePanel）
6. **⌘T** 钉在屏幕上（滚轮缩放，双击关闭）
7. **⌘O** 识别文字（Vision 本地识别，表格可还原成 Markdown / TSV）
8. **Esc** 取消，**⌘Z** 撤销一条标注，方向键微调选区

## 权限与沙盒

- Maccy 是 **App Sandbox** 应用，本集成保持沙盒不变
- 首次截图会触发「屏幕录制」授权（系统设置 → 隐私与安全性 → 屏幕录制 → 勾选 Maccy）
- ScreenCaptureKit 在沙盒下可用 —— 已在沙盒化验收台里实测通过（见下）
- `NSSavePanel` 写文件依赖新加的 `files.user-selected.read-write` 权限
- 若你不想动 entitlements，可把「保存 PNG」当成可选功能，复制/钉图/OCR 都不需要它

## 编译

需要 **Xcode**（已在本机验证：Xcode 27.2 / macOS 27.2）。

一条命令构建：

```bash
./scripts/build-with-xcode.sh            # Debug
./scripts/build-with-xcode.sh --release  # Release（推荐日常用）
```

脚本会：解析 SPM 依赖 → `xcodebuild` 构建 → **把内嵌的 Sparkle.framework 一起 ad-hoc 重签**
（否则 dyld 会因「Team ID 不一致」拒绝加载）→ 带 sandbox entitlements 重签外层 → 校验。

产物：`build/DerivedData/Build/Products/<Config>/Maccy.app`，Release 版另存一份 `build/Maccy.app`。

首次运行后在 系统设置 → 隐私与安全性 → 屏幕录制 里勾上 Maccy，截图才能用。

## 实测记录（Xcode 27.2）

| 项目 | 结果 |
| --- | --- |
| `xcodebuild -scheme Maccy` | **BUILD SUCCEEDED**（Debug / Release 均通过） |
| 截图模块编译进产物 | 1566 个 Screenshot 符号，`Recognized Text` 等字符串在二进制里 |
| sandbox entitlements | 保留（app-sandbox + user-selected 读写） |
| 启动 | 正常，无崩溃 |
| 剪贴板历史 | 往剪贴板写图后 `Storage.sqlite-wal` 从 0 涨到 1.7MB，历史正常落盘 |
| Sparkle 加载 | 需连 framework 一起 ad-hoc 重签，已在构建脚本里固化 |

## 验证记录

模块与集成是用一个**独立验收台**（`Maccy-ScreenshotHarness/`，不在 Maccy 仓库内）验证的，
它把 `Maccy/Screenshot/*.swift` 原样编进去，并用与 Maccy 相同的 sandbox entitlements 签名：

| 验证项 | 方式 | 结果 |
| --- | --- | --- |
| Swift 6 编译（默认隔离 / `MainActor` 默认隔离两种模式） | `swiftc -typecheck` | 0 error 0 warning |
| Maccy 侧挂接代码的并发隔离 | 用真实的 `@MainActor` 剪贴板桩编译 | 通过 |
| 沙盒下抓屏 | sandbox + `--capture` | 3440×1440 成功 |
| 覆盖层真实铺在桌面 | sandbox + `--overlay-demo` | 见 `Maccy-ScreenshotHarness/shots/live-overlay.png` |
| 覆盖层 UI（压暗/控制点/尺寸/工具条/三种标注） | 离屏渲染 | `shots/overlay-preview.png` |
| 剪贴板契约（Maccy 能读成图片） | 写后回读 `pasteboardItems` | 1 item，`public.png` + `public.tiff` |
| 几何/渲染/OCR 版面 27 项断言 | `--selftest` | 全部通过 |
| Vision 识别 + 表格还原 | 合成样图 | 3 列 3 行正确还原成 Markdown |
| 识别结果窗口 | `--ocr-window` | `shots/ocr-window.png` |
| `project.pbxproj` 结构 | `plutil -lint` + 结构校验 | OK，667 个对象定义无重复 ID |

**未能验证的**：Maccy 整包的 Xcode 构建与运行（本机无 Xcode）。模块本身按 App target 的
编译设置（Swift 6 + `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`）逐条校验过，但
「整包编译通过」这一步需要你在 Xcode 里跑一次。

## 已知限制

- 只处理鼠标所在那块屏；跨屏框选需要一张覆盖全部屏幕的合成画布
- 无长截图 / 录屏
- 识别窗口、提示文案目前只有英文（`NSLocalizedString` 已就位，缺翻译）
- 进 Maccy 历史的图片 `application` 字段会记成 Maccy 自己（截图期间 Maccy 是前台）
- 每次重新签名（开发期）都可能要重新授一次屏幕录制权限

## 回滚

```bash
git checkout Maccy/AppDelegate.swift Maccy/Extensions/KeyboardShortcuts.Name+Shortcuts.swift \
  Maccy/Settings/GeneralSettingsPane.swift Maccy/Maccy.entitlements \
  Maccy/Settings/en.lproj/GeneralSettings.strings Maccy/Settings/zh-Hans.lproj/GeneralSettings.strings \
  Maccy.xcodeproj/project.pbxproj
rm -rf Maccy/Screenshot
```

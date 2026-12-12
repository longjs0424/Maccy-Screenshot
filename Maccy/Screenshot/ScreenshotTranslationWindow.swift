import AppKit
@preconcurrency import Translation

/// 截图翻译窗口：把译文原地盖回截图，支持「译文 / 原文」切换、复制和保存。
/// 交互尽量贴近微信的截图翻译：整块替换、一眼能对照。
@MainActor
final class ScreenshotTranslationWindowController {

  private let panel: NSPanel
  private let imageView = NSImageView()
  private let statusLabel = NSTextField(labelWithString: "")
  private let segmented = NSSegmentedControl(labels: ["译文", "原文"],
                                             trackingMode: .selectOne,
                                             target: nil,
                                             action: nil)
  private let copyButton = NSButton()
  private let saveButton = NSButton()

  private let original: NSBitmapImageRep
  private let blocks: [ScreenshotTextBlock]
  private var translated: NSBitmapImageRep?
  private var translatedTexts: [String] = []
  private var task: AnyObject?

  var onClose: (() -> Void)?

  init(original: NSBitmapImageRep, blocks: [ScreenshotTextBlock]) {
    self.original = original
    self.blocks = blocks

    let pixelSize = NSSize(width: original.pixelsWide, height: original.pixelsHigh)
    let maxSize = NSSize(width: 900, height: 620)
    let scaleFactor = min(1, min(maxSize.width / max(pixelSize.width, 1),
                                 maxSize.height / max(pixelSize.height, 1)))
    let windowSize = NSSize(width: max(420, pixelSize.width * scaleFactor + 40),
                            height: max(260, pixelSize.height * scaleFactor + 100))

    panel = NSPanel(contentRect: NSRect(origin: .zero, size: windowSize),
                    styleMask: [.titled, .closable, .resizable],
                    backing: .buffered,
                    defer: false)
    panel.title = "截图翻译"
    panel.isReleasedWhenClosed = false
    panel.minSize = NSSize(width: 360, height: 240)

    buildInterface()
  }

  private func buildInterface() {
    segmented.selectedSegment = 0
    segmented.target = self
    segmented.action = #selector(segmentChanged)
    segmented.isEnabled = false

    statusLabel.font = .systemFont(ofSize: 11)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.stringValue = "正在识别并翻译…（首次使用某语言会提示下载语言包）"

    copyButton.title = "复制译文"
    copyButton.bezelStyle = .rounded
    copyButton.target = self
    copyButton.action = #selector(copyTranslation)
    copyButton.isEnabled = false

    saveButton.title = "保存图片"
    saveButton.bezelStyle = .rounded
    saveButton.target = self
    saveButton.action = #selector(saveImage)
    saveButton.isEnabled = false

    let closeButton = NSButton(title: "关闭", target: self, action: #selector(closePanel))
    closeButton.bezelStyle = .rounded
    closeButton.keyEquivalent = "\u{1b}"

    let spacer = NSView()
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

    let topBar = NSStackView(views: [segmented, statusLabel, spacer, copyButton, saveButton, closeButton])
    topBar.orientation = .horizontal
    topBar.spacing = 10
    topBar.alignment = .centerY
    topBar.translatesAutoresizingMaskIntoConstraints = false

    if let baseImage = original.cgImage {
      imageView.image = NSImage(cgImage: baseImage,
                                size: NSSize(width: original.pixelsWide, height: original.pixelsHigh))
    }
    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.translatesAutoresizingMaskIntoConstraints = false

    let container = NSView()
    container.addSubview(topBar)
    container.addSubview(imageView)
    panel.contentView = container

    NSLayoutConstraint.activate([
      topBar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
      topBar.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
      topBar.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),

      imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
      imageView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
      imageView.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 10),
      imageView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14)
    ])
  }

  // MARK: - 展示

  func show() {
    NSApp.activate(ignoringOtherApps: true)
    panel.center()
    panel.makeKeyAndOrderFront(nil)
  }

  /// 启动翻译：把段落文本交给系统 Translation 框架。
  func startTranslation(source: Locale.Language?, target: Locale.Language) {
    guard #available(macOS 15.0, *) else {
      statusLabel.stringValue = "截图翻译需要 macOS 15 或更高版本"
      return
    }
    let texts = blocks.map(\.text)
    guard !texts.isEmpty else {
      statusLabel.stringValue = "没有识别到文字"
      return
    }

    let translation = ScreenshotTranslationTask(source: source, target: target)
    task = translation
    translation.run(texts: texts, host: panel.contentView ?? NSView()) { [weak self] result in
      guard let self else { return }
      switch result {
      case .success(let translatedTexts):
        self.finish(texts: translatedTexts)
      case .failure(let error):
        self.statusLabel.stringValue = "翻译失败：\(error.localizedDescription)"
      }
    }
  }

  private func finish(texts: [String]) {
    translatedTexts = texts
    guard let composed = ScreenshotTranslationRenderer.compose(
      base: original,
      entries: zip(blocks, texts).map { .init(block: $0.0, translated: $0.1) }
    ), let cgImage = composed.cgImage else {
      statusLabel.stringValue = "译文排版失败"
      return
    }

    translated = composed
    imageView.image = NSImage(cgImage: cgImage,
                              size: NSSize(width: composed.pixelsWide, height: composed.pixelsHigh))
    segmented.isEnabled = true
    segmented.selectedSegment = 0
    copyButton.isEnabled = true
    saveButton.isEnabled = true
    statusLabel.stringValue = "已翻译 \(texts.count) 段"
  }

  // MARK: - 动作

  @objc private func segmentChanged() {
    let showingTranslation = segmented.selectedSegment == 0
    let rep = showingTranslation ? translated : original
    guard let rep, let cgImage = rep.cgImage else { return }
    imageView.image = NSImage(cgImage: cgImage,
                              size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh))
    copyButton.isEnabled = showingTranslation
  }

  @objc private func copyTranslation() {
    guard !translatedTexts.isEmpty else { return }
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(translatedTexts.joined(separator: "\n"), forType: .string)
    statusLabel.stringValue = "译文已复制，共 \(translatedTexts.count) 段"
  }

  @objc private func saveImage() {
    let rep = translated ?? original
    guard let data = rep.representation(using: .png, properties: [:]) else { return }
    let savePanel = NSSavePanel()
    savePanel.allowedContentTypes = [.png]
    savePanel.nameFieldStringValue = "翻译_\(Int(Date().timeIntervalSince1970)).png"
    NSApp.activate(ignoringOtherApps: true)
    guard savePanel.runModal() == .OK, let url = savePanel.url else { return }
    try? data.write(to: url)
  }

  @objc private func closePanel() {
    panel.orderOut(nil)
    onClose?()
  }
}

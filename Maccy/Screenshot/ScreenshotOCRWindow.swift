import AppKit

/// 识别结果窗口：可编辑文本 + 复制（纯文本 / Markdown / TSV）。
@MainActor
final class ScreenshotOCRWindowController {
  private let panel: NSPanel
  private let textView = NSTextView()
  private let statusLabel = NSTextField(labelWithString: "")
  private var markdownButton: NSButton?
  private var document: ScreenshotOCRDocument?

  var onClose: (() -> Void)?

  init() {
    panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false
    )
    panel.title = NSLocalizedString("Recognized Text", comment: "Screenshot OCR window title")
    panel.isReleasedWhenClosed = false
    panel.minSize = NSSize(width: 420, height: 260)
    build()
  }

  private func build() {
    statusLabel.font = .systemFont(ofSize: 11)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.stringValue = NSLocalizedString("Recognizing…", comment: "Screenshot OCR status")

    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.borderType = .bezelBorder
    scroll.translatesAutoresizingMaskIntoConstraints = false

    textView.isEditable = true
    textView.isRichText = false
    textView.allowsUndo = true
    textView.font = .systemFont(ofSize: 13)
    textView.textContainerInset = NSSize(width: 6, height: 6)
    textView.autoresizingMask = [.width]
    textView.isVerticallyResizable = true
    textView.isHorizontallyResizable = false
    textView.textContainer?.widthTracksTextView = true
    scroll.documentView = textView

    let copy = NSButton(title: NSLocalizedString("Copy", comment: ""),
                        target: self, action: #selector(copyPlain))
    copy.bezelStyle = .rounded
    copy.keyEquivalent = "c"
    copy.keyEquivalentModifierMask = [.command]

    let copyMarkdown = NSButton(title: NSLocalizedString("Copy as Markdown", comment: ""),
                                target: self, action: #selector(copyMarkdown))
    copyMarkdown.bezelStyle = .rounded
    markdownButton = copyMarkdown

    let copyTSV = NSButton(title: NSLocalizedString("Copy as TSV", comment: ""),
                           target: self, action: #selector(copyTSV))
    copyTSV.bezelStyle = .rounded

    let close = NSButton(title: NSLocalizedString("Close", comment: ""),
                         target: self, action: #selector(closePanel))
    close.bezelStyle = .rounded
    close.keyEquivalent = "\u{1b}"

    let spacer = NSView()
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

    let buttons = NSStackView(views: [copy, copyMarkdown, copyTSV, spacer, close])
    buttons.orientation = .horizontal
    buttons.spacing = 8
    buttons.translatesAutoresizingMaskIntoConstraints = false

    let stack = NSStackView(views: [statusLabel, scroll, buttons])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false

    let container = NSView()
    container.addSubview(stack)
    panel.contentView = container

    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
      stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
      stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
      stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12),
      scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
      scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 220),
      buttons.widthAnchor.constraint(equalTo: stack.widthAnchor)
    ])
  }

  func showBusy(near point: NSPoint?) {
    statusLabel.stringValue = NSLocalizedString("Recognizing…", comment: "Screenshot OCR status")
    textView.string = ""
    textView.isEditable = false
    markdownButton?.isEnabled = false
    present(near: point)
  }

  func show(document: ScreenshotOCRDocument) {
    self.document = document
    textView.isEditable = true
    textView.string = document.markdown

    let format = NSLocalizedString("%d lines recognized", comment: "Screenshot OCR result summary")
    statusLabel.stringValue = String(format: format, document.lineCount)
    markdownButton?.isEnabled = true
    panel.title = NSLocalizedString("Recognized Text", comment: "")
  }

  func showError(_ message: String) {
    statusLabel.stringValue = message
    textView.string = ""
    textView.isEditable = false
    markdownButton?.isEnabled = false
  }

  private func present(near point: NSPoint?) {
    NSApp.activate(ignoringOtherApps: true)
    if let screen = NSScreen.main {
      let visible = screen.visibleFrame
      var origin = NSPoint(
        x: visible.midX - panel.frame.width / 2,
        y: visible.midY - panel.frame.height / 2
      )
      if let point {
        origin = NSPoint(
          x: point.x - panel.frame.width / 2,
          y: point.y - panel.frame.height - 12
        )
      }
      origin.x = min(max(origin.x, visible.minX + 20), visible.maxX - panel.frame.width - 20)
      origin.y = min(max(origin.y, visible.minY + 20), visible.maxY - panel.frame.height - 20)
      panel.setFrameOrigin(origin)
    }
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(textView)
  }

  @objc private func copyPlain() {
    copyToPasteboard(document?.plainText ?? textView.string)
  }

  @objc private func copyMarkdown() {
    copyToPasteboard(document?.markdown ?? textView.string)
  }

  @objc private func copyTSV() {
    copyToPasteboard(document?.tsv ?? textView.string)
  }

  @objc private func copyToPasteboard(_ text: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
    let format = NSLocalizedString("Copied %d characters", comment: "Screenshot OCR copy status")
    statusLabel.stringValue = String(format: format, text.count)
  }

  @objc private func closePanel() {
    panel.orderOut(nil)
    onClose?()
  }
}

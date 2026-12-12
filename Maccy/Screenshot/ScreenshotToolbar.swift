import AppKit

/// 工具条两种形态：标注模式 / 翻译模式。
enum ScreenshotToolbarMode {
  case annotate
  case translate
}

/// 选区下方的工具条。用原生 NSButton，命中可靠、按下有反馈。
final class ScreenshotToolbarView: NSVisualEffectView {
  var onToolChange: ((ScreenshotTool) -> Void)?
  var onColorChange: ((Int) -> Void)?
  var onUndo: (() -> Void)?
  var onAction: ((ScreenshotAction) -> Void)?
  var onToggleTranslation: (() -> Void)?
  var onCopyTranslation: (() -> Void)?
  var onSaveTranslation: (() -> Void)?

  private var annotateItems: [NSView] = []
  private var translateItems: [NSView] = []
  private var items: [NSView] = []
  private var toolButtons: [ScreenshotTool: NSButton] = [:]
  private var colorButtons: [NSButton] = []
  private let toggleButton = NSButton()

  private let palette: [NSColor]
  private var selectedTool: ScreenshotTool = .move
  private var selectedColor = 0

  private(set) var mode: ScreenshotToolbarMode = .annotate

  private let pad: CGFloat = 9
  private let gap: CGFloat = 4
  private let buttonWidth: CGFloat = 38
  private let buttonHeight: CGFloat = 32

  init(palette: [NSColor]) {
    self.palette = palette
    super.init(frame: .zero)
    material = .hudWindow
    blendingMode = .withinWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = 12
    layer?.masksToBounds = true
    build()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  // MARK: - 构建

  private func build() {
    for tool in ScreenshotTool.allCases {
      let button = symbolButton(tool.symbolName, tooltip: tool.label,
                                action: #selector(toolTapped(_:)))
      button.tag = tool.rawValue
      toolButtons[tool] = button
      add(button, to: &annotateItems, width: buttonWidth, height: buttonHeight)
    }

    addSeparator(to: &annotateItems)

    for (index, color) in palette.enumerated() {
      let button = NSButton()
      button.isBordered = false
      button.title = ""
      button.focusRingType = .none
      button.refusesFirstResponder = true
      button.wantsLayer = true
      button.layer?.backgroundColor = color.cgColor
      button.layer?.cornerRadius = 9
      button.layer?.borderColor = NSColor(white: 1, alpha: 0.45).cgColor
      button.layer?.borderWidth = 1.5
      button.target = self
      button.action = #selector(colorTapped(_:))
      button.tag = index
      colorButtons.append(button)
      add(button, to: &annotateItems, width: 20, height: 20)
    }

    addSeparator(to: &annotateItems)

    add(symbolButton("text.viewfinder", tooltip: "识别文字 (⌘O)",
                     action: #selector(ocrTapped)), to: &annotateItems,
        width: buttonWidth, height: buttonHeight)
    add(symbolButton("character.bubble", tooltip: "翻译 (⌘Y)",
                     action: #selector(translateTapped)), to: &annotateItems,
        width: buttonWidth, height: buttonHeight)
    add(symbolButton("arrow.uturn.backward", tooltip: "撤销 (⌘Z)",
                     action: #selector(undoTapped)), to: &annotateItems,
        width: buttonWidth, height: buttonHeight)

    addSeparator(to: &annotateItems)

    add(symbolButton("doc.on.doc", tooltip: "复制 (↩)", action: #selector(copyTapped)),
        to: &annotateItems, width: buttonWidth, height: buttonHeight)
    add(symbolButton("square.and.arrow.down", tooltip: "保存 (⌘S)",
                     action: #selector(saveTapped)), to: &annotateItems,
        width: buttonWidth, height: buttonHeight)
    add(symbolButton("pin", tooltip: "钉在屏幕上 (⌘T)", action: #selector(pinTapped)),
        to: &annotateItems, width: buttonWidth, height: buttonHeight)
    add(symbolButton("xmark", tooltip: "取消 (Esc)", action: #selector(cancelTapped)),
        to: &annotateItems, width: buttonWidth, height: buttonHeight)

    // 翻译模式
    toggleButton.title = "原文"
    toggleButton.bezelStyle = .rounded
    toggleButton.controlSize = .regular
    toggleButton.font = .systemFont(ofSize: 12, weight: .medium)
    toggleButton.target = self
    toggleButton.action = #selector(toggleTranslationTapped)
    toggleButton.refusesFirstResponder = true
    add(toggleButton, to: &translateItems, width: 62, height: buttonHeight)

    addSeparator(to: &translateItems)

    add(symbolButton("doc.on.doc", tooltip: "复制译文", action: #selector(copyTranslationTapped)),
        to: &translateItems, width: buttonWidth, height: buttonHeight)
    add(symbolButton("square.and.arrow.down", tooltip: "保存翻译后的图片",
                     action: #selector(saveTranslationTapped)),
        to: &translateItems, width: buttonWidth, height: buttonHeight)
    add(symbolButton("xmark", tooltip: "关闭", action: #selector(cancelTapped)),
        to: &translateItems, width: buttonWidth, height: buttonHeight)

    for view in annotateItems + translateItems where !subviews.contains(view) {
      addSubview(view)
    }
    applyMode()
    refreshToolHighlight()
    refreshColorHighlight()
  }

  private func symbolButton(_ symbol: String, tooltip: String, action: Selector) -> NSButton {
    let button = NSButton()
    button.isBordered = false
    button.title = ""
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)?
      .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .medium))
    button.imagePosition = .imageOnly
    button.imageScaling = .scaleProportionallyDown
    button.contentTintColor = .white
    button.focusRingType = .none
    button.refusesFirstResponder = true
    button.wantsLayer = true
    button.layer?.cornerRadius = 7
    button.target = self
    button.action = action
    button.toolTip = tooltip
    return button
  }

  private func addSeparator(to list: inout [NSView]) {
    let line = NSView()
    line.wantsLayer = true
    line.layer?.backgroundColor = NSColor(white: 1, alpha: 0.18).cgColor
    add(line, to: &list, width: 1, height: 20)
  }

  private func add(_ view: NSView, to list: inout [NSView], width: CGFloat, height: CGFloat) {
    view.frame = NSRect(x: 0, y: 0, width: width, height: height)
    list.append(view)
  }

  // MARK: - 模式

  func setMode(_ mode: ScreenshotToolbarMode) {
    guard mode != self.mode else { return }
    self.mode = mode
    applyMode()
    needsLayout = true
    superview?.needsLayout = true
  }

  func setShowingTranslation(_ showing: Bool) {
    toggleButton.title = showing ? "原文" : "译文"
  }

  private func applyMode() {
    let active = mode == .annotate ? annotateItems : translateItems
    let inactive = mode == .annotate ? translateItems : annotateItems

    for view in active { view.isHidden = false }
    for view in inactive { view.isHidden = true }
    items = active
    invalidateIntrinsicContentSize()
    needsLayout = true
  }

  // MARK: - 尺寸与布局

  override var intrinsicContentSize: NSSize {
    var width = pad * 2
    for (index, view) in items.enumerated() {
      if index > 0 { width += gap }
      width += view.frame.width
    }
    let tallest = items.map(\.frame.height).max() ?? buttonHeight
    return NSSize(width: ceil(width), height: ceil(tallest + (pad - 6) * 2))
  }

  override func layout() {
    super.layout()
    var x = pad
    for view in items {
      view.frame.origin = NSPoint(x: x, y: (bounds.height - view.frame.height) / 2)
      x += view.frame.width + gap
    }
  }

  private func refreshToolHighlight() {
    for (tool, button) in toolButtons {
      button.layer?.backgroundColor = tool == selectedTool
        ? NSColor(white: 1, alpha: 0.26).cgColor
        : NSColor.clear.cgColor
    }
  }

  private func refreshColorHighlight() {
    for (index, button) in colorButtons.enumerated() {
      let active = index == selectedColor
      button.layer?.borderColor = active
        ? NSColor(white: 1, alpha: 1).cgColor
        : NSColor(white: 1, alpha: 0.35).cgColor
      button.layer?.borderWidth = active ? 2.5 : 1.2
    }
  }

  // MARK: - 动作

  @objc private func toolTapped(_ sender: NSButton) {
    guard let tool = ScreenshotTool(rawValue: sender.tag) else { return }
    selectedTool = tool
    refreshToolHighlight()
    onToolChange?(tool)
  }

  @objc private func colorTapped(_ sender: NSButton) {
    selectedColor = sender.tag
    refreshColorHighlight()
    onColorChange?(sender.tag)
  }

  @objc private func toggleTranslationTapped() { onToggleTranslation?() }
  @objc private func copyTranslationTapped() { onCopyTranslation?() }
  @objc private func saveTranslationTapped() { onSaveTranslation?() }
  @objc private func ocrTapped() { onAction?(.ocr) }
  @objc private func translateTapped() { onAction?(.translate) }
  @objc private func undoTapped() { onUndo?() }
  @objc private func copyTapped() { onAction?(.copy) }
  @objc private func saveTapped() { onAction?(.save) }
  @objc private func pinTapped() { onAction?(.pin) }
  @objc private func cancelTapped() { onAction?(.cancel) }
}

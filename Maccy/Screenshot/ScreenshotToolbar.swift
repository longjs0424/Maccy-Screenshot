import AppKit

/// 选区下方的工具条。用原生 NSButton，命中可靠、按下有反馈。
final class ScreenshotToolbarView: NSVisualEffectView {
  var onToolChange: ((ScreenshotTool) -> Void)?
  var onColorChange: ((Int) -> Void)?
  var onUndo: (() -> Void)?
  var onAction: ((ScreenshotAction) -> Void)?

  private var items: [NSView] = []
  private var toolButtons: [ScreenshotTool: NSButton] = [:]
  private var colorButtons: [NSButton] = []

  private let palette: [NSColor]
  private var selectedTool: ScreenshotTool = .move
  private var selectedColor = 0

  private let pad: CGFloat = 7
  private let gap: CGFloat = 3

  init(palette: [NSColor]) {
    self.palette = palette
    super.init(frame: .zero)
    material = .hudWindow
    blendingMode = .withinWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.masksToBounds = true
    build()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  private func build() {
    for tool in ScreenshotTool.allCases {
      let button = symbolButton(tool.symbolName, tooltip: tool.label,
                                action: #selector(toolTapped(_:)))
      button.tag = tool.rawValue
      toolButtons[tool] = button
      add(button, width: 28, height: 24)
    }

    addSeparator()

    for (index, color) in palette.enumerated() {
      let button = NSButton()
      button.isBordered = false
      button.title = ""
      button.focusRingType = .none
      button.refusesFirstResponder = true
      button.wantsLayer = true
      button.layer?.backgroundColor = color.cgColor
      button.layer?.cornerRadius = 7
      button.layer?.borderColor = NSColor(white: 1, alpha: 0.45).cgColor
      button.layer?.borderWidth = 1.5
      button.target = self
      button.action = #selector(colorTapped(_:))
      button.tag = index
      colorButtons.append(button)
      add(button, width: 15, height: 15)
    }

    addSeparator()

    add(symbolButton("text.viewfinder", tooltip: "Recognize text (⌘O)",
                     action: #selector(ocrTapped)), width: 28, height: 24)
    add(symbolButton("character.bubble", tooltip: "Translate (⌘Y)",
                     action: #selector(translateTapped)), width: 28, height: 24)
    add(symbolButton("arrow.uturn.backward", tooltip: "Undo (⌘Z)",
                     action: #selector(undoTapped)), width: 28, height: 24)

    addSeparator()

    add(symbolButton("doc.on.doc", tooltip: "Copy (↩)", action: #selector(copyTapped)),
        width: 28, height: 24)
    add(symbolButton("square.and.arrow.down", tooltip: "Save (⌘S)",
                     action: #selector(saveTapped)), width: 28, height: 24)
    add(symbolButton("pin", tooltip: "Pin on screen (⌘T)", action: #selector(pinTapped)),
        width: 28, height: 24)
    add(symbolButton("xmark", tooltip: "Cancel (Esc)", action: #selector(cancelTapped)),
        width: 28, height: 24)

    refreshToolHighlight()
    refreshColorHighlight()
  }

  private func symbolButton(_ symbol: String, tooltip: String, action: Selector) -> NSButton {
    let button = NSButton()
    button.isBordered = false
    button.title = ""
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
    button.imagePosition = .imageOnly
    button.imageScaling = .scaleProportionallyDown
    button.contentTintColor = .white
    button.focusRingType = .none
    // 保持焦点留在覆盖视图上，Esc / ↩ 才能稳定生效
    button.refusesFirstResponder = true
    button.wantsLayer = true
    button.layer?.cornerRadius = 5
    button.target = self
    button.action = action
    button.toolTip = tooltip
    return button
  }

  private func addSeparator() {
    let line = NSView()
    line.wantsLayer = true
    line.layer?.backgroundColor = NSColor(white: 1, alpha: 0.18).cgColor
    add(line, width: 1, height: 16)
  }

  private func add(_ view: NSView, width: CGFloat, height: CGFloat) {
    view.frame = NSRect(x: 0, y: 0, width: width, height: height)
    addSubview(view)
    items.append(view)
  }

  override var intrinsicContentSize: NSSize {
    var width = pad * 2
    for (index, view) in items.enumerated() {
      if index > 0 { width += gap }
      width += view.frame.width
    }
    let tallest = items.map(\.frame.height).max() ?? 24
    return NSSize(width: ceil(width), height: ceil(tallest + (pad - 4) * 2))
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

  @objc private func ocrTapped() { onAction?(.ocr) }
  @objc private func translateTapped() { onAction?(.translate) }
  @objc private func undoTapped() { onUndo?() }
  @objc private func copyTapped() { onAction?(.copy) }
  @objc private func saveTapped() { onAction?(.save) }
  @objc private func pinTapped() { onAction?(.pin) }
  @objc private func cancelTapped() { onAction?(.cancel) }
}

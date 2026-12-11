import AppKit

/// 置顶钉图：无边框浮窗，拖动移动、滚轮缩放、双击关闭、右键菜单。
final class ScreenshotPinPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

final class ScreenshotPinView: NSView {
  private let image: NSImage
  private var zoom: CGFloat = 1
  private var dragStartMouse: NSPoint = .zero
  private var dragStartFrame: NSRect = .zero

  private static let minZoom: CGFloat = 0.2
  private static let maxZoom: CGFloat = 6

  init(image: NSImage) {
    self.image = image
    super.init(frame: NSRect(origin: .zero, size: image.size))
    wantsLayer = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override var isFlipped: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func draw(_ dirtyRect: NSRect) {
    image.draw(in: bounds)
    NSColor(white: 1, alpha: 0.35).setStroke()
    let border = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
    border.lineWidth = 1
    border.stroke()
  }

  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      window?.close()
      return
    }
    dragStartMouse = NSEvent.mouseLocation
    dragStartFrame = window?.frame ?? .zero
  }

  override func mouseDragged(with event: NSEvent) {
    guard let window else { return }
    let current = NSEvent.mouseLocation
    window.setFrameOrigin(NSPoint(
      x: dragStartFrame.origin.x + current.x - dragStartMouse.x,
      y: dragStartFrame.origin.y + current.y - dragStartMouse.y
    ))
  }

  override func scrollWheel(with event: NSEvent) {
    guard let window else { return }
    let delta = event.hasPreciseScrollingDeltas
      ? event.scrollingDeltaY
      : event.scrollingDeltaY * 4
    let next = min(max(zoom * (1 + delta * 0.01), Self.minZoom), Self.maxZoom)
    guard abs(next - zoom) > 0.0001 else { return }

    let oldFrame = window.frame
    zoom = next
    let size = NSSize(width: image.size.width * zoom, height: image.size.height * zoom)
    window.setFrame(
      NSRect(x: oldFrame.minX, y: oldFrame.maxY - size.height,
             width: size.width, height: size.height),
      display: true
    )
  }

  override func rightMouseDown(with event: NSEvent) {
    let menu = NSMenu()
    let copy = NSMenuItem(title: NSLocalizedString("Copy", comment: ""),
                          action: #selector(copyImage), keyEquivalent: "")
    copy.target = self
    menu.addItem(copy)

    let close = NSMenuItem(title: NSLocalizedString("Close", comment: ""),
                           action: #selector(closePin), keyEquivalent: "")
    close.target = self
    menu.addItem(close)

    NSMenu.popUpContextMenu(menu, with: event, for: self)
  }

  @objc private func copyImage() {
    guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    if let png = rep.representation(using: .png, properties: [:]) {
      pasteboard.setData(png, forType: .png)
    }
  }

  @objc private func closePin() {
    window?.close()
  }
}

enum ScreenshotPinFactory {
  @MainActor
  static func pin(_ rep: NSBitmapImageRep, scale: CGFloat) -> ScreenshotPinPanel? {
    guard let cgImage = rep.cgImage else { return nil }
    let size = NSSize(
      width: CGFloat(rep.pixelsWide) / max(scale, 1),
      height: CGFloat(rep.pixelsHigh) / max(scale, 1)
    )
    let image = NSImage(cgImage: cgImage, size: size)

    let panel = ScreenshotPinPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.isMovableByWindowBackground = false
    panel.contentView = ScreenshotPinView(image: image)

    if let screen = NSScreen.main {
      let mouse = NSEvent.mouseLocation
      let visible = screen.visibleFrame
      var origin = NSPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2)
      origin.x = min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - size.width))
      origin.y = min(max(origin.y, visible.minY), max(visible.minY, visible.maxY - size.height))
      panel.setFrameOrigin(origin)
    }

    panel.orderFrontRegardless()
    return panel
  }
}

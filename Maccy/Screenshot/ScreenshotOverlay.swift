import AppKit

enum ScreenshotAction {
  case copy, save, pin, ocr, translate, cancel
}

/// 八向控制点 + 选区 + 工具栏的交互视图。
final class ScreenshotOverlayView: NSView {
  private let screenshot: NSImage
  private let captureScale: CGFloat

  var onAction: ((ScreenshotAction) -> Void)?
  var onToggleTranslation: (() -> Void)?
  var onCopyTranslation: (() -> Void)?
  var onSaveTranslation: (() -> Void)?

  enum TranslationDisplay {
    case idle
    case loading
    case ready(NSBitmapImageRep)
    case failed(String)
  }

  private(set) var translation: TranslationDisplay = .idle
  private var showingTranslation = true

  var translatedRep: NSBitmapImageRep? {
    if case .ready(let rep) = translation { return rep }
    return nil
  }

  private(set) var selection: CGRect?
  private var annotations: [ScreenshotAnnotation] = []
  private var selectedAnnotation: Int?
  private var dragGrab: AnnotationGrab?
  private var dragAnchorPoint: CGPoint = .zero
  private var dragOriginalPoints: [CGPoint] = []

  /// 标注的可拖拽部位
  private enum AnnotationGrab {
    case start, end
    case corner(Int)
  }
  private var inProgress: ScreenshotAnnotation?

  private var tool: ScreenshotTool = .move
  private var colorIndex = 0

  private enum DragMode {
    case none, create, move, resize(ScreenshotGeometry.Handle), draw
    case annotationPoint(Int, AnnotationGrab)
    case annotationBody(Int)
  }

  private var dragMode: DragMode = .none
  private var dragStart: CGPoint = .zero
  private var selectionAtDragStart: CGRect = .zero

  private var toolbar: ScreenshotToolbarView!
  private var tracking: NSTrackingArea?
  private static let palette: [NSColor] = [
    .systemRed,
    .systemOrange,
    .systemYellow,
    .systemGreen,
    .systemBlue,
    .white
  ]

  init(frame: NSRect, screenshot: NSImage, scale: CGFloat) {
    self.screenshot = screenshot
    self.captureScale = scale > 0 ? scale : 1
    super.init(frame: frame)
    wantsLayer = true
    buildToolbar()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(rect: bounds,
                              options: [.mouseMoved, .activeAlways, .inVisibleRect],
                              owner: self)
    addTrackingArea(area)
    tracking = area
  }

  /// 悬停在形状上时给光标反馈：端点/角可缩放，本体可拖动；其余情况用普通箭头，
  /// 只在拖拽框选的过程中才临时换成十字，避免十字挡着不方便点击。
  override func mouseMoved(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)

    if !toolbar.isHidden, toolbar.frame.contains(point) {
      NSCursor.arrow.set()
      return
    }

    if let index = annotationIndex(at: point, tolerance: 20) {
      if grabPoint(of: annotations[index], near: point) != nil {
        NSCursor.resizeLeftRight.set()
      } else {
        NSCursor.openHand.set()
      }
      return
    }

    NSCursor.arrow.set()
  }

  override var isFlipped: Bool { false }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private func buildToolbar() {
    let bar = ScreenshotToolbarView(palette: Self.palette)
    bar.isHidden = true
    bar.onToolChange = { [weak self] tool in
      guard let self else { return }
      self.tool = tool
      self.window?.invalidateCursorRects(for: self)
    }
    bar.onColorChange = { [weak self] index in
      self?.colorIndex = index
    }
    bar.onUndo = { [weak self] in self?.undo() }
    bar.onAction = { [weak self] action in self?.onAction?(action) }
    bar.onToggleTranslation = { [weak self] in self?.toggleTranslation() }
    bar.onCopyTranslation = { [weak self] in self?.onCopyTranslation?() }
    bar.onSaveTranslation = { [weak self] in self?.onSaveTranslation?() }
    addSubview(bar)
    toolbar = bar
  }

  // MARK: - 绘制

  override func draw(_ dirtyRect: NSRect) {
    screenshot.draw(in: bounds)

    if let selection, selection.width > 0.5, selection.height > 0.5 {
      drawDimming(keeping: selection)
      drawTranslation(in: selection)
      drawSelectionFrame(selection)
      if !isShowingTranslation {
        drawSizeLabel(for: selection)
      }
      drawTranslationStatus(in: selection)
    } else {
      NSColor(calibratedWhite: 0, alpha: 0.45).setFill()
      bounds.fill()
      drawHint()
    }

    for annotation in annotations {
      annotation.draw()
    }
    drawAnnotationSelection()
    inProgress?.draw()
  }

  private func drawDimming(keeping selection: CGRect) {
    let dim = NSBezierPath(rect: bounds)
    dim.append(NSBezierPath(rect: selection))
    dim.windingRule = .evenOdd
    NSColor(calibratedWhite: 0, alpha: 0.45).setFill()
    dim.fill()
  }

  /// 把译文原地盖在选区上——和微信截图翻译一样，不另开窗口。
  private func drawTranslation(in selection: CGRect) {
    guard isShowingTranslation, let rep = translatedRep, let cgImage = rep.cgImage else { return }
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: selection).addClip()
    NSImage(cgImage: cgImage, size: selection.size).draw(in: selection)
    NSGraphicsContext.restoreGraphicsState()
  }

  private func drawTranslationStatus(in selection: CGRect) {
    let message: String?
    switch translation {
    case .loading:
      message = "翻译中…（首次会提示下载语言包）"
    case .failed(let text):
      message = "翻译失败：\(text)"
    default:
      message = nil
    }
    guard let message else { return }

    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 12, weight: .medium),
      .foregroundColor: NSColor.white
    ]
    let text = message as NSString
    let size = text.size(withAttributes: attributes)
    let box = CGRect(x: selection.midX - size.width / 2 - 12,
                     y: selection.midY - size.height / 2 - 7,
                     width: size.width + 24,
                     height: size.height + 14)
    let path = NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7)
    NSColor(calibratedWhite: 0, alpha: 0.72).setFill()
    path.fill()
    text.draw(at: CGPoint(x: box.minX + 12, y: box.minY + 7), withAttributes: attributes)
  }

  private func drawSelectionFrame(_ selection: CGRect) {
    NSColor.controlAccentColor.setStroke()
    let border = NSBezierPath(rect: selection)
    border.lineWidth = 1
    border.stroke()

    guard !isShowingTranslation else { return }
    for handle in ScreenshotGeometry.Handle.allCases {
      let center = handle.point(in: selection)
      let rect = CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7)
      let path = NSBezierPath(rect: rect)
      NSColor.white.setFill()
      path.fill()
      NSColor.controlAccentColor.setStroke()
      path.lineWidth = 1
      path.stroke()
    }
  }

  private func drawSizeLabel(for selection: CGRect) {
    let width = Int((selection.width * captureScale).rounded())
    let height = Int((selection.height * captureScale).rounded())
    let text = "\(width) × \(height)" as NSString
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
      .foregroundColor: NSColor.white
    ]
    let textSize = text.size(withAttributes: attributes)
    let boxWidth = textSize.width + 12
    let boxHeight = textSize.height + 6

    var origin = CGPoint(x: selection.minX, y: selection.maxY + 6)
    if origin.y + boxHeight > bounds.maxY - 2 {
      origin.y = selection.maxY - boxHeight - 6
    }
    var box = CGRect(x: origin.x, y: origin.y, width: boxWidth, height: boxHeight)
    box.origin.x = min(max(box.minX, bounds.minX + 2), bounds.maxX - boxWidth - 2)

    let path = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
    NSColor(calibratedWhite: 0, alpha: 0.72).setFill()
    path.fill()
    text.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: attributes)
  }

  private func drawHint() {
    let text = "Drag to select    ·    Esc to cancel" as NSString
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 13, weight: .medium),
      .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.9)
    ]
    let textSize = text.size(withAttributes: attributes)
    let box = CGRect(
      x: bounds.midX - textSize.width / 2 - 14,
      y: bounds.midY - textSize.height / 2 - 8,
      width: textSize.width + 28,
      height: textSize.height + 16
    )
    let path = NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8)
    NSColor(calibratedWhite: 0, alpha: 0.6).setFill()
    path.fill()
    text.draw(at: CGPoint(x: box.minX + 14, y: box.minY + 8), withAttributes: attributes)
  }

  // MARK: - 鼠标

  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)

    guard let selection, selection.width > 1, selection.height > 1 else {
      beginNewSelection(at: point)
      return
    }

    // 按住已画的形状：靠近端点/角 → 缩放；按在形状身上 → 移动
    if let index = annotationIndex(at: point, tolerance: 20) {
      selectedAnnotation = index
      if let grab = grabPoint(of: annotations[index], near: point) {
        beginAnnotationDrag(index: index, grab: grab, at: point)
      } else {
        beginAnnotationDrag(index: index, grab: nil, at: point)
      }
      needsDisplay = true
      return
    }

    if selectedAnnotation != nil {
      selectedAnnotation = nil
      needsDisplay = true
    }

    if selection.contains(point), tool != .move {
      dragMode = .draw
      dragStart = point
      inProgress = ScreenshotAnnotation(
        tool: tool,
        color: Self.palette[colorIndex],
        lineWidth: 3,
        points: [point]
      )
      return
    }

    if let handle = ScreenshotGeometry.hitHandle(point, in: selection) {
      dragMode = .resize(handle)
      dragStart = point
      selectionAtDragStart = selection
      return
    }

    if selection.contains(point) {
      dragMode = .move
      dragStart = point
      selectionAtDragStart = selection
      return
    }

    beginNewSelection(at: point)
  }

  private func beginNewSelection(at point: CGPoint) {
    dragMode = .create
    NSCursor.crosshair.set()
    dragStart = point
    selection = CGRect(origin: point, size: .zero)
    updateToolbar()
    needsDisplay = true
  }

  override func mouseDragged(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)

    switch dragMode {
    case .create:
      NSCursor.crosshair.set()
      selection = ScreenshotGeometry.rect(from: dragStart, to: point)
    case .move:
      var rect = selectionAtDragStart
      rect.origin.x += point.x - dragStart.x
      rect.origin.y += point.y - dragStart.y
      selection = ScreenshotGeometry.clamp(
        ScreenshotGeometry.snap(rect, scale: captureScale),
        to: bounds
      )
    case .resize(let handle):
      selection = ScreenshotGeometry.resize(selectionAtDragStart, handle: handle, to: point)
    case .draw:
      inProgress?.points.append(point)
    case .annotationPoint(let index, let grab):
      guard index < annotations.count else { break }
      switch grab {
      case .start:
        annotations[index].points[0] = point
      case .end:
        if !annotations[index].points.isEmpty {
          annotations[index].points[annotations[index].points.count - 1] = point
        }
      case .corner:
        annotations[index].points = [dragAnchorPoint, point]
      }
    case .annotationBody(let index):
      guard index < annotations.count else { break }
      let dx = point.x - dragStart.x
      let dy = point.y - dragStart.y
      annotations[index].points = dragOriginalPoints.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    case .none:
      break
    }

    needsDisplay = true
    updateToolbar()
  }

  override func mouseUp(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)

    switch dragMode {
    case .create:
      let raw = ScreenshotGeometry.rect(from: dragStart, to: point)
      if raw.width < 3 || raw.height < 3 {
        selection = nil
      } else {
        selection = ScreenshotGeometry.clamp(
          ScreenshotGeometry.snap(raw, scale: captureScale),
          to: bounds
        )
      }
    case .resize:
      if let selection {
        self.selection = ScreenshotGeometry.clamp(
          ScreenshotGeometry.snap(selection, scale: captureScale),
          to: bounds
        )
      }
    case .draw:
      if let inProgress, inProgress.points.count > 1 {
        annotations.append(inProgress)
        selectedAnnotation = annotations.count - 1
      }
      inProgress = nil
    case .annotationPoint(let index, let grab):
      normalizeAnnotation(at: index, grab: grab)
    case .annotationBody:
      break
    case .move, .none:
      break
    }

    dragMode = .none
    NSCursor.arrow.set()
    needsDisplay = true
    updateToolbar()
  }

  private func updateToolbar() {
    guard let selection, selection.width >= 12, selection.height >= 12 else {
      toolbar.isHidden = true
      return
    }
    let size = toolbar.intrinsicContentSize
    let origin = ScreenshotGeometry.toolbarOrigin(
      selection: selection,
      toolbarSize: size,
      bounds: bounds
    )
    toolbar.frame = NSRect(origin: origin, size: size)
    toolbar.isHidden = false
    toolbar.needsLayout = true
  }

  // MARK: - 翻译显示

  func setTranslationLoading() {
    translation = .loading
    toolbar.setMode(.translate)
    needsDisplay = true
    updateToolbar()
  }

  func setTranslationImage(_ rep: NSBitmapImageRep) {
    translation = .ready(rep)
    showingTranslation = true
    toolbar.setMode(.translate)
    toolbar.setShowingTranslation(true)
    needsDisplay = true
    updateToolbar()
  }

  func setTranslationError(_ message: String) {
    translation = .failed(message)
    needsDisplay = true
    updateToolbar()
  }

  func toggleTranslation() {
    guard case .ready = translation else { return }
    showingTranslation.toggle()
    toolbar.setShowingTranslation(showingTranslation)
    needsDisplay = true
  }

  var isShowingTranslation: Bool {
    if case .ready = translation { return showingTranslation }
    return false
  }

  // MARK: - 键盘

  override func keyDown(with event: NSEvent) {
    if handleKey(event) || handleArrowKey(event) { return }
    super.keyDown(with: event)
  }

  private func handleKey(_ event: NSEvent) -> Bool {
    if event.modifierFlags.contains(.command) {
      switch event.charactersIgnoringModifiers?.lowercased() {
      case "z":
        undo(); return true
      case "s":
        onAction?(.save); return true
      case "c":
        onAction?(.copy); return true
      case "t":
        onAction?(.pin); return true
      case "o":
        onAction?(.ocr); return true
      case "y":
        onAction?(.translate); return true
      default:
        return false
      }
    }

    switch event.keyCode {
    case 53:
      onAction?(.cancel)
      return true
    case 36, 76:
      onAction?(.copy)
      return true
    case 51, 117:
      undo()
      return true
    default:
      return false
    }
  }

  private func handleArrowKey(_ event: NSEvent) -> Bool {
    guard var selection else { return false }
    let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
    var dx: CGFloat = 0
    var dy: CGFloat = 0
    switch event.keyCode {
    case 123: dx = -step
    case 124: dx = step
    case 125: dy = -step
    case 126: dy = step
    default: return false
    }
    selection.origin.x += dx
    selection.origin.y += dy
    self.selection = ScreenshotGeometry.clamp(selection, to: bounds)
    needsDisplay = true
    updateToolbar()
    return true
  }

  // MARK: - 标注选中与编辑

  private func beginAnnotationDrag(index: Int, grab: AnnotationGrab?, at point: CGPoint) {
    guard index < annotations.count else { return }
    dragStart = point
    dragGrab = grab
    dragOriginalPoints = annotations[index].points

    if let grab {
      if case .corner(let corner) = grab, annotations[index].points.count >= 2 {
        let rect = ScreenshotGeometry.rect(from: annotations[index].points[0],
                                           to: annotations[index].points[1])
        dragAnchorPoint = Self.oppositeCorner(of: rect, corner: corner)
      }
      dragMode = .annotationPoint(index, grab)
    } else {
      dragMode = .annotationBody(index)
    }
  }

  private static func oppositeCorner(of rect: CGRect, corner: Int) -> CGPoint {
    switch corner {
    case 0: return CGPoint(x: rect.maxX, y: rect.minY)  // 拖左上 → 固定右下
    case 1: return CGPoint(x: rect.minX, y: rect.minY)  // 拖右上 → 固定左下
    case 2: return CGPoint(x: rect.minX, y: rect.maxY)  // 拖右下 → 固定左上
    default: return CGPoint(x: rect.maxX, y: rect.maxY) // 拖左下 → 固定右上
    }
  }

  /// 鼠标是否落在已选标注的控制点上
  private func grabPoint(of annotation: ScreenshotAnnotation,
                         near point: CGPoint) -> AnnotationGrab? {
    switch annotation.tool {
    case .arrow:
      guard let first = annotation.points.first, let last = annotation.points.last else { return nil }
      if hypot(point.x - first.x, point.y - first.y) <= 24 { return .start }
      if hypot(point.x - last.x, point.y - last.y) <= 24 { return .end }
    case .rect:
      guard annotation.points.count >= 2 else { return nil }
      let rect = ScreenshotGeometry.rect(from: annotation.points[0], to: annotation.points[1])
      let corners = Self.corners(of: rect)
      for (index, corner) in corners.enumerated()
      where hypot(point.x - corner.x, point.y - corner.y) <= 24 {
        return .corner(index)
      }
    case .pen, .move:
      break
    }
    return nil
  }

  private static func corners(of rect: CGRect) -> [CGPoint] {
    [CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY),
     CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.minX, y: rect.minY)]
  }

  /// 命中最上层的标注
  private func annotationIndex(at point: CGPoint, tolerance: CGFloat = 12) -> Int? {
    for index in annotations.indices.reversed() where hitsBody(annotations[index], point, tolerance: tolerance) {
      return index
    }
    return nil
  }

  private func hitsBody(_ annotation: ScreenshotAnnotation,
                        _ point: CGPoint,
                        tolerance: CGFloat = 12) -> Bool {
    switch annotation.tool {
    case .rect:
      guard annotation.points.count >= 2 else { return false }
      let rect = ScreenshotGeometry.rect(from: annotation.points[0], to: annotation.points[1])
      // 边框附近或内部都算「按在矩形上」
      return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
    case .arrow:
      guard let start = annotation.points.first, let end = annotation.points.last else { return false }
      return Self.distance(from: point, toSegment: start, end) <= max(tolerance, 12)
    case .pen:
      return annotation.points.contains { hypot($0.x - point.x, $0.y - point.y) <= max(tolerance, 10) }
    case .move:
      return false
    }
  }

  private static func distance(from point: CGPoint, toSegment start: CGPoint, _ end: CGPoint) -> CGFloat {
    let dx = end.x - start.x
    let dy = end.y - start.y
    let lengthSquared = dx * dx + dy * dy
    guard lengthSquared > 0.0001 else { return hypot(point.x - start.x, point.y - start.y) }
    var t = ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared
    t = min(max(t, 0), 1)
    let projection = CGPoint(x: start.x + t * dx, y: start.y + t * dy)
    return hypot(point.x - projection.x, point.y - projection.y)
  }

  private func bounds(of annotation: ScreenshotAnnotation) -> CGRect {
    guard let first = annotation.points.first else { return .zero }
    var rect = CGRect(origin: first, size: .zero)
    for point in annotation.points.dropFirst() {
      rect = rect.union(CGRect(origin: point, size: .zero))
    }
    return rect
  }

  private func grabPoints(of annotation: ScreenshotAnnotation) -> [CGPoint] {
    switch annotation.tool {
    case .arrow:
      return [annotation.points.first, annotation.points.last].compactMap { $0 }
    case .rect:
      guard annotation.points.count >= 2 else { return [] }
      return Self.corners(of: ScreenshotGeometry.rect(from: annotation.points[0],
                                                      to: annotation.points[1]))
    case .pen, .move:
      return []
    }
  }

  private func drawAnnotationSelection() {
    guard let index = selectedAnnotation, index < annotations.count else { return }
    let annotation = annotations[index]
    guard !annotation.points.isEmpty else { return }

    let box = bounds(of: annotation).insetBy(dx: -6, dy: -6)
    NSColor.controlAccentColor.setStroke()
    let path = NSBezierPath(rect: box)
    path.lineWidth = 1
    let pattern: [CGFloat] = [4, 3]
    path.setLineDash(pattern, count: 2, phase: 0)
    path.stroke()

    for point in grabPoints(of: annotation) {
      let rect = CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)
      NSColor.white.setFill()
      NSBezierPath(ovalIn: rect).fill()
      NSColor.controlAccentColor.setStroke()
      let circle = NSBezierPath(ovalIn: rect)
      circle.lineWidth = 1
      circle.stroke()
    }
  }

  /// 矩形拖角后把两个对角点规范成正矩形
  private func normalizeAnnotation(at index: Int, grab: AnnotationGrab) {
    guard index < annotations.count else { return }
    guard case .corner = grab, annotations[index].points.count >= 2 else { return }
    let rect = ScreenshotGeometry.rect(from: annotations[index].points[0],
                                       to: annotations[index].points[1])
    annotations[index].points = [CGPoint(x: rect.minX, y: rect.minY),
                                 CGPoint(x: rect.maxX, y: rect.maxY)]
  }

  func undo() {
    if inProgress != nil {
      inProgress = nil
    } else if let index = selectedAnnotation, index < annotations.count {
      annotations.remove(at: index)
      selectedAnnotation = nil
    } else if !annotations.isEmpty {
      annotations.removeLast()
    }
    needsDisplay = true
  }

  // MARK: - 产出

  func renderResult() -> NSBitmapImageRep? {
    guard let selection, selection.width >= 1, selection.height >= 1 else { return nil }
    return ScreenshotRenderer.render(
      screenshot: screenshot,
      selection: selection,
      annotations: annotations,
      scale: captureScale
    )
  }

  // MARK: - 测试钩子（供验收台调用，不影响正常使用）

  func debugSelectTool(_ tool: ScreenshotTool) {
    self.tool = tool
  }

  var debugAnnotations: [ScreenshotAnnotation] { annotations }

  var debugSelectedIndex: Int? { selectedAnnotation }

  /// 离屏预览用：不经过鼠标也能摆好选区与标注。
  func configureForPreview(selection: CGRect, annotations: [ScreenshotAnnotation]) {
    self.selection = selection
    self.annotations = annotations
    self.selectedAnnotation = annotations.isEmpty ? nil : annotations.count - 1
    needsDisplay = true
    updateToolbar()
  }
}

/// 覆盖层窗口：无边框、全屏、置顶，接收键盘。
final class ScreenshotOverlayPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

@MainActor
final class ScreenshotOverlayController {
  private let panel: ScreenshotOverlayPanel
  private let view: ScreenshotOverlayView
  private let onFinish: (ScreenshotAction, NSBitmapImageRep?) -> Void
  private var finished = false
  private var translationTask: AnyObject?

  init(
    screen: NSScreen,
    image: CGImage,
    scale: CGFloat,
    onFinish: @escaping (ScreenshotAction, NSBitmapImageRep?) -> Void
  ) {
    self.onFinish = onFinish

    let frame = screen.frame
    let nsImage = NSImage(cgImage: image, size: frame.size)

    panel = ScreenshotOverlayPanel(
      contentRect: frame,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    view = ScreenshotOverlayView(frame: NSRect(origin: .zero, size: frame.size),
                                 screenshot: nsImage,
                                 scale: scale)

    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = false
    panel.isMovable = false
    panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.contentView = view
    panel.setFrame(frame, display: true)

    view.onAction = { [weak self] action in
      guard let self else { return }
      if action == .translate {
        self.startTranslation()
        return
      }
      self.finish(action)
    }
    view.onCopyTranslation = { [weak self] in self?.copyTranslated() }
    view.onSaveTranslation = { [weak self] in self?.saveTranslated() }
  }

  func show() {
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
    panel.orderFrontRegardless()
    panel.makeFirstResponder(view)
  }

  // MARK: - 翻译（原地显示）

  private func startTranslation() {
    guard let rep = view.renderResult(), let cgImage = rep.cgImage else { return }
    guard #available(macOS 15.0, *) else {
      view.setTranslationError("需要 macOS 15 或更高版本")
      return
    }
    view.setTranslationLoading()

    let box = ScreenshotImageBox(image: cgImage)
    Task { @MainActor in
      do {
        let document = try await ScreenshotOCRService.recognize(box)
        let blocks = ScreenshotBlockBuilder.blocks(from: document.items)
        guard !blocks.isEmpty else {
          self.view.setTranslationError("没有识别到文字")
          return
        }
        let languagePair = ScreenshotTargetLanguage.resolve(for: blocks.map(\.text))
        NSLog("sniplite: translate \(languagePair.source.minimalIdentifier) → \(languagePair.target.minimalIdentifier)")
        let task = ScreenshotTranslationTask(source: languagePair.source, target: languagePair.target)
        self.translationTask = task
        task.run(texts: blocks.map(\.text), host: self.view) { [weak self] result in
          guard let self else { return }
          switch result {
          case .success(let texts):
            guard let composed = ScreenshotTranslationRenderer.compose(
              base: rep,
              entries: zip(blocks, texts).map { .init(block: $0.0, translated: $0.1) }
            ) else {
              self.view.setTranslationError("译文排版失败")
              return
            }
            self.view.setTranslationImage(composed)
          case .failure(let error):
            NSLog("sniplite: translation failed: \(error)")
            self.view.setTranslationError(error.localizedDescription)
          }
        }
      } catch {
        self.view.setTranslationError(error.localizedDescription)
      }
    }
  }

  private func copyTranslated() {
    guard let rep = view.translatedRep,
          let png = ScreenshotRenderer.pngData(rep) else { return }
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    if let tiff = ScreenshotRenderer.tiffData(rep) {
      pasteboard.setData(tiff, forType: .tiff)
    }
  }

  private func saveTranslated() {
    guard let rep = view.translatedRep,
          let data = ScreenshotRenderer.pngData(rep) else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.png]
    panel.nameFieldStringValue = "翻译_\(Int(Date().timeIntervalSince1970)).png"
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try? data.write(to: url)
  }

  private func finish(_ action: ScreenshotAction) {
    guard !finished else { return }
    finished = true

    let result: NSBitmapImageRep? = action == .cancel ? nil : view.renderResult()
    close()
    onFinish(action, result)
  }

  private func close() {
    panel.orderOut(nil)
    panel.contentView = nil
    panel.close()
  }
}

import AppKit

enum ScreenshotTool: Int, CaseIterable {
  case move, pen, rect, arrow

  var symbolName: String {
    switch self {
    case .move: return "arrow.up.left.and.arrow.down.right"
    case .pen: return "pencil.tip"
    case .rect: return "rectangle"
    case .arrow: return "arrow.up.right"
    }
  }

  var label: String {
    switch self {
    case .move: return "Move / resize"
    case .pen: return "Pen"
    case .rect: return "Rectangle"
    case .arrow: return "Arrow"
    }
  }
}

/// 一条标注。points 使用视图坐标（y 向上，单位 point）。
nonisolated struct ScreenshotAnnotation {
  var tool: ScreenshotTool
  var color: NSColor
  var lineWidth: CGFloat
  var points: [CGPoint]

  @MainActor
  func draw() {
    guard let first = points.first else { return }
    color.setStroke()

    switch tool {
    case .move:
      break

    case .pen:
      let path = NSBezierPath()
      path.lineWidth = lineWidth
      path.lineCapStyle = .round
      path.lineJoinStyle = .round
      path.move(to: first)
      if points.count == 1 {
        path.line(to: first)
      } else {
        for point in points.dropFirst() {
          path.line(to: point)
        }
      }
      path.stroke()

    case .rect:
      guard points.count > 1 else { return }
      let path = NSBezierPath(rect: ScreenshotGeometry.rect(from: first, to: points[1]))
      path.lineWidth = lineWidth
      path.stroke()

    case .arrow:
      guard points.count > 1 else { return }
      drawArrow(from: first, to: points[1])
    }
  }

  @MainActor
  private func drawArrow(from start: CGPoint, to end: CGPoint) {
    let dx = end.x - start.x
    let dy = end.y - start.y
    let length = hypot(dx, dy)
    guard length > 0.5 else { return }
    let ux = dx / length, uy = dy / length

    let headLength = min(max(lineWidth * 4, 11), 24)
    let neck = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)

    let shaft = NSBezierPath()
    shaft.lineWidth = lineWidth
    shaft.lineCapStyle = .round
    shaft.move(to: start)
    shaft.line(to: neck)
    shaft.stroke()

    let halfWidth = headLength * 0.42
    let left = CGPoint(x: neck.x - uy * halfWidth, y: neck.y + ux * halfWidth)
    let right = CGPoint(x: neck.x + uy * halfWidth, y: neck.y - ux * halfWidth)
    let head = NSBezierPath()
    head.move(to: end)
    head.line(to: left)
    head.line(to: right)
    head.close()
    color.setFill()
    head.fill()
  }
}

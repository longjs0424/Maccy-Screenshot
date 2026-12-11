import AppKit

/// 截图选区用到的纯几何计算。与界面、网络、存储无关，方便单测。
nonisolated enum ScreenshotGeometry {
  /// 由两个对角点得到标准矩形（视图坐标 y 向上）。
  static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
    CGRect(
      x: min(a.x, b.x),
      y: min(a.y, b.y),
      width: abs(b.x - a.x),
      height: abs(b.y - a.y)
    )
  }

  enum Handle: Int, CaseIterable {
    case topLeft, topCenter, topRight
    case midLeft, midRight
    case bottomLeft, bottomCenter, bottomRight

    /// 视图坐标 y 向上，所以 "top" 是 maxY。
    func point(in rect: CGRect) -> CGPoint {
      switch self {
      case .topLeft: return CGPoint(x: rect.minX, y: rect.maxY)
      case .topCenter: return CGPoint(x: rect.midX, y: rect.maxY)
      case .topRight: return CGPoint(x: rect.maxX, y: rect.maxY)
      case .midLeft: return CGPoint(x: rect.minX, y: rect.midY)
      case .midRight: return CGPoint(x: rect.maxX, y: rect.midY)
      case .bottomLeft: return CGPoint(x: rect.minX, y: rect.minY)
      case .bottomCenter: return CGPoint(x: rect.midX, y: rect.minY)
      case .bottomRight: return CGPoint(x: rect.maxX, y: rect.minY)
      }
    }
  }

  /// 命中八向控制点。
  static func hitHandle(_ point: CGPoint, in rect: CGRect, radius: CGFloat = 7) -> Handle? {
    guard rect.width > 0, rect.height > 0 else { return nil }
    for handle in Handle.allCases {
      let center = handle.point(in: rect)
      if hypot(point.x - center.x, point.y - center.y) <= radius {
        return handle
      }
    }
    return nil
  }

  /// 拖动控制点后重算矩形；允许越过对边，结果自动标准化。
  static func resize(_ rect: CGRect, handle: Handle, to point: CGPoint) -> CGRect {
    var minX = rect.minX, maxX = rect.maxX
    var minY = rect.minY, maxY = rect.maxY
    switch handle {
    case .topLeft:
      minX = point.x; maxY = point.y
    case .topCenter:
      maxY = point.y
    case .topRight:
      maxX = point.x; maxY = point.y
    case .midLeft:
      minX = point.x
    case .midRight:
      maxX = point.x
    case .bottomLeft:
      minX = point.x; minY = point.y
    case .bottomCenter:
      minY = point.y
    case .bottomRight:
      maxX = point.x; minY = point.y
    }
    return ScreenshotGeometry.rect(
      from: CGPoint(x: minX, y: minY),
      to: CGPoint(x: maxX, y: maxY)
    )
  }

  static func clamp(_ rect: CGRect, to bounds: CGRect) -> CGRect {
    var out = rect
    out.origin.x = min(max(out.minX, bounds.minX), max(bounds.minX, bounds.maxX - out.width))
    out.origin.y = min(max(out.minY, bounds.minY), max(bounds.minY, bounds.maxY - out.height))
    return out
  }

  /// 让选区落在像素边界上，避免半像素模糊。
  static func snap(_ rect: CGRect, scale: CGFloat) -> CGRect {
    guard scale > 0 else { return rect }
    let minX = (rect.minX * scale).rounded() / scale
    let minY = (rect.minY * scale).rounded() / scale
    let maxX = (rect.maxX * scale).rounded() / scale
    let maxY = (rect.maxY * scale).rounded() / scale
    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
  }

  /// 工具栏位置：优先选区下方，空间不够翻到上方，再不够塞进选区内。
  static func toolbarOrigin(
    selection: CGRect,
    toolbarSize: CGSize,
    bounds: CGRect,
    gap: CGFloat = 8
  ) -> CGPoint {
    var y = selection.minY - toolbarSize.height - gap
    if y < bounds.minY + gap {
      y = selection.maxY + gap
    }
    if y + toolbarSize.height > bounds.maxY - gap {
      y = max(bounds.minY + gap, selection.minY + gap)
    }
    var x = selection.midX - toolbarSize.width / 2
    x = min(max(x, bounds.minX + gap), bounds.maxX - toolbarSize.width - gap)
    return CGPoint(x: x, y: y)
  }
}

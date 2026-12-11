import AppKit

/// 把「冻结截图 + 标注」按像素合成为位图（Retina 下不糊）。
@MainActor
enum ScreenshotRenderer {
  static func render(
    screenshot: NSImage,
    selection: CGRect,
    annotations: [ScreenshotAnnotation],
    scale: CGFloat
  ) -> NSBitmapImageRep? {
    let pixelWidth = Int((selection.width * scale).rounded())
    let pixelHeight = Int((selection.height * scale).rounded())
    guard pixelWidth > 0, pixelHeight > 0 else { return nil }

    guard let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: pixelWidth,
      pixelsHigh: pixelHeight,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0
    ) else { return nil }

    // 让绘图坐标等于 point，再整体缩放到像素
    rep.size = selection.size
    guard let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    graphics.cgContext.translateBy(x: -selection.minX * scale, y: -selection.minY * scale)
    graphics.cgContext.scaleBy(x: scale, y: scale)
    graphics.cgContext.interpolationQuality = .high

    screenshot.draw(
      in: NSRect(origin: .zero, size: screenshot.size),
      from: .zero,
      operation: .copy,
      fraction: 1
    )

    for annotation in annotations {
      annotation.draw()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
  }

  static func pngData(_ rep: NSBitmapImageRep) -> Data? {
    rep.representation(using: .png, properties: [:])
  }

  static func tiffData(_ rep: NSBitmapImageRep) -> Data? {
    rep.representation(using: .tiff, properties: [:])
  }

  static func cgImage(_ rep: NSBitmapImageRep) -> CGImage? {
    rep.cgImage
  }
}

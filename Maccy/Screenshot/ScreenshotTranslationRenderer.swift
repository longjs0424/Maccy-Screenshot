import AppKit

/// 把译文原地盖回截图：像微信截图翻译那样，用背景色块盖住原文，再把译文排进同一块区域。
@MainActor
enum ScreenshotTranslationRenderer {

  struct Entry {
    var block: ScreenshotTextBlock
    var translated: String
  }

  static func compose(base: NSBitmapImageRep, entries: [Entry]) -> NSBitmapImageRep? {
    let width = base.pixelsWide
    let height = base.pixelsHigh
    guard width > 0, height > 0,
          let output = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
          ) else { return nil }

    output.size = NSSize(width: width, height: height)
    guard let graphics = NSGraphicsContext(bitmapImageRep: output) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics

    let canvas = NSRect(x: 0, y: 0, width: width, height: height)
    if let baseImage = base.cgImage {
      NSImage(cgImage: baseImage, size: canvas.size)
        .draw(in: canvas, from: .zero, operation: .copy, fraction: 1)
    }

    for entry in entries {
      let rect = pixelRect(for: entry.block.box, width: width, height: height)
      guard rect.width > 4, rect.height > 4 else { continue }
      let dark = isDarkRegion(base, rect: rect)
      drawPatch(in: rect, dark: dark)
      drawText(entry.translated, in: rect, dark: dark)
    }

    NSGraphicsContext.restoreGraphicsState()
    return output
  }

  // MARK: - 几何

  private static func pixelRect(for box: CGRect, width: Int, height: Int) -> CGRect {
    // Vision 归一化坐标是左下原点、y 向上，正好和绘图坐标一致
    var rect = CGRect(
      x: box.minX * CGFloat(width),
      y: box.minY * CGFloat(height),
      width: box.width * CGFloat(width),
      height: box.height * CGFloat(height)
    )
    // 留一点内边距，避免盖住相邻内容
    rect = rect.insetBy(dx: -2, dy: -1)
    return rect.integral
  }

  // MARK: - 颜色

  private static func isDarkRegion(_ rep: NSBitmapImageRep, rect: CGRect) -> Bool {
    let samplesX = 5
    let samplesY = 3
    var total: CGFloat = 0
    var count = 0
    for xi in 0..<samplesX {
      for yi in 0..<samplesY {
        let x = Int(rect.minX + rect.width * (CGFloat(xi) + 0.5) / CGFloat(samplesX))
        let y = Int(rect.minY + rect.height * (CGFloat(yi) + 0.5) / CGFloat(samplesY))
        guard x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh,
              let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
        total += 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent
        count += 1
      }
    }
    guard count > 0 else { return false }
    return total / CGFloat(count) < 0.5
  }

  // MARK: - 绘制

  private static func drawPatch(in rect: CGRect, dark: Bool) {
    let path = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
    if dark {
      NSColor(calibratedWhite: 0.08, alpha: 1.0).setFill()
    } else {
      NSColor(calibratedWhite: 1.0, alpha: 1.0).setFill()
    }
    path.fill()
  }

  private static func drawText(_ text: String, in rect: CGRect, dark: Bool) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }

    let color: NSColor = dark ? .white : .black
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .left
    paragraph.lineBreakMode = .byWordWrapping

    // 从大字号往下试，直到塞进原文字块
    let linesInBlock = max(1, estimatedLines(trimmed, width: rect.width))
    let targetLineHeight = rect.height / CGFloat(linesInBlock)
    let maxFont = min(max(targetLineHeight * 0.85, 9), 40)
    var fontSize = maxFont
    while fontSize >= 7 {
      let font = NSFont.systemFont(ofSize: fontSize, weight: .regular)
      let attributed = NSAttributedString(string: trimmed, attributes: [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: paragraph
      ])
      let measured = attributed.boundingRect(
        with: CGSize(width: rect.width, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading]
      )
      if measured.height <= rect.height + 0.5 {
        draw(attributed, in: rect)
        return
      }
      fontSize -= 0.5
    }

    // 实在放不下（译文比原文长很多）就按最小字号裁剪绘制
    let font = NSFont.systemFont(ofSize: 7)
    let attributed = NSAttributedString(string: trimmed, attributes: [
      .font: font,
      .foregroundColor: color,
      .paragraphStyle: paragraph
    ])
    draw(attributed, in: rect)
  }

  private static func estimatedLines(_ text: String, width: CGFloat) -> Int {
    let approximateCharWidth = 7.0
    let perLine = max(1, Int(width / approximateCharWidth))
    return max(1, (text.count + perLine - 1) / perLine)
  }

  /// 位图上下文本身就是 y 向上，AppKit 会按上下文方向排版，不需要再翻转。
  /// 画之前裁剪到文字块内，避免译文过长时压到相邻内容。
  private static func draw(_ attributed: NSAttributedString, in rect: CGRect) {
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: rect).addClip()
    attributed.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    NSGraphicsContext.restoreGraphicsState()
  }
}

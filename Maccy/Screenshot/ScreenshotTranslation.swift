import AppKit
import SwiftUI
@preconcurrency import Translation

/// 一块「段落」：若干行 OCR 文本合并成一段，用于整段翻译 + 原地排版。
nonisolated struct ScreenshotTextBlock: Sendable {
  var text: String
  /// Vision 归一化坐标（左下原点）
  var box: CGRect
  var lineCount: Int
}

/// 把逐行 OCR 结果合并成段落，翻译按段落走，视觉上才像微信的截图翻译。
nonisolated enum ScreenshotBlockBuilder {
  static func blocks(from items: [ScreenshotOCRItem], mergeGapRatio: CGFloat = 0.45) -> [ScreenshotTextBlock] {
    let lines = items.compactMap { item -> (text: String, box: CGRect)? in
      let trimmed = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return nil }
      return (trimmed, item.box)
    }
    .sorted { a, b in
      let topA = 1 - a.box.maxY
      let topB = 1 - b.box.maxY
      if abs(topA - topB) > 0.004 { return topA < topB }
      return a.box.minX < b.box.minX
    }

    var blocks: [ScreenshotTextBlock] = []
    for line in lines {
      guard var last = blocks.popLast() else {
        blocks.append(ScreenshotTextBlock(text: line.text, box: line.box, lineCount: 1))
        continue
      }

      let lastBottom = 1 - last.box.minY
      let lineTop = 1 - line.box.maxY
      let gap = lineTop - lastBottom
      let averageHeight = (last.box.height + line.box.height) / 2
      let overlap = min(last.box.maxX, line.box.maxX) - max(last.box.minX, line.box.minX)
      let overlapRatio = overlap / max(min(last.box.width, line.box.width), 0.0001)

      // 同一段落：垂直相邻、水平对齐、字号接近
      // last.box 是多行合并后的外框，不能直接和单行比；按行数折算成单行高度
      let blockLineHeight = last.box.height / CGFloat(max(last.lineCount, 1))
      let heightRatio = max(blockLineHeight, line.box.height) / max(min(blockLineHeight, line.box.height), 0.0001)
      let leftAligned = abs(last.box.minX - line.box.minX) < 0.03

      if gap <= mergeGapRatio * averageHeight,
         gap > -averageHeight * 0.6,
         overlapRatio > 0.5,
         heightRatio < 1.45,
         leftAligned {
        let mergedBox = last.box.union(line.box)
        let joiner = needsSpace(between: last.text, and: line.text) ? " " : ""
        last.text += joiner + line.text
        last.box = mergedBox
        last.lineCount += 1
        blocks.append(last)
      } else {
        blocks.append(last)
        blocks.append(ScreenshotTextBlock(text: line.text, box: line.box, lineCount: 1))
      }
    }
    return blocks
  }

  /// 英文之间补空格；中文之间不补。
  private static func needsSpace(between first: String, and second: String) -> Bool {
    guard let last = first.unicodeScalars.last, let next = second.unicodeScalars.first else {
      return false
    }
    return !isCJK(last) && !isCJK(next)
  }

  static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x3040...0x30FF, 0xAC00...0xD7AF, 0xF900...0xFAFF:
      return true
    default:
      return false
    }
  }
}

/// 判断这段文字该翻译成什么语言。
nonisolated enum ScreenshotTargetLanguage {
  static func preferred() -> Locale.Language {
    let preferred = Locale.preferredLanguages.first ?? "zh-Hans"
    if preferred.hasPrefix("zh") { return Locale.Language(identifier: "zh-Hans") }
    return Locale.Language(identifier: String(preferred.prefix(2)))
  }

  /// 自己判定源语言并给出目标语言，不交给框架猜。
  /// 之前交给框架自动识别，中英混排的界面（Tailscale、DNS 之类）会被判成英文，
  /// 而我们又要求译成英文，于是「en → en」这种不支持的语言对被拒绝（TranslationErrorDomain 11）。
  static func resolve(for texts: [String]) -> (source: Locale.Language, target: Locale.Language) {
    let sample = texts.joined().prefix(400)
    var cjk = 0
    var latin = 0
    for scalar in sample.unicodeScalars {
      if ScreenshotBlockBuilder.isCJK(scalar) {
        cjk += 1
      } else if CharacterSet.letters.contains(scalar) {
        latin += 1
      }
    }
    let userLanguage = preferred()
    let userIsChinese = userLanguage.minimalIdentifier.hasPrefix("zh")
    let textIsChinese = cjk > latin

    let source = Locale.Language(identifier: textIsChinese ? "zh-Hans" : "en")
    var target = userLanguage

    // 源语言和目标语言不能相同
    if source.minimalIdentifier == target.minimalIdentifier {
      target = Locale.Language(identifier: userIsChinese ? "en" : "zh-Hans")
    }

    // 中文系统看中文 → 译成英文；中文系统看英文 → 译成中文；其余按用户语言
    return (source, target)
  }
}

/// 用系统 Translation 框架做设备端翻译（无需 API key、不联网上传）。
/// 首次使用某个语言对时，系统会弹出「下载语言包」对话框。
@available(macOS 15.0, *)
@MainActor
final class ScreenshotTranslationTask {
  private var hosting: NSHostingView<TranslationTaskView>?
  private var configuration: TranslationSession.Configuration
  private var completion: ((Result<[String], Error>) -> Void)?

  init(source: Locale.Language?, target: Locale.Language) {
    configuration = TranslationSession.Configuration(source: source, target: target)
  }

  func run(texts: [String], host: NSView, completion: @escaping (Result<[String], Error>) -> Void) {
    self.completion = completion

    let view = TranslationTaskView(
      configuration: configuration,
      texts: texts
    ) { [weak self] result in
      guard let self else { return }
      self.completion?(result)
      self.completion = nil
      self.hosting?.removeFromSuperview()
      self.hosting = nil
    }

    let hostingView = NSHostingView(rootView: view)
    hostingView.frame = NSRect(x: 0, y: 0, width: 2, height: 2)
    hostingView.translatesAutoresizingMaskIntoConstraints = true
    host.addSubview(hostingView)
    hosting = hostingView
  }
}

@available(macOS 15.0, *)
struct TranslationTaskView: View {
  let configuration: TranslationSession.Configuration
  /// 只传字符串（Sendable），Request 在闭包内部构造，避免跨隔离域传递
  let texts: [String]
  let onResult: @Sendable (Result<[String], Error>) -> Void

  var body: some View {
    Color.clear
      .frame(width: 2, height: 2)
      .translationTask(configuration) { session in
        // 逐段调用 translate(String)：Request 不是 Sendable，批量接口在 Swift 6 下过不去
        var translated: [String] = []
        do {
          for text in texts {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
              translated.append("")
              continue
            }
            let response = try await session.translate(trimmed)
            translated.append(response.targetText)
          }
          onResult(.success(translated))
        } catch {
          onResult(.failure(error))
        }
      }
  }
}

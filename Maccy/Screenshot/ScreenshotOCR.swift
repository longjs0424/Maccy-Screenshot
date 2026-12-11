import AppKit
import Vision

/// 一行识别结果。box 为 Vision 归一化坐标（左下原点，y 向上）。
nonisolated struct ScreenshotOCRItem: Sendable {
  var text: String
  var box: CGRect
}

/// 识别结果 + 版面还原。
nonisolated struct ScreenshotOCRDocument: Sendable {
  var items: [ScreenshotOCRItem]
  /// 阅读顺序（自上而下、自左而右）
  var rows: [[String]]
  /// 检测到表格时的二维网格
  var table: [[String]]?

  var plainText: String {
    rows.map { $0.joined(separator: " ") }.joined(separator: "\n")
  }

  var markdown: String {
    guard let table, table.count >= 2, let width = table.first?.count, width >= 2 else {
      return plainText
    }
    var lines = [
      "| " + table[0].joined(separator: " | ") + " |",
      "| " + Array(repeating: "---", count: width).joined(separator: " | ") + " |"
    ]
    for row in table.dropFirst() {
      var padded = row
      while padded.count < width { padded.append("") }
      lines.append("| " + padded.joined(separator: " | ") + " |")
    }
    return lines.joined(separator: "\n")
  }

  var tsv: String {
    guard let table else { return plainText }
    return table.map { $0.joined(separator: "\t") }.joined(separator: "\n")
  }

  var lineCount: Int { rows.count }
}

nonisolated enum ScreenshotOCRError: LocalizedError {
  case noImage

  var errorDescription: String? {
    switch self {
    case .noImage: return "Could not read image pixels"
    }
  }
}

/// Vision 文字识别，全程本机完成。
nonisolated enum ScreenshotOCRService {
  static func recognize(
    _ box: ScreenshotImageBox,
    languages: [String] = ["zh-Hans", "en-US"]
  ) async throws -> ScreenshotOCRDocument {
    try await Task.detached(priority: .userInitiated) {
      try recognizeSynchronously(box.image, languages: languages)
    }.value
  }

  private static func recognizeSynchronously(
    _ image: CGImage,
    languages: [String]
  ) throws -> ScreenshotOCRDocument {
    var items: [ScreenshotOCRItem] = []

    let request = VNRecognizeTextRequest { request, error in
      guard error == nil else { return }
      let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
      items = observations.compactMap { observation in
        guard let candidate = observation.topCandidates(1).first else { return nil }
        return ScreenshotOCRItem(text: candidate.string, box: observation.boundingBox)
      }
    }
    request.recognitionLevel = .accurate
    request.recognitionLanguages = languages
    request.usesLanguageCorrection = true

    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    return ScreenshotDocumentBuilder.build(items: items)
  }
}

/// 纯逻辑的版面还原（行列聚类），不依赖 Vision，便于单测。
nonisolated enum ScreenshotDocumentBuilder {
  struct Line {
    var text: String
    /// 归一化，左上原点、y 向下
    var x0: CGFloat
    var x1: CGFloat
    var top: CGFloat
    var bottom: CGFloat
    var height: CGFloat { bottom - top }
  }

  static func lines(from items: [ScreenshotOCRItem]) -> [Line] {
    items.map { item in
      Line(
        text: item.text,
        x0: item.box.minX,
        x1: item.box.maxX,
        top: 1 - item.box.maxY,
        bottom: 1 - item.box.minY
      )
    }
  }

  static func sameRow(_ a: Line, _ b: Line) -> Bool {
    let overlap = min(a.bottom, b.bottom) - max(a.top, b.top)
    let shorter = max(min(a.height, b.height), 0.0001)
    return overlap / shorter > 0.5
  }

  static func build(items: [ScreenshotOCRItem], tableDetection: Bool = true) -> ScreenshotOCRDocument {
    let all = lines(from: items)
    guard !all.isEmpty else {
      return ScreenshotOCRDocument(items: items, rows: [], table: nil)
    }

    let sorted = all.sorted { $0.top < $1.top }
    var rowGroups: [[Line]] = []
    for line in sorted {
      if let index = rowGroups.firstIndex(where: { row in
        row.contains { sameRow($0, line) }
      }) {
        rowGroups[index].append(line)
        rowGroups[index].sort { $0.x0 < $1.x0 }
      } else {
        rowGroups.append([line])
      }
    }
    rowGroups.sort { ($0.first?.top ?? 0) < ($1.first?.top ?? 0) }

    let rows = rowGroups.map { $0.map(\.text) }
    guard tableDetection, rows.count >= 2 else {
      return ScreenshotOCRDocument(items: items, rows: rows, table: nil)
    }

    let allLines = rowGroups.flatMap { $0 }
    let span = (allLines.map(\.x1).max() ?? 1) - (allLines.map(\.x0).min() ?? 0)
    let tolerance = max(span * 0.02, 0.004)

    var columns: [(min: CGFloat, max: CGFloat)] = []
    for line in allLines.sorted(by: { $0.x0 < $1.x0 }) {
      if let index = columns.firstIndex(where: { column in
        line.x0 <= column.max + tolerance && line.x1 >= column.min - tolerance
      }) {
        columns[index].min = min(columns[index].min, line.x0)
        columns[index].max = max(columns[index].max, line.x1)
      } else {
        columns.append((line.x0, line.x1))
      }
    }
    columns.sort { $0.min < $1.min }

    guard columns.count >= 2 else {
      return ScreenshotOCRDocument(items: items, rows: rows, table: nil)
    }

    var grid: [[String]] = []
    for group in rowGroups {
      var cells = Array(repeating: "", count: columns.count)
      for line in group {
        let center = (line.x0 + line.x1) / 2
        let columnIndex = columns.firstIndex {
          center >= $0.min - tolerance && center <= $0.max + tolerance
        } ?? nearestColumn(center: center, columns: columns)
        cells[columnIndex] = cells[columnIndex].isEmpty
          ? line.text
          : cells[columnIndex] + " " + line.text
      }
      grid.append(cells)
    }

    // 表格判定：列数合理、非空率高、每列都被大部分行用到
    let multiCellRows = rowGroups.filter { $0.count > 1 }.count
    let totalCells = grid.count * columns.count
    let filledCells = grid.reduce(0) { $0 + $1.filter { !$0.isEmpty }.count }
    let density = totalCells > 0 ? Double(filledCells) / Double(totalCells) : 0
    let multiCellRatio = grid.isEmpty ? 0 : Double(multiCellRows) / Double(grid.count)

    var minColumnCoverage = 1.0
    if !grid.isEmpty {
      for columnIndex in 0..<columns.count {
        let filled = grid.filter { columnIndex < $0.count && !$0[columnIndex].isEmpty }.count
        minColumnCoverage = min(minColumnCoverage, Double(filled) / Double(grid.count))
      }
    }

    let isTable = columns.count >= 2
      && columns.count <= 6
      && grid.count >= 2
      && density >= 0.55
      && multiCellRatio >= 0.7
      && minColumnCoverage >= 0.7

    return ScreenshotOCRDocument(items: items, rows: rows, table: isTable ? grid : nil)
  }

  private static func nearestColumn(
    center: CGFloat,
    columns: [(min: CGFloat, max: CGFloat)]
  ) -> Int {
    var bestIndex = 0
    var bestDistance = CGFloat.greatestFiniteMagnitude
    for (index, column) in columns.enumerated() {
      let distance = abs(center - (column.min + column.max) / 2)
      if distance < bestDistance {
        bestDistance = distance
        bestIndex = index
      }
    }
    return bestIndex
  }
}

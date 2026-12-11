import AppKit
import CoreGraphics
import ScreenCaptureKit

/// CGImage 跨 actor 传递的轻量包装（CoreGraphics 类型本身未标 Sendable）。
nonisolated struct ScreenshotImageBox: @unchecked Sendable {
  let image: CGImage
}

nonisolated enum ScreenshotCaptureError: LocalizedError {
  case noDisplay
  case permissionDenied
  case failed(String)

  var errorDescription: String? {
    switch self {
    case .noDisplay:
      return "No display available to capture"
    case .permissionDenied:
      return "Screen recording permission denied"
    case .failed(let message):
      return "Capture failed: \(message)"
    }
  }
}

/// 用 ScreenCaptureKit 抓一张整屏。
nonisolated enum ScreenshotCapturer {
  static var hasScreenRecordingPermission: Bool {
    CGPreflightScreenCaptureAccess()
  }

  @discardableResult
  static func requestScreenRecordingPermission() -> Bool {
    if CGPreflightScreenCaptureAccess() { return true }
    return CGRequestScreenCaptureAccess()
  }

  @MainActor
  static func openScreenRecordingSettings() {
    let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    )!
    NSWorkspace.shared.open(url)
  }

  static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
  }

  /// 抓取指定显示器。nonisolated：ScreenCaptureKit 的对象都停在函数内部，
  /// 不跨 actor 边界，只把 Sendable 的图片盒交回去。
  static func capture(displayID: CGDirectDisplayID) async throws -> ScreenshotImageBox {
    let content: SCShareableContent
    do {
      content = try await SCShareableContent.excludingDesktopWindows(
        false,
        onScreenWindowsOnly: true
      )
    } catch {
      let nsError = error as NSError
      if nsError.domain == SCStreamErrorDomain && nsError.code == -3801 {
        throw ScreenshotCaptureError.permissionDenied
      }
      throw ScreenshotCaptureError.failed(nsError.localizedDescription)
    }

    guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
      throw ScreenshotCaptureError.noDisplay
    }

    // 排除本进程自己的窗口，避免把 Maccy 的弹窗截进来
    let ownApplications = content.applications.filter { $0.processID == getpid() }
    let filter = SCContentFilter(
      display: display,
      excludingApplications: ownApplications,
      exceptingWindows: []
    )

    let configuration = SCStreamConfiguration()
    configuration.width = display.width
    configuration.height = display.height
    configuration.showsCursor = false
    configuration.capturesAudio = false
    configuration.queueDepth = 1
    configuration.pixelFormat = kCVPixelFormatType_32BGRA

    do {
      let image = try await SCScreenshotManager.captureImage(
        contentFilter: filter,
        configuration: configuration
      )
      return ScreenshotImageBox(image: image)
    } catch {
      let nsError = error as NSError
      if nsError.domain == SCStreamErrorDomain && nsError.code == -3801 {
        throw ScreenshotCaptureError.permissionDenied
      }
      throw ScreenshotCaptureError.failed(nsError.localizedDescription)
    }
  }
}

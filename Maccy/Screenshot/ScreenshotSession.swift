import AppKit
import UniformTypeIdentifiers

/// 一次截图会话：权限 → 捕获 → 覆盖层 → 复制 / 保存 / 钉图 / 识别。
///
/// 与 Maccy 的接缝只有两个回调：
/// - `onImageCopied`：截图已写进系统剪贴板，宿主去刷新历史记录
/// - `onError`：出错信息，宿主决定怎么提示
@MainActor
final class ScreenshotSession: NSObject, NSWindowDelegate {
  static let shared = ScreenshotSession()

  var onImageCopied: (@MainActor () -> Void)?
  var onError: (@MainActor (String) -> Void)?

  private var overlay: ScreenshotOverlayController?
  private var ocrWindow: ScreenshotOCRWindowController?
  private var translationWindow: ScreenshotTranslationWindowController?
  private var pins: [ScreenshotPinPanel] = []
  private var isCapturing = false

  private var isBusy: Bool { overlay != nil || isCapturing }

  private static let nameFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
    return formatter
  }()

  // MARK: - 入口

  func begin() {
    guard !isBusy else { return }

    guard ScreenshotCapturer.hasScreenRecordingPermission
      || ScreenshotCapturer.requestScreenRecordingPermission()
    else {
      presentError(NSLocalizedString(
        "Screen recording permission is required. Enable Maccy in System Settings → Privacy & Security → Screen Recording, then try again.",
        comment: "Screenshot permission error"
      ))
      ScreenshotCapturer.openScreenRecordingSettings()
      return
    }

    guard let screen = screenUnderMouse(),
          let displayID = ScreenshotCapturer.displayID(of: screen) else {
      presentError(NSLocalizedString("No display available to capture", comment: ""))
      return
    }

    isCapturing = true
    Task { @MainActor in
      defer { isCapturing = false }
      do {
        let box = try await ScreenshotCapturer.capture(displayID: displayID)
        present(image: box.image, on: screen)
      } catch {
        presentError(error.localizedDescription)
      }
    }
  }

  private func screenUnderMouse() -> NSScreen? {
    let location = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) } ?? NSScreen.main
  }

  // MARK: - 覆盖层

  private func present(image: CGImage, on screen: NSScreen) {
    let scale = CGFloat(image.width) / max(screen.frame.width, 1)
    let controller = ScreenshotOverlayController(
      screen: screen,
      image: image,
      scale: scale
    ) { [weak self] action, rep in
      guard let self else { return }
      self.overlay = nil
      self.handle(action: action, rep: rep, scale: scale)
    }
    overlay = controller
    controller.show()
  }

  private func handle(action: ScreenshotAction, rep: NSBitmapImageRep?, scale: CGFloat) {
    guard let rep else { return }
    switch action {
    case .copy:
      copyToPasteboard(rep)
    case .save:
      save(rep)
    case .pin:
      pin(rep, scale: scale)
    case .ocr:
      recognize(rep)
    case .translate:
      runTranslation(rep)
    case .cancel:
      break
    }
  }

  // MARK: - 复制 / 保存 / 钉图

  private func copyToPasteboard(_ rep: NSBitmapImageRep) {
    guard let png = ScreenshotRenderer.pngData(rep) else { return }
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    if let tiff = ScreenshotRenderer.tiffData(rep) {
      pasteboard.setData(tiff, forType: .tiff)
    }
    onImageCopied?()
  }

  private func save(_ rep: NSBitmapImageRep) {
    guard let data = ScreenshotRenderer.pngData(rep) else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.png]
    panel.canCreateDirectories = true
    panel.nameFieldStringValue = "Screenshot_\(Self.nameFormatter.string(from: Date())).png"
    panel.title = NSLocalizedString("Save Screenshot", comment: "")

    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try data.write(to: url)
    } catch {
      presentError(error.localizedDescription)
    }
  }

  private func pin(_ rep: NSBitmapImageRep, scale: CGFloat) {
    guard let panel = ScreenshotPinFactory.pin(rep, scale: scale) else { return }
    panel.delegate = self
    pins.append(panel)
  }

  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? ScreenshotPinPanel else { return }
    pins.removeAll { $0 == window }
  }

  // MARK: - 文字识别

  private func recognize(_ rep: NSBitmapImageRep) {
    guard let cgImage = ScreenshotRenderer.cgImage(rep) else { return }

    let controller = ocrWindow ?? ScreenshotOCRWindowController()
    controller.onClose = { [weak self] in self?.ocrWindow = nil }
    ocrWindow = controller
    controller.showBusy(near: NSEvent.mouseLocation)

    let box = ScreenshotImageBox(image: cgImage)
    Task { @MainActor in
      do {
        let document = try await ScreenshotOCRService.recognize(box)
        controller.show(document: document)
      } catch {
        controller.showError(error.localizedDescription)
      }
    }
  }

  // MARK: - 截图翻译

  /// 识别 → 合并段落 → 系统 Translation 框架翻译 → 译文原地盖回截图。
  private func runTranslation(_ rep: NSBitmapImageRep) {
    guard #available(macOS 15.0, *) else {
      presentError(NSLocalizedString("Screenshot translation requires macOS 15 or later.", comment: ""))
      return
    }
    guard let cgImage = ScreenshotRenderer.cgImage(rep) else { return }

    let box = ScreenshotImageBox(image: cgImage)
    Task { @MainActor in
      do {
        let document = try await ScreenshotOCRService.recognize(box)
        let blocks = ScreenshotBlockBuilder.blocks(from: document.items)
        guard !blocks.isEmpty else {
          self.presentError(NSLocalizedString("No text found in the selection.", comment: ""))
          return
        }

        let target = ScreenshotTargetLanguage.resolve(for: blocks.map(\.text)).target
        let controller = ScreenshotTranslationWindowController(original: rep, blocks: blocks)
        controller.onClose = { [weak self] in self?.translationWindow = nil }
        self.translationWindow = controller
        controller.show()
        controller.startTranslation(source: nil, target: target)
      } catch {
        self.presentError(error.localizedDescription)
      }
    }
  }

  // MARK: - 错误提示

  private func presentError(_ message: String) {
    if let onError {
      onError(message)
      return
    }
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = NSLocalizedString("Screenshot failed", comment: "")
    alert.informativeText = message
    NSApp.activate(ignoringOtherApps: true)
    alert.runModal()
  }
}

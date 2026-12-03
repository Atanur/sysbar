import AppKit
import ScreenCaptureKit

/// Small pictures of windows for the switcher, through the Screen Recording permission. Each opening
/// takes fresh ones; until they come, and for a window that cannot be pictured, the last one is kept.
@MainActor
final class WindowPreviews {
    /// The longest side of a picture, in pixels: enough for a tile on a Retina screen.
    private nonisolated static let longestSide: CGFloat = 360

    private(set) var images: [CGWindowID: NSImage] = [:]
    private var task: Task<Void, Never>?

    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks for the permission, and opens its pane in System Settings if macOS does not ask itself.
    static func askForAccess() {
        if !CGRequestScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Pictures `windows`, calling `onUpdate` as each one comes in.
    func capture(_ windows: [CGWindowID], onUpdate: @escaping () -> Void) {
        task?.cancel()
        guard Self.isAllowed, !windows.isEmpty else { return }
        let wanted = Set(windows)
        task = Task { [weak self] in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            else { return }
            let targets = content.windows.filter { wanted.contains($0.windowID) }
            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                for window in targets {
                    group.addTask { (window.windowID, await Self.picture(of: window)) }
                }
                for await (number, image) in group {
                    guard !Task.isCancelled, let self, let image else { continue }
                    self.images[number] = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                    onUpdate()
                }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    /// Forgets the pictures of windows that are gone.
    func keep(only windows: Set<CGWindowID>) {
        images = images.filter { windows.contains($0.key) }
    }

    private nonisolated static func picture(of window: SCWindow) async -> CGImage? {
        let frame = window.frame
        guard frame.width > 1, frame.height > 1 else { return nil }
        let scale = min(longestSide / max(frame.width, frame.height), 2)
        let configuration = SCStreamConfiguration()
        configuration.width = max(Int(frame.width * scale), 1)
        configuration.height = max(Int(frame.height * scale), 1)
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}

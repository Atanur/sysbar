import AppKit
import SwiftUI
import SysbarCore

extension ColorValue {
    /// A sampled `NSColor`, kept in extended sRGB so Display P3 colors stay accurate.
    init?(nsColor: NSColor) {
        guard let converted = nsColor.usingColorSpace(.extendedSRGB) ?? nsColor.usingColorSpace(.sRGB) else { return nil }
        self.init(red: converted.redComponent, green: converted.greenComponent, blue: converted.blueComponent)
    }

    /// For drawing a swatch in the app.
    var swiftUIColor: Color {
        let value = clamped
        return Color(.sRGB, red: value.red, green: value.green, blue: value.blue, opacity: 1)
    }
}

/// Picks a color from anywhere on the screen with macOS's own sampler, keeps it in the history,
/// copies it in the chosen format and shows what was copied in a toast.
@MainActor
final class ColorPickerController {
    private let preferences: Preferences
    private let toast = CopiedTextPopup()
    private var sampler: NSColorSampler?
    private(set) var isPicking = false

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// Opens the system eyedropper. A second press while it is open does nothing.
    func pick() {
        guard preferences.colorPickerEnabled, !isPicking else { return }
        isPicking = true
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finished(color) }
            }
        }
    }

    private func finished(_ color: NSColor?) {
        isPicking = false
        sampler = nil
        guard preferences.colorPickerEnabled, let color, let value = ColorValue(nsColor: color) else { return }
        copy(value, record: true)
    }

    /// Puts `color` on the clipboard in `format` (the chosen format when nil), optionally records it
    /// in the history, and shows the copied text in the toast.
    func copy(_ color: ColorValue, format: ColorFormat? = nil, record: Bool = false) {
        if record { preferences.colorPickerHistory.add(color) }
        let chosen = format ?? preferences.colorPickerFormat
        let text = color.formatted(as: chosen)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        // The chips copy the same color again in another format, and remember it as the chosen one.
        let chips = ColorFormat.allCases.map { option in
            (title: option.title, isSelected: option == chosen, choose: { [weak self] in
                self?.preferences.colorPickerFormat = option
                self?.copy(color, format: option)
            })
        }
        toast.show(text, background: preferences.notchBackground, formats: chips)
    }

    /// Closes the toast, as the feature is turned off or removed.
    func stop() {
        toast.close()
    }
}

import AppKit
import ApplicationServices

/// Types text where the cursor is, through the clipboard, which then gets back what it held. Dictation
/// and the command bar's snippets and emoji use it. With no text field in front, the text is left on the
/// clipboard to paste.
@MainActor
enum TextInserter {
    private static let restoreDelay: Duration = .milliseconds(400)
    private static let vKey: CGKeyCode = 9

    /// Returns false when there was no field to type into and the text was only copied.
    @discardableResult
    static func insert(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        guard canTryPaste() else {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            return false
        }
        let saved = contents(of: pasteboard)
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Marked as short-lived, so clipboard histories, Sysbar's included, leave it out.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.writeObjects([item])
        let written = pasteboard.changeCount
        pressPaste()
        Task {
            try? await Task.sleep(for: restoreDelay)
            // Only if nothing else was copied meanwhile.
            guard pasteboard.changeCount == written else { return }
            pasteboard.clearContents()
            if !saved.isEmpty { pasteboard.writeObjects(saved) }
        }
        return true
    }

    /// Copies of everything on the clipboard, every type of every item.
    private static func contents(of pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private static func pressPaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Whether pasting is worth a try: Sysbar may post keys, and the focused element is not known to be
    /// something that takes no text. Browsers and Electron apps often answer nothing about their focus
    /// even with a text box active, so an unanswered question counts as a yes; a copy shown in the
    /// popup is for when we know better.
    static func canTryPaste() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        var focused: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused)
        switch result {
        case .success: return focusedFieldIsEditable()
        case .noValue: return false
        default: return true
        }
    }

    /// Whether the focused element takes typing: a text field or area, or anything whose text can be set.
    static func focusedFieldIsEditable() -> Bool {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return false }
        let element = focused as! AXUIElement
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        let textRoles = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"] as [String]
        if let role = role as? String, textRoles.contains(role) { return true }
        var settable: DarwinBoolean = false
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextRangeAttribute as CFString, &settable) == .success, settable.boolValue {
            return true
        }
        return AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success && settable.boolValue
    }
}

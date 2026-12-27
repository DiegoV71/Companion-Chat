import AppKit
import ApplicationServices

enum SelectionShortcut {
    static let enabledKey = "insertSelectionOnOpenShortcut"

    static var hasPermission: Bool { AXIsProcessTrusted() }

    @MainActor
    static func requestPermission() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    @MainActor
    static func selectedText(in source: NSRunningApplication) -> String? {
        guard hasPermission else { return nil }
        let reader = SelectionReader(processIdentifier: source.processIdentifier)
        let application = AXUIElementCreateApplication(source.processIdentifier)
        do {
            let focused = try reader.elementAttribute(kAXFocusedUIElementAttribute, of: application)
            if let focused, let text = try reader.text(in: focused) {
                return text
            }
            // Selecting visible text can leave keyboard focus on a different widget.
            if let pointer = try reader.elementAtPointer(in: application),
               let text = try reader.text(near: pointer, skipping: focused) {
                return text
            }
            if let focused, let parent = try reader.elementAttribute(kAXParentAttribute, of: focused),
               let text = try reader.text(near: parent, skipping: focused) {
                return text
            }
            return nil
        } catch {
            return nil
        }
    }

    private struct SelectionReader {
        enum Blocked: Error { case permission, secureField }

        let processIdentifier: pid_t
        private let deadline = ContinuousClock.now + .milliseconds(180)

        func text(near element: AXUIElement, skipping focused: AXUIElement?) throws -> String? {
            var current: AXUIElement? = element
            for _ in 0..<6 {
                guard let node = current, ContinuousClock.now < deadline else { return nil }
                if focused.map({ !CFEqual($0, node) }) ?? true, let text = try text(in: node) {
                    return text
                }
                current = try elementAttribute(kAXParentAttribute, of: node)
            }
            return nil
        }

        func text(in element: AXUIElement) throws -> String? {
            if try attribute(kAXSubroleAttribute, of: element) as? String == kAXSecureTextFieldSubrole {
                throw Blocked.secureField
            }
            let selection = try selectionRange(of: element)
            if selection?.range.length == 0,
               let role = try attribute(kAXRoleAttribute, of: element) as? String,
               role == kAXTextFieldRole || role == kAXTextAreaRole {
                return nil
            }
            if let text = plainText(try attribute(kAXSelectedTextAttribute, of: element)) {
                return text
            }
            if let selection, selection.range.location >= 0, selection.range.length > 0,
               let text = plainText(try parameterized(kAXStringForRangeParameterizedAttribute, selection.value, of: element)) {
                return text
            }
            // Browser-backed views may expose a text-marker range for non-editable content.
            if let markers = try attribute("AXSelectedTextMarkerRange", of: element) {
                return plainText(try parameterized("AXStringForTextMarkerRange", markers, of: element))
            }
            return nil
        }

        private func selectionRange(of element: AXUIElement) throws -> (value: AXValue, range: CFRange)? {
            guard let value = try attribute(kAXSelectedTextRangeAttribute, of: element),
                  CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
            let rangeValue = value as! AXValue
            var range = CFRange()
            guard AXValueGetValue(rangeValue, .cfRange, &range) else { return nil }
            return (rangeValue, range)
        }

        func elementAtPointer(in application: AXUIElement) throws -> AXUIElement? {
            guard let cursor = CGEvent(source: nil)?.location, limitTimeout(for: application) else { return nil }
            var result: AXUIElement?
            let status = AXUIElementCopyElementAtPosition(application, Float(cursor.x), Float(cursor.y), &result)
            if status == .apiDisabled { throw Blocked.permission }
            guard status == .success, let result, isFromSource(result) else { return nil }
            return result
        }

        func elementAttribute(_ name: String, of element: AXUIElement) throws -> AXUIElement? {
            guard let value = try attribute(name, of: element),
                  CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            let result = value as! AXUIElement
            return isFromSource(result) ? result : nil
        }

        private func isFromSource(_ element: AXUIElement) -> Bool {
            var pid: pid_t = 0
            return AXUIElementGetPid(element, &pid) == .success && pid == processIdentifier
        }

        private func attribute(_ name: String, of element: AXUIElement) throws -> CFTypeRef? {
            try read(from: element) { AXUIElementCopyAttributeValue(element, name as CFString, &$0) }
        }

        private func parameterized(_ name: String, _ parameter: CFTypeRef, of element: AXUIElement) throws -> CFTypeRef? {
            try read(from: element) { AXUIElementCopyParameterizedAttributeValue(element, name as CFString, parameter, &$0) }
        }

        private func read(from element: AXUIElement, _ get: (inout CFTypeRef?) -> AXError) throws -> CFTypeRef? {
            guard limitTimeout(for: element) else { return nil }
            var value: CFTypeRef?
            let status = get(&value)
            if status == .apiDisabled { throw Blocked.permission }
            return status == .success ? value : nil
        }

        private func limitTimeout(for element: AXUIElement) -> Bool {
            let remaining = ContinuousClock.now.duration(to: deadline)
            guard remaining > .zero else { return false }
            let parts = remaining.components
            let seconds = Float(parts.seconds) + Float(parts.attoseconds) / 1e18
            AXUIElementSetMessagingTimeout(element, min(seconds, 0.05))
            return true
        }

        private func plainText(_ value: CFTypeRef?) -> String? {
            guard let text = value as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return text
        }
    }
}

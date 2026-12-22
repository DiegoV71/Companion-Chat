import AppKit
import Carbon

struct Shortcut: Codable, Equatable {
    static let `default` = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), keyName: "Space")
    static let codexDefault = Shortcut(
        keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey | shiftKey), keyName: "Space"
    )

    fileprivate let keyCode: UInt32
    fileprivate let modifiers: UInt32
    private let keyName: String

    private init(keyCode: UInt32, modifiers: UInt32, keyName: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyName = keyName
    }

    init(menuKey: String, keyCode: Int, modifiers: NSEvent.ModifierFlags = .command) {
        self.init(
            keyCode: UInt32(keyCode),
            modifiers: Self.carbonModifiers(modifiers),
            keyName: menuKey.uppercased()
        )
    }

    init?(event: NSEvent) {
        guard event.type == .keyDown, !event.isARepeat else {
            return nil
        }

        let flags = event.modifierFlags
        let commandModifiers: NSEvent.ModifierFlags = [.control, .option, .command]
        guard !flags.intersection(commandModifiers).isEmpty else {
            return nil
        }

        let keyCode = UInt32(event.keyCode)
        let keyName = Self.keyNames[keyCode]
            ?? event.characters(byApplyingModifiers: [])?.uppercased()
            ?? ""
        guard !keyName.isEmpty, keyName.unicodeScalars.allSatisfy({
            !CharacterSet.controlCharacters.contains($0)
        }) else {
            return nil
        }

        self.init(
            keyCode: keyCode,
            modifiers: Self.carbonModifiers(flags),
            keyName: keyName
        )
    }

    var displayName: String {
        let symbols = Self.modifierKeys.filter { modifiers & $0.mask != 0 }.map(\.symbol)
        let label = keyCode == UInt32(kVK_Space) ? L10n.text("Пробел") : keyName
        return symbols.joined() + label
    }

    var spokenName: String {
        let names = Self.modifierKeys.filter { modifiers & $0.mask != 0 }.map { L10n.text($0.name) }
        let key = Self.spokenKeyNames[keyCode].map { L10n.text($0) } ?? keyName
        guard !names.isEmpty else { return key }
        return L10n.text("%@ и %@", names.joined(separator: ", "), key)
    }

    var menuModifiers: NSEvent.ModifierFlags {
        Self.modifierKeys.reduce(into: []) { result, modifier in
            if modifiers & modifier.mask != 0 { result.insert(modifier.flag) }
        }
    }

    var menuKeyEquivalent: String? {
        switch Int(keyCode) {
        case kVK_Space: return " "
        case kVK_Return: return "\r"
        case kVK_ANSI_KeypadEnter: return "\u{3}"
        case kVK_Tab: return "\t"
        case kVK_Escape: return "\u{1B}"
        case kVK_Delete: return "\u{8}"
        default:
            if let special = Self.menuFunctionKeys[keyName],
               let scalar = UnicodeScalar(special) {
                return String(scalar)
            }
            let character = keyName.lowercased()
            return character.unicodeScalars.count == 1 ? character : nil
        }
    }

    func conflicts(with other: Shortcut) -> Bool {
        guard modifiers == other.modifiers else { return false }
        if keyCode == other.keyCode { return true }
        guard let equivalent = menuKeyEquivalent else { return false }
        return equivalent == other.menuKeyEquivalent
    }

    func matches(_ event: NSEvent) -> Bool {
        guard modifiers == Self.carbonModifiers(event.modifierFlags) else { return false }
        if keyCode == UInt32(event.keyCode) { return true }
        guard let equivalent = menuKeyEquivalent else { return false }
        return event.characters(byApplyingModifiers: [])?.lowercased() == equivalent
    }

    private static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        modifierKeys.reduce(0) { result, modifier in
            flags.contains(modifier.flag) ? result | modifier.mask : result
        }
    }

    private static let menuFunctionKeys: [String: Int] = [
        "←": NSLeftArrowFunctionKey, "→": NSRightArrowFunctionKey,
        "↑": NSUpArrowFunctionKey, "↓": NSDownArrowFunctionKey,
        "↖": NSHomeFunctionKey, "↘": NSEndFunctionKey, "⌦": NSDeleteFunctionKey,
        "⇞": NSPageUpFunctionKey, "⇟": NSPageDownFunctionKey
    ].merging(Dictionary(uniqueKeysWithValues: (1...20).map { ("F\($0)", NSF1FunctionKey + $0 - 1) })) { first, _ in first }

    private static let modifierKeys: [(flag: NSEvent.ModifierFlags, mask: UInt32, symbol: String, name: String)] = [
        (.control, UInt32(controlKey), "⌃", "Control"),
        (.option, UInt32(optionKey), "⌥", "Option"),
        (.shift, UInt32(shiftKey), "⇧", "Shift"),
        (.command, UInt32(cmdKey), "⌘", "Command"),
    ]

    private static let spokenKeyNames: [UInt32: String] = [
        UInt32(kVK_Space): "Пробел",
        UInt32(kVK_ANSI_LeftBracket): "Левая квадратная скобка",
        UInt32(kVK_ANSI_RightBracket): "Правая квадратная скобка",
        UInt32(kVK_Return): "Ввод",
        UInt32(kVK_ANSI_KeypadEnter): "Ввод на цифровой клавиатуре",
        UInt32(kVK_Tab): "Табуляция",
        UInt32(kVK_Escape): "Escape",
        UInt32(kVK_Delete): "Удалить влево",
        UInt32(kVK_ForwardDelete): "Удалить вправо",
        UInt32(kVK_LeftArrow): "Стрелка влево",
        UInt32(kVK_RightArrow): "Стрелка вправо",
        UInt32(kVK_UpArrow): "Стрелка вверх",
        UInt32(kVK_DownArrow): "Стрелка вниз",
        UInt32(kVK_Home): "Начало",
        UInt32(kVK_End): "Конец",
        UInt32(kVK_PageUp): "Предыдущая страница",
        UInt32(kVK_PageDown): "Следующая страница",
    ]

    private static let keyNames: [UInt32: String] = [
        UInt32(kVK_Space): "Space",
        UInt32(kVK_Return): "↩",
        UInt32(kVK_ANSI_KeypadEnter): "⌤",
        UInt32(kVK_Tab): "⇥",
        UInt32(kVK_Escape): "⎋",
        UInt32(kVK_Delete): "⌫",
        UInt32(kVK_ForwardDelete): "⌦",
        UInt32(kVK_LeftArrow): "←",
        UInt32(kVK_RightArrow): "→",
        UInt32(kVK_UpArrow): "↑",
        UInt32(kVK_DownArrow): "↓",
        UInt32(kVK_Home): "↖",
        UInt32(kVK_End): "↘",
        UInt32(kVK_PageUp): "⇞",
        UInt32(kVK_PageDown): "⇟",
        UInt32(kVK_F1): "F1",
        UInt32(kVK_F2): "F2",
        UInt32(kVK_F3): "F3",
        UInt32(kVK_F4): "F4",
        UInt32(kVK_F5): "F5",
        UInt32(kVK_F6): "F6",
        UInt32(kVK_F7): "F7",
        UInt32(kVK_F8): "F8",
        UInt32(kVK_F9): "F9",
        UInt32(kVK_F10): "F10",
        UInt32(kVK_F11): "F11",
        UInt32(kVK_F12): "F12",
        UInt32(kVK_F13): "F13",
        UInt32(kVK_F14): "F14",
        UInt32(kVK_F15): "F15",
        UInt32(kVK_F16): "F16",
        UInt32(kVK_F17): "F17",
        UInt32(kVK_F18): "F18",
        UInt32(kVK_F19): "F19",
        UInt32(kVK_F20): "F20",
    ]
}

@MainActor
final class GlobalShortcut {
    private enum EventSource: Equatable { case carbon, appKit }

    private let action: (Shortcut) -> Void
    private let resources = Resources()
    private var registeredShortcut: Shortcut?
    private var activeID: UInt32 = 0
    private var isPressed = false
    private var lastDispatch: (source: EventSource, timestamp: TimeInterval)?
    private static let signature: OSType = 0x4343_4854 // CCHT
    private static var lastIssuedID: UInt32 = 0

    init(action: @escaping (Shortcut) -> Void) {
        self.action = action
    }

    func register(_ shortcut: Shortcut) throws {
        if registeredShortcut?.keyCode == shortcut.keyCode,
           registeredShortcut?.modifiers == shortcut.modifiers {
            registeredShortcut = shortcut
            return
        }

        try installHandlerIfNeeded()

        // All instances receive events on the same Carbon application target.
        guard Self.lastIssuedID < UInt32.max else { throw RegistrationError.systemFailure }
        Self.lastIssuedID += 1
        let candidateID = Self.lastIssuedID
        var candidate: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            EventHotKeyID(signature: Self.signature, id: candidateID),
            GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive),
            &candidate
        )
        guard status == noErr, let candidate else {
            throw RegistrationError.unavailable(shortcut)
        }

        if let previous = resources.hotKey, UnregisterEventHotKey(previous) != noErr {
            UnregisterEventHotKey(candidate)
            throw RegistrationError.systemFailure
        }

        resources.hotKey = candidate
        registeredShortcut = shortcut
        activeID = candidateID
        isPressed = false
    }

    func unregister() {
        guard let hotKey = resources.hotKey, UnregisterEventHotKey(hotKey) == noErr else {
            return
        }
        resources.hotKey = nil
        registeredShortcut = nil
        isPressed = false
    }

    func handleLocalKey(_ event: NSEvent, shortcut: Shortcut? = nil) -> Bool {
        guard let shortcut = shortcut ?? registeredShortcut, shortcut.matches(event) else { return false }
        if !event.isARepeat {
            dispatch(Shortcut(event: event) ?? shortcut, from: .appKit, timestamp: event.timestamp)
        }
        return true
    }

    private func installHandlerIfNeeded() throws {
        guard resources.handler == nil else {
            return
        }

        let eventTypes = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else {
                    return OSStatus(eventNotHandledErr)
                }

                var hotKey = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKey
                )
                guard status == noErr else {
                    return OSStatus(eventNotHandledErr)
                }

                let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(userData).takeUnretainedValue()
                let kind = GetEventKind(event)
                let timestamp = GetEventTime(event)
                return MainActor.assumeIsolated {
                    shortcut.handle(hotKey, kind: kind, timestamp: timestamp)
                }
            },
            eventTypes.count,
            eventTypes,
            Unmanaged.passUnretained(self).toOpaque(),
            &resources.handler
        )
        guard status == noErr else {
            throw RegistrationError.systemFailure
        }
    }

    private func handle(_ hotKey: EventHotKeyID, kind: UInt32, timestamp: TimeInterval) -> OSStatus {
        guard let shortcut = registeredShortcut, hotKey.signature == Self.signature, hotKey.id == activeID else {
            return OSStatus(eventNotHandledErr)
        }
        if kind == UInt32(kEventHotKeyReleased) {
            isPressed = false
        } else if !isPressed {
            isPressed = true
            dispatch(shortcut, from: .carbon, timestamp: timestamp)
        }
        return noErr
    }

    private func dispatch(_ shortcut: Shortcut, from source: EventSource, timestamp: TimeInterval) {
        // Carbon and the in-window fallback can report the same physical press.
        if let lastDispatch, lastDispatch.source != source, abs(lastDispatch.timestamp - timestamp) < 0.03 {
            return
        }
        lastDispatch = (source, timestamp)
        action(shortcut)
    }

    private final class Resources {
        var hotKey: EventHotKeyRef?
        var handler: EventHandlerRef?

        deinit {
            if let handler {
                RemoveEventHandler(handler)
            }
            if let hotKey {
                UnregisterEventHotKey(hotKey)
            }
        }
    }

    private enum RegistrationError: LocalizedError {
        case unavailable(Shortcut)
        case systemFailure

        var errorDescription: String? {
            switch self {
            case .unavailable(let shortcut):
                return L10n.text("macOS не может назначить сочетание %@.", shortcut.displayName)
            case .systemFailure:
                return L10n.text("macOS не удалось настроить сочетание клавиш.")
            }
        }
    }
}

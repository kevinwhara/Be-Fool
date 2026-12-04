import Foundation
import Carbon

/// Supported trigger mechanisms for global activation.
public enum TriggerMode: String, Codable, CaseIterable, Sendable {
    case hotkey = "Hotkey Combo (⌘⇧...)"
    case functionKey = "Single Function Key (F1-F12)"
    case doubleTap = "Double-Tap Key"
    case keyword = "Keyword Sequence"
}

/// Modifier keys supported for double-tap activation.
public enum DoubleTapKey: String, Codable, CaseIterable, Sendable {
    case control = "Control (⌃ ⌃)"
    case shift = "Shift (⇧ ⇧)"
    case command = "Command (⌘ ⌘)"
    case option = "Option (⌥ ⌥)"
}

/// Modifier keys supported for traditional global hotkeys.
public struct ShortcutModifiers: OptionSet, Codable, Sendable, Hashable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let command = ShortcutModifiers(rawValue: 1 << 0)
    public static let option  = ShortcutModifiers(rawValue: 1 << 1)
    public static let control = ShortcutModifiers(rawValue: 1 << 2)
    public static let shift   = ShortcutModifiers(rawValue: 1 << 3)

    /// Converts into Carbon EventHotKey modifier flags.
    public var carbonFlags: UInt32 {
        var flags: UInt32 = 0
        if contains(.command) { flags |= UInt32(cmdKey) }
        if contains(.option)  { flags |= UInt32(optionKey) }
        if contains(.control) { flags |= UInt32(controlKey) }
        if contains(.shift)   { flags |= UInt32(shiftKey) }
        return flags
    }

    /// User-friendly display symbols (e.g. "⌘⇧").
    public var displayString: String {
        var symbols = ""
        if contains(.control) { symbols += "⌃" }
        if contains(.option)  { symbols += "⌥" }
        if contains(.shift)   { symbols += "⇧" }
        if contains(.command) { symbols += "⌘" }
        return symbols
    }
}

/// Represents a physical key code for a global shortcut.
public struct ShortcutKey: Codable, Sendable, Hashable {
    public let keyCode: UInt32
    public let name: String

    public init(keyCode: UInt32, name: String) {
        self.keyCode = keyCode
        self.name = name
    }

    // Common key presets
    public static let keyC = ShortcutKey(keyCode: 8, name: "C")
    public static let keyK = ShortcutKey(keyCode: 40, name: "K")
    public static let keyX = ShortcutKey(keyCode: 7, name: "X")
    public static let keySpace = ShortcutKey(keyCode: 49, name: "Space")
    public static let keyReturn = ShortcutKey(keyCode: 36, name: "Return")
    public static let keyA = ShortcutKey(keyCode: 0, name: "A")
    public static let keyS = ShortcutKey(keyCode: 1, name: "S")
    public static let key1 = ShortcutKey(keyCode: 18, name: "1")
    public static let key2 = ShortcutKey(keyCode: 19, name: "2")

    // Function keys presets
    public static let keyF1 = ShortcutKey(keyCode: 122, name: "F1")
    public static let keyF2 = ShortcutKey(keyCode: 120, name: "F2")
    public static let keyF3 = ShortcutKey(keyCode: 99, name: "F3")
    public static let keyF4 = ShortcutKey(keyCode: 118, name: "F4")
    public static let keyF5 = ShortcutKey(keyCode: 96, name: "F5")
    public static let keyF6 = ShortcutKey(keyCode: 97, name: "F6")
    public static let keyF7 = ShortcutKey(keyCode: 98, name: "F7")
    public static let keyF8 = ShortcutKey(keyCode: 100, name: "F8")
    public static let keyF9 = ShortcutKey(keyCode: 101, name: "F9")
    public static let keyF10 = ShortcutKey(keyCode: 109, name: "F10")
    public static let keyF11 = ShortcutKey(keyCode: 103, name: "F11")
    public static let keyF12 = ShortcutKey(keyCode: 111, name: "F12")

    public static let availableFunctionKeys: [ShortcutKey] = [
        .keyF1, .keyF2, .keyF3, .keyF4, .keyF5, .keyF6,
        .keyF7, .keyF8, .keyF9, .keyF10, .keyF11, .keyF12
    ]
}

/// Persistent configuration model for user-defined global trigger.
public struct ShortcutConfiguration: Codable, Sendable, Equatable {
    public var isEnabled: Bool
    public var mode: TriggerMode
    public var modifiers: ShortcutModifiers
    public var key: ShortcutKey
    public var functionKey: ShortcutKey
    public var doubleTapKey: DoubleTapKey
    public var keyword: String

    public init(
        isEnabled: Bool = true,
        mode: TriggerMode = .hotkey,
        modifiers: ShortcutModifiers = [.command, .shift],
        key: ShortcutKey = .keyC,
        functionKey: ShortcutKey = .keyF8,
        doubleTapKey: DoubleTapKey = .control,
        keyword: String = "bf"
    ) {
        self.isEnabled = isEnabled
        self.mode = mode
        self.modifiers = modifiers
        self.key = key
        self.functionKey = functionKey
        self.doubleTapKey = doubleTapKey
        self.keyword = keyword
    }

    /// Standard default trigger: Command + Shift + C.
    public static let `default` = ShortcutConfiguration(
        isEnabled: true,
        mode: .hotkey,
        modifiers: [.command, .shift],
        key: .keyC,
        functionKey: .keyF8,
        doubleTapKey: .control,
        keyword: "bf"
    )

    /// Default trigger for Offline Answer Key matching: Command + Shift + K.
    public static let defaultAnswerKey = ShortcutConfiguration(
        isEnabled: true,
        mode: .hotkey,
        modifiers: [.command, .shift],
        key: .keyK,
        functionKey: .keyF9,
        doubleTapKey: .option,
        keyword: "bk"
    )

    /// Full human-readable display string based on active mode.
    public var displayString: String {
        switch mode {
        case .hotkey:
            return "\(modifiers.displayString)\(key.name)"
        case .functionKey:
            return functionKey.name
        case .doubleTap:
            return doubleTapKey.rawValue
        case .keyword:
            return "\"\(keyword)\""
        }
    }
}

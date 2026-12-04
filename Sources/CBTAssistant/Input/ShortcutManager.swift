import Foundation
import Carbon
import AppKit

/// Named shortcut registration slots so AI analysis and Answer Key matching have independent triggers.
public enum ShortcutSlot: String, CaseIterable, Sendable {
    case aiAnalysis
    case answerKeyMatch

    var hotKeyID: UInt32 {
        switch self {
        case .aiAnalysis: return 1
        case .answerKeyMatch: return 2
        }
    }

    init?(hotKeyID: UInt32) {
        switch hotKeyID {
        case 1: self = .aiAnalysis
        case 2: self = .answerKeyMatch
        default: return nil
        }
    }
}

/// Protocol defining shortcut manager behaviors for testing and abstraction.
public protocol ShortcutManaging: AnyObject, Sendable {
    func register(configuration: ShortcutConfiguration, handler: @escaping @Sendable () -> Void) throws
    func register(slot: ShortcutSlot, configuration: ShortcutConfiguration, handler: @escaping @Sendable () -> Void) throws
    func unregister()
    func unregister(slot: ShortcutSlot)
    var isRegistered: Bool { get }
    func isRegistered(slot: ShortcutSlot) -> Bool
}

/// Native macOS event manager supporting multiple independent triggers (Hotkeys, Function Keys, Double-Tap modifiers, and Keyword sequences).
public final class ShortcutManager: ShortcutManaging, @unchecked Sendable {
    public static let shared = ShortcutManager()

    private let signature: OSType = 1128354881 // 'CBTA'
    private var eventHandlerRef: EventHandlerRef?

    private final class SlotState {
        var hotKeyRef: EventHotKeyRef?
        var actionHandler: (@Sendable () -> Void)?
        var globalEventMonitor: Any?
        var localEventMonitor: Any?
        var lastModifierFlags: NSEvent.ModifierFlags = []
        var lastModifierPressTime: Date = .distantPast
        var keyBuffer: String = ""
        var targetKeyword: String = ""

        var isRegistered: Bool {
            hotKeyRef != nil || globalEventMonitor != nil
        }
    }

    private var slots: [ShortcutSlot: SlotState] = [
        .aiAnalysis: SlotState(),
        .answerKeyMatch: SlotState()
    ]

    private let lock = NSLock()

    public init() {}

    public var isRegistered: Bool {
        lock.lock()
        defer { lock.unlock() }
        return slots.values.contains { $0.isRegistered }
    }

    public func isRegistered(slot: ShortcutSlot) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return slots[slot]?.isRegistered ?? false
    }

    /// Backwards-compatible registration targeting the primary AI Analysis slot.
    public func register(
        configuration: ShortcutConfiguration,
        handler: @escaping @Sendable () -> Void
    ) throws {
        try register(slot: .aiAnalysis, configuration: configuration, handler: handler)
    }

    /// Registers a trigger for a specific shortcut slot according to the chosen TriggerMode.
    public func register(
        slot: ShortcutSlot,
        configuration: ShortcutConfiguration,
        handler: @escaping @Sendable () -> Void
    ) throws {
        lock.lock()
        defer { lock.unlock() }

        guard let state = slots[slot] else { return }

        guard configuration.isEnabled else {
            unregisterLocked(slot: slot)
            return
        }

        unregisterLocked(slot: slot)
        state.actionHandler = handler

        switch configuration.mode {
        case .hotkey:
            try registerCarbonHotKey(
                slot: slot,
                state: state,
                keyCode: configuration.key.keyCode,
                carbonModifiers: configuration.modifiers.carbonFlags
            )
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "[\(slot.rawValue)] Registered Hotkey combo: \(configuration.displayString)")

        case .functionKey:
            try registerCarbonHotKey(
                slot: slot,
                state: state,
                keyCode: configuration.functionKey.keyCode,
                carbonModifiers: 0
            )
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "[\(slot.rawValue)] Registered Function Key: \(configuration.displayString)")

        case .doubleTap:
            registerDoubleTapMonitor(slot: slot, state: state, key: configuration.doubleTapKey)
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "[\(slot.rawValue)] Registered Double-Tap trigger: \(configuration.displayString)")

        case .keyword:
            registerKeywordMonitor(slot: slot, state: state, keyword: configuration.keyword)
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "[\(slot.rawValue)] Registered Keyword trigger: \"\(configuration.keyword)\"")
        }
    }

    /// Unregisters all active hotkeys and event monitors across all slots.
    public func unregister() {
        lock.lock()
        defer { lock.unlock() }
        for slot in ShortcutSlot.allCases {
            unregisterLocked(slot: slot)
        }
    }

    /// Unregisters active hotkey and event monitors for a single slot.
    public func unregister(slot: ShortcutSlot) {
        lock.lock()
        defer { lock.unlock() }
        unregisterLocked(slot: slot)
    }

    private func unregisterLocked(slot: ShortcutSlot) {
        guard let state = slots[slot] else { return }

        if let ref = state.hotKeyRef {
            UnregisterEventHotKey(ref)
            state.hotKeyRef = nil
        }

        if let monitor = state.globalEventMonitor {
            NSEvent.removeMonitor(monitor)
            state.globalEventMonitor = nil
        }
        if let monitor = state.localEventMonitor {
            NSEvent.removeMonitor(monitor)
            state.localEventMonitor = nil
        }

        state.keyBuffer = ""
        state.targetKeyword = ""
        state.lastModifierFlags = []
        state.lastModifierPressTime = .distantPast
        state.actionHandler = nil
    }

    // MARK: - Carbon EventHotKey (Hotkey & Function Key)

    private func registerCarbonHotKey(
        slot: ShortcutSlot,
        state: SlotState,
        keyCode: UInt32,
        carbonModifiers: UInt32
    ) throws {
        if eventHandlerRef == nil {
            var eventType = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )

            let selfPointer = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())

            let installStatus = InstallEventHandler(
                GetApplicationEventTarget(),
                carbonEventHandler,
                1,
                &eventType,
                selfPointer,
                &eventHandlerRef
            )

            guard installStatus == noErr else {
                throw CBTError.shortcutRegistrationFailed(
                    reason: "Failed to install Carbon event handler (OSStatus: \(installStatus))"
                )
            }
        }

        let hotKeyIdentifier = EventHotKeyID(signature: signature, id: slot.hotKeyID)
        var newHotKeyRef: EventHotKeyRef?

        let regStatus = RegisterEventHotKey(
            keyCode,
            carbonModifiers,
            hotKeyIdentifier,
            GetApplicationEventTarget(),
            0,
            &newHotKeyRef
        )

        guard regStatus == noErr, let validRef = newHotKeyRef else {
            throw CBTError.shortcutRegistrationFailed(
                reason: "RegisterEventHotKey returned OSStatus \(regStatus). The key may conflict with macOS system shortcuts."
            )
        }

        state.hotKeyRef = validRef
    }

    // MARK: - Double-Tap Monitor

    private func registerDoubleTapMonitor(slot: ShortcutSlot, state: SlotState, key: DoubleTapKey) {
        let targetFlag: NSEvent.ModifierFlags
        switch key {
        case .control: targetFlag = .control
        case .shift:   targetFlag = .shift
        case .command: targetFlag = .command
        case .option:  targetFlag = .option
        }

        state.lastModifierPressTime = .distantPast

        let handler: (NSEvent) -> Void = { [weak self] event in
            guard let self = self else { return }
            self.lock.lock()
            guard let slotState = self.slots[slot] else {
                self.lock.unlock()
                return
            }

            let currentFlags = event.modifierFlags.intersection([.control, .shift, .command, .option])
            let isPressed = currentFlags.contains(targetFlag)
            let wasPressed = slotState.lastModifierFlags.contains(targetFlag)
            var matchedHandler: (@Sendable () -> Void)?

            if isPressed && !wasPressed {
                let now = Date()
                let interval = now.timeIntervalSince(slotState.lastModifierPressTime)
                if interval <= 0.38 {
                    slotState.lastModifierPressTime = .distantPast
                    matchedHandler = slotState.actionHandler
                } else {
                    slotState.lastModifierPressTime = now
                }
            }

            slotState.lastModifierFlags = currentFlags
            self.lock.unlock()

            if let matchedHandler = matchedHandler {
                DispatchQueue.main.async {
                    matchedHandler()
                }
            }
        }

        state.globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handler)
        state.localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handler(event)
            return event
        }
    }

    // MARK: - Keyword Sequence Monitor

    private func registerKeywordMonitor(slot: ShortcutSlot, state: SlotState, keyword: String) {
        let cleanKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanKeyword.isEmpty else { return }

        state.targetKeyword = cleanKeyword
        state.keyBuffer = ""

        let handleKeyDown: (NSEvent) -> Void = { [weak self] event in
            guard let self = self else { return }
            guard let chars = event.characters?.lowercased(), !chars.isEmpty else { return }

            if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) {
                return
            }

            self.lock.lock()
            guard let slotState = self.slots[slot], !slotState.targetKeyword.isEmpty else {
                self.lock.unlock()
                return
            }

            slotState.keyBuffer.append(chars)

            let maxBuffer = max(slotState.targetKeyword.count, 8)
            if slotState.keyBuffer.count > maxBuffer {
                slotState.keyBuffer = String(slotState.keyBuffer.suffix(maxBuffer))
            }

            var matchedHandler: (@Sendable () -> Void)?
            if slotState.keyBuffer.hasSuffix(slotState.targetKeyword) {
                slotState.keyBuffer = ""
                matchedHandler = slotState.actionHandler
            }
            self.lock.unlock()

            if let matchedHandler = matchedHandler {
                DispatchQueue.main.async {
                    matchedHandler()
                }
            }
        }

        state.globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: handleKeyDown)
        state.localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handleKeyDown(event)
            return event
        }
    }

    fileprivate func triggerAction(forHotKeyID hotKeyID: UInt32) {
        lock.lock()
        let handler = ShortcutSlot(hotKeyID: hotKeyID).flatMap { slots[$0]?.actionHandler }
        lock.unlock()
        handler?()
    }
}

// MARK: - Carbon C Callback
private func carbonEventHandler(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData = userData, let event = event else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    guard status == noErr else { return status }
    let manager = Unmanaged<ShortcutManager>.fromOpaque(userData).takeUnretainedValue()
    manager.triggerAction(forHotKeyID: hotKeyID.id)
    return noErr
}

import Foundation
import Carbon
import AppKit

/// Protocol defining shortcut manager behaviors for testing and abstraction.
public protocol ShortcutManaging: AnyObject, Sendable {
    func register(configuration: ShortcutConfiguration, handler: @escaping @Sendable () -> Void) throws
    func unregister()
    var isRegistered: Bool { get }
}

/// Native macOS event manager supporting Hotkeys, Function Keys, Double-Tap modifiers, and Keyword sequences.
public final class ShortcutManager: @unchecked Sendable {
    public static let shared = ShortcutManager()

    private let signature: OSType = 1128354881 // 'CBTA'
    private let hotKeyID: UInt32 = 1

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var actionHandler: (@Sendable () -> Void)?

    // Event monitors for Double-Tap & Keyword sequence triggers
    private var globalEventMonitor: Any?
    private var localEventMonitor: Any?

    // Double-tap tracking state
    private var lastModifierFlags: NSEvent.ModifierFlags = []
    private var lastModifierPressTime: Date = .distantPast

    // Keyword sequence tracking state (rolling in-memory buffer)
    private var keyBuffer: String = ""
    private var targetKeyword: String = ""

    private let lock = NSLock()

    public init() {}

    public var isRegistered: Bool {
        lock.lock()
        defer { lock.unlock() }
        return hotKeyRef != nil || globalEventMonitor != nil
    }

    /// Registers the trigger according to the chosen TriggerMode.
    public func register(
        configuration: ShortcutConfiguration,
        handler: @escaping @Sendable () -> Void
    ) throws {
        lock.lock()
        defer { lock.unlock() }

        guard configuration.isEnabled else {
            unregisterLocked()
            return
        }

        unregisterLocked()
        self.actionHandler = handler

        switch configuration.mode {
        case .hotkey:
            try registerCarbonHotKey(keyCode: configuration.key.keyCode, carbonModifiers: configuration.modifiers.carbonFlags)
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "Registered Hotkey combo: \(configuration.displayString)")

        case .functionKey:
            try registerCarbonHotKey(keyCode: configuration.functionKey.keyCode, carbonModifiers: 0)
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "Registered Function Key: \(configuration.displayString)")

        case .doubleTap:
            registerDoubleTapMonitor(key: configuration.doubleTapKey)
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "Registered Double-Tap trigger: \(configuration.displayString)")

        case .keyword:
            registerKeywordMonitor(keyword: configuration.keyword)
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "Registered Keyword trigger: \"\(configuration.keyword)\"")
        }
    }

    /// Unregisters all active hotkeys and event monitors.
    public func unregister() {
        lock.lock()
        defer { lock.unlock() }
        unregisterLocked()
    }

    private func unregisterLocked() {
        // Remove Carbon hotkey
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }

        // Remove Global & Local event monitors
        if let monitor = globalEventMonitor {
            NSEvent.removeMonitor(monitor)
            globalEventMonitor = nil
        }
        if let monitor = localEventMonitor {
            NSEvent.removeMonitor(monitor)
            localEventMonitor = nil
        }

        self.keyBuffer = ""
        self.actionHandler = nil
    }

    // MARK: - Carbon EventHotKey (Hotkey & Function Key)

    private func registerCarbonHotKey(keyCode: UInt32, carbonModifiers: UInt32) throws {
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

        let hotKeyIdentifier = EventHotKeyID(signature: signature, id: hotKeyID)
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

        self.hotKeyRef = validRef
    }

    // MARK: - Double-Tap Monitor

    private func registerDoubleTapMonitor(key: DoubleTapKey) {
        let targetFlag: NSEvent.ModifierFlags
        switch key {
        case .control: targetFlag = .control
        case .shift:   targetFlag = .shift
        case .command: targetFlag = .command
        case .option:  targetFlag = .option
        }

        self.lastModifierPressTime = .distantPast

        let handler: (NSEvent) -> Void = { [weak self] event in
            guard let self = self else { return }

            let currentFlags = event.modifierFlags.intersection([.control, .shift, .command, .option])
            let isPressed = currentFlags.contains(targetFlag)
            let wasPressed = self.lastModifierFlags.contains(targetFlag)

            // Detect key-down transition for the target modifier
            if isPressed && !wasPressed {
                let now = Date()
                let interval = now.timeIntervalSince(self.lastModifierPressTime)
                if interval <= 0.38 { // Double-tap detected within 380ms
                    self.lastModifierPressTime = .distantPast
                    DispatchQueue.main.async {
                        self.actionHandler?()
                    }
                } else {
                    self.lastModifierPressTime = now
                }
            }

            self.lastModifierFlags = currentFlags
        }

        self.globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handler)
        self.localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handler(event)
            return event
        }
    }

    // MARK: - Keyword Sequence Monitor

    private func registerKeywordMonitor(keyword: String) {
        let cleanKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanKeyword.isEmpty else { return }

        self.targetKeyword = cleanKeyword
        self.keyBuffer = ""

        let handleKeyDown: (NSEvent) -> Void = { [weak self] event in
            guard let self = self else { return }
            guard let chars = event.characters?.lowercased(), !chars.isEmpty else { return }

            // Ignore command/control modified keystrokes
            if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) {
                return
            }

            self.keyBuffer.append(chars)

            // Keep buffer size clamped to target keyword length + 2
            let maxBuffer = max(self.targetKeyword.count, 8)
            if self.keyBuffer.count > maxBuffer {
                self.keyBuffer = String(self.keyBuffer.suffix(maxBuffer))
            }

            // Check if buffer ends with the target keyword
            if self.keyBuffer.hasSuffix(self.targetKeyword) {
                self.keyBuffer = ""
                DispatchQueue.main.async {
                    self.actionHandler?()
                }
            }
        }

        self.globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: handleKeyDown)
        self.localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handleKeyDown(event)
            return event
        }
    }

    fileprivate func triggerAction() {
        actionHandler?()
    }
}

// MARK: - Carbon C Callback
private func carbonEventHandler(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData = userData else { return OSStatus(eventNotHandledErr) }
    let manager = Unmanaged<ShortcutManager>.fromOpaque(userData).takeUnretainedValue()
    manager.triggerAction()
    return noErr
}

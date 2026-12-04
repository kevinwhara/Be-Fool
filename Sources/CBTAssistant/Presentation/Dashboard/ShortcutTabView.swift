import SwiftUI
import Carbon

/// Global shortcut & trigger settings tab supporting Hotkeys, Function Keys, Double-Tap, and Keyword sequences.
public struct ShortcutTabView: View {
    @ObservedObject var coordinator: AppCoordinator

    @State private var selectedSlot: ShortcutSlot = .aiAnalysis
    @State private var isSyncingFromCoordinator: Bool = false

    @State private var isEnabled: Bool = true
    @State private var selectedMode: TriggerMode = .hotkey

    // Hotkey Combo State
    @State private var useCommand: Bool = true
    @State private var useShift: Bool = true
    @State private var useOption: Bool = false
    @State private var useControl: Bool = false
    @State private var selectedKeyCode: UInt32 = 8 // 'C'

    // Function Key State
    @State private var selectedFunctionKeyCode: UInt32 = 100 // 'F8'

    // Double-Tap State
    @State private var selectedDoubleTapKey: DoubleTapKey = .control

    // Keyword Sequence State
    @State private var keywordInput: String = "bf"

    private let availableKeys: [(name: String, code: UInt32)] = [
        ("C", 8),
        ("K", 40),
        ("X", 7),
        ("A", 0),
        ("S", 1),
        ("D", 2),
        ("Z", 6),
        ("Space", 49),
        ("Return", 36),
        ("1", 18),
        ("2", 19)
    ]

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                slotSelectorSection
                activationToggleSection
                modeSelectorSection

                switch selectedMode {
                case .hotkey:
                    hotkeyConfigurationSection
                case .functionKey:
                    functionKeySection
                case .doubleTap:
                    doubleTapSection
                case .keyword:
                    keywordSection
                }

                registrationStatusSection
                privacyNoticeSection
            }
            .padding(20)
        }
        .onAppear {
            loadFromCoordinator()
        }
        .onChange(of: selectedSlot) {
            loadFromCoordinator()
        }
    }

    private var slotSelectorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $selectedSlot) {
                Text("AI Analysis (\(coordinator.shortcutConfiguration.displayString))").tag(ShortcutSlot.aiAnalysis)
                Text("Answer Key (\(coordinator.answerKeyShortcutConfiguration.displayString))").tag(ShortcutSlot.answerKeyMatch)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(selectedSlot == .aiAnalysis
                 ? "Triggers screen capture, OCR, and AI provider analysis."
                 : "Triggers screen capture, OCR, and offline Answer Key matching (no AI).")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var activationToggleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Enable Global Trigger")
                        .font(.headline)
                    Text("Instantly triggers Be Fool to capture and analyze the visible CBT question.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Toggle("", isOn: $isEnabled)
                    .toggleStyle(.switch)
                    .onChange(of: isEnabled) { applyConfiguration() }
            }
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var modeSelectorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Trigger Mechanism")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                Spacer()

                Picker("", selection: $selectedMode) {
                    ForEach(TriggerMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 260)
                .disabled(!isEnabled)
                .onChange(of: selectedMode) { applyConfiguration() }
            }

            Text(modeExplanation(for: selectedMode))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var hotkeyConfigurationSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Hotkey Modifiers & Key")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)], alignment: .leading, spacing: 10) {
                Toggle("⌘ Command", isOn: $useCommand)
                    .disabled(!isEnabled)
                    .onChange(of: useCommand) { applyConfiguration() }

                Toggle("⇧ Shift", isOn: $useShift)
                    .disabled(!isEnabled)
                    .onChange(of: useShift) { applyConfiguration() }

                Toggle("⌥ Option", isOn: $useOption)
                    .disabled(!isEnabled)
                    .onChange(of: useOption) { applyConfiguration() }

                Toggle("⌃ Control", isOn: $useControl)
                    .disabled(!isEnabled)
                    .onChange(of: useControl) { applyConfiguration() }
            }

            Divider()

            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Key:")
                        .font(.body)

                    Picker("", selection: $selectedKeyCode) {
                        ForEach(availableKeys, id: \.code) { item in
                            Text(item.name).tag(item.code)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 110)
                    .disabled(!isEnabled)
                    .onChange(of: selectedKeyCode) { applyConfiguration() }

                    Spacer()
                    previewBadge
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Key:")
                            .font(.body)

                        Picker("", selection: $selectedKeyCode) {
                            ForEach(availableKeys, id: \.code) { item in
                                Text(item.name).tag(item.code)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 110)
                        .disabled(!isEnabled)
                        .onChange(of: selectedKeyCode) { applyConfiguration() }
                    }

                    previewBadge
                }
            }
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var functionKeySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Single Function Key (No Modifiers Needed)")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Select Function Key:")
                        .font(.body)

                    Picker("", selection: $selectedFunctionKeyCode) {
                        ForEach(ShortcutKey.availableFunctionKeys, id: \.keyCode) { item in
                            Text(item.name).tag(item.keyCode)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 110)
                    .disabled(!isEnabled)
                    .onChange(of: selectedFunctionKeyCode) { applyConfiguration() }

                    Spacer()
                    previewBadge
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Select Function Key:")
                            .font(.body)

                        Picker("", selection: $selectedFunctionKeyCode) {
                            ForEach(ShortcutKey.availableFunctionKeys, id: \.keyCode) { item in
                                Text(item.name).tag(item.keyCode)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 110)
                        .disabled(!isEnabled)
                        .onChange(of: selectedFunctionKeyCode) { applyConfiguration() }
                    }

                    previewBadge
                }
            }

            Text("Pressing this single key from any application will instantly trigger Be Fool.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var doubleTapSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Double-Tap Modifier Key")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Key to Double-Tap:")
                        .font(.body)

                    Picker("", selection: $selectedDoubleTapKey) {
                        ForEach(DoubleTapKey.allCases, id: \.self) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 160)
                    .disabled(!isEnabled)
                    .onChange(of: selectedDoubleTapKey) { applyConfiguration() }

                    Spacer()
                    previewBadge
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Key to Double-Tap:")
                            .font(.body)

                        Picker("", selection: $selectedDoubleTapKey) {
                            ForEach(DoubleTapKey.allCases, id: \.self) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 160)
                        .disabled(!isEnabled)
                        .onChange(of: selectedDoubleTapKey) { applyConfiguration() }
                    }

                    previewBadge
                }
            }

            Text("Quickly tap this key twice in succession (within 380ms) to trigger Be Fool.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var keywordSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Keyword Sequence (Type letters naturally)")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            HStack {
                Text("Activation Word:")
                    .font(.body)

                TextField("Keyword (e.g. bf or fool)", text: $keywordInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                    .disabled(!isEnabled)
                    .onChange(of: keywordInput) { applyConfiguration() }

                Spacer()
                previewBadge
            }

            Text("Simply type this word anywhere while testing to activate Be Fool without holding any special buttons.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var activeShortcutConfiguration: ShortcutConfiguration {
        selectedSlot == .aiAnalysis ? coordinator.shortcutConfiguration : coordinator.answerKeyShortcutConfiguration
    }

    private var activeShortcutStatus: ShortcutStatus {
        selectedSlot == .aiAnalysis ? coordinator.shortcutStatus : coordinator.answerKeyShortcutStatus
    }

    private var previewBadge: some View {
        HStack(spacing: 8) {
            Text("Active Trigger:")
                .font(.caption)
                .foregroundColor(.secondary)

            Text(activeShortcutConfiguration.displayString)
                .font(.system(.body, design: .monospaced))
                .fontWeight(.bold)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color(NSColor.windowBackgroundColor))
                .cornerRadius(6)
        }
    }

    private var registrationStatusSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Trigger Status")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            HStack {
                switch activeShortcutStatus {
                case .registered(let combo):
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("Active and listening for \(combo)")
                        .font(.body)
                case .disabled:
                    Image(systemName: "pause.circle.fill")
                        .foregroundColor(.orange)
                    Text("Trigger is currently disabled")
                        .font(.body)
                case .error(let reason):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.red)
                    Text("Status: \(reason)")
                        .font(.body)
                }
                Spacer()
            }
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var privacyNoticeSection: some View {
        HStack(spacing: 8) {
            Image(systemName: "shield.lefthalf.filled")
                .foregroundColor(.secondary)
            Text("Privacy Guarantee: Trigger monitors operate strictly in volatile memory to detect your configured trigger. Be Fool never logs or records your keystrokes.")
                .font(.caption)
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(12)
        .background(Color(NSColor.windowBackgroundColor))
        .cornerRadius(6)
    }

    private func modeExplanation(for mode: TriggerMode) -> String {
        switch mode {
        case .hotkey:
            return "Presses a standard key combination with modifiers (Command, Shift, Option, Control)."
        case .functionKey:
            return "Presses a single function key (F1-F12) without holding any modifier buttons."
        case .doubleTap:
            return "Quickly taps a modifier key twice to activate."
        case .keyword:
            return "Types a short sequence of letters (e.g. 'bf') anywhere without special action buttons."
        }
    }

    private func loadFromCoordinator() {
        isSyncingFromCoordinator = true
        let config = activeShortcutConfiguration
        self.isEnabled = config.isEnabled
        self.selectedMode = config.mode
        self.useCommand = config.modifiers.contains(.command)
        self.useShift = config.modifiers.contains(.shift)
        self.useOption = config.modifiers.contains(.option)
        self.useControl = config.modifiers.contains(.control)
        self.selectedKeyCode = config.key.keyCode
        self.selectedFunctionKeyCode = config.functionKey.keyCode
        self.selectedDoubleTapKey = config.doubleTapKey
        self.keywordInput = config.keyword
        DispatchQueue.main.async {
            self.isSyncingFromCoordinator = false
        }
    }

    private func applyConfiguration() {
        guard !isSyncingFromCoordinator else { return }

        var mods: ShortcutModifiers = []
        if useCommand { mods.insert(.command) }
        if useShift { mods.insert(.shift) }
        if useOption { mods.insert(.option) }
        if useControl { mods.insert(.control) }

        let keyName = availableKeys.first(where: { $0.code == selectedKeyCode })?.name ?? "C"
        let shortcutKey = ShortcutKey(keyCode: selectedKeyCode, name: keyName)

        let fnName = ShortcutKey.availableFunctionKeys.first(where: { $0.keyCode == selectedFunctionKeyCode })?.name ?? "F8"
        let fnKey = ShortcutKey(keyCode: selectedFunctionKeyCode, name: fnName)

        let defaultKeyword = selectedSlot == .aiAnalysis ? "bf" : "bk"
        let newConfig = ShortcutConfiguration(
            isEnabled: isEnabled,
            mode: selectedMode,
            modifiers: mods,
            key: shortcutKey,
            functionKey: fnKey,
            doubleTapKey: selectedDoubleTapKey,
            keyword: keywordInput.isEmpty ? defaultKeyword : keywordInput
        )

        if selectedSlot == .aiAnalysis {
            coordinator.updateShortcutConfiguration(newConfig)
        } else {
            coordinator.updateAnswerKeyShortcutConfiguration(newConfig)
        }
    }
}

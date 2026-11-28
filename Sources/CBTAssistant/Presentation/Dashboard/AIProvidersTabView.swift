import SwiftUI

/// AI Providers configuration tab for provider selection, model configuration, Keychain credentials, and connection testing.
public struct AIProvidersTabView: View {
    @ObservedObject var coordinator: AppCoordinator

    @State private var selectedProvider: AIProviderKind = .mock
    @State private var apiKeyInput: String = ""
    @State private var showApiKey: Bool = false
    @State private var customModelInput: String = ""
    @State private var testResult: (isSuccess: Bool, message: String)?
    @State private var isTestingConnection: Bool = false
    @State private var keyHasSaved: Bool = false

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                providerSelectionSection
                credentialsSection
                modelConfigurationSection
                testConnectionSection
                privacyNoticeSection
            }
            .padding(20)
        }
        .onAppear {
            self.selectedProvider = coordinator.activeProviderKind
            loadProviderSettings()
        }
        .onChange(of: selectedProvider) { _, newProvider in
            coordinator.setActiveProviderKind(newProvider)
            loadProviderSettings()
        }
    }

    private var providerSelectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Active AI Provider")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                Spacer()

                Picker("", selection: $selectedProvider) {
                    ForEach(AIProviderKind.allCases, id: \.self) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 240)
            }

            Text(providerDescription(for: selectedProvider))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var credentialsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("API Key & Keychain Credentials")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                Spacer()

                if selectedProvider != .mock {
                    if keyHasSaved {
                        Label("Saved in Keychain", systemImage: "checkmark.shield.fill")
                            .font(.caption)
                            .foregroundColor(.green)
                    } else {
                        Label("Not Set", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
            }

            if selectedProvider == .mock {
                Text("Mock Provider runs entirely offline and generates deterministic responses for testing without an API key.")
                    .font(.body)
                    .foregroundColor(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        if showApiKey {
                            TextField("Enter \(selectedProvider.rawValue) API Key", text: $apiKeyInput)
                                .textFieldStyle(.roundedBorder)
                        } else {
                            SecureField("Enter \(selectedProvider.rawValue) API Key", text: $apiKeyInput)
                                .textFieldStyle(.roundedBorder)
                        }

                        Button(action: {
                            showApiKey.toggle()
                        }) {
                            Image(systemName: showApiKey ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 10) {
                        Button("Save to Keychain") {
                            saveKey()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty)

                        if keyHasSaved {
                            Button("Delete from Keychain") {
                                deleteKey()
                            }
                            .buttonStyle(.bordered)
                        }

                        Spacer()
                    }
                }
            }
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var modelConfigurationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Model Configuration")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            HStack {
                TextField("Model Name", text: $customModelInput)
                    .textFieldStyle(.roundedBorder)

                Button("Save Model") {
                    coordinator.updateModelName(customModelInput, for: selectedProvider)
                }
                .buttonStyle(.bordered)

                Button("Reset Default") {
                    let defaultModel = AppSettings.default.model(for: selectedProvider)
                    customModelInput = defaultModel
                    coordinator.updateModelName(defaultModel, for: selectedProvider)
                }
                .buttonStyle(.borderless)
            }

            Text("Specifies the model identifier sent in API requests (e.g. gpt-4o-mini, gemini-1.5-flash, claude-3-5-haiku).")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var testConnectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Connection Diagnostic")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                Spacer()

                if isTestingConnection {
                    ProgressView()
                        .scaleEffect(0.7)
                }

                Button(action: {
                    runConnectionTest()
                }) {
                    Label("Test Connection", systemImage: "network")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isTestingConnection)
            }

            if let result = testResult {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: result.isSuccess ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundColor(result.isSuccess ? .green : .red)
                    Text(result.message)
                        .font(.caption)
                        .foregroundColor(result.isSuccess ? .green : .red)
                    Spacer()
                }
                .padding(10)
                .background((result.isSuccess ? Color.green : Color.red).opacity(0.1))
                .cornerRadius(6)
            }
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }

    private var privacyNoticeSection: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .foregroundColor(.secondary)
            Text("API keys are stored exclusively in your local macOS Keychain. They are never written to unencrypted configuration files or SQLite databases.")
                .font(.caption)
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(12)
        .background(Color(NSColor.windowBackgroundColor))
        .cornerRadius(6)
    }

    private func loadProviderSettings() {
        self.keyHasSaved = coordinator.hasAPIKey(for: selectedProvider)
        self.apiKeyInput = coordinator.keychainManager.getKey(for: selectedProvider) ?? ""
        self.customModelInput = coordinator.settingsStore.settings.model(for: selectedProvider)
        self.testResult = nil
    }

    private func saveKey() {
        do {
            try coordinator.saveAPIKey(apiKeyInput, for: selectedProvider)
            self.keyHasSaved = true
            self.testResult = (true, "Key saved to macOS Keychain.")
        } catch {
            self.testResult = (false, "Failed to save key: \(error.localizedDescription)")
        }
    }

    private func deleteKey() {
        do {
            try coordinator.deleteAPIKey(for: selectedProvider)
            self.apiKeyInput = ""
            self.keyHasSaved = false
            self.testResult = (true, "Key removed from Keychain.")
        } catch {
            self.testResult = (false, "Failed to delete key: \(error.localizedDescription)")
        }
    }

    private func runConnectionTest() {
        isTestingConnection = true
        testResult = nil

        Task {
            let res = await coordinator.testProviderConnection(kind: selectedProvider)
            await MainActor.run {
                self.isTestingConnection = false
                self.testResult = (res.success, res.message)
            }
        }
    }

    private func providerDescription(for kind: AIProviderKind) -> String {
        switch kind {
        case .openai:
            return "Uses OpenAI API (Chat Completions) with structured JSON output."
        case .gemini:
            return "Uses Google Gemini 1.5 API with rapid response latency."
        case .claude:
            return "Uses Anthropic Claude Messages API with high analytical precision."
        case .mock:
            return "Local offline deterministic simulator for test environments and automated verification."
        }
    }
}

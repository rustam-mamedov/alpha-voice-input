import AppKit
import SwiftUI

private struct SettingsCard<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    init(title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            content
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(0.075))
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: PermissionManager
    let keychain: KeychainService
    let transcriber: TranscriptionService
    let onRetryHotkey: () -> Void
    let onOpenUsageInsights: () -> Void

    @State private var apiKey = ""
    @State private var keyStatus = ""
    @State private var isTestingKey = false

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    hero.id("settings-top")

                    HStack(alignment: .top, spacing: 14) {
                        shortcutCard
                        behaviorCard
                    }

                    openAICard
                    languageCard
                    analyticsCard
                    permissionsCard
                }
                .padding(22)
            }
            .onAppear {
                DispatchQueue.main.async {
                    scrollProxy.scrollTo("settings-top", anchor: .top)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(width: 680, height: 800)
        .onAppear {
            apiKey = (try? keychain.loadAPIKey()) ?? ""
            permissions.refresh()
        }
    }

    private var hero: some View {
        HStack(spacing: 17) {
            Image("BrandIcon")
                .resizable()
                .interpolation(.high)
                .frame(width: 72, height: 72)
                .shadow(color: .blue.opacity(0.25), radius: 15, y: 7)

            VStack(alignment: .leading, spacing: 5) {
                Text("Alpha Voice Input")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                Text("Your voice, exactly where the cursor is.")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Label(readinessTitle, systemImage: isReady ? "checkmark.seal.fill" : "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isReady ? .green : .cyan)
                    .padding(.top, 3)
            }
            Spacer()

            VStack(spacing: 5) {
                Text("fn ⇧  /  fn ⌃")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .frame(width: 124, height: 45)
                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(.white.opacity(0.20)))
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 3)
                Text("HOLD  /  HANDS-FREE")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.indigo.opacity(0.28), Color.cyan.opacity(0.12), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.cyan.opacity(0.30), .indigo.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
    }

    private var shortcutCard: some View {
        SettingsCard(title: "GLOBAL SHORTCUT", systemImage: "keyboard") {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Push to talk")
                        .font(.headline)
                    Text("Hold Fn + Shift anywhere, release to insert.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("fn  ⇧")
                    .font(.body.monospaced().bold())
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hands-free dictation")
                        .font(.headline)
                    Text("Tap once to start. Enter or Fn + Control finishes; Escape cancels.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("fn  ⌃")
                    .font(.body.monospaced().bold())
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
            Text("Either Shift key works. Other function and media keys keep their normal behavior.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var behaviorCard: some View {
        SettingsCard(title: "FEEL", systemImage: "wand.and.stars") {
            Toggle("Smart cleanup", isOn: $settings.smartCleanup)
            Toggle("Start & stop sounds", isOn: $settings.soundsEnabled)
            Toggle("Pause background media while listening", isOn: $settings.pauseMediaDuringRecording)
            Text("Cleanup only adjusts punctuation and spacing. It never translates or paraphrases.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text("Now Playing resumes only when this app paused it.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var openAICard: some View {
        SettingsCard(title: "OPENAI", systemImage: "key.horizontal.fill") {
            SecureField("OpenAI API key", text: $apiKey)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 9) {
                Button("Save") { saveKey() }
                Button {
                    Task { await testKey() }
                } label: {
                    HStack(spacing: 6) {
                        if isTestingKey { ProgressView().controlSize(.small) }
                        Text(isTestingKey ? "Testing…" : "Test connection")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isTestingKey || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if !keyStatus.isEmpty {
                    Label(keyStatus, systemImage: keyStatus == "Connected" ? "checkmark.circle.fill" : "info.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(keyStatus == "Connected" ? .green : .secondary)
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                }
                Spacer()
                Label("macOS Keychain", systemImage: "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .animation(.easeOut(duration: 0.2), value: keyStatus)
        }
    }

    private var languageCard: some View {
        SettingsCard(title: "LANGUAGE", systemImage: "character.bubble.fill") {
            Picker("Language", selection: $settings.languageMode) {
                Text("Auto-detect").tag(LanguageMode.auto)
                Text("Russian · forced").tag(LanguageMode.russian)
                Text("English · forced").tag(LanguageMode.english)
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            HStack(spacing: 7) {
                Image(systemName: settings.languageMode == .auto ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(settings.languageMode == .auto ? .green : .orange)
                Text(languageHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var analyticsCard: some View {
        SettingsCard(title: "PRIVACY & USAGE", systemImage: "hand.raised.fill") {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Local usage analytics", isOn: $settings.usageAnalyticsEnabled)
                        .font(.headline)
                    Text("Tracks outcomes, modes, timing, destination apps, and feature usage. Never stores dictated text, audio, API keys, clipboard contents, or file names.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("View Insights…", action: onOpenUsageInsights)
            }
            Label("Nothing is uploaded automatically", systemImage: "lock.fill")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.green)
        }
    }

    private var permissionsCard: some View {
        SettingsCard(title: "SYSTEM ACCESS", systemImage: "checkmark.shield.fill") {
            VStack(spacing: 0) {
                permissionRow(
                    name: "Microphone",
                    detail: "Records only during an active dictation",
                    systemImage: "mic.fill",
                    state: permissions.microphone,
                    request: { Task { _ = await permissions.requestMicrophone() } },
                    open: permissions.openMicrophoneSettings
                )
                Divider().padding(.leading, 39)
                permissionRow(
                    name: "Accessibility",
                    detail: "Inserts text into the focused field",
                    systemImage: "accessibility",
                    state: permissions.accessibility,
                    request: permissions.requestAccessibility,
                    open: permissions.openAccessibilitySettings
                )
                Divider().padding(.leading, 39)
                permissionRow(
                    name: "Input Monitoring",
                    detail: "Detects both global shortcuts",
                    systemImage: "keyboard.badge.eye",
                    state: permissions.inputMonitoring,
                    request: permissions.requestInputMonitoring,
                    open: permissions.openInputMonitoringSettings
                )
            }

            HStack {
                Button("Refresh status") { permissions.refresh() }
                Button("Retry global shortcut") { onRetryHotkey() }
                Spacer()
                Text("A restart may be required after granting access.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func permissionRow(
        name: String,
        detail: String,
        systemImage: String,
        state: PermissionManager.State,
        request: @escaping () -> Void,
        open: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 11) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(state == .granted ? .green : .orange)
                .frame(width: 28, height: 28)
                .background((state == .granted ? Color.green : Color.orange).opacity(0.10), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.medium))
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Label(state.title, systemImage: state == .granted ? "checkmark.circle.fill" : "circle.dashed")
                .font(.caption.weight(.semibold))
                .foregroundStyle(state == .granted ? .green : .orange)
            if state != .granted {
                Button("Request", action: request).controlSize(.small)
                Button("Settings", action: open).controlSize(.small)
            }
        }
        .padding(.vertical, 9)
    }

    private var isReady: Bool {
        !apiKey.isEmpty && permissions.microphone == .granted
            && permissions.accessibility == .granted && permissions.inputMonitoring == .granted
    }

    private var readinessTitle: String {
        isReady ? "Ready to dictate" : "Finish setup below"
    }

    private var languageHint: String {
        switch settings.languageMode {
        case .auto: return "Best for Russian, English, and mixed speech in one sentence."
        case .russian: return "Russian is forced. Switch back to Auto-detect for mixed speech."
        case .english: return "English is forced. Switch back to Auto-detect for mixed speech."
        }
    }

    private func saveKey() {
        do {
            try keychain.saveAPIKey(apiKey)
            keyStatus = "Saved securely"
        } catch {
            keyStatus = error.localizedDescription
        }
    }

    private func testKey() async {
        isTestingKey = true
        defer { isTestingKey = false }
        do {
            try keychain.saveAPIKey(apiKey)
            try await transcriber.testAPIKey(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
            keyStatus = "Connected"
        } catch {
            keyStatus = error.localizedDescription
        }
    }
}

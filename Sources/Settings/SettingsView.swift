import AppKit
import SwiftUI

private enum ShortcutKind: Equatable {
    case pushToTalk
    case handsFree
}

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
    let onShortcutCaptureChanged: (Bool) -> Void
    let onOpenUsageInsights: () -> Void

    @State private var apiKey = ""
    @State private var keyStatus = ""
    @State private var isTestingKey = false
    @State private var editingShortcut: ShortcutKind?
    @State private var shortcutPreview: HotkeyShortcut?
    @State private var shortcutMessage = ""
    @State private var shortcutMessageIsError = false

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    hero.id("settings-top")

                    shortcutCard
                    inputModeCard

                    HStack(alignment: .top, spacing: 14) {
                        behaviorCard
                        languageCard
                    }

                    openAICard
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
        .onDisappear {
            onShortcutCaptureChanged(false)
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
                Text("\(settings.pushToTalkShortcut.compactDisplayString)  /  \(settings.handsFreeShortcut.compactDisplayString)")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .frame(width: 142, height: 45)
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
        SettingsCard(title: "VOICE SHORTCUTS", systemImage: "keyboard.badge.ellipsis") {
            VStack(spacing: 10) {
                shortcutRow(
                    kind: .pushToTalk,
                    title: "Push to talk",
                    detail: "Hold while speaking, then release to insert",
                    systemImage: "waveform.circle.fill",
                    accent: .cyan,
                    shortcut: settings.pushToTalkShortcut
                )
                shortcutRow(
                    kind: .handsFree,
                    title: "Hands-free",
                    detail: "Tap to start · Enter to finish · Escape to cancel",
                    systemImage: "mic.circle.fill",
                    accent: .indigo,
                    shortcut: settings.handsFreeShortcut
                )
            }

            HStack(spacing: 8) {
                Image(systemName: shortcutMessageIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(shortcutMessageIsError ? .orange : .green)
                    .opacity(shortcutMessage.isEmpty ? 0 : 1)
                Text(shortcutMessage.isEmpty
                     ? "Use an F-key, a key plus a modifier, or two modifier keys together."
                     : shortcutMessage)
                    .font(.caption)
                    .foregroundStyle(shortcutMessage.isEmpty ? .tertiary : .secondary)
                    .animation(.easeOut(duration: 0.18), value: shortcutMessage)
                Spacer()
                Button("Restore Defaults") {
                    settings.restoreDefaultShortcuts()
                    editingShortcut = nil
                    shortcutPreview = nil
                    onShortcutCaptureChanged(false)
                    showShortcutMessage("Default shortcuts restored.", isError: false)
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            KeyboardShortcutCaptureView(
                activeKind: editingShortcut,
                otherShortcut: editingShortcut == .pushToTalk
                    ? settings.handsFreeShortcut
                    : settings.pushToTalkShortcut,
                onPreview: { shortcutPreview = $0 },
                onCommit: commitShortcut,
                onCancel: cancelShortcutCapture,
                onError: { showShortcutMessage($0, isError: true) }
            )
            .frame(width: 0, height: 0)
        }
    }

    private func shortcutRow(
        kind: ShortcutKind,
        title: String,
        detail: String,
        systemImage: String,
        accent: Color,
        shortcut: HotkeyShortcut
    ) -> some View {
        let isEditing = editingShortcut == kind
        let shownShortcut = isEditing ? shortcutPreview : shortcut

        return HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 43, height: 43)
                .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Text(isEditing ? "Press your new combination now" : detail)
                    .font(.caption)
                    .foregroundStyle(isEditing ? accent : .secondary)
            }
            Spacer(minLength: 12)

            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
                    let nextKind: ShortcutKind? = isEditing ? nil : kind
                    editingShortcut = nextKind
                    shortcutPreview = nil
                    shortcutMessage = ""
                    onShortcutCaptureChanged(nextKind != nil)
                }
            } label: {
                HStack(spacing: 8) {
                    if isEditing {
                        Circle()
                            .fill(accent)
                            .frame(width: 7, height: 7)
                            .shadow(color: accent.opacity(0.7), radius: 5)
                    }
                    Text(shownShortcut?.displayString ?? "Press keys…")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(isEditing ? accent : .primary)
                        .lineLimit(1)
                        .frame(minWidth: 92)
                    Image(systemName: isEditing ? "xmark" : "pencil")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 13)
                .frame(height: 38)
                .background(
                    isEditing ? accent.opacity(0.12) : Color.primary.opacity(0.055),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isEditing ? accent.opacity(0.55) : Color.primary.opacity(0.09))
                }
            }
            .buttonStyle(.plain)
            .help(isEditing ? "Cancel shortcut recording" : "Change \(title.lowercased()) shortcut")
        }
        .padding(12)
        .background(Color.primary.opacity(isEditing ? 0.055 : 0.025), in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(isEditing ? accent.opacity(0.24) : Color.primary.opacity(0.05))
        }
        .animation(.easeOut(duration: 0.18), value: isEditing)
    }

    private var behaviorCard: some View {
        SettingsCard(title: "FEEL", systemImage: "wand.and.stars") {
            Toggle("Dictation cleanup", isOn: $settings.smartCleanup)
                .disabled(settings.inputMode == .promptInput)
            Toggle("Start & stop sounds", isOn: $settings.soundsEnabled)
            Toggle("Pause background media while listening", isOn: $settings.pauseMediaDuringRecording)
            Text(settings.inputMode == .promptInput
                 ? "Prompt input uses its own rewriting step. Dictation cleanup is saved for Dictation mode."
                 : "Cleanup only adjusts punctuation and spacing. It never translates or paraphrases.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text("Now Playing resumes only when this app paused it.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var inputModeCard: some View {
        SettingsCard(title: "INPUT MODE", systemImage: "text.bubble") {
            Picker("Input mode", selection: $settings.inputMode) {
                ForEach(InputMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text(settings.inputMode.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Applies to your next recording, with either shortcut. You can also switch from the menu bar.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text("During hands-free listening, tap Control alone to switch mode for that recording. Your saved default stays unchanged.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if settings.inputMode == .promptInput {
                Text("Uses an additional OpenAI request with your API key, which adds processing time and API usage. Only this transcription is sent; screen content and history are not included. If polishing fails, the original text is inserted.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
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

    private func commitShortcut(_ shortcut: HotkeyShortcut) {
        guard let editingShortcut else { return }
        switch editingShortcut {
        case .pushToTalk:
            settings.pushToTalkShortcut = shortcut
        case .handsFree:
            settings.handsFreeShortcut = shortcut
        }
        self.editingShortcut = nil
        shortcutPreview = nil
        onShortcutCaptureChanged(false)
        showShortcutMessage("Saved — the new shortcut is active everywhere.", isError: false)
    }

    private func cancelShortcutCapture() {
        editingShortcut = nil
        shortcutPreview = nil
        shortcutMessage = ""
        onShortcutCaptureChanged(false)
    }

    private func showShortcutMessage(_ message: String, isError: Bool) {
        shortcutMessageIsError = isError
        shortcutMessage = message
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

private struct KeyboardShortcutCaptureView: NSViewRepresentable {
    let activeKind: ShortcutKind?
    let otherShortcut: HotkeyShortcut
    let onPreview: (HotkeyShortcut?) -> Void
    let onCommit: (HotkeyShortcut) -> Void
    let onCancel: () -> Void
    let onError: (String) -> Void

    func makeNSView(context: Context) -> ShortcutCaptureNSView {
        let view = ShortcutCaptureNSView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: ShortcutCaptureNSView, context: Context) {
        update(nsView)
        guard nsView.activeKind != activeKind else { return }
        nsView.activeKind = activeKind
        nsView.candidateModifiers = []
        if activeKind != nil {
            DispatchQueue.main.async { [weak nsView] in
                nsView?.window?.makeFirstResponder(nsView)
            }
        } else if nsView.window?.firstResponder === nsView {
            nsView.window?.makeFirstResponder(nil)
        }
    }

    private func update(_ view: ShortcutCaptureNSView) {
        view.otherShortcut = otherShortcut
        view.onPreview = onPreview
        view.onCommit = onCommit
        view.onCancel = onCancel
        view.onError = onError
    }
}

private final class ShortcutCaptureNSView: NSView {
    var activeKind: ShortcutKind?
    var otherShortcut = HotkeyShortcut.defaultHandsFree
    var candidateModifiers: ShortcutModifiers = []
    var onPreview: ((HotkeyShortcut?) -> Void)?
    var onCommit: ((HotkeyShortcut) -> Void)?
    var onCancel: (() -> Void)?
    var onError: ((String) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        guard activeKind != nil else {
            super.keyDown(with: event)
            return
        }
        _ = captureKey(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard activeKind != nil else { return super.performKeyEquivalent(with: event) }
        return captureKey(event)
    }

    override func flagsChanged(with event: NSEvent) {
        guard activeKind != nil else {
            super.flagsChanged(with: event)
            return
        }

        let modifiers = Self.modifiers(from: event.modifierFlags)
        if !modifiers.isEmpty {
            if modifiers.count >= candidateModifiers.count {
                candidateModifiers = modifiers
            }
            onPreview?(HotkeyShortcut(modifiers: candidateModifiers))
        } else if !candidateModifiers.isEmpty {
            let shortcut = HotkeyShortcut(modifiers: candidateModifiers)
            candidateModifiers = []
            validateAndCommit(shortcut)
        }
    }

    private func captureKey(_ event: NSEvent) -> Bool {
        guard !event.isARepeat else { return true }
        let modifiers = Self.modifiers(from: event.modifierFlags)
        let keyCode = Int64(event.keyCode)

        if keyCode == 53 && modifiers.isEmpty {
            onCancel?()
            return true
        }

        let shortcut = HotkeyShortcut(
            modifiers: modifiers,
            keyCode: keyCode,
            keyLabel: Self.keyLabel(for: event)
        )
        candidateModifiers = []
        onPreview?(shortcut)
        validateAndCommit(shortcut)
        return true
    }

    private func validateAndCommit(_ shortcut: HotkeyShortcut) {
        if let message = shortcut.validationMessage {
            onPreview?(nil)
            onError?(message)
            return
        }
        if shortcut == otherShortcut {
            onPreview?(nil)
            onError?("That combination is already assigned to the other voice mode.")
            return
        }
        onCommit?(shortcut)
    }

    private static func modifiers(from flags: NSEvent.ModifierFlags) -> ShortcutModifiers {
        var modifiers: ShortcutModifiers = []
        if flags.contains(.function) { modifiers.insert(.function) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }

    private static func keyLabel(for event: NSEvent) -> String {
        let names: [UInt16: String] = [
            36: "↩", 48: "Tab", 49: "Space", 51: "⌫", 53: "Esc", 71: "Clear",
            76: "Enter", 117: "⌦", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
            123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
            105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
            80: "F19", 90: "F20"
        ]
        if let name = names[event.keyCode] { return name }
        let characters = event.charactersIgnoringModifiers?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased() ?? ""
        return characters.isEmpty ? "Key \(event.keyCode)" : characters
    }
}

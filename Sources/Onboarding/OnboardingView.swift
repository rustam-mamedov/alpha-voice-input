import AppKit
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var flow: OnboardingFlowModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: PermissionManager
    @ObservedObject var history: TranscriptionHistoryStore

    let keychain: any APIKeyStore
    let transcriber: TranscriptionService
    let onRetryHotkey: () -> Void
    let onComplete: () -> Void

    @State private var apiKey = ""
    @State private var verifiedKey = ""
    @State private var keyMessage = ""
    @State private var isTestingKey = false
    @State private var practiceText = ""
    @State private var historyCountAtPracticeStart: Int?
    @FocusState private var practiceFocused: Bool

    private let steps = [
        ("Meet Alpha", "sparkles"),
        ("Connect OpenAI", "key.fill"),
        ("Enable access", "checkmark.shield.fill"),
        ("Learn the flow", "keyboard.fill"),
        ("Try it live", "waveform.badge.mic"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            brandRail
                .frame(width: 274)
            VStack(spacing: 0) {
                stepHeader
                Divider().opacity(0.6)
                stepContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider().opacity(0.6)
                navigation
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 920, height: 660)
        .onAppear(perform: loadInitialState)
        .onChange(of: flow.step) { _, newStep in
            settings.onboardingStep = newStep
            if newStep == 2 { permissions.refresh() }
            if newStep == 4 {
                historyCountAtPracticeStart = history.entries.count
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    practiceFocused = true
                }
            }
        }
        .task(id: flow.step) {
            guard flow.step == 2 else { return }
            while !Task.isCancelled && flow.step == 2 {
                permissions.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var brandRail: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.035, green: 0.075, blue: 0.20), Color(red: 0.08, green: 0.055, blue: 0.25)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [.cyan.opacity(0.22), .clear],
                center: .topLeading,
                startRadius: 10,
                endRadius: 330
            )

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Image("BrandIcon")
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 58, height: 58)
                        .shadow(color: .cyan.opacity(0.28), radius: 14, y: 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ALPHA")
                            .font(.system(size: 17, weight: .black, design: .rounded))
                            .tracking(1.8)
                        Text("VOICE INPUT")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(.white.opacity(0.58))
                    }
                }

                Text("Your thoughts,\nright where you need them.")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .lineSpacing(3)
                    .padding(.top, 25)

                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .fill(stepColor(for: index).opacity(index == flow.step ? 0.26 : 0.10))
                                if index < flow.step {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                } else {
                                    Text("\(index + 1)")
                                        .font(.system(size: 9, weight: .bold, design: .rounded))
                                }
                            }
                            .frame(width: 25, height: 25)
                            .foregroundStyle(stepColor(for: index))

                            Label(step.0, systemImage: step.1)
                                .font(
                                    .system(
                                        size: 12.5, weight: index == flow.step ? .semibold : .medium, design: .rounded)
                                )
                                .foregroundStyle(index == flow.step ? .white : .white.opacity(0.48))
                        }
                    }
                }
                .padding(.top, 28)

                Spacer()
                HStack(spacing: 7) {
                    Image(systemName: "lock.shield.fill")
                    Text("Audio is temporary. History stays local.")
                }
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.48))
            }
            .foregroundStyle(.white)
            .padding(25)
        }
    }

    private var stepHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("STEP \(flow.step + 1) OF \(steps.count)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Text(steps[flow.step].0)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
            }
            Spacer()
            HStack(spacing: 5) {
                ForEach(0..<steps.count, id: \.self) { index in
                    Capsule()
                        .fill(index <= flow.step ? Color.cyan : Color.secondary.opacity(0.18))
                        .frame(width: index == flow.step ? 24 : 7, height: 7)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: flow.step)
        }
        .padding(.horizontal, 28)
        .frame(height: 72)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch flow.step {
        case 0: welcomeStep
        case 1: apiKeyStep
        case 2: permissionsStep
        case 3: controlsStep
        default: practiceStep
        }
    }

    private var welcomeStep: some View {
        VStack(spacing: 24) {
            VoicePulse()
                .frame(width: 260, height: 96)

            VStack(spacing: 8) {
                Text("Stop typing. Start talking.")
                    .font(.system(size: 31, weight: .bold, design: .rounded))
                Text(
                    "Alpha turns natural speech into clean text in any app —\neditors, browsers, chats, and even terminal AI tools."
                )
                .font(.system(size: 14.5, weight: .medium, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
            }

            HStack(spacing: 12) {
                featurePill("Hold to talk", "hand.tap.fill", .cyan)
                featurePill("Hands-free", "waveform", .indigo)
                featurePill("Instant insert", "text.cursor", .blue)
            }
        }
        .padding(32)
    }

    private var apiKeyStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            onboardingTitle(
                "Connect your OpenAI key",
                "Your key pays for your transcription and optional prompt polishing. Alpha stores it securely in macOS Keychain and never puts it in history or logs.",
                "key.fill",
                .indigo
            )

            VStack(alignment: .leading, spacing: 12) {
                Text("OPENAI API KEY")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(.secondary)
                SecureField("sk-…", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .onChange(of: apiKey) { _, newValue in
                        if newValue.trimmingCharacters(in: .whitespacesAndNewlines) != verifiedKey {
                            keyMessage = ""
                        }
                    }

                HStack(spacing: 10) {
                    Button {
                        Task { await verifyKey() }
                    } label: {
                        HStack(spacing: 7) {
                            if isTestingKey { ProgressView().controlSize(.small) }
                            Image(systemName: isKeyVerified ? "checkmark.seal.fill" : "bolt.fill")
                            Text(isTestingKey ? "Checking…" : isKeyVerified ? "Connected" : "Save & verify")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isTestingKey || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("Get an API key ↗") {
                        NSWorkspace.shared.open(URL(string: "https://platform.openai.com/api-keys")!)
                    }
                    .buttonStyle(.link)

                    Spacer()
                    if !keyMessage.isEmpty {
                        Text(keyMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isKeyVerified ? .green : .orange)
                    }
                }
            }
            .padding(18)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.08)))

            Label(
                "API usage is billed separately by OpenAI. A card or API credits may be required.",
                systemImage: "info.circle.fill"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            Spacer()
        }
        .padding(30)
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 17) {
            onboardingTitle(
                "Three permissions. One smooth workflow.",
                "macOS keeps these controls in your hands. Alpha only listens during a session you start and uses keyboard access solely for shortcuts and text insertion.",
                "checkmark.shield.fill",
                .cyan
            )

            VStack(spacing: 0) {
                onboardingPermissionRow(
                    "Microphone", "Records only while Alpha is listening", "mic.fill", permissions.microphone,
                    request: { Task { _ = await permissions.requestMicrophone() } },
                    openSettings: permissions.openMicrophoneSettings
                )
                Divider().padding(.leading, 53)
                onboardingPermissionRow(
                    "Accessibility", "Returns text to the field you were using", "accessibility",
                    permissions.accessibility,
                    request: permissions.requestAccessibility,
                    openSettings: permissions.openAccessibilitySettings
                )
                Divider().padding(.leading, 53)
                onboardingPermissionRow(
                    "Input Monitoring", "Detects your shortcuts everywhere", "keyboard.badge.eye",
                    permissions.inputMonitoring,
                    request: permissions.requestInputMonitoring,
                    openSettings: permissions.openInputMonitoringSettings
                )
            }
            .padding(.horizontal, 16)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.08)))

            HStack {
                Button("Refresh & activate shortcuts") {
                    permissions.refresh()
                    onRetryHotkey()
                }
                Spacer()
                Label(
                    permissionsReady ? "Alpha is ready" : "Enable all three to continue",
                    systemImage: permissionsReady ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(permissionsReady ? .green : .secondary)
            }

            Text(
                "If a switch is already on but still shows orange, quit Alpha and open it again — this guide will continue from here."
            )
            .font(.caption2)
            .foregroundStyle(.tertiary)
            Spacer()
        }
        .padding(30)
    }

    private var controlsStep: some View {
        VStack(alignment: .leading, spacing: 19) {
            onboardingTitle(
                "Two ways to capture a thought",
                "Use push-to-talk for quick phrases or hands-free mode when your idea needs room. Both work in whichever app was active when you started.",
                "keyboard.fill",
                .blue
            )

            HStack(spacing: 14) {
                shortcutCard(
                    title: "Quick dictation",
                    shortcut: settings.pushToTalkShortcut.displayString,
                    accent: .cyan,
                    lines: ["Hold to start", "Speak naturally", "Release to insert"]
                )
                shortcutCard(
                    title: "Hands-free",
                    shortcut: settings.handsFreeShortcut.displayString,
                    accent: .indigo,
                    lines: ["Tap once to start", "Tap Control to switch mode", "Enter to finish · Escape to cancel"]
                )
            }

            HStack(spacing: 10) {
                Label("Every dictation is saved in History", systemImage: "clock.arrow.circlepath")
                Spacer()
                Label("Russian + English can mix", systemImage: "character.bubble.fill")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(14)
            .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 5) {
                Label("Dictation or Prompt input", systemImage: "text.bubble")
                    .font(.caption.weight(.semibold))
                Text(
                    "Choose Input mode from the menu bar or Settings. Dictation preserves your wording; Prompt input adds an OpenAI request to polish spoken instructions into a clear prompt. Both use the same shortcuts."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(30)
    }

    private var practiceStep: some View {
        VStack(alignment: .leading, spacing: 17) {
            onboardingTitle(
                practiceSucceeded ? "That’s it — you’re live!" : "Your first voice input",
                practiceSucceeded
                    ? "Alpha heard you, transcribed the audio, and returned the text right here. The same flow now works across your Mac."
                    : "Click the field, hold \(settings.pushToTalkShortcut.compactDisplayString), say a sentence, then release. Watch your words appear without touching the keyboard.",
                practiceSucceeded ? "checkmark.seal.fill" : "waveform.badge.mic",
                practiceSucceeded ? .green : .cyan
            )

            ZStack(alignment: .topLeading) {
                TextEditor(text: $practiceText)
                    .focused($practiceFocused)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .lineSpacing(5)
                    .scrollContentBackground(.hidden)
                    .padding(13)
                if practiceText.isEmpty {
                    Text("Your voice will appear here…")
                        // Match TextEditor's font metrics and native text-container
                        // inset so the placeholder shares the caret's baseline.
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 17)
                        .padding(.top, 10)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 180)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(
                        practiceSucceeded ? Color.green.opacity(0.45) : Color.cyan.opacity(0.22), lineWidth: 1.5)
            }
            .shadow(color: (practiceSucceeded ? Color.green : Color.cyan).opacity(0.08), radius: 18, y: 6)

            HStack {
                Label("Hold \(settings.pushToTalkShortcut.compactDisplayString)", systemImage: "hand.tap.fill")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(.cyan.opacity(0.12), in: Capsule())
                    .foregroundStyle(.cyan)
                Text("Try: “Alpha, this is my first voice message.”")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            Spacer()
        }
        .padding(30)
    }

    private var navigation: some View {
        HStack {
            if flow.step > 0 {
                Button("Back") { move(to: flow.step - 1) }
            }
            Spacer()
            if flow.step == 1 && !isKeyVerified {
                Text("Verify your key to continue")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if flow.step == 2 && !permissionsReady {
                Text("Complete the three permissions above")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                if flow.step == 4 {
                    settings.didCompleteOnboarding = true
                    onComplete()
                } else {
                    if flow.step == 2 { onRetryHotkey() }
                    move(to: flow.step + 1)
                }
            } label: {
                HStack(spacing: 7) {
                    Text(flow.step == 4 ? "Start using Alpha" : "Continue")
                    Image(systemName: flow.step == 4 ? "sparkles" : "arrow.right")
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!canContinue)
        }
        .padding(.horizontal, 28)
        .frame(height: 72)
    }

    private var permissionsReady: Bool {
        permissions.microphone == .granted
            && permissions.accessibility == .granted
            && permissions.inputMonitoring == .granted
    }

    private var isKeyVerified: Bool {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed == verifiedKey
    }

    private var practiceSucceeded: Bool {
        if !practiceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        guard let baseline = historyCountAtPracticeStart else { return false }
        return history.entries.count > baseline
    }

    private var canContinue: Bool {
        switch flow.step {
        case 1: return isKeyVerified
        case 2: return permissionsReady
        default: return true
        }
    }

    private func loadInitialState() {
        permissions.refresh()
        if let saved = try? keychain.loadAPIKey(), !saved.isEmpty {
            apiKey = saved
            verifiedKey = saved
            keyMessage = "Saved in Keychain"
        }
        if flow.step == 4 {
            historyCountAtPracticeStart = history.entries.count
            practiceFocused = true
        }
    }

    private func verifyKey() async {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isTestingKey = true
        keyMessage = ""
        defer { isTestingKey = false }
        do {
            try keychain.saveAPIKey(trimmed)
            try await transcriber.testAPIKey(trimmed)
            verifiedKey = trimmed
            keyMessage = "Connected"
        } catch {
            verifiedKey = ""
            keyMessage = error.localizedDescription
        }
    }

    private func move(to step: Int) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            flow.step = max(0, min(steps.count - 1, step))
        }
    }

    private func stepColor(for index: Int) -> Color {
        if index < flow.step { return .green }
        if index == flow.step { return .cyan }
        return .white.opacity(0.42)
    }

    private func featurePill(_ title: String, _ icon: String, _ color: Color) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(color.opacity(0.10), in: Capsule())
    }

    private func onboardingTitle(_ title: String, _ subtitle: String, _ icon: String, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: 15) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
            }
        }
    }

    private func onboardingPermissionRow(
        _ name: String,
        _ detail: String,
        _ icon: String,
        _ state: PermissionManager.State,
        request: @escaping () -> Void,
        openSettings: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(state == .granted ? .green : .orange)
                .frame(width: 36, height: 36)
                .background((state == .granted ? Color.green : Color.orange).opacity(0.11), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if state == .granted {
                Label("Ready", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Button("Enable", action: request).buttonStyle(.borderedProminent).controlSize(.small)
                Button(action: openSettings) {
                    Image(systemName: "gearshape")
                }
                .controlSize(.small)
                .help("Open System Settings")
            }
        }
        .padding(.vertical, 12)
    }

    private func shortcutCard(title: String, shortcut: String, accent: Color, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(shortcut)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    .foregroundStyle(accent)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    HStack(spacing: 9) {
                        Text("\(index + 1)")
                            .font(.caption2.bold())
                            .foregroundStyle(accent)
                            .frame(width: 20, height: 20)
                            .background(accent.opacity(0.10), in: Circle())
                        Text(line).font(.system(size: 12.5, weight: .medium, design: .rounded))
                    }
                }
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(accent.opacity(0.16)))
    }
}

private struct VoicePulse: View {
    private let weights: [Double] = [0.32, 0.55, 0.76, 0.94, 0.68, 1.0, 0.72, 0.48, 0.28]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 7) {
                ForEach(Array(weights.enumerated()), id: \.offset) { index, weight in
                    let wave = (sin(time * 3.2 + Double(index) * 0.72) + 1) / 2
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.cyan, .blue, .indigo],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 8, height: 18 + (weight * 42) + (wave * 15))
                        .shadow(color: .cyan.opacity(0.18), radius: 7)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

import AppKit
import Combine
import Foundation

/// Runs a dictation from the key press to the inserted text.
///
/// Everything that belongs to one recording lives in `session`. There is at most one: a session ends only
/// after its text is inserted and the clipboard is restored, or when it fails or is cancelled.
@MainActor
final class AppCoordinator {
    @MainActor
    struct Dependencies {
        var hotkey = HotkeyManager()
        var recorder: any AudioRecording = AudioRecorder()
        var mediaPlayback = MediaPlaybackController()
        var transcriber = TranscriptionService()
        var polisher: any PromptPolishing = PromptPolishingService()
        var inserter: any TextInserting = TextInsertionService()
        var loadAPIKey: () throws -> String? = { try KeychainService().loadAPIKey() }
        var frontmostApplication: () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication }
    }

    private enum RecordingMode {
        case pushToTalk
        case handsFree

        var usageMode: UsageRecordingMode { self == .pushToTalk ? .pushToTalk : .handsFree }
    }

    private struct Session {
        enum Stage {
            /// Waiting for the media player, the microphone permission or the microphone itself.
            case starting
            case recording
            /// The microphone is off; the text is being transcribed, polished or inserted.
            case processing
        }

        let mode: RecordingMode
        let target: NSRunningApplication?
        var configuration: DictationConfiguration
        var stage: Stage = .starting
        /// Push-to-talk only: a key released during startup ends the recording as soon as it begins.
        var isShortcutHeld = true
        /// Nil when the user has turned usage analytics off.
        var usage: UsageSession?
    }

    private let model: AppModel
    private let settings: AppSettings
    private let permissions: PermissionManager
    private let history: TranscriptionHistoryStore
    private let analytics: UsageAnalyticsStore
    private let dependencies: Dependencies
    private let promptProcessor: PromptInputProcessor
    private let sounds = SoundFeedback()

    private var session: Session? {
        didSet { sessionDidChange() }
    }
    /// Starts the recording, then transcribes and inserts it. Cancelled together with its session.
    private var sessionTask: Task<Void, Never>?
    /// A start pressed while the previous insertion was still restoring the clipboard.
    private var pendingStart: RecordingMode?
    private var resetTask: Task<Void, Never>?
    private var settingsCancellables = Set<AnyCancellable>()

    private var hotkey: HotkeyManager { dependencies.hotkey }
    private var recorder: any AudioRecording { dependencies.recorder }

    init(
        model: AppModel,
        settings: AppSettings,
        permissions: PermissionManager,
        history: TranscriptionHistoryStore,
        analytics: UsageAnalyticsStore,
        dependencies: Dependencies = Dependencies()
    ) {
        self.model = model
        self.settings = settings
        self.permissions = permissions
        self.history = history
        self.analytics = analytics
        self.dependencies = dependencies
        promptProcessor = PromptInputProcessor(polisher: dependencies.polisher)

        hotkey.onKeyDown = { [weak self] in self?.startRecording(mode: .pushToTalk) }
        hotkey.onKeyUp = { [weak self] in self?.handleKeyUp() }
        hotkey.onHandsFreeToggle = { [weak self] in self?.handleHandsFreeToggle() }
        hotkey.onHandsFreeFinish = { [weak self] in self?.finishHandsFree(orCancelBecause: .enterDuringStartup) }
        hotkey.onHandsFreeCancel = { [weak self] in self?.cancelHandsFree(because: .escape) }
        hotkey.onAccidentalStart = { [weak self] in self?.withdrawAccidentalStart(of: $0) }
        hotkey.onInputModeToggle = { [weak self] in self?.toggleRecordingInputMode() }
        hotkey.onAvailabilityChanged = { [weak self] available in self?.model.hotkeyAvailable = available }
        settings.$pushToTalkShortcut
            .combineLatest(settings.$handsFreeShortcut)
            .sink { [weak self] pushToTalk, handsFree in
                self?.hotkey.pushToTalkShortcut = pushToTalk
                self?.hotkey.handsFreeShortcut = handsFree
            }
            .store(in: &settingsCancellables)
        recorder.onLevelChange = { [weak self] level in self?.model.audioLevel = Double(level) }
    }

    func startHotkey() {
        permissions.refresh()
        guard !hotkey.start() else { return }
        // Without global shortcuts nothing could stop a running recording.
        if session?.stage != .processing { abandonSession(as: .cancelled) }
        showTemporary(.error("Enable Accessibility & Input Monitoring"), seconds: 4)
    }

    func retryHotkey() {
        pendingStart = nil
        hotkey.stop()
        startHotkey()
    }

    func setShortcutCaptureActive(_ isActive: Bool) {
        if isActive { pendingStart = nil }
        hotkey.isSuspended = isActive
    }

    func shutdown() {
        pendingStart = nil
        hotkey.stop()
        abandonSession(as: .cancelled, because: .applicationTerminated)
        dependencies.inserter.finishClipboardRestore()
    }

    // MARK: - Shortcuts

    private func handleKeyUp() {
        // Released before the previous insertion finished, so there is nothing to record.
        if pendingStart == .pushToTalk { pendingStart = nil }
        guard session?.mode == .pushToTalk else { return }
        session?.isShortcutHeld = false
        finishRecording()
    }

    private func handleHandsFreeToggle() {
        // A second toggle withdraws a start still waiting for the previous insertion.
        if pendingStart == .handsFree {
            pendingStart = nil
        } else if session?.mode == .handsFree, session?.stage != .processing {
            finishHandsFree(orCancelBecause: .shortcutToggle)
        } else {
            startRecording(mode: .handsFree)
        }
    }

    private func finishHandsFree(orCancelBecause reason: UsageCancellationReason) {
        guard session?.mode == .handsFree else { return }
        if session?.stage == .recording { finishRecording() } else { cancelHandsFree(because: reason) }
    }

    private func cancelHandsFree(because reason: UsageCancellationReason) {
        guard let session, session.mode == .handsFree, session.stage != .processing else { return }
        let elapsed = model.listeningStartedAt.map { Date().timeIntervalSince($0) }
        abandonSession(as: .cancelled, because: reason)
        model.lastCancellation = AppModel.CancellationSummary(
            elapsed: elapsed,
            keyLabel: AppModel.CancellationSummary.keyLabel(
                for: reason, handsFreeShortcut: settings.handsFreeShortcut
            )
        )
        showTemporary(.canceled, seconds: AppModel.canceledDisplayDuration)
        Log.audio.info("Hands-free recording cancelled (\(reason.rawValue, privacy: .public))")
    }

    /// Nothing is said about it on screen or in the statistics: the user never meant to dictate.
    private func withdrawAccidentalStart(of kind: ShortcutKind) {
        let mode: RecordingMode = kind == .pushToTalk ? .pushToTalk : .handsFree
        if pendingStart == mode { pendingStart = nil }
        guard session?.mode == mode, session?.stage != .processing else { return }
        session?.usage = nil
        abandonSession(as: .cancelled)
        model.phase = .idle
    }

    private func toggleRecordingInputMode() {
        guard var current = session, current.mode == .handsFree, current.stage == .recording else { return }
        current.configuration.toggleInputMode()
        current.usage?.smartCleanupEnabled = current.configuration.smartCleanup
        session = current
        model.sessionInputMode = current.configuration.inputMode
        model.modeSwitchCount += 1
    }

    // MARK: - Recording

    private func startRecording(mode: RecordingMode) {
        // A confirmation must not block an immediate retry.
        guard model.phase.allowsNewRecording else { return }
        guard session == nil else {
            // Only an insertion finishing behind its outcome is about to end; anything else could take seconds.
            let isOutcomeShown = model.phase == .success || model.phase == .originalInserted
            if session?.stage == .processing, isOutcomeShown { pendingStart = mode }
            return
        }
        pendingStart = nil
        resetTask?.cancel()
        if model.phase != .idle { model.phase = .idle }

        let configuration = DictationConfiguration(settings: settings)
        let target = dependencies.frontmostApplication()
        let pausesMedia = settings.pauseMediaDuringRecording && dependencies.mediaPlayback.isAvailable
        session = Session(
            mode: mode,
            target: target,
            configuration: configuration,
            usage: analytics.isEnabled
                ? UsageSession(
                    mode: mode.usageMode,
                    targetApplication: target?.localizedName,
                    targetBundleIdentifier: target?.bundleIdentifier,
                    configuration: configuration,
                    mediaPauseEnabled: pausesMedia
                ) : nil
        )
        model.sessionInputMode = configuration.inputMode
        sessionTask = Task { [weak self] in await self?.beginRecording(pausesMedia: pausesMedia) }
    }

    private func beginRecording(pausesMedia: Bool) async {
        do {
            // Fail before the user speaks. The key is read again when the recording is sent.
            guard try hasAPIKey() else {
                return failSession(as: .setupRequired, message: "Add your OpenAI API key in Settings")
            }
            if pausesMedia {
                let didPause = await dependencies.mediaPlayback.pauseIfPlaying()
                try Task.checkCancellation()
                session?.usage?.mediaWasPaused = didPause
            }
            try await recorder.start()
        } catch {
            // Whoever cancelled this start has already cleaned up, and a new session may be running.
            guard !Task.isCancelled else { return }
            return failSession(as: .recordingFailed, message: error.localizedDescription)
        }
        session?.stage = .recording
        model.listeningStartedAt = Date()
        model.phase = .listening
        sounds.playStart(enabled: settings.soundsEnabled)
        if session?.mode == .pushToTalk, session?.isShortcutHeld == false { finishRecording() }
    }

    private func finishRecording() {
        guard session?.stage == .recording else { return }
        guard let recording = recorder.stop() else {
            return failSession(as: .recordingFailed, message: AudioRecorderError.couldNotStart.localizedDescription)
        }
        session?.usage?.recordingDuration = recording.duration
        sounds.playStop(enabled: settings.soundsEnabled)
        guard recording.isMeaningful else {
            try? FileManager.default.removeItem(at: recording.url)
            return failSession(as: .noSpeech, message: "No speech detected — canceled", seconds: 1.5)
        }

        session?.stage = .processing
        resumeMedia()
        model.phase = .transcribing
        sessionTask = Task { [weak self] in
            await self?.process(recording)
            try? FileManager.default.removeItem(at: recording.url)
            self?.startPendingRecording()
        }
    }

    // MARK: - Transcription and insertion

    private func process(_ recording: RecordingResult) async {
        guard let configuration = session?.configuration else { return }
        let target = session?.target

        let apiKey: String
        let transcription: TranscriptionResult
        let transcriptionStartedAt = Date()
        do {
            guard let key = try dependencies.loadAPIKey(), !key.isEmpty else {
                return failSession(as: .setupRequired, message: "Add your OpenAI API key in Settings")
            }
            apiKey = key
            transcription = try await dependencies.transcriber.transcribe(
                audioURL: recording.url,
                apiKey: apiKey,
                languageMode: configuration.languageMode,
                smartCleanup: configuration.smartCleanup
            )
            try Task.checkCancellation()
        } catch {
            guard !Task.isCancelled else { return }
            Log.app.error("Dictation transcription failed")
            session?.usage?.transcriptionDuration = Date().timeIntervalSince(transcriptionStartedAt)
            return failSession(as: .transcriptionFailed, message: error.localizedDescription)
        }
        session?.usage?.transcriptionDuration = Date().timeIntervalSince(transcriptionStartedAt)

        // Saved before anything else can fail, so the text is never lost.
        let languages = transcription.languages?.map(\.code) ?? []
        let isPrompt = configuration.inputMode == .promptInput
        let entry = history.add(
            text: transcription.text,
            languages: languages,
            sourceApplication: target?.localizedName,
            sourceBundleIdentifier: target?.bundleIdentifier,
            recordingDuration: recording.duration,
            inputMode: configuration.inputMode,
            originalTranscription: isPrompt ? transcription.text : nil
        )
        session?.usage?.languages = languages
        session?.usage?.transcriptionID = entry?.id

        if isPrompt { model.phase = .polishing }
        // Cancellation is never a request to insert the unpolished text.
        guard
            let processed = try? await promptProcessor.process(
                transcription.text, mode: configuration.inputMode, apiKey: apiKey
            )
        else { return }
        if isPrompt, let entry {
            history.completePromptProcessing(
                id: entry.id, text: processed.text, polishingFailed: processed.polishingFailed
            )
        }
        session?.usage?.count(processed.text)
        await insert(processed, into: target)
    }

    private func insert(_ processed: PromptInputResult, into target: NSRunningApplication?) async {
        // The processing spinner stays up until the text lands. The outcome appears right then, while the
        // clipboard restore finishes behind it.
        let outcome: AppModel.Phase = processed.polishingFailed ? .originalInserted : .success
        let displayDuration: TimeInterval = processed.polishingFailed ? 3 : 0.8
        let startedAt = Date()
        var deliveredAt = startedAt
        do {
            guard let target else { throw TextInsertionError.targetUnavailable }
            try await dependencies.inserter.insert(processed.text, into: target) {
                deliveredAt = Date()
                model.phase = outcome
            }
            try Task.checkCancellation()
        } catch {
            guard !Task.isCancelled else { return }
            Log.app.error("Dictation insertion failed: \(error.localizedDescription, privacy: .public)")
            session?.usage?.insertionDuration = Date().timeIntervalSince(startedAt)
            return failSession(as: .insertionFailed, message: error.localizedDescription)
        }
        session?.usage?.insertionDuration = deliveredAt.timeIntervalSince(startedAt)
        endSession(as: .success, at: deliveredAt)
        // If something else, such as a hotkey error, replaced the outcome, its own timer owns it.
        if model.phase == outcome {
            scheduleIdle(
                after: AppModel.remainingDisplayTime(
                    displayDuration, shownFor: Date().timeIntervalSince(deliveredAt)
                ))
        }
    }

    private func startPendingRecording() {
        guard let mode = pendingStart else { return }
        pendingStart = nil
        startRecording(mode: mode)
    }

    // MARK: - Session end

    private func endSession(
        as outcome: UsageOutcome, because reason: UsageCancellationReason? = nil, at endedAt: Date = Date()
    ) {
        if let usage = session?.usage { analytics.record(usage.ended(as: outcome, because: reason, at: endedAt)) }
        session = nil
    }

    private func failSession(as outcome: UsageOutcome, message: String, seconds: TimeInterval = 4) {
        if session?.stage != .processing { resumeMedia() }
        endSession(as: outcome)
        showTemporary(.error(message), seconds: seconds)
    }

    /// Ends a session at any stage and undoes everything it has started.
    private func abandonSession(as outcome: UsageOutcome, because reason: UsageCancellationReason? = nil) {
        guard session != nil else { return }
        sessionTask?.cancel()
        recorder.cancel()
        resumeMedia()
        endSession(as: outcome, because: reason)
    }

    private func sessionDidChange() {
        let isHandsFree = session?.mode == .handsFree && session?.stage != .processing
        let isRecording = session?.stage == .recording
        hotkey.escapeCancelsHandsFree = isHandsFree
        hotkey.enterFinishesHandsFree = isHandsFree
        hotkey.controlTapSwitchesInputMode = isHandsFree && isRecording
        if model.isHandsFreeRecording != isHandsFree { model.isHandsFreeRecording = isHandsFree }
        if !isRecording, model.listeningStartedAt != nil { model.listeningStartedAt = nil }
    }

    private func hasAPIKey() throws -> Bool {
        try dependencies.loadAPIKey()?.isEmpty == false
    }

    private func resumeMedia() {
        Task { await dependencies.mediaPlayback.resumeIfNeeded() }
    }

    // MARK: - Overlay

    private func showTemporary(_ phase: AppModel.Phase, seconds: TimeInterval) {
        model.phase = phase
        scheduleIdle(after: seconds)
    }

    /// Returns to idle later without re-publishing the phase, which would re-announce it to VoiceOver.
    private func scheduleIdle(after seconds: TimeInterval) {
        resetTask?.cancel()
        let shownPhase = model.phase
        resetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            // A stale timer must never end a phase it wasn't scheduled for, such as a new recording.
            guard !Task.isCancelled, self?.model.phase == shownPhase else { return }
            self?.model.phase = .idle
        }
    }
}

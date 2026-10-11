import AppKit
import Combine
import Foundation

@MainActor
final class AppCoordinator {
    private enum RecordingMode: Equatable {
        case pushToTalk
        case handsFree

        var usageMode: UsageRecordingMode {
            switch self {
            case .pushToTalk: return .pushToTalk
            case .handsFree: return .handsFree
            }
        }
    }

    private struct ActiveUsageSession {
        let id: UUID
        let startedAt: Date
        let mode: UsageRecordingMode
        let targetApplication: String?
        let targetBundleIdentifier: String?
        let languageMode: String
        var smartCleanupEnabled: Bool
        let mediaPauseEnabled: Bool
        var mediaWasPaused: Bool
    }

    private let model: AppModel
    private let settings: AppSettings
    private let keychain: KeychainService
    private let permissions: PermissionManager
    private let history: TranscriptionHistoryStore
    private let analytics: UsageAnalyticsStore
    private let hotkey = HotkeyManager()
    private let recorder = AudioRecorder()
    private let mediaPlayback = MediaPlaybackController()
    private let transcriber = TranscriptionService()
    private let promptProcessor = PromptInputProcessor(polisher: PromptPolishingService())
    private let inserter = TextInsertionService()
    private let sounds = SoundFeedback()

    private var recordingMode: RecordingMode?
    private var pushToTalkIsHeld = false
    private var beginTask: Task<Void, Never>?
    private var processTask: Task<Void, Never>?
    /// A start pressed while the previous insertion was still restoring the clipboard.
    private var pendingStart: RecordingMode?
    private var inputConfiguration: DictationConfiguration?
    private var targetApplication: NSRunningApplication?
    private var resetTask: Task<Void, Never>?
    private var activeUsageSession: ActiveUsageSession?
    private var settingsCancellables = Set<AnyCancellable>()

    init(
        model: AppModel,
        settings: AppSettings,
        keychain: KeychainService,
        permissions: PermissionManager,
        history: TranscriptionHistoryStore,
        analytics: UsageAnalyticsStore
    ) {
        self.model = model
        self.settings = settings
        self.keychain = keychain
        self.permissions = permissions
        self.history = history
        self.analytics = analytics
        hotkey.onKeyDown = { [weak self] in self?.handleKeyDown() }
        hotkey.onKeyUp = { [weak self] in self?.handleKeyUp() }
        hotkey.onHandsFreeToggle = { [weak self] in self?.handleHandsFreeToggle() }
        hotkey.onHandsFreeFinish = { [weak self] in self?.finishHandsFreeFromKeyboard() }
        hotkey.onHandsFreeCancel = { [weak self] in self?.cancelHandsFreeRecording() }
        hotkey.onInputModeToggle = { [weak self] in self?.toggleRecordingInputMode() }
        hotkey.onAvailabilityChanged = { [weak self] available in
            Task { @MainActor in self?.model.hotkeyAvailable = available }
        }
        settings.$pushToTalkShortcut
            .combineLatest(settings.$handsFreeShortcut)
            .sink { [weak self] pushToTalk, handsFree in
                self?.hotkey.pushToTalkShortcut = pushToTalk
                self?.hotkey.handsFreeShortcut = handsFree
            }
            .store(in: &settingsCancellables)
        recorder.onLevelChange = { [weak self] level in
            self?.model.audioLevel = Double(level)
        }
    }

    func startHotkey() {
        permissions.refresh()
        if !hotkey.start() {
            showTemporary(.error("Enable Accessibility & Input Monitoring"), seconds: 4)
        }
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
        completeUsage(outcome: .cancelled, cancellationReason: .applicationTerminated)
        beginTask?.cancel()
        processTask?.cancel()
        hotkey.stop()
        recorder.cancel()
        Task { await mediaPlayback.resumeIfNeeded() }
        clearRecordingMode()
    }

    private func handleKeyDown() {
        startRecording(mode: .pushToTalk)
    }

    private func startRecording(mode: RecordingMode) {
        // A confirmation must not block an immediate retry.
        guard model.phase.allowsNewRecording, recordingMode == nil else { return }
        // Load-bearing: the previous session must finish first, or its cleanup would clear this
        // session's target and usage record. The press waits for it instead of being dropped.
        guard processTask == nil else {
            // Only an insertion finishing behind its outcome is about to end; anything else could take seconds.
            if model.phase == .success || model.phase == .originalInserted { pendingStart = mode }
            return
        }
        pendingStart = nil
        if model.phase != .idle {
            resetTask?.cancel()
            model.phase = .idle
        }
        recordingMode = mode
        let configuration = DictationConfiguration(settings: settings)
        inputConfiguration = configuration
        model.sessionInputMode = configuration.inputMode
        hotkey.escapeCancelsHandsFree = mode == .handsFree
        hotkey.enterFinishesHandsFree = mode == .handsFree
        pushToTalkIsHeld = mode == .pushToTalk
        model.isHandsFreeRecording = mode == .handsFree
        targetApplication = NSWorkspace.shared.frontmostApplication
        if analytics.isEnabled {
            activeUsageSession = ActiveUsageSession(
                id: UUID(),
                startedAt: Date(),
                mode: mode.usageMode,
                targetApplication: targetApplication?.localizedName,
                targetBundleIdentifier: targetApplication?.bundleIdentifier,
                languageMode: settings.languageMode.rawValue,
                smartCleanupEnabled: configuration.smartCleanup,
                mediaPauseEnabled: settings.pauseMediaDuringRecording,
                mediaWasPaused: false
            )
        }
        resetTask?.cancel()

        beginTask = Task { [weak self] in
            guard let self else { return }
            await self.beginRecording()
        }
    }

    private func beginRecording() async {
        defer { beginTask = nil }
        do {
            guard let apiKey = try keychain.loadAPIKey(), !apiKey.isEmpty else {
                completeUsage(outcome: .setupRequired)
                showTemporary(.error("Add your OpenAI API key in Settings"), seconds: 4)
                clearRecordingMode()
                return
            }
            _ = apiKey // Check early; retrieve again only when the recording is submitted.
            if settings.pauseMediaDuringRecording {
                let didPause = await mediaPlayback.pauseIfPlaying()
                if var session = activeUsageSession {
                    session.mediaWasPaused = didPause
                    activeUsageSession = session
                }
            }
            try Task.checkCancellation()
            guard recordingMode != nil else { throw CancellationError() }
            try await recorder.start()
            try Task.checkCancellation()
            guard recordingMode != nil else { throw CancellationError() }
            model.listeningStartedAt = Date()
            model.phase = .listening
            hotkey.controlTapSwitchesInputMode = recordingMode == .handsFree
            sounds.playStart(enabled: settings.soundsEnabled)
            if recordingMode == .pushToTalk && !pushToTalkIsHeld { finishRecording() }
        } catch is CancellationError {
            completeUsage(outcome: .cancelled, cancellationReason: .startupCancelled)
            recorder.cancel()
            await mediaPlayback.resumeIfNeeded()
            clearRecordingMode()
            // An explicit hands-free cancel already shows its own confirmation.
            if model.phase != .canceled { model.phase = .idle }
        } catch {
            completeUsage(outcome: .recordingFailed)
            await mediaPlayback.resumeIfNeeded()
            showTemporary(.error(error.localizedDescription), seconds: 4)
            clearRecordingMode()
        }
    }

    private func handleKeyUp() {
        pushToTalkIsHeld = false
        // Released before the previous insertion finished, so there is nothing to record.
        if pendingStart == .pushToTalk { pendingStart = nil }
        guard recordingMode == .pushToTalk else { return }
        if model.phase == .listening { finishRecording() }
    }

    private func toggleRecordingInputMode() {
        guard recordingMode == .handsFree, model.phase == .listening,
              var configuration = inputConfiguration else { return }
        configuration.toggleInputMode()
        inputConfiguration = configuration
        model.sessionInputMode = configuration.inputMode
        model.modeSwitchCount += 1
        if var session = activeUsageSession {
            session.smartCleanupEnabled = configuration.smartCleanup
            activeUsageSession = session
        }
    }

    private func handleHandsFreeToggle() {
        if recordingMode == .handsFree {
            if model.phase == .listening {
                finishRecording()
            } else {
                cancelHandsFreeRecording(reason: .shortcutToggle)
            }
            return
        }
        // A second toggle withdraws a start still waiting for the previous insertion.
        if pendingStart == .handsFree {
            pendingStart = nil
            return
        }
        startRecording(mode: .handsFree)
    }

    private func cancelHandsFreeRecording(reason: UsageCancellationReason = .escape) {
        guard recordingMode == .handsFree else { return }
        let elapsed = model.phase == .listening
            ? model.listeningStartedAt.map { Date().timeIntervalSince($0) }
            : nil
        completeUsage(outcome: .cancelled, cancellationReason: reason)
        beginTask?.cancel()
        recorder.cancel()
        Task { await mediaPlayback.resumeIfNeeded() }
        targetApplication = nil
        clearRecordingMode()
        model.lastCancellation = AppModel.CancellationSummary(
            elapsed: elapsed,
            keyLabel: AppModel.CancellationSummary.keyLabel(
                for: reason, handsFreeShortcut: settings.handsFreeShortcut
            )
        )
        showTemporary(.canceled, seconds: AppModel.canceledDisplayDuration)
        Log.audio.info("Hands-free recording cancelled (\(reason.rawValue, privacy: .public))")
    }

    private func finishHandsFreeFromKeyboard() {
        guard recordingMode == .handsFree else { return }
        if model.phase == .listening {
            finishRecording()
        } else {
            // If Enter lands during the very short startup phase, cancel cleanly.
            cancelHandsFreeRecording(reason: .enterDuringStartup)
        }
    }

    private func finishRecording() {
        guard let configuration = inputConfiguration else { return }
        let destination = targetApplication
        clearRecordingMode()
        let result = recorder.stop()
        Task { await mediaPlayback.resumeIfNeeded() }
        guard let result else {
            completeUsage(outcome: .recordingFailed)
            return
        }
        sounds.playStop(enabled: settings.soundsEnabled)

        guard result.isMeaningful else {
            completeUsage(outcome: .noSpeech, recordingDuration: result.duration)
            try? FileManager.default.removeItem(at: result.url)
            showTemporary(.error("No speech detected — canceled"), seconds: 1.5)
            return
        }

        model.phase = .transcribing
        processTask = Task { [weak self] in
            guard let self else { return }
            await self.process(result, configuration: configuration, destination: destination)
        }
    }

    private func process(
        _ recording: RecordingResult,
        configuration: DictationConfiguration,
        destination: NSRunningApplication?
    ) async {
        defer {
            try? FileManager.default.removeItem(at: recording.url)
            processTask = nil
            if let mode = pendingStart {
                pendingStart = nil
                startRecording(mode: mode)
            }
        }

        guard let apiKey = try? keychain.loadAPIKey(), !apiKey.isEmpty else {
            completeUsage(outcome: .setupRequired, recordingDuration: recording.duration)
            showTemporary(.error(TranscriptionError.invalidAPIKey.localizedDescription), seconds: 4)
            targetApplication = nil
            return
        }

        let transcriptionStartedAt = Date()
        let result: TranscriptionResult
        do {
            result = try await transcriber.transcribe(
                audioURL: recording.url,
                apiKey: apiKey,
                languageMode: configuration.languageMode,
                smartCleanup: configuration.smartCleanup
            )
            try Task.checkCancellation()
        } catch {
            guard !Task.isCancelled else { return }
            completeUsage(
                outcome: .transcriptionFailed,
                recordingDuration: recording.duration,
                transcriptionDuration: Date().timeIntervalSince(transcriptionStartedAt)
            )
            Log.app.error("Dictation transcription failed")
            showTemporary(.error(error.localizedDescription), seconds: 4)
            targetApplication = nil
            return
        }

        let transcriptionDuration = Date().timeIntervalSince(transcriptionStartedAt)
        let languages = result.languages?.map(\.code) ?? []
        let historyEntry = history.add(
            text: result.text,
            languages: languages,
            sourceApplication: destination?.localizedName,
            sourceBundleIdentifier: destination?.bundleIdentifier,
            recordingDuration: recording.duration,
            inputMode: configuration.inputMode,
            originalTranscription: configuration.inputMode == .promptInput ? result.text : nil
        )

        let processed: PromptInputResult
        do {
            if configuration.inputMode == .promptInput { model.phase = .polishing }
            processed = try await promptProcessor.process(
                result.text, mode: configuration.inputMode, apiKey: apiKey
            )
            try Task.checkCancellation()
        } catch {
            // Cancellation is never a request to insert the unpolished text.
            return
        }
        if configuration.inputMode == .promptInput, let historyEntry {
            history.completePromptProcessing(
                id: historyEntry.id, text: processed.text, polishingFailed: processed.polishingFailed
            )
        }

        guard let destinationApplication = destination else {
            completeUsage(
                outcome: .insertionFailed,
                recordingDuration: recording.duration,
                transcriptionDuration: transcriptionDuration,
                text: processed.text,
                languages: languages,
                transcriptionID: historyEntry?.id
            )
            showTemporary(.error(TextInsertionError.targetUnavailable.localizedDescription), seconds: 4)
            return
        }

        // The processing spinner stays up until the text lands; the outcome appears right then,
        // while the clipboard restore finishes behind it.
        let outcome: AppModel.Phase = processed.polishingFailed ? .originalInserted : .success
        let outcomeSeconds: TimeInterval = processed.polishingFailed ? 3 : 0.8
        let insertionStartedAt = Date()
        var deliveredAt: Date?
        do {
            try Task.checkCancellation()
            try await inserter.insert(processed.text, into: destinationApplication) {
                deliveredAt = Date()
                model.phase = outcome
            }
            try Task.checkCancellation()
            completeUsage(
                outcome: .success,
                recordingDuration: recording.duration,
                transcriptionDuration: transcriptionDuration,
                insertionDuration: Date().timeIntervalSince(insertionStartedAt),
                text: processed.text,
                languages: languages,
                transcriptionID: historyEntry?.id
            )
            // Shown since delivery; it stays up for the rest of its time, counted from then.
            if let deliveredAt {
                // If something else (such as a hotkey error) replaced the outcome, its own timer owns it.
                if model.phase == outcome {
                    scheduleIdle(after: AppModel.remainingDisplayTime(
                        outcomeSeconds, shownFor: Date().timeIntervalSince(deliveredAt)
                    ))
                }
            } else {
                showTemporary(outcome, seconds: outcomeSeconds)
            }
        } catch {
            guard !Task.isCancelled else { return }
            completeUsage(
                outcome: .insertionFailed,
                recordingDuration: recording.duration,
                transcriptionDuration: transcriptionDuration,
                insertionDuration: Date().timeIntervalSince(insertionStartedAt),
                text: processed.text,
                languages: languages,
                transcriptionID: historyEntry?.id
            )
            Log.app.error("Dictation insertion failed: \(error.localizedDescription, privacy: .public)")
            showTemporary(.error(error.localizedDescription), seconds: 4)
        }
        targetApplication = nil
    }

    private func completeUsage(
        outcome: UsageOutcome,
        cancellationReason: UsageCancellationReason? = nil,
        recordingDuration: TimeInterval? = nil,
        transcriptionDuration: TimeInterval? = nil,
        insertionDuration: TimeInterval? = nil,
        text: String? = nil,
        languages: [String] = [],
        transcriptionID: UUID? = nil
    ) {
        guard let session = activeUsageSession else { return }
        activeUsageSession = nil
        let endedAt = Date()
        analytics.record(UsageSessionRecord(
            id: session.id,
            startedAt: session.startedAt,
            endedAt: endedAt,
            mode: session.mode,
            outcome: outcome,
            cancellationReason: cancellationReason,
            targetApplication: session.targetApplication,
            targetBundleIdentifier: session.targetBundleIdentifier,
            recordingDuration: recordingDuration,
            transcriptionDuration: transcriptionDuration,
            insertionDuration: insertionDuration,
            totalDuration: endedAt.timeIntervalSince(session.startedAt),
            characterCount: text?.count,
            wordCount: text.map(UsageAnalyticsStore.wordCount),
            languages: languages,
            languageMode: session.languageMode,
            smartCleanupEnabled: session.smartCleanupEnabled,
            mediaPauseEnabled: session.mediaPauseEnabled,
            mediaWasPaused: session.mediaWasPaused,
            transcriptionID: transcriptionID
        ))
    }

    private func clearRecordingMode() {
        recordingMode = nil
        inputConfiguration = nil
        hotkey.escapeCancelsHandsFree = false
        hotkey.enterFinishesHandsFree = false
        hotkey.controlTapSwitchesInputMode = false
        pushToTalkIsHeld = false
        model.isHandsFreeRecording = false
        model.listeningStartedAt = nil
    }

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

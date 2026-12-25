import AVFoundation
import Foundation

struct RecordingResult {
    let url: URL
    let duration: TimeInterval
    let peakPowerDB: Float

    var isMeaningful: Bool {
        Self.isMeaningful(duration: duration, peakPowerDB: peakPowerDB)
    }

    static func isMeaningful(duration: TimeInterval, peakPowerDB: Float) -> Bool {
        duration >= 0.35 && peakPowerDB > -42
    }
}

enum AudioRecorderError: LocalizedError {
    case microphoneDenied
    case couldNotStart

    var errorDescription: String? {
        switch self {
        case .microphoneDenied: "Microphone permission is required"
        case .couldNotStart: "Could not start audio recording"
        }
    }
}

@MainActor
protocol AudioRecording: AnyObject {
    /// Loudness from 0 to 1, reported about twenty times a second.
    var onLevelChange: ((Float) -> Void)? { get set }
    func start() async throws
    /// Ends the recording. The caller owns the file from here on and must delete it.
    func stop() -> RecordingResult?
    /// Ends the recording and deletes its file. Does nothing when no recording is running.
    func cancel()
}

@MainActor
final class AudioRecorder: AudioRecording {
    /// Separate from other temporary files, so that everything in it can be deleted.
    nonisolated static let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(AppIdentity.bundleIdentifier).recordings", isDirectory: true)

    static func removeLeftovers(in directory: URL = directory) {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            Log.audio.error("Could not delete old recordings: \(error.localizedDescription, privacy: .public)")
        }
    }

    var onLevelChange: ((Float) -> Void)?

    private var recorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var startedAt: Date?
    private var peakPowerDB: Float = -160

    func start() async throws {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        let allowed: Bool
        if status == .notDetermined {
            allowed = await AVCaptureDevice.requestAccess(for: .audio)
        } else {
            allowed = status == .authorized
        }
        // The recording may have been cancelled while the permission prompt was open.
        try Task.checkCancellation()
        guard allowed else { throw AudioRecorderError.microphoneDenied }

        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        let url = Self.directory.appendingPathComponent("\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 24_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        let newRecorder = try AVAudioRecorder(url: url, settings: settings)
        newRecorder.isMeteringEnabled = true
        newRecorder.prepareToRecord()
        guard newRecorder.record() else {
            newRecorder.deleteRecording()
            throw AudioRecorderError.couldNotStart
        }

        recorder = newRecorder
        startedAt = Date()
        peakPowerDB = -160
        onLevelChange?(0)
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sampleMeter() }
        }
        Log.audio.info("Recording started")
    }

    func stop() -> RecordingResult? {
        guard let recorder, let startedAt else { return nil }
        sampleMeter()
        recorder.stop()
        meterTimer?.invalidate()
        meterTimer = nil
        self.recorder = nil
        self.startedAt = nil
        onLevelChange?(0)
        let result = RecordingResult(
            url: recorder.url,
            duration: Date().timeIntervalSince(startedAt),
            peakPowerDB: peakPowerDB
        )
        Log.audio.info(
            "Recording stopped; duration=\(result.duration, privacy: .public)s, peak=\(result.peakPowerDB, privacy: .public)dB"
        )
        return result
    }

    func cancel() {
        guard let result = stop() else { return }
        try? FileManager.default.removeItem(at: result.url)
    }

    private func sampleMeter() {
        guard let recorder, recorder.isRecording else { return }
        recorder.updateMeters()
        let peak = recorder.peakPower(forChannel: 0)
        peakPowerDB = max(peakPowerDB, peak)
        let average = recorder.averagePower(forChannel: 0)
        let normalized = max(0, min(1, (average + 52) / 42))
        onLevelChange?(normalized)
    }
}

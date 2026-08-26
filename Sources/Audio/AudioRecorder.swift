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
        case .microphoneDenied: return "Microphone permission is required"
        case .couldNotStart: return "Could not start audio recording"
        }
    }
}

@MainActor
final class AudioRecorder {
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
        guard allowed else { throw AudioRecorderError.microphoneDenied }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("openai-voice-\(UUID().uuidString)")
            .appendingPathExtension("m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 24_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        let newRecorder = try AVAudioRecorder(url: url, settings: settings)
        newRecorder.isMeteringEnabled = true
        newRecorder.prepareToRecord()
        guard newRecorder.record() else { throw AudioRecorderError.couldNotStart }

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
        Log.audio.info("Recording stopped; duration=\(result.duration, privacy: .public)s, peak=\(result.peakPowerDB, privacy: .public)dB")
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

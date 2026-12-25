import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case listening
        case transcribing
        case polishing
        case success
        case originalInserted
        case canceled
        case error(String)

        var title: String {
            switch self {
            case .idle: return "Ready — hold or go hands-free"
            case .listening: return "Listening…"
            case .transcribing: return "Transcribing…"
            case .polishing: return "Polishing prompt…"
            case .success: return "Inserted"
            case .originalInserted: return "Original text inserted"
            case .canceled: return "Canceled"
            case .error(let message): return message
            }
        }

        var symbolName: String {
            switch self {
            case .idle: return "waveform"
            case .listening: return "waveform.circle.fill"
            case .transcribing: return "ellipsis.circle"
            case .polishing: return "sparkles"
            case .success: return "checkmark.circle.fill"
            case .originalInserted: return "info.circle.fill"
            case .canceled: return "xmark.circle"
            case .error: return "exclamationmark.triangle.fill"
            }
        }

        var showsOverlay: Bool { self != .idle }

        /// Cancellation and insertion confirmations are informational; they never block the next recording.
        var allowsNewRecording: Bool {
            switch self {
            case .idle, .canceled, .success, .originalInserted: return true
            case .listening, .transcribing, .polishing, .error: return false
            }
        }
    }

    /// What the overlay shows after a hands-free recording is discarded.
    struct CancellationSummary: Equatable {
        /// How long the microphone was live, or nil when cancelled before listening began.
        let elapsed: TimeInterval?
        /// The key the user pressed to cancel, shown as a keycap.
        let keyLabel: String
        /// Identifies this cancellation and anchors its countdown.
        var canceledAt = Date()

        static func keyLabel(for reason: UsageCancellationReason, handsFreeShortcut: HotkeyShortcut) -> String {
            switch reason {
            case .enterDuringStartup: return "⏎"
            case .shortcutToggle: return handsFreeShortcut.compactDisplayString
            case .escape, .startupCancelled, .applicationTerminated: return "esc"
            }
        }
    }

    nonisolated static let canceledDisplayDuration: TimeInterval = 1.8

    /// How much longer an outcome stays up after already showing for `elapsed`, never more than `duration`.
    nonisolated static func remainingDisplayTime(_ duration: TimeInterval, shownFor elapsed: TimeInterval)
        -> TimeInterval
    {
        min(duration, max(0, duration - elapsed))
    }

    @Published var phase: Phase = .idle
    @Published var sessionInputMode: InputMode = .dictation
    @Published var hotkeyAvailable = false
    @Published var audioLevel: Double = 0
    @Published var isHandsFreeRecording = false
    @Published var listeningStartedAt: Date?
    @Published var lastCancellation: CancellationSummary?
    /// Counts Control-tap mode switches so only a switch (not a new session) animates the overlay.
    @Published var modeSwitchCount = 0
}

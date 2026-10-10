import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case listening
        case transcribing
        case polishing
        case inserting
        case success
        case originalInserted
        case error(String)

        var title: String {
            switch self {
            case .idle: return "Ready — hold or go hands-free"
            case .listening: return "Listening…"
            case .transcribing: return "Transcribing…"
            case .polishing: return "Polishing prompt…"
            case .inserting: return "Inserting…"
            case .success: return "Inserted"
            case .originalInserted: return "Original text inserted"
            case .error(let message): return message
            }
        }

        var symbolName: String {
            switch self {
            case .idle: return "waveform"
            case .listening: return "waveform.circle.fill"
            case .transcribing: return "ellipsis.circle"
            case .polishing: return "sparkles"
            case .inserting: return "text.cursor"
            case .success: return "checkmark.circle.fill"
            case .originalInserted: return "info.circle.fill"
            case .error: return "exclamationmark.triangle.fill"
            }
        }

        var showsOverlay: Bool { self != .idle }
    }

    @Published var phase: Phase = .idle
    @Published var sessionInputMode: InputMode = .dictation
    @Published var hotkeyAvailable = false
    @Published var audioLevel: Double = 0
    @Published var isHandsFreeRecording = false
}

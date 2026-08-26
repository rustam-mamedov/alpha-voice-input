import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case listening
        case transcribing
        case inserting
        case success
        case error(String)

        var title: String {
            switch self {
            case .idle: return "Ready — hold or go hands-free"
            case .listening: return "Listening…"
            case .transcribing: return "Transcribing…"
            case .inserting: return "Inserting…"
            case .success: return "Inserted"
            case .error(let message): return message
            }
        }

        var symbolName: String {
            switch self {
            case .idle: return "waveform"
            case .listening: return "waveform.circle.fill"
            case .transcribing: return "ellipsis.circle"
            case .inserting: return "text.cursor"
            case .success: return "checkmark.circle.fill"
            case .error: return "exclamationmark.triangle.fill"
            }
        }

        var showsOverlay: Bool { self != .idle }
    }

    @Published var phase: Phase = .idle
    @Published var hotkeyAvailable = false
    @Published var audioLevel: Double = 0
    @Published var isHandsFreeRecording = false
}

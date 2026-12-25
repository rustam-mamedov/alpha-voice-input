import Foundation
import OSLog

enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.local.OpenAIVoiceInput"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let hotkey = Logger(subsystem: subsystem, category: "hotkey")
    static let audio = Logger(subsystem: subsystem, category: "audio")
    static let media = Logger(subsystem: subsystem, category: "media")
    static let network = Logger(subsystem: subsystem, category: "network")
    static let insertion = Logger(subsystem: subsystem, category: "insertion")
}

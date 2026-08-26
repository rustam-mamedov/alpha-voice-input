import OSLog

enum Log {
    static let app = Logger(subsystem: "com.local.OpenAIVoiceInput", category: "app")
    static let hotkey = Logger(subsystem: "com.local.OpenAIVoiceInput", category: "hotkey")
    static let audio = Logger(subsystem: "com.local.OpenAIVoiceInput", category: "audio")
    static let media = Logger(subsystem: "com.local.OpenAIVoiceInput", category: "media")
    static let network = Logger(subsystem: "com.local.OpenAIVoiceInput", category: "network")
    static let insertion = Logger(subsystem: "com.local.OpenAIVoiceInput", category: "insertion")
}

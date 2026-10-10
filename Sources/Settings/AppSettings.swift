import Combine
import Foundation

enum InputMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case dictation
    case promptInput

    var id: String { rawValue }
    var title: String { self == .dictation ? "Dictation" : "Prompt input" }
    var explanation: String {
        self == .dictation
            ? "Transcribe your speech into text, preserving your wording."
            : "Turn spoken instructions into a clear prompt, preserving your intent and languages."
    }
}

struct DictationConfiguration: Equatable {
    private(set) var inputMode: InputMode
    let languageMode: LanguageMode
    private let dictationCleanup: Bool
    var smartCleanup: Bool { inputMode == .dictation && dictationCleanup }

    @MainActor
    init(settings: AppSettings) {
        inputMode = settings.inputMode
        languageMode = settings.languageMode
        dictationCleanup = settings.smartCleanup
    }

    mutating func toggleInputMode() {
        inputMode = inputMode == .dictation ? .promptInput : .dictation
    }
}

enum LanguageMode: String, CaseIterable, Identifiable {
    case auto
    case russian
    case english

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto-detect (recommended)"
        case .russian: return "Russian (forced)"
        case .english: return "English (forced)"
        }
    }

    var languageHint: String? {
        switch self {
        case .auto: return nil
        case .russian: return "ru"
        case .english: return "en"
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private enum Key {
        static let inputMode = "inputMode"
        static let languageMode = "languageMode"
        static let smartCleanup = "smartCleanup"
        static let soundsEnabled = "soundsEnabled"
        static let pauseMediaDuringRecording = "pauseMediaDuringRecording"
        static let usageAnalyticsEnabled = "usageAnalyticsEnabled"
        static let pushToTalkShortcut = "pushToTalkShortcut"
        static let handsFreeShortcut = "handsFreeShortcut"
        static let didCompleteAlphaOnboarding = "didCompleteAlphaOnboarding"
        static let alphaOnboardingStep = "alphaOnboardingStep"
    }

    private let defaults: UserDefaults

    @Published var inputMode: InputMode {
        didSet { defaults.set(inputMode.rawValue, forKey: Key.inputMode) }
    }

    @Published var languageMode: LanguageMode {
        didSet { defaults.set(languageMode.rawValue, forKey: Key.languageMode) }
    }

    @Published var smartCleanup: Bool {
        didSet { defaults.set(smartCleanup, forKey: Key.smartCleanup) }
    }

    @Published var soundsEnabled: Bool {
        didSet { defaults.set(soundsEnabled, forKey: Key.soundsEnabled) }
    }

    @Published var pauseMediaDuringRecording: Bool {
        didSet { defaults.set(pauseMediaDuringRecording, forKey: Key.pauseMediaDuringRecording) }
    }

    @Published var usageAnalyticsEnabled: Bool {
        didSet { defaults.set(usageAnalyticsEnabled, forKey: Key.usageAnalyticsEnabled) }
    }

    @Published var pushToTalkShortcut: HotkeyShortcut {
        didSet { save(pushToTalkShortcut, forKey: Key.pushToTalkShortcut) }
    }

    @Published var handsFreeShortcut: HotkeyShortcut {
        didSet { save(handsFreeShortcut, forKey: Key.handsFreeShortcut) }
    }

    var didCompleteOnboarding: Bool {
        get { defaults.bool(forKey: Key.didCompleteAlphaOnboarding) }
        set { defaults.set(newValue, forKey: Key.didCompleteAlphaOnboarding) }
    }

    var onboardingStep: Int {
        get { defaults.integer(forKey: Key.alphaOnboardingStep) }
        set { defaults.set(max(0, min(4, newValue)), forKey: Key.alphaOnboardingStep) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        inputMode = InputMode(rawValue: defaults.string(forKey: Key.inputMode) ?? "") ?? .dictation
        languageMode = LanguageMode(rawValue: defaults.string(forKey: Key.languageMode) ?? "") ?? .auto
        smartCleanup = defaults.object(forKey: Key.smartCleanup) as? Bool ?? false
        soundsEnabled = defaults.object(forKey: Key.soundsEnabled) as? Bool ?? true
        pauseMediaDuringRecording = defaults.object(forKey: Key.pauseMediaDuringRecording) as? Bool ?? true
        usageAnalyticsEnabled = defaults.object(forKey: Key.usageAnalyticsEnabled) as? Bool ?? true
        let savedPushToTalk = Self.loadShortcut(
            from: defaults,
            key: Key.pushToTalkShortcut,
            fallback: .defaultPushToTalk
        )
        let savedHandsFree = Self.loadShortcut(
            from: defaults,
            key: Key.handsFreeShortcut,
            fallback: .defaultHandsFree
        )
        pushToTalkShortcut = savedPushToTalk
        handsFreeShortcut = savedHandsFree == savedPushToTalk ? .defaultHandsFree : savedHandsFree
    }

    func restoreDefaultShortcuts() {
        pushToTalkShortcut = .defaultPushToTalk
        handsFreeShortcut = .defaultHandsFree
    }

    private func save(_ shortcut: HotkeyShortcut, forKey key: String) {
        guard let data = try? PropertyListEncoder().encode(shortcut) else { return }
        defaults.set(data, forKey: key)
    }

    private static func loadShortcut(
        from defaults: UserDefaults,
        key: String,
        fallback: HotkeyShortcut
    ) -> HotkeyShortcut {
        guard let data = defaults.data(forKey: key),
              let shortcut = try? PropertyListDecoder().decode(HotkeyShortcut.self, from: data),
              shortcut.validationMessage == nil else {
            return fallback
        }
        return shortcut
    }
}

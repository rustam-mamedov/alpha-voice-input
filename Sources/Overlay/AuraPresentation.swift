import Foundation
import SwiftUI

/// What the Aura overlay says and which elements it shows for one moment of a session.
/// Kept free of drawing code so the state mapping can be unit-tested.
struct AuraPresentation: Equatable {
    enum Tone: Equatable {
        case dictation, prompt, success, notice, error, canceled
    }

    enum Glyph: Equatable {
        case voice
        case spinner
        case symbol(String)
        case cancel
    }

    enum Accessory: Equatable {
        case modeToggle
        /// Push-to-talk cannot switch modes, so it only names the current one.
        case modeBadge
        case cancelKey(String)
        case none
    }

    struct Hint: Equatable {
        let key: String
        let label: String
        var isModeSwitch = false

        /// VoiceOver reads key symbols literally ("up arrowhead"), so name them.
        var spokenKey: String {
            key.split(separator: " ").map { part in
                switch part {
                case "⏎": return "Return"
                case "esc": return "Escape"
                case "fn": return "Function"
                case "⌃": return "Control"
                case "⌥": return "Option"
                case "⇧": return "Shift"
                case "⌘": return "Command"
                default: return String(part)
                }
            }.joined(separator: " ")
        }
    }

    let tone: Tone
    let title: String
    let subtitle: String
    let glyph: Glyph
    let accessory: Accessory
    let hints: [Hint]
    /// Live recording timer, counted from `AppModel.listeningStartedAt`.
    let showsLiveTimer: Bool
    /// Final recording length, shown struck through after a cancellation.
    let canceledElapsed: String?
    /// Whether the orb, rim and glow move continuously.
    let isAnimated: Bool

    init(
        phase: AppModel.Phase,
        mode: InputMode,
        isHandsFree: Bool,
        pushToTalkShortcut: String,
        cancellation: AppModel.CancellationSummary?
    ) {
        let isPrompt = mode == .promptInput
        let sessionTone: Tone = isPrompt ? .prompt : .dictation
        var accessory = Accessory.none
        var hints: [Hint] = []
        var showsLiveTimer = false
        var canceledElapsed: String?
        var isAnimated = false

        switch phase {
        case .idle, .listening:
            tone = sessionTone
            title = mode.title
            subtitle = isPrompt ? "AI polishes it into a clear prompt" : "Typed exactly as you say it"
            glyph = .voice
            showsLiveTimer = true
            // The hidden idle overlay must never keep the animation clock running.
            isAnimated = phase == .listening
            if isHandsFree {
                accessory = .modeToggle
                hints = [
                    Hint(key: "⏎", label: isPrompt ? "Polish & insert" : "Insert"),
                    Hint(key: "esc", label: "Cancel"),
                    Hint(key: "⌃", label: isPrompt ? "Back to Dictation" : "Switch to Prompt", isModeSwitch: true),
                ]
            } else {
                accessory = .modeBadge
                hints = [
                    Hint(key: pushToTalkShortcut, label: isPrompt ? "Release to polish & insert" : "Release to insert")
                ]
            }
        case .transcribing:
            tone = sessionTone
            title = phase.title
            subtitle = "Preserving every spoken language"
            glyph = .spinner
            isAnimated = true
        case .polishing:
            tone = .prompt
            title = phase.title
            subtitle = "Improving clarity, preserving your intent"
            glyph = .symbol("sparkles")
            isAnimated = true
        case .success:
            tone = .success
            title = phase.title
            subtitle = "Ready for the next thought"
            glyph = .symbol("checkmark")
        case .originalInserted:
            tone = .notice
            title = phase.title
            subtitle = "Prompt polishing unavailable · original used"
            glyph = .symbol("text.quote")
        case .canceled:
            tone = .canceled
            title = phase.title
            subtitle = "Audio deleted · nothing sent or inserted"
            glyph = .cancel
            accessory = .cancelKey(cancellation?.keyLabel ?? "esc")
            canceledElapsed = cancellation?.elapsed.map(Self.elapsedText)
        case .error(let message):
            tone = .error
            title = message
            // Messages already say what went wrong and what to do; a generic hint misleads.
            subtitle = ""
            glyph = .symbol("exclamationmark")
        }

        self.accessory = accessory
        self.hints = hints
        self.showsLiveTimer = showsLiveTimer
        self.canceledElapsed = canceledElapsed
        self.isAnimated = isAnimated
    }

    static func elapsedText(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

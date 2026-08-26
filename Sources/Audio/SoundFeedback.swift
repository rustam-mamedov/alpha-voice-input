import AppKit
import Foundation

@MainActor
final class SoundFeedback {
    private lazy var startSound = NSSound(contentsOfFile: "/System/Library/Sounds/Tink.aiff", byReference: true)
    private lazy var stopSound = NSSound(contentsOfFile: "/System/Library/Sounds/Pop.aiff", byReference: true)

    func playStart(enabled: Bool) {
        guard enabled else { return }
        startSound?.volume = 0.22
        startSound?.play()
    }

    func playStop(enabled: Bool) {
        guard enabled else { return }
        stopSound?.volume = 0.20
        stopSound?.play()
    }
}

import AVFoundation
import AppKit
import ApplicationServices
import Combine

@MainActor
final class PermissionManager: ObservableObject {
    enum State: Equatable {
        case granted
        case denied
        case notDetermined

        var title: String {
            switch self {
            case .granted: return "Granted"
            case .denied: return "Not granted"
            case .notDetermined: return "Not requested"
            }
        }
    }

    struct Status: Equatable {
        var microphone = State.notDetermined
        var accessibility = State.notDetermined
        var inputMonitoring = State.notDetermined

        @MainActor
        static func current() -> Status {
            var status = Status()
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: status.microphone = .granted
            case .notDetermined: status.microphone = .notDetermined
            default: status.microphone = .denied
            }
            status.accessibility = AXIsProcessTrusted() ? .granted : .denied
            status.inputMonitoring = CGPreflightListenEventAccess() ? .granted : .denied
            return status
        }
    }

    @Published private var status: Status
    private let readStatus: @MainActor () -> Status

    var microphone: State { status.microphone }
    var accessibility: State { status.accessibility }
    var inputMonitoring: State { status.inputMonitoring }

    init(readStatus: @escaping @MainActor () -> Status = Status.current) {
        self.readStatus = readStatus
        status = readStatus()
    }

    func refresh() { status = readStatus() }

    func requestMicrophone() async -> Bool {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        refresh()
        return granted
    }

    func requestAccessibility() {
        // The value of kAXTrustedCheckOptionPrompt, which Swift 6 rejects because it is a global variable.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refresh()
    }

    func requestInputMonitoring() {
        _ = CGRequestListenEventAccess()
        refresh()
    }

    func openMicrophoneSettings() { openPrivacyPane("Privacy_Microphone") }
    func openAccessibilitySettings() { openPrivacyPane("Privacy_Accessibility") }
    func openInputMonitoringSettings() { openPrivacyPane("Privacy_ListenEvent") }

    private func openPrivacyPane(_ anchor: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else { return }
        NSWorkspace.shared.open(url)
    }
}

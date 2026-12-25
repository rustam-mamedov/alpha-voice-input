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

    @Published private(set) var microphone: State = .notDetermined
    @Published private(set) var accessibility: State = .notDetermined
    @Published private(set) var inputMonitoring: State = .notDetermined

    init() { refresh() }

    func refresh() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: microphone = .granted
        case .notDetermined: microphone = .notDetermined
        default: microphone = .denied
        }
        accessibility = AXIsProcessTrusted() ? .granted : .denied
        inputMonitoring = CGPreflightListenEventAccess() ? .granted : .denied
    }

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

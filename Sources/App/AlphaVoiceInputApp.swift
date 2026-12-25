import AppKit

@main
enum AlphaVoiceInputApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        #if DEBUG
            // Unit tests are hosted by this binary. They must not install the event tap, open
            // onboarding or read stored data, so the app never finishes launching around them.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
                application.setActivationPolicy(.prohibited)
                application.run()
                return
            }
        #endif
        let delegate = AppDelegate()
        application.delegate = delegate
        ApplicationMenu.install(on: application)
        application.setActivationPolicy(.accessory)
        application.run()
    }
}

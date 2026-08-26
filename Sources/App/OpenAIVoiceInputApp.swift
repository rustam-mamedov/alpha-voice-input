import AppKit

@main
enum OpenAIVoiceInputApplication {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        ApplicationMenu.install(on: application)
        application.setActivationPolicy(.accessory)
        application.run()
    }
}

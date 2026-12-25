import SwiftUI
import XCTest

@testable import AlphaVoiceInput

/// Draws the pictures in `docs/images` from the real views and invented data.
/// Skipped in normal test runs; use `scripts/screenshots.sh`.
@MainActor
final class ScreenshotTests: XCTestCase {
    private var output: URL!
    private var directory: URL!
    private var settings: AppSettings!
    private var demo: DemoData!

    private static let suite = "AlphaVoiceInputScreenshots"

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIRECTORY"] else {
            throw XCTSkip("Set SCREENSHOT_DIRECTORY to draw the pictures")
        }
        output = URL(fileURLWithPath: path, isDirectory: true)
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for folder in [output!, directory!] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: Self.suite))
        defaults.removePersistentDomain(forName: Self.suite)
        settings = AppSettings(defaults: defaults)
        demo = try DemoData(directory: directory)
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: Self.suite)?.removePersistentDomain(forName: Self.suite)
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    /// One hands-free dictation as numbered frames: speak, switch to Prompt input, finish, inserted.
    func testOverlay() async throws {
        let model = AppModel()
        model.isHandsFreeRecording = true
        let window = show(
            RecordingIndicatorView(model: model, settings: settings), size: AuraMetrics.windowSize, style: .borderless
        )
        window.backgroundColor = .clear
        window.isOpaque = false
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))
        let renderer = try XCTUnwrap(LayerRenderer(view: XCTUnwrap(window.contentView)))

        let framesPerSecond = 20.0
        let steps: [(at: Double, action: () -> Void)] = [
            (
                0,
                {
                    model.listeningStartedAt = Date()
                    model.phase = .listening
                }
            ),
            (
                3,
                {
                    model.sessionInputMode = .promptInput
                    model.modeSwitchCount += 1
                }
            ),
            (6, { model.phase = .transcribing }),
            (7.4, { model.phase = .polishing }),
            (9, { model.phase = .success }),
        ]
        var frames: [CGImage] = []
        var remaining = steps[...]
        let start = ContinuousClock.now
        for frame in 0..<Int(10.4 * framesPerSecond) {
            let time = Double(frame) / framesPerSecond
            if let step = remaining.first, step.at <= time {
                step.action()
                remaining.removeFirst()
            }
            model.audioLevel = Self.speechLevel(at: time)
            try await Task.sleep(until: start + .seconds(time + 0.03), clock: .continuous)
            frames.append(try XCTUnwrap(renderer.image()))
        }
        for (index, frame) in frames.enumerated() {
            try write(NSBitmapImageRep(cgImage: frame), to: String(format: "overlay-%03d.png", index))
        }
    }

    /// Syllables inside phrases, with a short pause after each phrase.
    private static func speechLevel(at time: Double) -> Double {
        let phrase = max(0, sin(time * 2 * .pi / 2.3 + 0.4))
        let syllables = 0.6 + 0.4 * sin(time * 2 * .pi * 3.1)
        return 0.08 + 0.6 * phrase * syllables
    }

    func testHistory() async throws {
        let view = TranscriptionHistoryView(
            store: demo.history, analytics: demo.analytics, session: TranscriptionHistorySession()
        )
        try await captureWindow(view, "history", title: "Transcription History", size: CGSize(width: 920, height: 640))
    }

    func testUsageInsights() async throws {
        let view = UsageInsightsView(store: demo.analytics, settings: settings)
        try await captureWindow(view, "usage-insights", title: "Usage Insights", size: CGSize(width: 980, height: 760))
    }

    func testSettings() async throws {
        let view = SettingsView(
            settings: settings,
            permissions: grantedPermissions,
            keychain: DemoKeyStore(),
            transcriber: TranscriptionService(),
            onRetryHotkey: {},
            onShortcutCaptureChanged: { _ in },
            onOpenUsageInsights: {}
        )
        try await captureWindow(
            view, "settings", title: "Alpha Voice Input Settings", size: CGSize(width: 680, height: 800))
    }

    func testOnboarding() async throws {
        for step in 0..<5 {
            let view = OnboardingView(
                flow: OnboardingFlowModel(step: step),
                settings: settings,
                permissions: grantedPermissions,
                history: demo.history,
                keychain: DemoKeyStore(),
                transcriber: TranscriptionService(),
                onRetryHotkey: {},
                onComplete: {}
            )
            try await captureWindow(
                view, "onboarding-\(step + 1)", title: "Welcome to Alpha Voice Input",
                size: CGSize(width: 920, height: 660)
            )
        }
    }

    private var grantedPermissions: PermissionManager {
        PermissionManager { .init(microphone: .granted, accessibility: .granted, inputMonitoring: .granted) }
    }

    private func captureWindow(_ view: some View, _ name: String, title: String, size: CGSize) async throws {
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let window = show(view, size: size, style: [.titled, .closable, .miniaturizable, .resizable])
            defer { window.close() }
            window.title = title
            window.appearance = NSAppearance(named: appearance)
            try await Task.sleep(for: .seconds(1))
            let frameView = try XCTUnwrap(window.contentView?.superview)
            try write(try framed(try copy(frameView)), to: "\(name)-\(suffix).png")
        }
    }

    private func show(_ view: some View, size: CGSize, style: NSWindow.StyleMask) -> NSWindow {
        let window = OffscreenWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
        window.setContentSize(size)
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        return window
    }

    private func copy(_ view: NSView) throws -> NSBitmapImageRep {
        let bitmap = try emptyBitmap(size: view.bounds.size)
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    /// Gives a square window copy its rounded corners and a soft shadow.
    private func framed(_ content: NSBitmapImageRep) throws -> NSBitmapImageRep {
        let margin: CGFloat = 40
        let result = try emptyBitmap(
            size: CGSize(
                width: content.size.width + margin * 2, height: content.size.height + margin * 2
            ))
        let frame = NSRect(origin: CGPoint(x: margin, y: margin + 8), size: content.size)
        let shape = NSBezierPath(roundedRect: frame, xRadius: 16, yRadius: 16)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: result))
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = 28
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.set()
        NSColor.black.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        shape.addClip()
        content.draw(in: frame)
        return result
    }

    private func emptyBitmap(size: CGSize) throws -> NSBitmapImageRep {
        let scale: CGFloat = 2
        let bitmap = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
        bitmap.size = size
        return bitmap
    }

    private func write(_ bitmap: NSBitmapImageRep, to name: String) throws {
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: output.appendingPathComponent(name))
    }
}

/// AppKit moves ordinary titled windows back onto the screen.
private final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }

    // AppKit asks these private methods whether to draw a window as active. The test never becomes the
    // active app, because that would take the focus from whoever is using the Mac.
    @objc(_hasActiveAppearance) func hasActiveAppearance() -> Bool { true }
    @objc(_hasKeyAppearance) func hasKeyAppearanceUnderscored() -> Bool { true }
    @objc(hasKeyAppearance) func hasKeyAppearance() -> Bool { true }
    @objc(hasMainAppearance) func hasMainAppearance() -> Bool { true }
    @objc(_hasActiveControls) func hasActiveControls() -> Bool { true }
}

private struct DemoKeyStore: APIKeyStore {
    func loadAPIKey() throws -> String? { "sk-demo-key-for-screenshots" }
    func saveAPIKey(_ key: String) throws {}
}

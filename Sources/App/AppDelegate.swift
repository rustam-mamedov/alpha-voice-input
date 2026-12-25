import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private let settings = AppSettings()
    private let permissions = PermissionManager()
    private let keychain = KeychainService()
    private let history = TranscriptionHistoryStore()
    private let windowPresenter = AppWindowPresenter()
    private lazy var analytics = UsageAnalyticsStore(isEnabled: { [weak self] in
        self?.settings.usageAnalyticsEnabled ?? false
    })
    private lazy var onboardingFlow = OnboardingFlowModel(step: settings.onboardingStep)
    private lazy var coordinator = AppCoordinator(
        model: model,
        settings: settings,
        permissions: permissions,
        history: history,
        analytics: analytics
    )
    private lazy var overlay = OverlayController(model: model, settings: settings)
    private lazy var statusBar = StatusBarController(model: model, settings: settings)
    private lazy var settingsWindow = SettingsWindowController(
        rootView: SettingsView(
            settings: settings,
            permissions: permissions,
            keychain: keychain,
            transcriber: TranscriptionService(),
            onRetryHotkey: { [weak self] in self?.coordinator.retryHotkey() },
            onShortcutCaptureChanged: { [weak self] isActive in
                self?.coordinator.setShortcutCaptureActive(isActive)
            },
            onOpenUsageInsights: { [weak self] in self?.showUsageInsights() }
        ))
    private lazy var historyWindow = TranscriptionHistoryWindowController(store: history, analytics: analytics)
    private lazy var usageInsightsWindow = UsageInsightsWindowController(store: analytics, settings: settings)
    private lazy var onboardingWindow = OnboardingWindowController(
        rootView: OnboardingView(
            flow: onboardingFlow,
            settings: settings,
            permissions: permissions,
            history: history,
            keychain: keychain,
            transcriber: TranscriptionService(),
            onRetryHotkey: { [weak self] in self?.coordinator.retryHotkey() },
            onComplete: { [weak self] in
                self?.completeOnboarding()
            }
        )
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A crash or a power cut can leave an audio file behind.
        AudioRecorder.removeLeftovers()
        _ = overlay
        analytics.backfill(from: history.entries)
        statusBar.onOpenSettings = { [weak self] in
            guard let self else { return }
            self.analytics.recordInteraction(.settingsOpened)
            self.settingsWindow.show(using: self.windowPresenter)
        }
        statusBar.onOpenHistory = { [weak self] in
            guard let self else { return }
            self.analytics.recordInteraction(.historyOpened)
            self.historyWindow.show(using: self.windowPresenter)
        }
        statusBar.onOpenUsageInsights = { [weak self] in self?.showUsageInsights() }
        statusBar.onOpenOnboarding = { [weak self] in
            guard let self else { return }
            self.analytics.recordInteraction(.onboardingOpened)
            self.onboardingWindow.show(using: self.windowPresenter)
        }
        statusBar.onRetryHotkey = { [weak self] in self?.coordinator.retryHotkey() }

        permissions.refresh()
        if settings.didCompleteOnboarding
            || (permissions.accessibility == .granted && permissions.inputMonitoring == .granted)
        {
            coordinator.startHotkey()
        }

        if !settings.didCompleteOnboarding {
            onboardingWindow.show(using: windowPresenter)
        }
        Log.app.info("Alpha Voice Input launched")
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        permissions.refresh()
        windowPresenter.bringVisibleWindowsForward()
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        windowPresenter.bringVisibleWindowsForward()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.shutdown()
        AudioRecorder.removeLeftovers()
    }

    private func completeOnboarding() {
        settings.didCompleteOnboarding = true
        coordinator.retryHotkey()
        onboardingWindow.close()
    }

    private func showUsageInsights() {
        analytics.backfill(from: history.entries)
        analytics.recordInteraction(.insightsOpened)
        usageInsightsWindow.show(using: windowPresenter)
    }
}

import AppKit
import Combine

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let model: AppModel
    private let settings: AppSettings
    private var cancellables = Set<AnyCancellable>()

    var onOpenSettings: (() -> Void)?
    var onOpenHistory: (() -> Void)?
    var onOpenUsageInsights: (() -> Void)?
    var onOpenOnboarding: (() -> Void)?
    var onRetryHotkey: (() -> Void)?

    init(model: AppModel, settings: AppSettings) {
        self.model = model
        self.settings = settings
        super.init()
        menu.delegate = self
        item.menu = menu
        model.$phase
            .sink { [weak self] phase in self?.updateIcon(for: phase) }
            .store(in: &cancellables)
        settings.$pushToTalkShortcut
            .combineLatest(settings.$handsFreeShortcut)
            .sink { [weak self] _, _ in self?.rebuildMenu() }
            .store(in: &cancellables)
        settings.$inputMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateIcon(for: self.model.phase)
                self.rebuildMenu()
            }
            .store(in: &cancellables)
        model.$sessionInputMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateIcon(for: self.model.phase)
                self.rebuildMenu()
            }
            .store(in: &cancellables)
        rebuildMenu()
    }

    func menuWillOpen(_ menu: NSMenu) { rebuildMenu() }

    private func updateIcon(for phase: AppModel.Phase) {
        let image = NSImage(systemSymbolName: phase.symbolName, accessibilityDescription: phase.title)
        switch phase {
        case .listening, .error:
            image?.isTemplate = false
        default:
            image?.isTemplate = true
        }
        item.button?.image = image
        let mode = phase == .idle ? settings.inputMode : model.sessionInputMode
        item.button?.toolTip = "Alpha Voice Input — \(mode.title) · \(phase.title)"
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        let mode = model.phase == .idle ? settings.inputMode : model.sessionInputMode
        let title = model.phase == .idle ? "Ready" : model.phase.title
        let status = NSMenuItem(title: "\(title) · \(mode.title)", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        let modeItem = NSMenuItem(
            title: "Default input mode: \(settings.inputMode.title)", action: nil, keyEquivalent: "")
        let modeMenu = NSMenu()
        for (index, mode) in InputMode.allCases.enumerated() {
            let option = NSMenuItem(title: mode.title, action: #selector(selectInputMode(_:)), keyEquivalent: "")
            option.target = self
            option.tag = index
            option.state = settings.inputMode == mode ? .on : .off
            modeMenu.addItem(option)
        }
        if model.phase != .idle {
            let hint = NSMenuItem(title: "Applies to your next recording", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            modeMenu.addItem(.separator())
            modeMenu.addItem(hint)
        }
        modeItem.submenu = modeMenu
        menu.addItem(modeItem)
        menu.addItem(.separator())

        let instruction = NSMenuItem(
            title: "Hold \(settings.pushToTalkShortcut.compactDisplayString) to dictate",
            action: nil,
            keyEquivalent: ""
        )
        instruction.isEnabled = false
        menu.addItem(instruction)
        let handsFree = NSMenuItem(
            title: "Hands-free: \(settings.handsFreeShortcut.compactDisplayString) · Enter finishes · Esc cancels",
            action: nil,
            keyEquivalent: ""
        )
        handsFree.isEnabled = false
        menu.addItem(handsFree)
        let modeHint = NSMenuItem(
            title: "Hands-free: tap Control to switch this recording's mode", action: nil, keyEquivalent: "")
        modeHint.isEnabled = false
        menu.addItem(modeHint)

        if !model.hotkeyAvailable {
            let retry = NSMenuItem(title: "Retry Global Shortcut", action: #selector(retryHotkey), keyEquivalent: "r")
            retry.target = self
            menu.addItem(retry)
        }

        menu.addItem(.separator())
        let history = NSMenuItem(
            title: "Transcription History…",
            action: #selector(openHistory),
            keyEquivalent: "h"
        )
        history.target = self
        history.keyEquivalentModifierMask = [.command, .option]
        history.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
        menu.addItem(history)

        let insights = NSMenuItem(
            title: "Usage Insights…",
            action: #selector(openUsageInsights),
            keyEquivalent: "u"
        )
        insights.target = self
        insights.keyEquivalentModifierMask = [.command, .option]
        insights.image = NSImage(systemSymbolName: "chart.line.uptrend.xyaxis", accessibilityDescription: nil)
        menu.addItem(insights)

        let onboarding = NSMenuItem(
            title: "Getting Started…",
            action: #selector(openOnboarding),
            keyEquivalent: ""
        )
        onboarding.target = self
        onboarding.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        menu.addItem(onboarding)

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Alpha Voice Input", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func openSettings() { onOpenSettings?() }
    @objc private func selectInputMode(_ sender: NSMenuItem) {
        guard InputMode.allCases.indices.contains(sender.tag) else { return }
        settings.inputMode = InputMode.allCases[sender.tag]
    }
    @objc private func openHistory() { onOpenHistory?() }
    @objc private func openUsageInsights() { onOpenUsageInsights?() }
    @objc private func openOnboarding() { onOpenOnboarding?() }
    @objc private func retryHotkey() { onRetryHotkey?() }
    @objc private func quit() { NSApp.terminate(nil) }
}

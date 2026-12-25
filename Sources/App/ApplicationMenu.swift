import AppKit

@MainActor
enum ApplicationMenu {
    static func install(on application: NSApplication) {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Alpha Voice Input")
        appMenu.addItem(
            item(
                "About Alpha Voice Input",
                action: #selector(NSApplication.orderFrontStandardAboutPanel(_:))
            ))
        appMenu.addItem(.separator())
        appMenu.addItem(
            item(
                "Hide Alpha Voice Input",
                action: #selector(NSApplication.hide(_:)),
                key: "h"
            ))
        let hideOthers = item(
            "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            key: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(
            item(
                "Show All",
                action: #selector(NSApplication.unhideAllApplications(_:))
            ))
        appMenu.addItem(.separator())
        appMenu.addItem(
            item(
                "Quit Alpha Voice Input",
                action: #selector(NSApplication.terminate(_:)),
                key: "q"
            ))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(item("Undo", action: Selector(("undo:")), key: "z"))
        editMenu.addItem(item("Redo", action: Selector(("redo:")), key: "Z"))
        editMenu.addItem(.separator())
        editMenu.addItem(item("Cut", action: #selector(NSText.cut(_:)), key: "x"))
        editMenu.addItem(item("Copy", action: #selector(NSText.copy(_:)), key: "c"))
        editMenu.addItem(item("Paste", action: #selector(NSText.paste(_:)), key: "v"))
        editMenu.addItem(item("Select All", action: #selector(NSText.selectAll(_:)), key: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(
            item(
                "Minimize",
                action: #selector(NSWindow.performMiniaturize(_:)),
                key: "m"
            ))
        windowMenu.addItem(.separator())
        windowMenu.addItem(
            item(
                "Bring All to Front",
                action: #selector(NSApplication.arrangeInFront(_:))
            ))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        application.mainMenu = mainMenu
        application.windowsMenu = windowMenu
    }

    private static func item(
        _ title: String,
        action: Selector,
        key: String = ""
    ) -> NSMenuItem {
        NSMenuItem(title: title, action: action, keyEquivalent: key)
    }
}

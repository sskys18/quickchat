// QuickChat: Option+Space shows a floating ChatGPT window, rendered by QuickChat's own web view.
import AppKit
import Carbon.HIToolbox
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let overlay = OverlayController()
    private var statusItem: NSStatusItem!
    private var hotKey: EventHotKeyRef?
    private var busy = false

    func applicationDidFinishLaunching(_ note: Notification) {
        if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            log("QuickChat is already running")
            exit(0)
        }
        guard registerHotKey() else {
            report(LauncherError("⌥Space is taken by another app. Free that shortcut, then start QuickChat again."))
            exit(1)
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: "QuickChat")
        let menu = NSMenu()
        menu.addItem(withTitle: "Show or Hide (⌥Space)", action: #selector(toggle), keyEquivalent: "")
        menu.addItem(withTitle: "New Chat", action: #selector(newChat), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit QuickChat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        registerLoginItem()

        Task { await overlay.load() }
    }

    /// Opening QuickChat again while it runs does the same as the shortcut.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        toggle()
        return false
    }

    @objc func toggle() {
        run { try await self.overlay.toggle() }
    }

    @objc func newChat() {
        run { try await self.overlay.newChat() }
    }

    /// One action at a time; presses that arrive while one is in flight are dropped.
    private func run(_ action: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await action() } catch { report(error) }
        }
    }

    private func report(_ error: Error) {
        log("error: \(error)")
        let alert = NSAlert()
        alert.messageText = "QuickChat"
        alert.informativeText = "\(error)"
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func registerHotKey() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData!).takeUnretainedValue()
            DispatchQueue.main.async { delegate.toggle() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        let id = EventHotKeyID(signature: OSType(0x5143_4854), id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
        log("⌥Space registration status \(status)")
        return status == noErr
    }

    /// Starts QuickChat at Mac login. macOS lists it under System Settings, General, Login Items.
    private func registerLoginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status != .enabled { try service.register() }
            log("login item status \(service.status.rawValue)")
        } catch {
            log("login item registration failed: \(error)")
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // Without a main menu, ⌘C/⌘V/⌘X/⌘A/⌘Z have no key equivalents to reach the web view.
    let editMenu = NSMenu(title: "Edit")
    editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    let editItem = NSMenuItem()
    editItem.submenu = editMenu
    let mainMenu = NSMenu()
    mainMenu.addItem(editItem)
    app.mainMenu = mainMenu
    app.run()
}

struct LauncherError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func log(_ line: String) {
    let time = Date().formatted(date: .omitted, time: .standard)
    FileHandle.standardError.write(Data("\(time) \(line)\n".utf8))
}

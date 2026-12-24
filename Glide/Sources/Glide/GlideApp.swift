import AppKit
import SwiftUI

// AppKit owns the windows. SwiftUI is used for the panel, settings, and overlay.

@main
enum GlideMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel()
    private var hudPanel: NSPanel?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var hotkeys: HotkeyMonitor?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        showHUD()
        installStatusItem()
        hotkeys = HotkeyMonitor(
            onToggle: { [weak self] in self?.toggleHUD() },
            onStop: { [weak self] in self?.model.stop() },
            onUserMouse: { [weak self] in self?.model.noteUserMouseActivity() }
        )
        hotkeys?.start()
        NotificationCenter.default.addObserver(forName: .glideShowSettings, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.showSettings()
            }
        }
        model.overlay.show()
        if model.showOnboarding {
            showOnboarding()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func showHUD() {
        if hudPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
                styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.title = "Geleya"
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.isMovableByWindowBackground = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let hosting = NSHostingView(rootView: HUDView(model: model).padding(8))
            panel.contentView = hosting
            panel.backgroundColor = .clear
            panel.isOpaque = false
            hosting.layoutSubtreeIfNeeded()
            let fitting = hosting.fittingSize
            panel.setContentSize(NSSize(width: max(480, fitting.width), height: max(210, fitting.height)))
            hudPanel = panel
            positionHUD(panel)
        }
        hudPanel?.orderFrontRegardless()
    }

    private func toggleHUD() {
        guard let hudPanel else {
            showHUD()
            return
        }
        if hudPanel.isVisible {
            hudPanel.orderOut(nil)
        } else {
            hudPanel.orderFrontRegardless()
        }
    }

    private func positionHUD(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let size = panel.frame.size
        let origin = NSPoint(
            x: screen.visibleFrame.midX - size.width / 2,
            y: screen.visibleFrame.minY + 28
        )
        panel.setFrameOrigin(origin)
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "Geleya"
        let menu = NSMenu()
        menu.addItem(withTitle: "Show Geleya", action: #selector(showHUDAction), keyEquivalent: "")
        menu.addItem(withTitle: "Stop", action: #selector(stopAction), keyEquivalent: "")
        menu.addItem(withTitle: "Settings…", action: #selector(showSettingsAction), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Geleya", action: #selector(quitAction), keyEquivalent: "q")
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item
    }

    private func showOnboarding() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Geleya"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: OnboardingView(model: model))
        window.center()
        if let screen = NSScreen.main {
            var frame = window.frame
            frame.origin.y = screen.visibleFrame.midY + 20
            window.setFrame(frame, display: true)
        }
        window.makeKeyAndOrderFront(nil)
        onboardingWindow = window
    }

    private func showSettings() {
        model.refreshPermissionsSoon()
        if settingsWindow == nil || settingsWindow?.contentView == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 680),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Geleya Settings"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.level = .floating
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            window.center()
            if let screen = NSScreen.main {
                let visible = screen.visibleFrame
                var frame = window.frame
                frame.size.height = min(680, visible.height - 24)
                frame.origin.x = visible.midX - frame.size.width / 2
                frame.origin.y = max(visible.minY + 12, visible.maxY - frame.size.height - 12)
                window.setFrame(frame, display: true)
            }
            settingsWindow = window
        }
        settingsWindow?.level = .floating
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === settingsWindow {
            settingsWindow = nil
        }
        if window === onboardingWindow {
            onboardingWindow = nil
        }
    }

    @objc private func showHUDAction() { showHUD() }
    @objc private func stopAction() { model.stop() }
    @objc private func showSettingsAction() { showSettings() }
    @objc private func quitAction() { NSApp.terminate(nil) }
}

extension Notification.Name {
    static let glideShowSettings = Notification.Name("glideShowSettings")
}

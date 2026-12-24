import AppKit
import Foundation

@MainActor
final class HotkeyMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var lastEscape: Date?
    private var lastMouse: NSPoint?
    private let onToggle: () -> Void
    private let onStop: () -> Void
    private let onUserMouse: () -> Void

    init(onToggle: @escaping () -> Void, onStop: @escaping () -> Void, onUserMouse: @escaping () -> Void) {
        self.onToggle = onToggle
        self.onStop = onStop
        self.onUserMouse = onUserMouse
    }

    func start() {
        stop()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .mouseMoved, .leftMouseDown]) { [weak self] event in
            Task { @MainActor in
                self?.handle(event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .mouseMoved, .leftMouseDown]) { [weak self] event in
            Task { @MainActor in
                self?.handle(event)
            }
            return event
        }
    }

    func stop() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }
        globalMonitor = nil
        localMonitor = nil
    }

    private func handle(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.keyCode == 49, event.modifierFlags.contains(.control), !event.modifierFlags.contains(.command) {
                onToggle()
                return
            }
            if event.keyCode == 53 {
                let now = Date()
                if let lastEscape, now.timeIntervalSince(lastEscape) < 0.45 {
                    onStop()
                    self.lastEscape = nil
                } else {
                    lastEscape = now
                }
            }
        } else if event.type == .leftMouseDown {
            onUserMouse()
        } else if event.type == .mouseMoved {
            let point = NSEvent.mouseLocation
            if let lastMouse {
                let distance = hypot(point.x - lastMouse.x, point.y - lastMouse.y)
                if distance > 18 {
                    onUserMouse()
                }
            }
            lastMouse = point
        }
    }
}

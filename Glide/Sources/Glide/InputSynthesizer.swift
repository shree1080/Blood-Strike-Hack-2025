import AppKit
import CoreGraphics
import Foundation
import GlideCore

@MainActor
final class InputSynthesizer {
    var cursorSpeed: Double = 1.25
    private(set) var isSynthesizing = false

    func perform(_ call: FunctionCall, bounds: CGRect) async throws -> String {
        isSynthesizing = true
        defer { isSynthesizing = false }

        switch call.name {
        case "click", "click_at":
            let point = point(call, bounds: bounds)
            try await move(to: point)
            click(at: point, button: .left, count: 1)
            return "Clicked at \(Int(point.x)), \(Int(point.y))."
        case "double_click":
            let point = point(call, bounds: bounds)
            try await move(to: point)
            click(at: point, button: .left, count: 2)
            return "Double-clicked at \(Int(point.x)), \(Int(point.y))."
        case "triple_click":
            let point = point(call, bounds: bounds)
            try await move(to: point)
            click(at: point, button: .left, count: 3)
            return "Triple-clicked at \(Int(point.x)), \(Int(point.y))."
        case "right_click":
            let point = point(call, bounds: bounds)
            try await move(to: point)
            click(at: point, button: .right, count: 1)
            return "Right-clicked at \(Int(point.x)), \(Int(point.y))."
        case "middle_click":
            let point = point(call, bounds: bounds)
            try await move(to: point)
            click(at: point, button: .center, count: 1)
            return "Middle-clicked at \(Int(point.x)), \(Int(point.y))."
        case "move", "hover_at":
            let point = point(call, bounds: bounds)
            try await move(to: point)
            return "Moved to \(Int(point.x)), \(Int(point.y))."
        case "mouse_down":
            let point = point(call, bounds: bounds)
            try await move(to: point)
            postMouse(.leftMouseDown, at: point, button: .left)
            return "Pressed the mouse button."
        case "mouse_up":
            let point = currentMouse()
            postMouse(.leftMouseUp, at: point, button: .left)
            return "Released the mouse button."
        case "type", "type_text_at":
            if call.arguments["x"]?.intValue != nil, call.arguments["y"]?.intValue != nil {
                let point = point(call, bounds: bounds)
                try await move(to: point)
                click(at: point, button: .left, count: 1)
            }
            let text = call.arguments["text"]?.stringValue ?? ""
            typeText(text)
            if call.arguments["press_enter"]?.boolValue == true {
                pressKey(named: "return")
            }
            return "Typed \(text.count) characters."
        case "drag_and_drop":
            let start = CoordinateMap.point(
                normalizedX: call.arguments["start_x"]?.intValue ?? call.arguments["x"]?.intValue ?? 0,
                normalizedY: call.arguments["start_y"]?.intValue ?? call.arguments["y"]?.intValue ?? 0,
                in: bounds
            )
            let end = CoordinateMap.point(
                normalizedX: call.arguments["end_x"]?.intValue ?? call.arguments["destination_x"]?.intValue ?? 0,
                normalizedY: call.arguments["end_y"]?.intValue ?? call.arguments["destination_y"]?.intValue ?? 0,
                in: bounds
            )
            try await drag(from: start, to: end)
            return "Dragged from \(Int(start.x)), \(Int(start.y)) to \(Int(end.x)), \(Int(end.y))."
        case "scroll", "scroll_at", "scroll_document":
            let point: CGPoint
            if call.arguments["x"]?.intValue != nil {
                point = self.point(call, bounds: bounds)
                try await move(to: point)
            } else {
                point = currentMouse()
            }
            let direction = call.arguments["direction"]?.stringValue ?? "down"
            let magnitude = call.arguments["magnitude_in_pixels"]?.intValue
                ?? call.arguments["magnitude"]?.intValue
                ?? 300
            scroll(direction: direction, magnitude: magnitude, at: point)
            return "Scrolled \(direction)."
        case "press_key":
            let key = call.arguments["key"]?.stringValue ?? ""
            pressKey(named: key)
            return "Pressed \(key)."
        case "key_down":
            let key = call.arguments["key"]?.stringValue ?? ""
            keyEvent(named: key, down: true)
            return "Held \(key)."
        case "key_up":
            let key = call.arguments["key"]?.stringValue ?? ""
            keyEvent(named: key, down: false)
            return "Released \(key)."
        case "hotkey", "key_combination":
            let keys = call.arguments["keys"]?.stringArray
                ?? call.arguments["key"]?.stringArray
                ?? []
            pressHotkey(keys)
            return "Pressed \(keys.joined(separator: "+"))."
        case "wait", "wait_5_seconds":
            let seconds = call.name == "wait_5_seconds" ? 5.0 : (call.arguments["seconds"]?.doubleValue ?? 1)
            let capped = min(max(seconds, 0.2), 8)
            try await Task.sleep(nanoseconds: UInt64(capped * 1_000_000_000))
            return "Waited \(capped) seconds."
        case "take_screenshot":
            return "Captured the current screen."
        default:
            throw GlideError.invalidResponse("Unsupported action \(call.name).")
        }
    }

    private func point(_ call: FunctionCall, bounds: CGRect) -> CGPoint {
        CoordinateMap.point(
            normalizedX: call.arguments["x"]?.intValue ?? 0,
            normalizedY: call.arguments["y"]?.intValue ?? 0,
            in: bounds
        )
    }

    private func move(to point: CGPoint) async throws {
        let start = currentMouse()
        let distance = hypot(point.x - start.x, point.y - start.y)
        let steps = max(1, min(8, Int(distance / max(40, 80 * cursorSpeed))))
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let next = CGPoint(
                x: start.x + (point.x - start.x) * t,
                y: start.y + (point.y - start.y) * t
            )
            postMouse(.mouseMoved, at: next, button: .left)
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        postMouse(.mouseMoved, at: point, button: .left)
    }

    private func click(at point: CGPoint, button: CGMouseButton, count: Int) {
        let down: CGEventType
        let up: CGEventType
        switch button {
        case .right:
            down = .rightMouseDown
            up = .rightMouseUp
        case .center:
            down = .otherMouseDown
            up = .otherMouseUp
        default:
            down = .leftMouseDown
            up = .leftMouseUp
        }
        for index in 1...count {
            postMouse(down, at: point, button: button, clickCount: index)
            postMouse(up, at: point, button: button, clickCount: index)
        }
    }

    private func drag(from start: CGPoint, to end: CGPoint) async throws {
        try await move(to: start)
        postMouse(.leftMouseDown, at: start, button: .left)
        let steps = 12
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let next = CGPoint(
                x: start.x + (end.x - start.x) * t,
                y: start.y + (end.y - start.y) * t
            )
            postMouse(.leftMouseDragged, at: next, button: .left)
            try await Task.sleep(nanoseconds: 4_000_000)
        }
        postMouse(.leftMouseUp, at: end, button: .left)
    }

    private func scroll(direction: String, magnitude: Int, at point: CGPoint) {
        postMouse(.mouseMoved, at: point, button: .left)
        let amount = Int32(max(1, magnitude / 10))
        var wheel1: Int32 = 0
        var wheel2: Int32 = 0
        switch direction.lowercased() {
        case "up": wheel1 = amount
        case "down": wheel1 = -amount
        case "left": wheel2 = amount
        case "right": wheel2 = -amount
        default: wheel1 = -amount
        }
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: 2,
            wheel1: wheel1,
            wheel2: wheel2,
            wheel3: 0
        )
        event?.location = point
        event?.post(tap: .cghidEventTap)
    }

    private func typeText(_ text: String) {
        for scalar in text.utf16 {
            var value = scalar
            let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)
            let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)
            down?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &value)
            up?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &value)
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }

    private func pressHotkey(_ keys: [String]) {
        let normalized = keys.flatMap { key -> [String] in
            key.split(separator: "+").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        }
        let modifiers = normalized.filter { modifierFlag(for: $0) != nil }
        let primary = normalized.filter { modifierFlag(for: $0) == nil }
        var flags: CGEventFlags = []
        for modifier in modifiers {
            if let flag = modifierFlag(for: modifier) {
                flags.insert(flag)
            }
        }
        for key in primary {
            keyEvent(named: key, down: true, flags: flags)
        }
        for key in primary.reversed() {
            keyEvent(named: key, down: false, flags: flags)
        }
    }

    private func pressKey(named name: String) {
        if name.contains("+") {
            pressHotkey(name.split(separator: "+").map(String.init))
            return
        }
        keyEvent(named: name, down: true)
        keyEvent(named: name, down: false)
    }

    private func keyEvent(named name: String, down: Bool, flags: CGEventFlags = []) {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let code = Self.keyCodes[key] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
            return
        }
        if key.count == 1, let scalar = key.utf16.first {
            var value = scalar
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &value)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private func postMouse(_ type: CGEventType, at point: CGPoint, button: CGMouseButton, clickCount: Int = 1) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
        event?.post(tap: .cghidEventTap)
    }

    private func currentMouse() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private func modifierFlag(for name: String) -> CGEventFlags? {
        switch name {
        case "command", "cmd", "meta", "super", "⌘": return .maskCommand
        case "shift", "⇧": return .maskShift
        case "option", "alt", "⌥": return .maskAlternate
        case "control", "ctrl", "⌃": return .maskControl
        case "fn": return .maskSecondaryFn
        default: return nil
        }
    }

    private static let keyCodes: [String: CGKeyCode] = [
        "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51,
        "escape": 53, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126,
        "home": 115, "end": 119, "pageup": 116, "pagedown": 121, "forwarddelete": 117,
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
        "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
        "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
        "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
        "`": 50, "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
    ]
}

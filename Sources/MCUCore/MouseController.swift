import CoreGraphics
import AppKit
import Foundation

public enum MouseButton: String, Sendable {
    case left, right, middle
}

public enum ScrollDirection: String, Sendable {
    case up, down, left, right
}

public enum InputError: Error, Sendable {
    case eventCreationFailed
}

/// Mouse controller — CGEvent-based click, scroll, drag.
public struct MouseController: Sendable {

    public init() {}

    /// Click at a screen coordinate via HID events.
    public func click(at point: CGPoint, button: MouseButton = .left, clickCount: Int = 1) throws {
        let (downType, upType, cgButton) = eventTypes(for: button)
        for i in 1...clickCount {
            guard let down = CGEvent(mouseEventSource: nil, mouseType: downType, mouseCursorPosition: point, mouseButton: cgButton) else {
                throw InputError.eventCreationFailed
            }
            down.setIntegerValueField(.mouseEventClickState, value: Int64(i))
            down.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.05)

            guard let up = CGEvent(mouseEventSource: nil, mouseType: upType, mouseCursorPosition: point, mouseButton: cgButton) else {
                throw InputError.eventCreationFailed
            }
            up.setIntegerValueField(.mouseEventClickState, value: Int64(i))
            up.post(tap: .cghidEventTap)
        }
        Thread.sleep(forTimeInterval: 0.05)
    }

    /// Click via CGEvent.postToPid (targets specific process without moving mouse globally)
    public func clickPostToPid(at point: CGPoint, pid: pid_t, button: MouseButton = .left, clickCount: Int = 1) throws {
        let (downType, upType, cgButton) = eventTypes(for: button)
        for i in 1...clickCount {
            guard let down = CGEvent(mouseEventSource: nil, mouseType: downType, mouseCursorPosition: point, mouseButton: cgButton) else {
                throw InputError.eventCreationFailed
            }
            down.setIntegerValueField(.mouseEventClickState, value: Int64(i))
            down.postToPid(pid)
            Thread.sleep(forTimeInterval: 0.05)

            guard let up = CGEvent(mouseEventSource: nil, mouseType: upType, mouseCursorPosition: point, mouseButton: cgButton) else {
                throw InputError.eventCreationFailed
            }
            up.setIntegerValueField(.mouseEventClickState, value: Int64(i))
            up.postToPid(pid)
        }
        Thread.sleep(forTimeInterval: 0.05)
    }

    /// Scroll at a position
    public func scroll(at point: CGPoint, direction: ScrollDirection, pages: Double = 1.0) throws {
        try moveCursor(to: point)
        let units = Int32(pages * 10)
        let (deltaY, deltaX): (Int32, Int32) = switch direction {
        case .up: (-units, 0)
        case .down: (units, 0)
        case .left: (0, -units)
        case .right: (0, units)
        }
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: deltaY, wheel2: deltaX, wheel3: 0) else {
            throw InputError.eventCreationFailed
        }
        event.post(tap: .cghidEventTap)
    }

    /// Drag from one point to another
    public func drag(from start: CGPoint, to end: CGPoint, button: MouseButton = .left) throws {
        let (downType, upType, cgButton) = eventTypes(for: button)
        let dragType: CGEventType = button == .left ? .leftMouseDragged : .rightMouseDragged

        guard let down = CGEvent(mouseEventSource: nil, mouseType: downType, mouseCursorPosition: start, mouseButton: cgButton) else {
            throw InputError.eventCreationFailed
        }
        down.post(tap: .cghidEventTap)

        let steps = 20
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            let pt = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            guard let drag = CGEvent(mouseEventSource: nil, mouseType: dragType, mouseCursorPosition: pt, mouseButton: cgButton) else { continue }
            drag.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.01)
        }

        guard let up = CGEvent(mouseEventSource: nil, mouseType: upType, mouseCursorPosition: end, mouseButton: cgButton) else {
            throw InputError.eventCreationFailed
        }
        up.post(tap: .cghidEventTap)
    }

    /// Move cursor to position
    public func moveCursor(to point: CGPoint) throws {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) else {
            throw InputError.eventCreationFailed
        }
        event.post(tap: .cghidEventTap)
    }

    // MARK: - Private

    private func eventTypes(for button: MouseButton) -> (down: CGEventType, up: CGEventType, btn: CGMouseButton) {
        switch button {
        case .left: return (.leftMouseDown, .leftMouseUp, .left)
        case .right: return (.rightMouseDown, .rightMouseUp, .right)
        case .middle: return (.otherMouseDown, .otherMouseUp, .center)
        }
    }
}

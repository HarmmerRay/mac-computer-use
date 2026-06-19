import ApplicationServices
import CoreGraphics
import Foundation
import AppKit

/// Skyshot = Screenshot + AX Tree, the core data structure for computer use.
public struct Skyshot: Sendable {
    public let tree: [AXTreeNode]
    public let flatElements: [AXTreeNode]
    public let appName: String
    public let windowTitle: String?
    public let captureTimestamp: Date

    public init(tree: [AXTreeNode], flatElements: [AXTreeNode], appName: String, windowTitle: String?) {
        self.tree = tree
        self.flatElements = flatElements
        self.appName = appName
        self.windowTitle = windowTitle
        self.captureTimestamp = Date()
    }

    public var treeDescription: String {
        var lines = ["App: \(appName)"]
        if let wt = windowTitle { lines.append("Window: \(wt)") }
        lines.append("Elements (\(flatElements.count)):")
        lines.append("")
        for root in tree {
            lines.append(root.textRepresentation())
        }
        return lines.joined(separator: "\n")
    }
}

/// Wraps AXUIElement for cross-boundary use
public struct SendableAXUIElement: @unchecked Sendable {
    public let element: AXUIElement
    public init(_ element: AXUIElement) { self.element = element }
}

/// Captures Skyshots, caches element indices for subsequent actions.
public actor SkyshotCapture {
    private let treeWalker = AXTreeWalker()
    private var lastElementMap: [Int: SendableAXUIElement] = [:]
    private var lastAppPID: pid_t?

    public init() {}

    /// Capture AX tree (and optionally screenshot) for an app.
    public func capture(pid: pid_t, appName: String) -> Skyshot {
        let appElement = AXUIElement.applicationElement(pid: pid)
        let (roots, elementMap) = treeWalker.walk(appElement: appElement)

        self.lastElementMap = elementMap.mapValues { SendableAXUIElement($0) }
        self.lastAppPID = pid

        var flat: [AXTreeNode] = []
        for root in roots { flat.append(contentsOf: root.flatten()) }

        let windowTitle: String? = {
            let windows: [AXUIElement] = appElement.children
            return windows.first?.title
        }()

        return Skyshot(tree: roots, flatElements: flat, appName: appName, windowTitle: windowTitle)
    }

    /// Get the live AXUIElement for a given index
    public func element(atIndex index: Int) -> SendableAXUIElement? {
        lastElementMap[index]
    }

    /// Get center point of an element by index
    public func elementCenter(atIndex index: Int) -> CGPoint? {
        guard let wrapper = lastElementMap[index], let frame = wrapper.element.frame else { return nil }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// Try AX click actions (AXPress, AXOpen, AXConfirm) on element or its children.
    /// Returns true if any succeeded.
    public func tryClickAction(atIndex index: Int) -> Bool {
        guard let wrapper = lastElementMap[index] else { return false }
        let element = wrapper.element
        let clickActions = ["AXPress", "AXOpen", "AXConfirm"]

        // Try on element itself
        for action in clickActions {
            if element.actionNames.contains(action) {
                if (try? element.performAction(action)) != nil { return true }
            }
        }

        // Try on immediate children
        for child in element.children {
            for action in clickActions {
                if child.actionNames.contains(action) {
                    if (try? child.performAction(action)) != nil { return true }
                }
            }
        }

        return false
    }

    /// AX hit-test at screen position, then try AXPress up the ancestor chain
    public func tryClickAtPosition(_ point: CGPoint, pid: pid_t) -> Bool {
        let appElement = AXUIElement.applicationElement(pid: pid)
        guard let hitElement = appElement.elementAtPosition(point) else { return false }

        var candidate: AXUIElement? = hitElement
        for _ in 0..<4 {
            guard let el = candidate else { break }
            for action in ["AXPress", "AXOpen", "AXConfirm"] {
                if el.actionNames.contains(action) {
                    if (try? el.performAction(action)) != nil { return true }
                }
            }
            candidate = el.parent
        }
        return false
    }

    /// Set value on element by index (for text fields)
    public func setValue(atIndex index: Int, value: String) throws {
        guard let wrapper = lastElementMap[index] else {
            throw AXError.invalidElement
        }
        try wrapper.element.setValue(value as CFTypeRef)
    }

    /// Set value on the focused element
    public func setFocusedValue(_ value: String, pid: pid_t) -> Bool {
        let appElement = AXUIElement.applicationElement(pid: pid)
        guard let focused: AXUIElement = appElement.attribute(kAXFocusedUIElementAttribute) else { return false }
        let result = AXUIElementSetAttributeValue(focused, kAXValueAttribute as CFString, value as CFTypeRef)
        return result == .success
    }

    /// Get action names for element
    public func actionNames(atIndex index: Int) -> [String] {
        lastElementMap[index]?.element.actionNames ?? []
    }

    public var elementCount: Int { lastElementMap.count }
    public var appPID: pid_t? { lastAppPID }
}

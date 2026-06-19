import ApplicationServices
import AppKit
import CoreGraphics
import Foundation

/// Walks the AX tree of an application, building a filtered/collapsed node tree.
public final class AXTreeWalker: Sendable {
    public let maxDepth: Int
    public let maxNodes: Int

    public init(maxDepth: Int = 30, maxNodes: Int = 800) {
        self.maxDepth = maxDepth
        self.maxNodes = maxNodes
    }

    /// Walk the AX tree, returning root nodes and an element index map.
    public func walk(appElement: AXUIElement) -> (roots: [AXTreeNode], elementMap: [Int: AXUIElement]) {
        var counter = 0
        var elementMap: [Int: AXUIElement] = [:]
        var roots: [AXTreeNode] = []

        // Menu bar
        if let menuBar: AXUIElement = appElement.attribute(kAXMenuBarAttribute) {
            if let node = buildNode(element: menuBar, depth: 0, counter: &counter, elementMap: &elementMap) {
                roots.append(node)
            }
        }

        // Key window
        let windows: [AXUIElement] = appElement.children
        let keyWindow = windows.first { $0.role == "AXWindow" }
        if let window = keyWindow {
            if let node = buildNode(element: window, depth: 0, counter: &counter, elementMap: &elementMap) {
                roots.append(node)
            }
        }

        return (roots, elementMap)
    }

    private func buildNode(
        element: AXUIElement,
        depth: Int,
        counter: inout Int,
        elementMap: inout [Int: AXUIElement],
        skipOffscreenCheck: Bool = false
    ) -> AXTreeNode? {
        guard depth < maxDepth, counter < maxNodes else { return nil }
        guard let role = element.role else { return nil }
        if shouldSkip(role: role, element: element) { return nil }

        // Skip offscreen (but not top-level windows)
        if !skipOffscreenCheck && depth > 0, let frame = element.frame, isOffscreen(frame: frame) {
            return nil
        }

        let index = counter
        counter += 1
        elementMap[index] = element

        // Build children
        var childNodes: [AXTreeNode] = []
        let childElements = element.children
        let maxChildren = isListContainer(role: role) ? 30 : childElements.count
        let visibleChildren = Array(childElements.prefix(maxChildren))

        let rowHasTextField = (role == "AXRow") && visibleChildren.contains { $0.role == "AXTextField" }

        for child in visibleChildren {
            guard counter < maxNodes else { break }
            if role == "AXRow" && rowHasTextField && child.role == "AXStaticText" { continue }
            if let childNode = buildNode(element: child, depth: depth + 1, counter: &counter, elementMap: &elementMap, skipOffscreenCheck: skipOffscreenCheck) {
                childNodes.append(childNode)
            }
        }

        // Collapse pass-through containers
        if shouldCollapse(role: role, element: element, children: childNodes) {
            if childNodes.count == 1 { return childNodes[0] }
            if childNodes.isEmpty { return nil }
        }

        // Modal detection
        let modalSubroles: Set<String> = ["AXDialog", "AXSheet", "AXFloatingWindow", "AXSystemDialog"]
        let isModal = element.subrole.map { modalSubroles.contains($0) } ?? false

        // Label
        let nodeTitle: String? = {
            let base = bestLabel(element)
            if isModal {
                let tag = (element.subrole == "AXSheet") ? "[modal]" : "[dialog]"
                return base.map { "\(tag) \($0)" } ?? tag
            }
            return base
        }()

        let isSettable: Bool = {
            let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
            if textRoles.contains(role) { return element.isValueSettable }
            return false
        }()

        let actions = element.actionNames.filter { $0 == "AXRaise" }

        return AXTreeNode(
            index: index,
            role: simplifyRole(role),
            subrole: element.subrole,
            title: nodeTitle,
            value: truncateValue(element.axValue),
            axDescription: truncateLabel(element.axDescription),
            roleDescription: element.roleDescription,
            isSettable: isSettable,
            frame: element.frame,
            isEnabled: element.isEnabled,
            isFocused: element.isFocused,
            isModal: isModal,
            actions: actions,
            children: childNodes
        )
    }

    // MARK: - Filtering

    private func shouldSkip(role: String, element: AXUIElement) -> Bool {
        let skipRoles: Set<String> = [
            "AXUnknown", "AXSplitter", "AXGrowArea", "AXMatte",
            "AXRuler", "AXRulerMarker", "AXValueIndicator",
            "AXIncrementArrow", "AXDecrementArrow", "AXColumn", "AXScrollBar",
        ]
        if skipRoles.contains(role) { return true }
        if role == "AXButton" && element.title == nil && !element.isEnabled { return true }
        return false
    }

    private func isOffscreen(frame: CGRect) -> Bool {
        if frame.width <= 0 || frame.height <= 0 { return true }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return false }
        let totalBounds = screens.reduce(CGRect.null) { $0.union($1.frame) }
        return !frame.intersects(totalBounds)
    }

    private func isListContainer(role: String) -> Bool {
        ["AXOutline", "AXTable", "AXList", "AXBrowser", "AXGrid"].contains(role)
    }

    private func shouldCollapse(role: String, element: AXUIElement, children: [AXTreeNode]) -> Bool {
        if children.isEmpty && element.axValue == nil && element.actionNames.isEmpty {
            let alwaysCollapse: Set<String> = ["AXCell", "AXGroup", "AXLayoutArea", "AXLayoutItem", "AXSplitGroup", "AXRow"]
            if alwaysCollapse.contains(role) { return true }
        }
        let collapsible: Set<String> = ["AXCell", "AXLayoutArea", "AXLayoutItem"]
        if collapsible.contains(role) && element.title == nil && element.axValue == nil && children.count == 1 { return true }
        if role == "AXGroup" && element.title == nil && element.axValue == nil && children.count <= 1 { return true }
        return false
    }

    private func simplifyRole(_ role: String) -> String {
        role.hasPrefix("AX") ? String(role.dropFirst(2)) : role
    }

    private func bestLabel(_ element: AXUIElement) -> String? {
        var label: String?
        if let title = element.title, !title.isEmpty { label = title }
        else if let desc = element.axDescription, !desc.isEmpty { label = desc }
        guard let text = label else { return nil }
        var cleaned = truncateLabel(text) ?? text
        cleaned = cleaned.replacingOccurrences(of: "\n", with: " ")
        return cleaned
    }

    private func truncateLabel(_ text: String?) -> String? {
        guard let t = text, !t.isEmpty else { return nil }
        return t.count > 60 ? String(t.prefix(57)) + "..." : t
    }

    private func truncateValue(_ value: String?) -> String? {
        guard let v = value, !v.isEmpty else { return nil }
        return v.count > 80 ? String(v.prefix(80)) + "..." : v
    }
}

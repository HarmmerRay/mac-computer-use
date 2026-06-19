import CoreGraphics
import Foundation

/// A node in the AX tree, flattened for LLM consumption.
public struct AXTreeNode: Sendable {
    public let index: Int
    public let role: String
    public let subrole: String?
    public let title: String?
    public let value: String?
    public let axDescription: String?
    public let roleDescription: String?
    public let isSettable: Bool
    public let frame: CGRect?
    public let isEnabled: Bool
    public let isFocused: Bool
    public let isModal: Bool
    public let actions: [String]
    public let children: [AXTreeNode]

    public init(
        index: Int, role: String, subrole: String? = nil, title: String? = nil,
        value: String? = nil, axDescription: String? = nil, roleDescription: String? = nil,
        isSettable: Bool = false, frame: CGRect? = nil, isEnabled: Bool = true,
        isFocused: Bool = false, isModal: Bool = false,
        actions: [String] = [], children: [AXTreeNode] = []
    ) {
        self.index = index
        self.role = role
        self.subrole = subrole
        self.title = title
        self.value = value
        self.axDescription = axDescription
        self.roleDescription = roleDescription
        self.isSettable = isSettable
        self.frame = frame
        self.isEnabled = isEnabled
        self.isFocused = isFocused
        self.isModal = isModal
        self.actions = actions
        self.children = children
    }

    public var label: String? { title ?? axDescription ?? roleDescription }

    public var displayRole: String {
        if let rd = roleDescription, !rd.isEmpty { return rd }
        return role
    }

    /// Compact one-line description: "5 按钮 Choose Files"
    public var shortDescription: String {
        var parts: [String] = []
        var roleStr = displayRole
        if isSettable { roleStr += " (settable)" }
        parts.append("\(index) \(roleStr)")
        if let t = title, !t.isEmpty { parts.append(t) }
        var meta: [String] = []
        if let v = value, !v.isEmpty, v != title { meta.append("Value: \(v)") }
        if !isEnabled { meta.append("disabled") }
        if isModal { meta.append("[modal]") }
        if !meta.isEmpty { parts.append(meta.joined(separator: ", ")) }
        return parts.joined(separator: " ")
    }

    /// Recursive text with 4-space indent
    public func textRepresentation(indent: Int = 0) -> String {
        let prefix = String(repeating: "    ", count: indent)
        var lines = [prefix + shortDescription]
        for child in children {
            lines.append(child.textRepresentation(indent: indent + 1))
        }
        return lines.joined(separator: "\n")
    }

    /// Flatten tree into array
    public func flatten() -> [AXTreeNode] {
        var result = [self]
        for child in children { result.append(contentsOf: child.flatten()) }
        return result
    }
}

import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Parses xdotool-style key syntax: "super+c", "ctrl+shift+a", "Return", "Tab"
public struct KeySyntaxParser: Sendable {
    public init() {}

    public struct ParsedKey: Sendable {
        public let keyCode: CGKeyCode
        public let modifiers: CGEventFlags
    }

    public func parse(_ spec: String) throws -> ParsedKey {
        let parts = spec.split(separator: "+").map { String($0).trimmingCharacters(in: .whitespaces) }
        guard !parts.isEmpty else { throw InputError.eventCreationFailed }

        var modifiers: CGEventFlags = []
        let keyName = parts.last!

        for modifier in parts.dropLast() {
            switch modifier.lowercased() {
            case "super", "command", "cmd", "meta": modifiers.insert(.maskCommand)
            case "ctrl", "control": modifiers.insert(.maskControl)
            case "alt", "option", "opt": modifiers.insert(.maskAlternate)
            case "shift": modifiers.insert(.maskShift)
            case "fn", "function": modifiers.insert(.maskSecondaryFn)
            default: throw InputError.eventCreationFailed
            }
        }

        guard let keyCode = keyCodeForName(keyName) ?? keyCodeForCharacter(keyName) else {
            throw InputError.eventCreationFailed
        }

        return ParsedKey(keyCode: keyCode, modifiers: modifiers)
    }

    private func keyCodeForName(_ name: String) -> CGKeyCode? {
        Self.namedKeys[name.lowercased()]
    }

    private func keyCodeForCharacter(_ char: String) -> CGKeyCode? {
        guard char.count == 1 else { return nil }
        return Self.charKeys[char.lowercased()]
    }

    private static let namedKeys: [String: CGKeyCode] = [
        "return": CGKeyCode(kVK_Return), "enter": CGKeyCode(kVK_Return),
        "tab": CGKeyCode(kVK_Tab), "space": CGKeyCode(kVK_Space),
        "delete": CGKeyCode(kVK_Delete), "backspace": CGKeyCode(kVK_Delete),
        "forwarddelete": CGKeyCode(kVK_ForwardDelete),
        "escape": CGKeyCode(kVK_Escape), "esc": CGKeyCode(kVK_Escape),
        "up": CGKeyCode(kVK_UpArrow), "down": CGKeyCode(kVK_DownArrow),
        "left": CGKeyCode(kVK_LeftArrow), "right": CGKeyCode(kVK_RightArrow),
        "home": CGKeyCode(kVK_Home), "end": CGKeyCode(kVK_End),
        "pageup": CGKeyCode(kVK_PageUp), "pagedown": CGKeyCode(kVK_PageDown),
        "f1": CGKeyCode(kVK_F1), "f2": CGKeyCode(kVK_F2), "f3": CGKeyCode(kVK_F3),
        "f4": CGKeyCode(kVK_F4), "f5": CGKeyCode(kVK_F5), "f6": CGKeyCode(kVK_F6),
        "f7": CGKeyCode(kVK_F7), "f8": CGKeyCode(kVK_F8), "f9": CGKeyCode(kVK_F9),
        "f10": CGKeyCode(kVK_F10), "f11": CGKeyCode(kVK_F11), "f12": CGKeyCode(kVK_F12),
    ]

    private static let charKeys: [String: CGKeyCode] = [
        "a": CGKeyCode(kVK_ANSI_A), "b": CGKeyCode(kVK_ANSI_B),
        "c": CGKeyCode(kVK_ANSI_C), "d": CGKeyCode(kVK_ANSI_D),
        "e": CGKeyCode(kVK_ANSI_E), "f": CGKeyCode(kVK_ANSI_F),
        "g": CGKeyCode(kVK_ANSI_G), "h": CGKeyCode(kVK_ANSI_H),
        "i": CGKeyCode(kVK_ANSI_I), "j": CGKeyCode(kVK_ANSI_J),
        "k": CGKeyCode(kVK_ANSI_K), "l": CGKeyCode(kVK_ANSI_L),
        "m": CGKeyCode(kVK_ANSI_M), "n": CGKeyCode(kVK_ANSI_N),
        "o": CGKeyCode(kVK_ANSI_O), "p": CGKeyCode(kVK_ANSI_P),
        "q": CGKeyCode(kVK_ANSI_Q), "r": CGKeyCode(kVK_ANSI_R),
        "s": CGKeyCode(kVK_ANSI_S), "t": CGKeyCode(kVK_ANSI_T),
        "u": CGKeyCode(kVK_ANSI_U), "v": CGKeyCode(kVK_ANSI_V),
        "w": CGKeyCode(kVK_ANSI_W), "x": CGKeyCode(kVK_ANSI_X),
        "y": CGKeyCode(kVK_ANSI_Y), "z": CGKeyCode(kVK_ANSI_Z),
        "0": CGKeyCode(kVK_ANSI_0), "1": CGKeyCode(kVK_ANSI_1),
        "2": CGKeyCode(kVK_ANSI_2), "3": CGKeyCode(kVK_ANSI_3),
        "4": CGKeyCode(kVK_ANSI_4), "5": CGKeyCode(kVK_ANSI_5),
        "6": CGKeyCode(kVK_ANSI_6), "7": CGKeyCode(kVK_ANSI_7),
        "8": CGKeyCode(kVK_ANSI_8), "9": CGKeyCode(kVK_ANSI_9),
        "-": CGKeyCode(kVK_ANSI_Minus), "=": CGKeyCode(kVK_ANSI_Equal),
        "[": CGKeyCode(kVK_ANSI_LeftBracket), "]": CGKeyCode(kVK_ANSI_RightBracket),
        "\\": CGKeyCode(kVK_ANSI_Backslash), ";": CGKeyCode(kVK_ANSI_Semicolon),
        "'": CGKeyCode(kVK_ANSI_Quote), ",": CGKeyCode(kVK_ANSI_Comma),
        ".": CGKeyCode(kVK_ANSI_Period), "/": CGKeyCode(kVK_ANSI_Slash),
        "`": CGKeyCode(kVK_ANSI_Grave),
    ]
}

/// Keyboard controller — type via CGEvent Unicode (bypasses IME), press keys.
public struct KeyboardController: Sendable {
    private let parser = KeySyntaxParser()

    public init() {}

    /// Type text using CGEvent Unicode keyboard events.
    /// This bypasses the input method editor (IME) entirely.
    public func typeText(_ text: String) throws {
        let maxUTF16Units = 15
        let utf16 = Array(text.utf16)
        var offset = 0

        while offset < utf16.count {
            let remaining = utf16.count - offset
            let chunkLen = min(remaining, maxUTF16Units)
            let chars = Array(utf16[offset..<(offset + chunkLen)])

            guard let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) else {
                throw InputError.eventCreationFailed
            }
            keyDown.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
            keyDown.post(tap: .cghidEventTap)

            guard let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else {
                throw InputError.eventCreationFailed
            }
            keyUp.post(tap: .cghidEventTap)

            offset += chunkLen
            if offset < utf16.count { Thread.sleep(forTimeInterval: 0.03) }
        }
    }

    /// Press a key combination (xdotool syntax: "super+c", "Return", "ctrl+shift+a")
    public func pressKey(_ spec: String) throws {
        let parsed = try parser.parse(spec)

        guard let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: parsed.keyCode, keyDown: true) else {
            throw InputError.eventCreationFailed
        }
        keyDown.flags = parsed.modifiers
        keyDown.post(tap: .cghidEventTap)

        guard let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: parsed.keyCode, keyDown: false) else {
            throw InputError.eventCreationFailed
        }
        keyUp.flags = parsed.modifiers
        keyUp.post(tap: .cghidEventTap)
    }
}

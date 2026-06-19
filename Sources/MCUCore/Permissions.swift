import ApplicationServices
import AppKit
import Foundation

/// Permission checker for Accessibility and Screen Recording.
public struct PermissionChecker: Sendable {
    public init() {}

    public enum Status: String {
        case granted, denied
    }

    public func accessibilityStatus() -> Status {
        let opts: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
        let trusted = AXIsProcessTrustedWithOptions(opts as CFDictionary)
        return trusted ? .granted : .denied
    }

    public func screenRecordingStatus() -> Status {
        // CGPreflightScreenCaptureAccess returns true if already granted
        if CGPreflightScreenCaptureAccess() { return .granted }
        return .denied
    }

    public func allGranted() -> Bool {
        accessibilityStatus() == .granted && screenRecordingStatus() == .granted
    }

    public func requestAccessibility() {
        let opts: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(opts as CFDictionary)
    }

    public func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
    }

    public func printStatus() {
        print("Permissions:")
        print("  Accessibility: \(accessibilityStatus().rawValue)")
        print("  Screen Recording: \(screenRecordingStatus().rawValue)")
        if !allGranted() {
            print("\n⚠️  Missing permissions! Run: mcu permissions --request")
        }
    }

    /// Find the real binary path (not a symlink) for permission troubleshooting
    public static func realBinaryPath() -> String {
        let execPath = CommandLine.arguments.first ?? ""
        // Resolve symlinks
        let resolved = URL(fileURLWithPath: execPath).resolvingSymlinksInPath()
        return resolved.path
    }
}

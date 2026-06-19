import ScreenCaptureKit
import CoreGraphics
import AppKit
import Foundation

public enum CaptureError: Error, Sendable {
    case noContent
    case windowNotFound(String)
    case captureFailed(String)
}

public struct ScreenCapture: Sendable {
    public init() {}

    /// Capture a screenshot of a specific window by PID
    public func captureWindow(pid: pid_t) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let appWindows = content.windows.filter { $0.owningApplication?.processID == pid }

        guard let window = selectWindow(from: appWindows) else {
            throw CaptureError.windowNotFound("No window found for PID \(pid)")
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.scalesToFit = false
        config.showsCursor = false
        config.captureResolution = .best
        config.width = Int(window.frame.width) * 2
        config.height = Int(window.frame.height) * 2

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// Capture the full screen
    public func captureScreen() async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else {
            throw CaptureError.noContent
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.scalesToFit = false
        config.showsCursor = true
        config.captureResolution = .best

        if let screen = NSScreen.main {
            config.width = Int(screen.frame.width) * 2
            config.height = Int(screen.frame.height) * 2
        }

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private func selectWindow(from windows: [SCWindow]) -> SCWindow? {
        let real = windows.filter { w in
            w.frame.width >= 200 && w.frame.height >= 200
        }
        let onScreen = real.filter { $0.isOnScreen }
        return (onScreen.isEmpty ? real : onScreen)
            .sorted { $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height }
            .first
    }
}

// MARK: - CGImage helpers

public extension CGImage {
    func savePNG(to path: String) -> Bool {
        let rep = NSBitmapImageRep(cgImage: self)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        return FileManager.default.createFile(atPath: path, contents: data)
    }

    func saveJPEG(to path: String, quality: Double = 0.8) -> Bool {
        let rep = NSBitmapImageRep(cgImage: self)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]) else { return false }
        return FileManager.default.createFile(atPath: path, contents: data)
    }

    func base64JPEG(quality: Double = 0.7) -> String? {
        let rep = NSBitmapImageRep(cgImage: self)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]) else { return nil }
        return data.base64EncodedString()
    }
}

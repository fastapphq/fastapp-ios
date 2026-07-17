import Foundation

/// One captured screen frame.
public struct CapturedFrame {
    public let jpegData: Data
    public let timestamp: Date
    public let sessionID: String
    public let width: CGFloat
    public let height: CGFloat
}

/// Where captured frames go. Point this at your own upload backend, or keep frames
/// on disk / in a callback. First-party — no third party involved.
public protocol FrameSink: AnyObject {
    func record(_ frame: CapturedFrame)
}

/// Writes each frame as a JPEG into a directory (defaults to a session folder in Caches).
public final class DiskFrameSink: FrameSink {
    private let directory: URL
    private let fileManager = FileManager.default

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            self.directory = caches.appendingPathComponent("FastAppSessionReplay", isDirectory: true)
        }
        try? fileManager.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    public func record(_ frame: CapturedFrame) {
        let ms = Int(frame.timestamp.timeIntervalSince1970 * 1000)
        let url = directory.appendingPathComponent("\(frame.sessionID)-\(ms).jpg")
        try? frame.jpegData.write(to: url)
    }

    /// Captured frame files for the current session, oldest first.
    public func frames(for sessionID: String) -> [URL] {
        let all = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(sessionID) }.sorted { $0.path < $1.path }
    }
}

/// Hands frames to a closure — useful for wiring your own uploader or tests.
public final class CallbackFrameSink: FrameSink {
    private let handler: (CapturedFrame) -> Void
    public init(_ handler: @escaping (CapturedFrame) -> Void) { self.handler = handler }
    public func record(_ frame: CapturedFrame) { handler(frame) }
}

import UIKit

/// First-party session replay — periodically snapshots the app's key window and
/// sends privacy-masked JPEG frames to a `FrameSink`. Our own implementation; no
/// third-party SDK.
///
/// Privacy by default: secure text fields and any views you register via
/// `mask(_:)` are painted over before the frame leaves the device.
///
/// ```swift
/// let recorder = SessionRecorder(sink: DiskFrameSink())
/// recorder.start()
/// // mark sensitive views:
/// recorder.mask(cardNumberField)
/// ```
@MainActor
public final class SessionRecorder {
    public struct Options {
        /// Seconds between snapshots.
        public var interval: TimeInterval
        /// JPEG compression quality (0…1). Lower = smaller frames.
        public var jpegQuality: CGFloat
        /// Downscale factor applied to the capture (0…1). 0.5 halves resolution.
        public var scale: CGFloat
        /// Automatically mask any `UITextField` with `isSecureTextEntry`.
        public var maskSecureText: Bool

        public init(
            interval: TimeInterval = 1.0,
            jpegQuality: CGFloat = 0.4,
            scale: CGFloat = 0.5,
            maskSecureText: Bool = true
        ) {
            self.interval = interval
            self.jpegQuality = jpegQuality
            self.scale = scale
            self.maskSecureText = maskSecureText
        }
    }

    public let sessionID: String
    private let sink: FrameSink
    private let options: Options
    private var timer: Timer?
    private let maskedViews = NSHashTable<UIView>.weakObjects()

    public init(sink: FrameSink, options: Options = Options(), sessionID: String = UUID().uuidString) {
        self.sink = sink
        self.options = options
        self.sessionID = sessionID
    }

    /// Begin periodic capture.
    public func start() {
        guard timer == nil else { return }
        let t = Timer.scheduledTimer(withTimeInterval: options.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.captureFrame() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Stop capture.
    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Register a view to be masked (painted over) in every frame.
    public func mask(_ view: UIView) {
        maskedViews.add(view)
    }

    // MARK: - Capture

    private func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    func captureFrame() {
        guard let window = keyWindow(), window.bounds.width > 0 else { return }

        let format = UIGraphicsImageRendererFormat()
        format.scale = max(0.1, min(1, options.scale)) * window.screen.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)

        let image = renderer.image { ctx in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            // Paint masks on top.
            UIColor.black.setFill()
            for frame in maskFrames(in: window) {
                ctx.cgContext.fill(frame)
            }
        }

        guard let data = image.jpegData(compressionQuality: options.jpegQuality) else { return }
        sink.record(CapturedFrame(
            jpegData: data,
            timestamp: Date(),
            sessionID: sessionID,
            width: image.size.width,
            height: image.size.height
        ))
    }

    /// Frames (in window coordinates) of everything that must be masked.
    private func maskFrames(in window: UIWindow) -> [CGRect] {
        var rects: [CGRect] = []
        collect(view: window, root: window, into: &rects)
        return rects
    }

    private func collect(view: UIView, root: UIView, into rects: inout [CGRect]) {
        if view.isHidden || view.alpha == 0 { return }

        let isSecure = options.maskSecureText
            && (view as? UITextField)?.isSecureTextEntry == true
        if isSecure || maskedViews.contains(view) {
            rects.append(view.convert(view.bounds, to: root))
            return // no need to descend into a masked subtree
        }
        for sub in view.subviews {
            collect(view: sub, root: root, into: &rects)
        }
    }
}

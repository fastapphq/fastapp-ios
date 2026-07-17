import Foundation

/// Uploads each captured frame to your FastApp server at `{baseURL}/frames` as a
/// multipart/form-data request (fields: `session_id`, `timestamp`, `width`,
/// `height`; file field: `frame`). Fire-and-forget; failures are ignored so
/// capture never blocks the UI.
public final class NetworkFrameSink: FrameSink {
    private let endpoint: URL
    private let headers: [String: String]
    private let session: URLSession

    public init(baseURL: URL, headers: [String: String] = [:], session: URLSession = .shared) {
        self.endpoint = baseURL.appendingPathComponent("frames")
        self.headers = headers
        self.session = session
    }

    public func record(_ frame: CapturedFrame) {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        let boundary = "FastAppBoundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }

        let ms = Int(frame.timestamp.timeIntervalSince1970 * 1000)
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n")
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            body.append("\(value)\r\n")
        }
        field("session_id", frame.sessionID)
        field("timestamp", String(ms))
        field("width", String(Int(frame.width)))
        field("height", String(Int(frame.height)))

        body.append("--\(boundary)\r\n")
        body.append("Content-Disposition: form-data; name=\"frame\"; filename=\"\(frame.sessionID)-\(ms).jpg\"\r\n")
        body.append("Content-Type: image/jpeg\r\n\r\n")
        body.append(frame.jpegData)
        body.append("\r\n--\(boundary)--\r\n")

        request.httpBody = body
        session.dataTask(with: request).resume()
    }
}

private extension Data {
    mutating func append(_ string: String) {
        if let d = string.data(using: .utf8) { append(d) }
    }
}

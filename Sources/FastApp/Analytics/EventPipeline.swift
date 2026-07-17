import Foundation

/// Buffers events and flushes them in batches to an `EventTransport`.
/// Flushes when the buffer reaches `batchSize`, or on explicit `flush()`.
actor EventPipeline {
    private let transport: EventTransport
    private let batchSize: Int
    private var buffer: [FastAppEvent] = []

    init(transport: EventTransport, batchSize: Int = 20) {
        self.transport = transport
        self.batchSize = max(1, batchSize)
    }

    func enqueue(_ event: FastAppEvent) {
        buffer.append(event)
        if buffer.count >= batchSize {
            let batch = buffer
            buffer.removeAll()
            Task { try? await transport.send(batch) }
        }
    }

    /// Deliver anything buffered right now (call on app background / logout).
    func flush() async {
        guard !buffer.isEmpty else { return }
        let batch = buffer
        buffer.removeAll()
        try? await transport.send(batch)
    }

    /// Test hook.
    var pendingCount: Int { buffer.count }
}

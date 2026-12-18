import Foundation

/// A subscription can occupy five slots. Reserve the sixth for manual taps.
/// A cancelled job can finish after a replacement with the same server ID.
public struct PingQueue<Value> {
    public struct Job {
        public let id: UUID
        public let value: Value
        public let deadline: TimeInterval?
        fileprivate let token = UUID()
    }

    public private(set) var ids: Set<UUID> = []
    public private(set) var batchIDs: Set<UUID> = []
    private var pending: [Job] = []
    private var running: [UUID: UUID] = [:]

    public init() {}

    public mutating func enqueue(_ id: UUID, _ value: Value, deadline: TimeInterval? = nil) {
        guard ids.insert(id).inserted else { return }
        if deadline != nil { batchIDs.insert(id) }
        let job = Job(id: id, value: value, deadline: deadline)
        if deadline == nil, let firstBatch = pending.firstIndex(where: { $0.deadline != nil }) {
            pending.insert(job, at: firstBatch)
        } else {
            pending.append(job)
        }
    }

    public mutating func dropExpired(at now: TimeInterval) -> Bool {
        guard let nextBatch = pending.first(where: { $0.deadline != nil }),
              let deadline = nextBatch.deadline, deadline <= now else { return false }
        let expired = Set(pending.compactMap { job -> UUID? in
            guard let deadline = job.deadline, deadline <= now else { return nil }
            return job.id
        })
        cancel(expired)
        return true
    }

    public mutating func take() -> Job? {
        guard let job = pending.first, running.count < 6 else { return nil }
        if job.deadline != nil && running.keys.filter({ batchIDs.contains($0) }).count >= 5 { return nil }
        pending.removeFirst()
        running[job.id] = job.token
        return job
    }

    public mutating func finish(_ job: Job) -> Bool {
        guard running[job.id] == job.token else { return false }
        running[job.id] = nil
        ids.remove(job.id)
        batchIDs.remove(job.id)
        return true
    }

    public mutating func cancel(_ stopped: Set<UUID>) {
        pending.removeAll { stopped.contains($0.id) }
        for id in stopped { running[id] = nil }
        ids.subtract(stopped)
        batchIDs.subtract(stopped)
    }
}

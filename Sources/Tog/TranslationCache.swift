import Foundation

/// A bounded, process-local cache of completed translations. No selection is
/// serialized. Even an idle app releases expired entries.
@MainActor
final class TranslationCache {
    static let shared = TranslationCache()

    struct Key: Hashable {
        let input: Data
        let source: String
        let target: String
        let engine: TranslationEngine
        let task: String

        init(_ request: LookupRequest, engine: TranslationEngine, task: String = "translate") {
            input = Data(request.text.utf8)
            source = request.source.rawValue
            target = request.target.rawValue
            self.engine = engine
            self.task = task
        }
    }

    private struct Entry {
        let text: String
        let expires: ContinuousClock.Instant
    }

    private var storage: [Key: Entry] = [:]
    private var expiry: Task<Void, Never>?
    private let capacity: Int
    private let lifetime: Duration
    private(set) var generation = 0

    init(capacity: Int = 64, lifetime: Duration = .seconds(180)) {
        self.capacity = max(1, capacity)
        self.lifetime = lifetime
    }

    deinit { expiry?.cancel() }

    func value(for key: Key) -> String? {
        guard let item = storage[key], item.expires > .now else { return nil }
        return item.text
    }

    func insert(_ text: String, for key: Key, generation: Int) {
        guard generation == self.generation, !text.isEmpty else { return }
        if storage[key] == nil, storage.count >= capacity,
           let oldest = storage.min(by: { $0.value.expires < $1.value.expires }) {
            storage[oldest.key] = nil
        }
        storage[key] = Entry(text: text, expires: .now + lifetime)
        if expiry == nil { scheduleExpiry() }
    }

    func removeAll() {
        generation += 1
        expiry?.cancel()
        expiry = nil
        storage.removeAll()
    }

    private func scheduleExpiry() {
        guard let deadline = storage.values.map(\.expires).min() else {
            expiry = nil
            return
        }
        expiry = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard let self, !Task.isCancelled else { return }
            storage = storage.filter { $0.value.expires > .now }
            scheduleExpiry()
        }
    }
}

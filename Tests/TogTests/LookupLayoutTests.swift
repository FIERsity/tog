import Foundation
import Testing
@testable import Tog

@Suite("Lookup popovers")
struct LookupLayoutTests {
    @Test("Short selections shrink, screen limits win, long comparisons reserve equal space")
    @MainActor func sizing() throws {
        let limit = CGSize(width: 348, height: 388)
        let short = LookupRequest("Hello there!")
        let long = LookupRequest(String(repeating: "The boats drift with the tide. ", count: 15))
        #expect(LookupLayout.size(short, limit: limit).width < limit.width)
        #expect(LookupLayout.size(long, limit: limit) == limit)
        let narrow = CGSize(width: 252, height: 200)
        #expect(LookupLayout.size(LookupRequest("environment"), limit: narrow) == narrow)
        #expect(LookupLayout.paneHeight(for: short, count: 3, available: 316) == nil)
        let height = try #require(LookupLayout.paneHeight(for: long, count: 3, available: 316))
        #expect(height * 3 + 20 <= 316)
        #expect(LookupLayout.paneHeight(for: long, count: 3, available: 170) == nil)
        #expect(LookupLayout.paneHeight(for: long, count: 5, available: 316) == nil)
    }

    @Test("Only byte-identical final translations can fold, in configured order")
    func grouping() {
        let model = TranslationEngine.magpie("one/flash")
        let order: [TranslationEngine] = [model, .google, .youdao]
        var results: [TranslationEngine: TranslationBatch.State] = [
            .google: .finished("译文。"), .youdao: .loading("译文"), model: .finished("译文")
        ]
        func groups(_ merge: Bool) -> [[TranslationEngine]] {
            TranslationRow.group(order, results: results, merge: merge).map(\.engines)
        }
        #expect(groups(true) == [[model], [.google], [.youdao]])
        results[.youdao] = .finished("译文 ")
        #expect(groups(true).count == 3)
        results[.youdao] = .finished("译文")
        #expect(groups(true) == [[model, .youdao], [.google]])
        #expect(groups(false) == [[model], [.google], [.youdao]])
        results[.google] = .finished("译文")
        #expect(groups(true) == [order])
    }

    @Test("Cache isolates selections, full model IDs and tasks, and ignores writes after clearing")
    @MainActor func isolation() {
        let cache = TranslationCache(capacity: 2)
        let request = LookupRequest("The boats drift with the tide.")
        let first = TranslationEngine.magpie("one/flash")
        let a = TranslationCache.Key(request, engine: first)
        let b = TranslationCache.Key(request, engine: .magpie("two/flash"))
        let c = TranslationCache.Key(request, engine: first, task: "explain")
        let generation = cache.generation
        cache.insert("A", for: a, generation: generation)
        #expect(cache.value(for: .init(LookupRequest(request.text + "!"), engine: first)) == nil)
        #expect(cache.value(for: b) == nil)
        #expect(cache.value(for: c) == nil)
        cache.insert("B", for: b, generation: generation)
        cache.insert("C", for: c, generation: generation)
        #expect(cache.value(for: a) == nil)
        #expect(cache.value(for: b) == "B")
        cache.removeAll()
        cache.insert("late", for: c, generation: generation)
        #expect(cache.value(for: b) == nil)
        #expect(cache.value(for: c) == nil)
    }

    @Test("Non-streaming Magpie responses with a length cutoff cannot become cache hits")
    func truncatedResponse() throws {
        let truncated = Data(#"{"choices":[{"message":{"content":"half"},"finish_reason":"length"}]}"#.utf8)
        let complete = Data(#"{"choices":[{"message":{"content":"full"},"finish_reason":"stop"}]}"#.utf8)
        #expect(throws: URLError.self) { try MagpieTranslator.completedText(truncated) }
        #expect(try MagpieTranslator.completedText(complete) == "full")
    }

    @Test("Cached translations expire even without a new query")
    @MainActor func expiry() async throws {
        let cache = TranslationCache(lifetime: .milliseconds(40))
        let key = TranslationCache.Key(LookupRequest("A short sentence."), engine: .youdao)
        cache.insert("译文", for: key, generation: cache.generation)
        #expect(cache.value(for: key) == "译文")
        try await Task.sleep(for: .milliseconds(80))
        #expect(cache.value(for: key) == nil)
    }

    @Test("Reopen reuses successful engines only, new engines run once and late callbacks cannot overwrite retries")
    @MainActor func staggeredResults() async throws {
        let cache = TranslationCache()
        let input = LookupRequest("A short sentence.")
        let model = TranslationEngine.magpie("one/flash")
        var starts: [TranslationEngine: Int] = [:]
        var streams: [TranslationBatch.Partial] = []
        func session() -> TranslationBatch {
            TranslationBatch(request: input, dictionary: OxfordDictionary(), cache: cache, timeout: .milliseconds(300)) { engine, partial in
                starts[engine, default: 0] += 1
                if engine == model { streams.append(partial) }
                return DelayedTranslation(delay: engine == model ? .seconds(5) : .milliseconds(10))
            }
        }
        let first = session()
        first.show([model, .youdao])
        streams[0]("partial")
        let deadline = ContinuousClock.now + .seconds(3)
        while case .loading = first.results[model] {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case let .failed(error as URLError) = first.results[model], error.code == .timedOut,
              case .finished("译文") = first.results[.youdao] else {
            Issue.record("Timeout must only affect the slow model")
            return
        }
        #expect(cache.value(for: .init(input, engine: model)) == nil)
        first.retry(model)
        let retry = try #require(streams.last)
        retry("new")
        streams[0]("stale")
        guard case .loading("new") = first.results[model] else {
            Issue.record("A stale callback overwrote the new attempt")
            return
        }
        first.close()
        retry("late")
        let next = session()
        defer { next.close() }
        next.show([.youdao, model, .google])
        next.show([.google, model, .youdao])
        guard case .finished("译文") = next.results[.youdao] else {
            Issue.record("The result should be available synchronously from cache")
            return
        }
        #expect(starts == [.youdao: 1, model: 3, .google: 1])
    }
}

private struct DelayedTranslation: TranslationProvider {
    let delay: Duration
    func translate(_ request: LookupRequest) async throws -> String {
        try await Task.sleep(for: delay)
        return "译文"
    }
}

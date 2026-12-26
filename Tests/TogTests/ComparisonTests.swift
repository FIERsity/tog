import Foundation
import Testing
@testable import Tog

@Suite("Translation comparison")
struct ComparisonTests {
    @Test("Default comparison takes a snapshot and different models remain independent")
    func settings() throws {
        let name = "tog.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = EnginePreferences(defaults: defaults)
        let first = TranslationEngine.magpie("provider/first")
        let second = TranslationEngine.magpie("provider/second")
        settings.select(first)
        #expect(settings.comparison == [first, .youdao])
        #expect(!settings.compareByDefault)
        settings.toggleComparison(second)
        settings.setCompareByDefault(true)
        settings.select(.youdao)
        #expect(settings.current == .youdao)
        #expect(settings.comparison == [first, .youdao, second])
        settings.toggleComparison(.youdao)
        #expect(settings.comparison == [first, second])
        #expect(settings.compareByDefault)
        settings.toggleComparison(first)
        #expect(settings.comparison == [second])
        #expect(!settings.compareByDefault)
        settings.setCompareByDefault(true)
        #expect(!settings.compareByDefault)
        settings.toggleComparison(first)
        #expect(settings.comparison == [second, first])
        #expect(!settings.compareByDefault)
    }

    @Test("Moving models preserves the default, saves ordering and rejects stale drops")
    func order() throws {
        let name = "tog.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = EnginePreferences(defaults: defaults)
        let a = TranslationEngine.magpie("a/model")
        let b = TranslationEngine.magpie("b/model")
        prefs.select(a)
        let initial: [TranslationEngine] = [a, .youdao, b]
        prefs.setComparison(initial)
        prefs.setCompareByDefault(true)
        prefs.moveComparison(initial, from: [0], to: 3)
        let reopened = EnginePreferences(defaults: defaults)
        #expect(reopened.comparison == [.youdao, b, a])
        #expect(reopened.current == a && reopened.compareByDefault)
        #expect(reopened.lookupChoices == [.youdao, a, b])
        prefs.moveComparison(initial, from: [2], to: 0)
        prefs.moveComparison(prefs.comparison, from: [5], to: 0)
        prefs.moveComparison(prefs.comparison, from: [0], to: 5)
        #expect(prefs.comparison == [.youdao, b, a])
        prefs.moveComparison(prefs.comparison, from: [1], to: 0)
        #expect(prefs.comparison == [b, .youdao, a])
        prefs.toggleComparison(b)
        #expect(!prefs.lookupChoices.contains(b))
    }

    @Test("Removing Google credentials disables an incomplete comparison")
    func credentials() throws {
        let name = "tog.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = EnginePreferences(defaults: defaults)
        settings.setGoogleConfigured(true)
        settings.setComparison([.google, .youdao, .google])
        settings.setCompareByDefault(true)
        #expect(settings.comparison == [.google, .youdao])
        settings.setGoogleConfigured(false)
        settings.setGoogleConfigured(true)
        #expect(settings.comparison == [.youdao])
        #expect(!settings.compareByDefault)
    }

    @Test("Display labels disambiguate models with the same name")
    func labels() {
        let models: [TranslationEngine] = [.magpie("aa/deepseek-flash"), .magpie("bb/deepseek-flash")]
        #expect(models.first?.modelName == "DeepSeek Flash")
        #expect(models[0].displayName(in: models) != models[1].displayName(in: models))
        for model in models { #expect(TranslationEngine(identifier: model.identifier) == model) }
    }

    @Test("Stream shows only translation content and requires a final event")
    func streaming() throws {
        var stream = MagpieStream()
        let ignored = try stream.append(#"data: {"choices":[{"delta":{"role":"assistant","reasoning_content":"private"}}]}"#)
        #expect(!ignored)
        _ = try stream.append(#"data: {"choices":[{"delta":{"content":"城市"}}]}"#)
        #expect(stream.text == "城市")
        #expect(throws: URLError.self) { try stream.result() }
        _ = try stream.append(#"data: {"choices":[{"delta":{"content":"绿地"},"finish_reason":"stop"}]}"#)
        #expect(try stream.result() == "城市绿地")
        var truncated = MagpieStream()
        #expect(throws: URLError.self) {
            try truncated.append(#"data: {"choices":[{"delta":{"content":"half"},"finish_reason":"length"}]}"#)
        }
    }

    @Test("A failed engine retries alone and switching modes reuses completed results")
    @MainActor func independentRetry() async throws {
        var attempts: [TranslationEngine: Int] = [:]
        let session = TranslationBatch(request: LookupRequest("A short sentence."), dictionary: OxfordDictionary()) { engine, _ in
            attempts[engine, default: 0] += 1
            return TestTranslation(fail: engine == .google && attempts[engine] == 1)
        }
        defer { session.close() }
        func waitForResults() async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while session.results.values.contains(where: { if case .loading = $0 { true } else { false } }) {
                guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
                try await Task.sleep(for: .milliseconds(5))
            }
        }
        session.show([.youdao])
        session.show([.google, .youdao])
        try await waitForResults()
        guard case .finished("译文") = session.results[.youdao], case .failed = session.results[.google] else {
            Issue.record("A failing engine must leave the other result visible")
            return
        }
        session.retry(.youdao)
        session.retry(.google)
        session.retry(.google)
        try await waitForResults()
        session.show([.youdao])
        session.show([.google, .youdao])
        guard case .finished("译文") = session.results[.google] else {
            Issue.record("Retry should replace only the failure")
            return
        }
        #expect(attempts == [.google: 2, .youdao: 1])
    }

    @Test("Only a missing Chinese gloss uses the preferred single translator, preserving the reading")
    @MainActor func wordFallback() async throws {
        let engine = TranslationEngine.magpie("sample/model")
        let request = LookupRequest("木漏れ日")
        let cache = TranslationCache()
        var calls: [TranslationEngine] = []
        func make(_ meanings: String) -> TranslationBatch {
            let dictionary = WordFixture(entry: TogWord(phonetic: "こもれび", meanings: meanings))
            return TranslationBatch(request: request, dictionary: dictionary, cache: cache) { item, _ in
                calls.append(item)
                return TestTranslation(fail: false)
            }
        }
        let local = make("透过树叶的阳光")
        await local.lookupWord(fallback: engine)
        #expect(local.results.isEmpty)
        #expect(calls.isEmpty)
        let missing = make("")
        defer { missing.close() }
        await missing.lookupWord(fallback: engine)
        await missing.lookupWord(fallback: engine)
        #expect(missing.word?.phonetic == "こもれび")
        #expect(calls == [engine])
        let deadline = ContinuousClock.now + .seconds(2)
        while case .loading = missing.results[engine] {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(5))
        }
        let repeated = make("sunlight")
        await repeated.lookupWord(fallback: engine)
        guard case .finished("译文") = repeated.results[engine] else {
            Issue.record("A cache hit should be immediately available for a non-Chinese gloss")
            return
        }
        let manual = make("")
        await manual.lookupWord(fallback: nil)
        #expect(manual.results.isEmpty)
        manual.show([.youdao, .google], onlineWord: true)
        #expect(manual.results.isEmpty)
        manual.show([engine], onlineWord: true)
        #expect(manual.results.count == 1)
        #expect(calls == [engine])
    }

    @Test("A closed popup or a Chinese-to-English lookup never triggers Chinese definition fallback")
    @MainActor func preventFallback() async {
        for input in ["木漏れ日", "木"] {
            let session = TranslationBatch(request: LookupRequest(input), dictionary: WordFixture(entry: TogWord())) { _, _ in
                Issue.record("Unexpected online request")
                return TestTranslation(fail: false)
            }
            if input == "木漏れ日" { session.close() }
            await session.lookupWord(fallback: .google)
            #expect(session.results.isEmpty)
        }
    }

    @Test("A word, an oversized selection and a closed popup cannot start online comparisons")
    @MainActor func guards() {
        for input in ["environment", String(repeating: "a ", count: 2600)] {
            let session = TranslationBatch(request: LookupRequest(input), dictionary: OxfordDictionary())
            session.show([.youdao, .google])
            #expect(session.results.isEmpty)
            session.close()
            session.show([.youdao], onlineWord: true)
            #expect(session.results.isEmpty)
        }
    }
}

private struct TestTranslation: TranslationProvider {
    let fail: Bool

    func translate(_ request: LookupRequest) async throws -> String {
        if fail { throw URLError(.notConnectedToInternet) }
        return "译文"
    }
}

private struct WordFixture: DictionaryProvider {
    let entry: TogWord
    func lookup(_ term: String) async -> TogWord { entry }
}

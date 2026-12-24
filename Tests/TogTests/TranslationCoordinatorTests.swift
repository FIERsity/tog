//
//  TranslationCoordinatorTests.swift
//  TogTests
//

import Foundation
import NaturalLanguage
import Testing
@testable import Tog

// MARK: - TranslationCoordinatorTests

@Suite("Tog translation routing")
struct TranslationCoordinatorTests {
    @Test("An unknown word stays local until the user chooses online translation")
    func dictionaryMiss() async throws {
        let probe = RoutingProbe()
        let coordinator = TranslationCoordinator(dictionary: probe, translator: probe)
        let request = LookupRequest("“drift”")
        #expect(request.text == "drift")
        guard case let .word(entry) = try await coordinator.query(request) else {
            Issue.record("A single word should only consult the dictionary")
            return
        }
        #expect(entry.meanings.isEmpty)
        #expect(await probe.calls == ["dictionary"])
        _ = try await coordinator.query(request, onlineWord: true)
        #expect(await probe.calls == ["dictionary", "translator"])
    }

    @Test("Phrases and Chinese sentences use the requested direction")
    func directions() async throws {
        let probe = RoutingProbe()
        let coordinator = TranslationCoordinator(dictionary: probe, translator: probe)
        for text in ["climate change", "The boats drift with the tide.", "城市绿地有助于降温。"] {
            let request = LookupRequest(text)
            #expect(!request.isWord)
            #expect(request.target == (text.hasPrefix("城市") ? .english : .simplifiedChinese))
            _ = try await coordinator.query(request)
        }
        #expect(await probe.calls == ["translator", "translator", "translator"])
    }

    @Test("Invalid input is rejected before either provider is called")
    func length() async {
        let probe = RoutingProbe()
        let coordinator = TranslationCoordinator(dictionary: probe, translator: probe)
        await #expect(throws: TranslationCoordinator.Failure.empty) {
            try await coordinator.query(LookupRequest(""))
        }
        await #expect(throws: TranslationCoordinator.Failure.tooLong) {
            try await coordinator.query(LookupRequest(String(repeating: "🐕", count: 2501)))
        }
        #expect(await probe.calls.isEmpty)
    }

    @Test("A cancelled request never returns a stale result")
    func cancellation() async {
        let probe = RoutingProbe()
        let coordinator = TranslationCoordinator(dictionary: probe, translator: probe)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await coordinator.query(LookupRequest("a phrase"))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await probe.calls.isEmpty)
    }
}

// MARK: - RoutingProbe

private actor RoutingProbe: DictionaryProvider, TranslationProvider {
    private(set) var calls: [String] = []

    func lookup(_ term: String) async -> TogWord {
        calls.append("dictionary")
        return TogWord()
    }

    func translate(_ request: LookupRequest) async throws -> String {
        calls.append("translator")
        return request.text
    }
}

// MARK: - LiveProviderTests

extension Tag {
    @Tag static var requiresLocalEnvironment: Self
}

// MARK: - LiveProviderTests

@Suite(
    "Tog live providers",
    .tags(.requiresLocalEnvironment),
    .enabled(if: ProcessInfo.processInfo.environment["TOG_LIVE_TESTS"] == "1")
)
struct LiveProviderTests {
    @Test("Local Oxford entry and both Youdao directions")
    func providers() async throws {
        let coordinator = TranslationCoordinator(dictionary: OxfordDictionary(), translator: YoudaoTranslator())
        guard case let .word(entry) = try await coordinator.query(LookupRequest("environment")) else {
            Issue.record("Expected local dictionary")
            return
        }
        #expect(entry.meanings.contains("环境"))
        #expect(!entry.phonetic.isEmpty)
        for (input, expected) in [("The boats drift with the tide.", "船"), ("我喜欢苹果。", "apple")] {
            guard case let .translation(result) = try await coordinator.query(LookupRequest(input)) else {
                Issue.record("Expected a sentence translation")
                return
            }
            #expect(result.lowercased().contains(expected))
        }
    }
}

@Suite(
    "Local Magpie gateway",
    .tags(.requiresLocalEnvironment),
    .enabled(if: ProcessInfo.processInfo.environment["TOG_MAGPIE_TEST_MODEL"] != nil)
)
struct MagpieTests {
    @Test("Selected model translates a fixed English sentence via Magpie")
    func translates() async throws {
        let model = try #require(ProcessInfo.processInfo.environment["TOG_MAGPIE_TEST_MODEL"])
        let models = try await MagpieTranslator.models()
        try #require(models.contains(model))
        let coordinator = TranslationCoordinator(dictionary: OxfordDictionary(), translator: MagpieTranslator(model: model))
        guard case let .translation(text) = try await coordinator.query(LookupRequest("The boats drift with the tide.")) else {
            Issue.record("Expected a sentence")
            return
        }
        #expect(text.contains("船") || text.contains("舟"))
    }
}

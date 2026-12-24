//
//  TranslationCoordinator.swift
//  Tog
//

import Foundation
import NaturalLanguage

// MARK: - LookupRequest

struct LookupRequest: Sendable {
    // MARK: Lifecycle

    init(_ selection: String) {
        let term = selection.nativeLookupTerm
        self.text = term ?? selection
        self.isWord = term != nil
        if text.isChineseText {
            self.source = .simplifiedChinese
        } else if isWord, text.range(of: #"^[a-zA-Z'’‐‑-]+$"#, options: .regularExpression) != nil {
            self.source = .english
        } else {
            self.source = NLLanguageRecognizer.dominantLanguage(for: text) ?? .undetermined
        }
        self.target = source == .simplifiedChinese || source == .traditionalChinese ? .english : .simplifiedChinese
    }

    // MARK: Internal

    let text: String
    let isWord: Bool
    let source: NLLanguage
    let target: NLLanguage

    var tooLong: Bool { text.utf16.count > 5000 }
}

// MARK: - DictionaryProvider

protocol DictionaryProvider: Sendable {
    func lookup(_ term: String) async -> TogWord
}

// MARK: - TranslationProvider

protocol TranslationProvider: Sendable {
    func translate(_ request: LookupRequest) async throws -> String
}

// MARK: - TranslationCoordinator

struct TranslationCoordinator: Sendable {
    enum Result {
        case word(TogWord)
        case translation(String)
    }

    enum Failure: Error {
        case tooLong
        case empty
    }

    let dictionary: any DictionaryProvider
    let translator: any TranslationProvider

    /// A dictionary miss is still a local result. Only the explicit online action can send a word.
    func query(_ request: LookupRequest, onlineWord: Bool = false) async throws -> Result {
        try Task.checkCancellation()
        guard !request.text.isEmpty else { throw Failure.empty }
        guard !request.tooLong else { throw Failure.tooLong }
        if request.isWord, !onlineWord {
            let word = await dictionary.lookup(request.text)
            try Task.checkCancellation()
            return .word(word)
        }
        let text = try await translator.translate(request).trimmingCharacters(in: .whitespacesAndNewlines)
        try Task.checkCancellation()
        guard !text.isEmpty else { throw Failure.empty }
        return .translation(text)
    }
}

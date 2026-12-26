//
//  TranslationCoordinator.swift
//  Tog
//

import Foundation
import NaturalLanguage

// MARK: - LookupRequest

struct LookupRequest: Sendable {
    // MARK: Lifecycle

    init(japaneseTerm: String, entry: TogWord) {
        self.text = japaneseTerm
        self.isWord = true
        self.source = .japanese
        self.target = .simplifiedChinese
        self.preparedEntry = entry
    }

    init(_ selection: String) {
        self.preparedEntry = nil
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

    private let preparedEntry: TogWord?

    func localEntry(in dictionary: any DictionaryProvider) async -> TogWord {
        if let preparedEntry { return preparedEntry }
        return await dictionary.lookup(text)
    }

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

    /// The popover decides whether an online word lookup is enabled. The default stays local.
    func query(_ request: LookupRequest, onlineWord: Bool = false) async throws -> Result {
        try Task.checkCancellation()
        guard !request.text.isEmpty else { throw Failure.empty }
        guard !request.tooLong else { throw Failure.tooLong }
        if request.isWord, !onlineWord {
            let word = await request.localEntry(in: dictionary)
            try Task.checkCancellation()
            return .word(word)
        }
        let text = try await translator.translate(request).trimmingCharacters(in: .whitespacesAndNewlines)
        try Task.checkCancellation()
        guard !text.isEmpty else { throw Failure.empty }
        return .translation(text)
    }
}

/// Never relay selected text or credentials to a redirect target.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

enum TranslationEngine: Hashable, Sendable, TranslationProvider {
    case youdao
    case google
    case magpie(String)

    var title: String {
        switch self {
        case .youdao: String(localized: "tog.standard")
        case .google: String(localized: "tog.google")
        case .magpie: "Magpie AI"
        }
    }

    func translate(_ request: LookupRequest) async throws -> String {
        switch self {
        case .youdao: try await YoudaoTranslator().translate(request)
        case .google: try await GoogleTranslator().translate(request)
        case let .magpie(model): try await MagpieTranslator(model: model).translate(request)
        }
    }
}

/// Preserve the selected model across engine changes and migrate the alpha.4 preference.
struct EnginePreferences {
    let defaults: UserDefaults

    var model: String? { defaults.string(forKey: "tog.magpie.model").flatMap { $0.isEmpty ? nil : $0 } }
    var googleConfigured: Bool { defaults.bool(forKey: "tog.google.configured") }

    var current: TranslationEngine {
        switch defaults.string(forKey: "tog.engine") {
        case "google": .google
        case nil, "magpie": model.map(TranslationEngine.magpie) ?? .youdao
        default: .youdao
        }
    }

    var choices: [TranslationEngine] {
        var result: [TranslationEngine] = [.youdao]
        if googleConfigured || current == .google { result.append(.google) }
        if let model { result.append(.magpie(model)) }
        return result
    }

    func select(_ engine: TranslationEngine) {
        switch engine {
        case .youdao: defaults.set("youdao", forKey: "tog.engine")
        case .google: defaults.set("google", forKey: "tog.engine")
        case let .magpie(id):
            defaults.set(id, forKey: "tog.magpie.model")
            defaults.set("magpie", forKey: "tog.engine")
        }
    }

    func setGoogleConfigured(_ configured: Bool) {
        if !configured, defaults.stringArray(forKey: "tog.comparison.engines") != nil {
            setComparison(comparison.filter { $0 != .google })
        }
        defaults.set(configured, forKey: "tog.google.configured")
        if !configured, current == .google { select(.youdao) }
    }
}

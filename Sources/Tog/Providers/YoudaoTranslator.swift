//
//  YoudaoTranslator.swift
//  Tog
//

import Foundation
import NaturalLanguage

struct YoudaoTranslator: TranslationProvider {
    // MARK: Internal

    func translate(_ request: LookupRequest) async throws -> String {
        let result = try await YoudaoWebClient().translate(
            text: request.text,
            fromCode: code(request.source),
            toCode: code(request.target)
        )
        return result.translatedLines.joined(separator: "\n")
    }

    // MARK: Private

    private func code(_ language: NLLanguage) -> String {
        switch language {
        case .simplifiedChinese: "zh-CHS"
        case .traditionalChinese: "zh-CHT"
        case .arabic, .dutch, .english, .french, .german, .indonesian, .italian, .japanese,
             .korean, .portuguese, .russian, .spanish, .thai, .vietnamese:
            language.rawValue
        default: "auto"
        }
    }
}

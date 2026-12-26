//
//  OxfordDictionary.swift
//  Tog
//

import Foundation

/// Serialize access to the local dictionary independently of the main actor.
actor OxfordDictionary: DictionaryProvider {
    func lookup(_ term: String) async -> TogWord {
        if term.range(of: #"[\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) != nil {
            let crown = SystemDictionary(named: "超級クラウン中日辞典 / クラウン日中辞典")
            let entries = crown?.entries(for: term) ?? []
            let japanese = SystemDictionary(named: "スーパー大辞林")
            return TogWord.japanese(term, bilingual: entries, readings: japanese?.entries(for: term) ?? [])
        }
        let dictionary = SystemDictionary(named: "牛津英汉汉英词典")
            ?? SystemDictionary.active.first { $0.identifier == "com.apple.dictionary.zh_CN-en.OCD" }
        guard let dictionary else { return TogWord() }
        let normalized = term.replacingOccurrences(of: "’", with: "'")
        let entries = dictionary.entries(for: normalized)
        let exact = entries.filter {
            $0.headword.caseInsensitiveCompare(normalized) == .orderedSame
                || (term.isChineseText && $0.headword.hasPrefix(normalized + " "))
        }
        // Retain English inflection matches but require an exact Chinese headword.
        let matches = exact.isEmpty && !term.isChineseText ? entries : exact
        return TogWord.parse(matches.prefix(3).map(\.html))
    }
}

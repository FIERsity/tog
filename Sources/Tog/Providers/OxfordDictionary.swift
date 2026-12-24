//
//  OxfordDictionary.swift
//  Tog
//

import Foundation

/// Serialize access to the local dictionary independently of the main actor.
actor OxfordDictionary: DictionaryProvider {
    func lookup(_ term: String) async -> TogWord {
        let dictionary = SystemDictionary(named: "牛津英汉汉英词典")
            ?? SystemDictionary.active.first { $0.identifier == "com.apple.dictionary.zh_CN-en.OCD" }
        guard let dictionary else { return TogWord() }
        let normalized = term.replacingOccurrences(of: "’", with: "'")
        let entries = dictionary.entries(for: normalized)
        let exact = entries.filter {
            $0.headword.caseInsensitiveCompare(normalized) == .orderedSame
                || (term.isChineseText && $0.headword.hasPrefix(normalized + " "))
        }
        // DictionaryServices can return the first character of a longer Chinese selection.
        let matches = exact.isEmpty && !term.isChineseText ? entries : exact
        return TogWord.parse(matches.prefix(3).map(\.html))
    }
}

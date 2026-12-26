//
//  OxfordDictionary.swift
//  Tog
//

import Foundation

/// Serialize dictionary classification and lookup off the main actor.
actor OxfordDictionary: DictionaryProvider {
    /// A tokenizer may split a Japanese expression into several Chinese words.
    /// Resolve the whole selection before the popover chooses a layout or sends any requests.
    func prepare(_ selection: String) -> LookupRequest {
        guard let term = selection.lookupCandidate, term.count <= 12,
              term.range(of: #"^[\p{Han}\p{Hiragana}\p{Katakana}ー]+$"#, options: .regularExpression) != nil,
              !term.isChineseText || term.count >= 3 else { return LookupRequest(selection) }
        let entry = japaneseEntry(term)
        guard !entry.phonetic.isEmpty || !entry.meanings.isEmpty else { return LookupRequest(selection) }
        if term.isChineseText {
            // Keep Chinese for shared expressions, including traditional spellings.
            let simplified = term.applyingTransform(.init("Traditional-Simplified"), reverse: false) ?? term
            guard !entry.phonetic.isEmpty, !entry.meanings.components(separatedBy: "、").contains(simplified) else {
                return LookupRequest(selection)
            }
            for name in ["牛津英汉汉英词典", "现代汉语规范词典"] {
                if SystemDictionary(named: name)?.entries(for: simplified).contains(where: {
                    $0.headword == simplified || $0.headword.hasPrefix(simplified + " ")
                }) == true { return LookupRequest(selection) }
            }
        }
        return LookupRequest(japaneseTerm: term, entry: entry)
    }

    private func japaneseEntry(_ term: String) -> TogWord {
        let crown = SystemDictionary(named: "超級クラウン中日辞典 / クラウン日中辞典")
        let japanese = SystemDictionary(named: "スーパー大辞林")
        let bilingual = crown?.entries(for: term) ?? []
        // Crown can return a search alias for a longer compound, e.g. 日本人 → 日本.
        if term.isChineseText, !bilingual.isEmpty, !bilingual.contains(where: { $0.headword.hasPrefix(term + "【") }) {
            return TogWord()
        }
        return TogWord.japanese(term, bilingual: bilingual, readings: japanese?.entries(for: term) ?? [])
    }

    func lookup(_ term: String) async -> TogWord {
        if term.range(of: #"[\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) != nil {
            return japaneseEntry(term)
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

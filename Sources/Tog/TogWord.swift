//
//  TogWord.swift
//  Tog
//

import Foundation

/// A compact reading of the installed Oxford bilingual dictionary, independent of system ordering.
struct TogWord: Sendable {
    // MARK: Internal

    var phonetic = ""
    var meanings = ""
    var example = ""

    static func parse(_ articles: [String]) -> TogWord {
        var word = TogWord()
        var rows: [String] = []
        for article in articles {
            guard let document = try? XMLDocument(xmlString: article, options: [.nodeLoadExternalEntitiesNever]) else {
                continue
            }
            if word.phonetic.isEmpty {
                let british = values(document, "//span[@class='ph' and @dialect='BrE']").first
                let american = values(document, "//span[@class='ph' and @dialect='AmE']").first
                if let british, let american, british != american {
                    word.phonetic = "UK /\(british)/   US /\(american)/"
                } else if let ipa = british ?? american {
                    word.phonetic = "/\(ipa)/"
                } else {
                    word.phonetic = values(document, "//span[@class='ph']").first ?? ""
                }
            }
            let groups = "//*[local-name()='entry']/span[starts-with(@class,'gramb ')]"
            for group in (try? document.nodes(forXPath: groups)) ?? [] {
                // Skip translations in examples and nested phrasal verbs.
                let senses = "./span[starts-with(@class,'semb ')]"
                let translations = senses + "/span[starts-with(@class,'trg')]"
                let path = translations + "/span[@class='trans'] | "
                    + translations + "/span[@class='trg']/span[@class='trans']"
                let definitions = values(group, path)
                guard !definitions.isEmpty else { continue }
                let part = values(group, "./span/span[@class='ps']").first ?? ""
                let label = labels[part] ?? part
                let row = (label.isEmpty ? "" : label + "  ") + definitions.prefix(4).joined(separator: "、")
                if !rows.contains(row) { rows.append(row) }
                if word.example.isEmpty {
                    let examples = senses + "/span[starts-with(@class,'exg ')]"
                    if let first = try? group.nodes(forXPath: examples).first,
                       let original = values(first, ".//span[@class='ex']").first,
                       let translated = values(first, ".//span[@class='trans']").first {
                        word.example = original + "\n" + translated
                    }
                }
            }
        }
        word.meanings = rows.joined(separator: "\n")
        return word
    }

    static func japanese(
        _ term: String, bilingual: [SystemDictionary.Entry], readings: [SystemDictionary.Entry]
    ) -> TogWord {
        func matches(_ entry: SystemDictionary.Entry) -> Bool {
            entry.headword == term || entry.headword.hasPrefix(term + "【")
        }
        var word = TogWord()
        let exact = bilingual.filter(matches)
        for entry in exact + readings.filter(matches) {
            let kana = String(entry.headword.dropFirst(term.count + 1).dropLast())
            if entry.headword.hasSuffix("】"), kana != term,
               kana.range(of: #"^[\p{Hiragana}\p{Katakana}ー]+$"#, options: .regularExpression) != nil {
                word.phonetic = kana
                break
            }
        }
        // Crown articles also include English glosses, pinyin and examples.
        let path = "//*[local-name()='entry' and @lang='ja']/span[starts-with(@class,'gramb ')]"
            + "/span[starts-with(@class,'semb ')]/span[starts-with(@class,'trg ')]"
            + "/span[@class='trans' and @lang='zh-cmn-Hans']"
        for entry in exact {
            guard let document = try? XMLDocument(xmlString: entry.html, options: [.nodeLoadExternalEntitiesNever]) else {
                continue
            }
            let title = "//*[local-name()='entry']/@*[local-name()='title']"
            if let headword = values(document, title).first, headword != term { continue }
            let definitions = values(document, path)
            if !definitions.isEmpty {
                word.meanings = definitions.prefix(4).joined(separator: "、")
                break
            }
        }
        return word
    }

    // MARK: Private

    private static let labels = [
        "noun": "n.", "transitive verb": "vt.", "intransitive verb": "vi.", "verb": "v.",
        "adjective": "adj.", "adverb": "adv.", "preposition": "prep.", "pronoun": "pron.",
        "conjunction": "conj.", "plural noun": "n.", "interjection": "int.",
    ]

    private static func values(_ node: XMLNode, _ path: String) -> [String] {
        let matches = (try? node.nodes(forXPath: path)) ?? []
        var seen = Set<String>()
        return matches.compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

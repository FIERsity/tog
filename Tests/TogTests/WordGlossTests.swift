import Foundation
import NaturalLanguage
import Testing
@testable import Tog

@Suite("Dictionary language and generated definitions")
struct WordGlossTests {
    @Test("Strip only standalone labels before displaying or caching a definition")
    func heading() {
        let gloss = WordGloss("sonder")
        let definition = "忽然意识到每个陌生人都有自己复杂而鲜活的人生。"
        for prefix in ["sonder\n\n", "**Sonder**：", "  ## SONDER\r\n", "「sonder」— ", ""] {
            #expect(gloss.clean(prefix + definition) == definition)
        }
        #expect(gloss.clean("sonder") == "")
        #expect(gloss.clean("sonderful：保留") == "sonderful：保留")
        #expect(gloss.clean("也称 sonder。") == "也称 sonder。")
        #expect(WordGloss("一期一会").clean("一期一会\n珍惜每次相遇。") == "珍惜每次相遇。")
    }

    @Test("Keep one complete word sense when the stream repeats a paraphrase")
    func oneSense() {
        let gloss = WordGloss("一期一会")
        let first = "一生仅此一次的相会，当珍惜当下。"
        #expect(gloss.clean(first + "一生仅有一次的相逢，须珍惜当下。") == first)
        #expect(gloss.clean(first + "一生") == first)
        #expect(gloss.clean("一生仅此一次的相会") == "一生仅此一次的相会")
        #expect(gloss.clean("“请进。”的敬语形式。") == "“请进。”的敬语形式。")
    }

    @Test("Japanese word evidence determines the prompt, request language, and cache key")
    func wordLanguage() async throws {
        let entry = TogWord(phonetic: "いちごいちえ")
        let request = LookupRequest(japaneseTerm: "一期一会", entry: entry)
        #expect(request.isWord)
        #expect(request.source == .japanese)
        #expect(request.target == .simplifiedChinese)
        #expect(MagpieTranslator.instruction(for: request).contains("日语"))
        #expect(MagpieTranslator.instruction(for: LookupRequest("sonder")).contains("释义"))
        #expect(!MagpieTranslator.instruction(for: LookupRequest("The meeting is over.")).contains("释义"))
        let google = try GoogleTranslator.makeRequest(request, key: "test-only")
        let fields = try JSONDecoder().decode([String: String].self, from: #require(google.httpBody))
        #expect(fields["source"] == "ja")
        #expect(fields["target"] == "zh-CN")
        #expect(TranslationCache.Key(request, engine: .google) != TranslationCache.Key(LookupRequest("一期一会"), engine: .google))
    }

    @Test("Reject a Japanese dictionary alias that maps to a different article")
    func alias() {
        let article = """
        <entry lang="ja" title="日本"><span class="gramb g"><span class="semb s"><span class="trg t">
        <span class="trans" lang="zh-cmn-Hans">日本</span></span></span></span></entry>
        """
        let alias = SystemDictionary.Entry(headword: "日本人", text: "", html: article)
        #expect(TogWord.japanese("日本人", bilingual: [alias], readings: []).meanings.isEmpty)
    }

    @Test("Use whole dictionary headwords before tokenization and keep Chinese and sentences intact")
    func preparation() async {
        let dictionary = OxfordDictionary()
        for text in ["自由自在", "大丈夫", "我爱你", "春夏秋冬", "环境", "研究生", "今天下雨了。"] {
            let request = await dictionary.prepare(text)
            #expect(request.target == .english)
        }
        let sentence = await dictionary.prepare("一期一会を大切にする。")
        #expect(!sentence.isWord)
        #expect(sentence.target == .simplifiedChinese)
        // The Japanese dictionaries are optional macOS downloads.
        if let japanese = SystemDictionary(named: "スーパー大辞林"),
           japanese.entries(for: "一期一会").contains(where: { $0.headword == "一期一会【いちごいちえ】" }) {
            let request = await dictionary.prepare("「一期一会」")
            #expect(request.text == "一期一会")
            #expect(request.source == .japanese)
            #expect(request.isWord)
            #expect(await request.localEntry(in: dictionary).phonetic == "いちごいちえ")
        }
    }
}

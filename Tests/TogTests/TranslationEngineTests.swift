import Foundation
import Testing
@testable import Tog

@Suite("Translation engines")
struct TranslationEngineTests {
    @Test("Engine changes preserve other providers and the previous Magpie preference")
    func preferences() throws {
        let name = "tog.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = EnginePreferences(defaults: defaults)
        #expect(settings.choices == [.youdao])
        #expect(settings.current == .youdao)
        defaults.set("provider/model", forKey: "tog.magpie.model")
        #expect(settings.current == .magpie("provider/model"))
        settings.setGoogleConfigured(true)
        settings.select(.google)
        #expect(settings.choices == [.youdao, .google, .magpie("provider/model")])
        #expect(settings.current == .google)
        settings.select(.youdao)
        #expect(settings.current == .youdao)
        #expect(settings.model == "provider/model")
        settings.select(.google)
        settings.setGoogleConfigured(false)
        #expect(settings.current == .youdao)
        #expect(!settings.choices.contains(.google))
    }

    @Test("Basic v2 uses plain text, automatic source detection and a header credential")
    func request() throws {
        for (input, target) in [("Fish & chips <3", "zh-CN"), ("我喜欢苹果。", "en")] {
            let request = try GoogleTranslator.makeRequest(LookupRequest(input), key: "test-only")
            #expect(request.url?.absoluteString == "https://translation.googleapis.com/language/translate/v2")
            #expect(request.value(forHTTPHeaderField: "X-Goog-Api-Key") == "test-only")
            #expect(request.httpMethod == "POST")
            let body = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
            #expect(body == ["format": "text", "target": target, "q": input])
        }
        #expect(throws: GoogleTranslator.Failure.missingKey) {
            try GoogleTranslator.makeRequest(LookupRequest("Hello!"), key: "")
        }
    }

    @Test("Responses keep literal text and distinguish access from quota failures")
    func responses() throws {
        let data = Data(#"{"data":{"translations":[{"translatedText":"A & B <3","detectedSourceLanguage":"zh-CN"}]}}"#.utf8)
        #expect(try GoogleTranslator.decode(data, status: 200) == "A & B <3")
        #expect(throws: GoogleTranslator.Failure.access) { try GoogleTranslator.decode(Data(), status: 403) }
        #expect(throws: GoogleTranslator.Failure.quota) { try GoogleTranslator.decode(Data(), status: 429) }
        #expect(throws: TranslationCoordinator.Failure.empty) {
            try GoogleTranslator.decode(Data(#"{"data":{"translations":[]}}"#.utf8), status: 200)
        }
    }

    @Test("Google Cloud Translation with a configured key", .tags(.requiresLocalEnvironment),
          .enabled(if: ProcessInfo.processInfo.environment["TOG_GOOGLE_LIVE"] == "1"))
    func googleLive() async throws {
        let text = try await TranslationEngine.google.translate(LookupRequest("The boats drift with the tide."))
        #expect(text.contains("船") || text.contains("舟"))
    }
}

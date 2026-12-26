//
//  GoogleTranslator.swift
//  Tog
//

import Foundation
import NaturalLanguage
import Security

struct GoogleTranslator: TranslationProvider {
    enum Failure: Error, Equatable {
        case missingKey, keychain, access, quota, unavailable
    }

    func translate(_ request: LookupRequest) async throws -> String {
        let key = try GoogleKey.load()
        try Task.checkCancellation()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: Self.makeRequest(request, key: key), delegate: NoRedirect())
        return try Self.decode(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func makeRequest(_ input: LookupRequest, key: String) throws -> URLRequest {
        guard !key.isEmpty else { throw Failure.missingKey }
        let url = URL(string: "https://translation.googleapis.com/language/translate/v2")!
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        var fields = ["q": input.text, "format": "text", "target": input.target == .english ? "en" : "zh-CN"]
        if input.isWord, input.source == .japanese { fields["source"] = "ja" }
        request.httpBody = try JSONEncoder().encode(fields)
        return request
    }

    static func decode(_ data: Data, status: Int) throws -> String {
        struct Response: Decodable {
            struct Payload: Decodable {
                struct Entry: Decodable { let translatedText: String }
                let translations: [Entry]
            }

            let data: Payload
        }
        switch status {
        case 200:
            let response = try JSONDecoder().decode(Response.self, from: data)
            guard let text = response.data.translations.first?.translatedText else {
                throw TranslationCoordinator.Failure.empty
            }
            return text
        case 429: throw Failure.quota
        case 400, 401, 403: throw Failure.access
        default: throw Failure.unavailable
        }
    }
}

/// One app-specific generic password. Never enumerate other Keychain items.
enum GoogleKey {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.fiersity.Tog.google-translate",
            kSecAttrAccount as String: "api-key",
        ]
    }

    static func load() throws -> String {
        var search = query
        search[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecItemNotFound { throw GoogleTranslator.Failure.missingKey }
        guard status == errSecSuccess, let data = item as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            throw GoogleTranslator.Failure.keychain
        }
        return value
    }

    static func save(_ raw: String) throws {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw GoogleTranslator.Failure.missingKey
        }
        let changes = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = Data(value.utf8)
            item[kSecAttrLabel as String] = "Tog · Google Cloud Translation"
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw GoogleTranslator.Failure.keychain }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw GoogleTranslator.Failure.keychain }
    }
}

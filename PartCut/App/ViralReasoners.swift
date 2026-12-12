import Foundation
import Security
#if canImport(FoundationModels)
import FoundationModels
#endif

struct URLSessionViralHTTP: ViralHTTPClient {
    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// The optional Groq key lives only in this iPhone's Keychain (never in the project, the repo or UserDefaults).
enum Keychain {
    static let service = "com.bobbymedia.partcut"
    static let groqAccount = "groq-api-key"

    static func base() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: groqAccount]
    }

    @discardableResult
    static func saveGroq(_ value: String) -> Bool {
        deleteGroq()
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { return true }
        var q = base()
        q[kSecValueData as String] = Data(v.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func loadGroq() -> String? {
        var q = base()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func deleteGroq() { SecItemDelete(base() as CFDictionary) }
}

#if canImport(FoundationModels)
/// Tier 1: Apple Intelligence on iOS 26+ (free, on the phone). FoundationModels is weak-linked, so iOS 16-25 never load it.
@available(iOS 26.0, *)
struct AppleViralReasoner: ViralReasoner {
    let engine = ViralEngine.appleIntelligence

    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    func complete(system: String, user: String) async throws -> String {
        guard Self.isAvailable else { throw ViralAIError.unavailable("Apple Intelligence is off or not supported on this iPhone") }
        let session = LanguageModelSession()
        let prompt = system + "\n\n" + user
        let response = try await session.respond(to: prompt)
        return response.content
    }
}
#endif

enum ViralReasoners {
    static func apple() -> ViralReasoner? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), AppleViralReasoner.isAvailable { return AppleViralReasoner() }
        #endif
        return nil
    }

    static var appleStatus: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return AppleViralReasoner.isAvailable ? "Available on this iPhone" : "Off or not supported (turn on Apple Intelligence)"
        }
        #endif
        return "Needs iOS 26 with Apple Intelligence"
    }

    static func groq() -> ViralReasoner? {
        guard let key = Keychain.loadGroq(), GroqViralReasoner.isPlausibleKey(key) else { return nil }
        return GroqViralReasoner(apiKey: key, client: URLSessionViralHTTP())
    }

    /// Free-first order: Apple Intelligence, then the user's own Groq key. The Smart Scorer result is always kept as the fallback.
    static func cascade() -> [ViralReasoner] {
        [apple(), groq()].compactMap { $0 }
    }
}

import Foundation
import Security

public struct AccountKeychain {
    public enum AccessError: LocalizedError {
        case authorizationRequired

        public var errorDescription: String? {
            "Keychain needs your permission to access the saved sign-in."
        }
    }

    let project: SupabaseProject

    public init(project: SupabaseProject) { self.project = project }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(Bundle.main.bundleIdentifier ?? "app.omux.desktop").supabase",
            kSecAttrAccount as String: project.url.absoluteString
        ]
    }

    public func read(allowInteraction: Bool = true) throws -> SupabaseAccountSession? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = try withInteraction(allowed: allowInteraction) {
            SecItemCopyMatching(lookup as CFDictionary, &result)
        }
        if status == errSecItemNotFound { return nil }
        try check(status, allowInteraction: allowInteraction)
        guard let data = result as? Data else { throw BrowserAuthError.keychain }
        return try JSONDecoder().decode(SupabaseAccountSession.self, from: data)
    }

    public func write(_ session: SupabaseAccountSession, allowInteraction: Bool = true) throws {
        let data = try JSONEncoder().encode(session)
        let attributes = [kSecValueData as String: data]
        let status = try withInteraction(allowed: allowInteraction) {
            let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            guard status == errSecItemNotFound else { return status }
            var item = query.merging(attributes) { _, replacement in replacement }
            #if os(iOS)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            #endif
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecDuplicateItem else { return added }
            return SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        }
        try check(status, allowInteraction: allowInteraction)
    }

    public func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw BrowserAuthError.keychain }
    }

    private func check(_ status: OSStatus, allowInteraction: Bool) throws {
        if !allowInteraction, status == errSecInteractionNotAllowed || status == errSecAuthFailed {
            throw AccessError.authorizationRequired
        }
        guard status == errSecSuccess else { throw BrowserAuthError.keychain }
    }

    private func withInteraction(allowed: Bool, _ operation: () -> OSStatus) throws -> OSStatus {
        #if os(macOS) && !targetEnvironment(macCatalyst)
        if !allowed {
            // Existing sessions use the file-based login Keychain. Its ACL prompts
            // honor this API. Restore the previous setting before returning.
            var previous: DarwinBoolean = true
            guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
                  SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
                throw BrowserAuthError.keychain
            }
            defer { SecKeychainSetUserInteractionAllowed(previous.boolValue) }
            return operation()
        }
        #endif
        return operation()
    }
}

import Foundation
import Security
import CryptoKit
import CommonCrypto

// MARK: - Keychain Manager
final class KeychainManager {
    static let shared = KeychainManager()
    private init() {}

    private let service = Constants.Security.keychainService

    // MARK: - Store
    @discardableResult
    func store(key: String, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String:            kSecClassGenericPassword,
            kSecAttrService as String:      service,
            kSecAttrAccount as String:      key,
            kSecValueData as String:        data,
            kSecAttrAccessible as String:   kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemDelete(query as CFDictionary)
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    // MARK: - Retrieve
    func retrieve(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String:        kSecClassGenericPassword,
            kSecAttrService as String:  service,
            kSecAttrAccount as String:  key,
            kSecReturnData as String:   true,
            kSecMatchLimit as String:   kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else { return nil }
        return string
    }

    // MARK: - Delete
    @discardableResult
    func delete(key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String:        kSecClassGenericPassword,
            kSecAttrService as String:  service,
            kSecAttrAccount as String:  key
        ]
        return SecItemDelete(query as CFDictionary) == errSecSuccess
    }

    // MARK: - Store Stream Key (encrypted)
    func storeStreamKey(_ key: String, for destinationID: UUID) {
        store(key: "streamkey_\(destinationID.uuidString)", value: key)
    }

    func retrieveStreamKey(for destinationID: UUID) -> String? {
        retrieve(key: "streamkey_\(destinationID.uuidString)")
    }

    func deleteStreamKey(for destinationID: UUID) {
        delete(key: "streamkey_\(destinationID.uuidString)")
    }

    // MARK: - Auth Token
    func storeAuthToken(_ token: String) {
        store(key: "auth_token", value: token)
    }

    func retrieveAuthToken() -> String? {
        retrieve(key: "auth_token")
    }

    func clearAuthToken() {
        delete(key: "auth_token")
    }
}

// MARK: - Encryption Utilities
enum EncryptionUtils {
    // AES-GCM encrypt using CryptoKit (iOS 13+)
    static func encrypt(_ plaintext: String, using key: SymmetricKey) -> Data? {
        guard let data = plaintext.data(using: .utf8) else { return nil }
        let sealed = try? AES.GCM.seal(data, using: key)
        return sealed?.combined
    }

    static func decrypt(_ ciphertext: Data, using key: SymmetricKey) -> String? {
        guard let sealedBox = try? AES.GCM.SealedBox(combined: ciphertext),
              let decrypted = try? AES.GCM.open(sealedBox, using: key),
              let string = String(data: decrypted, encoding: .utf8) else { return nil }
        return string
    }

    // Derive key from password using PBKDF2
    static func deriveKey(from password: String, salt: Data) -> SymmetricKey? {
        guard let passwordData = password.data(using: .utf8) else { return nil }
        var derivedKey = Data(count: 32)
        let result = derivedKey.withUnsafeMutableBytes { derivedKeyBytes in
            passwordData.withUnsafeBytes { passwordBytes in
                salt.withUnsafeBytes { saltBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.baseAddress, passwordData.count,
                        saltBytes.baseAddress, salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(Constants.Security.pbkdf2Iterations),
                        derivedKeyBytes.baseAddress, 32
                    )
                }
            }
        }
        guard result == kCCSuccess else { return nil }
        return SymmetricKey(data: derivedKey)
    }

    static func generateSalt() -> Data {
        var salt = Data(count: Constants.Security.saltLength)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, Constants.Security.saltLength, $0.baseAddress!) }
        return salt
    }
}

// MARK: - Network Security (Certificate Pinning)
final class NetworkSecurityDelegate: NSObject, URLSessionDelegate {
    static let shared = NetworkSecurityDelegate()
    private override init() { super.init() }

    // Expected certificate SHA-256 hashes for stormcaster.live
    private let pinnedHashes: Set<String> = [
        // Replace with actual certificate hashes in production
        "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
    ]

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard Constants.Security.certificatePinningEnabled,
              challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let serverTrust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        // Evaluate trust
        var error: CFError?
        guard SecTrustEvaluateWithError(serverTrust, &error) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        // Check certificate chain
        let certCount = SecTrustGetCertificateCount(serverTrust)
        for i in 0..<certCount {
            if let cert = SecTrustGetCertificateAtIndex(serverTrust, i) {
                let certData = SecCertificateCopyData(cert) as Data
                let hash = SHA256.hash(data: certData)
                    .compactMap { String(format: "%02x", $0) }.joined()
                if pinnedHashes.contains(hash) {
                    completionHandler(.useCredential, URLCredential(trust: serverTrust))
                    return
                }
            }
        }

        // In development/debug, allow all. In production, reject.
        #if DEBUG
        completionHandler(.useCredential, URLCredential(trust: serverTrust))
        #else
        completionHandler(.cancelAuthenticationChallenge, nil)
        #endif
    }
}

// MARK: - Input Sanitization
enum InputSanitizer {
    static func sanitizeRTMPURL(_ input: String) -> String {
        // Ensure URL starts with rtmp:// or rtmps://
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("rtmp://") || trimmed.hasPrefix("rtmps://") else {
            return ""
        }
        // Remove potentially dangerous characters
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ":/._-?=&@%+"))
        return trimmed.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
    }

    static func sanitizeRTSPURL(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("rtsp://") else { return "" }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ":/._-?=&@%+"))
        return trimmed.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
    }

    static func sanitizeStreamKey(_ input: String) -> String {
        // Stream keys: alphanumeric + hyphens/underscores only
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return trimmed.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
    }

    static func sanitizeUsername(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 50 else { return String(trimmed.prefix(50)) }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " ._-"))
        return trimmed.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
    }
}

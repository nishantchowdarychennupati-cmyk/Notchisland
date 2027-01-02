import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// Small secrets in the Keychain of this Mac. They don't go to iCloud, and no other app gets them without asking you.
enum Secrets {
    private static let service = "NotchIsland"
    private static func query(_ name: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name] }

    enum Answer { case data(Data), none, refused }

    /// "Not there" and "you said no" are two different things: taking one for the other would start over with an empty box.
    static func ask(_ name: String) -> Answer {
        var all = query(name), found: CFTypeRef?
        all[kSecReturnData] = true
        switch SecItemCopyMatching(all as CFDictionary, &found) {
        case errSecSuccess: return (found as? Data).map(Answer.data) ?? .refused
        case errSecItemNotFound: return .none
        default: return .refused
        }
    }
    static func read(_ name: String) -> Data? { if case .data(let data) = ask(name) { return data }; return nil }

    @discardableResult static func write(_ name: String, _ data: Data?) -> Bool {
        guard let data else { let status = SecItemDelete(query(name) as CFDictionary); return status == errSecSuccess || status == errSecItemNotFound }
        let status = SecItemUpdate(query(name) as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var new = query(name)
        new[kSecValueData] = data
        new[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }

    /// Touch ID, your watch, or the Mac's password.
    static func prove(_ why: String, _ done: @escaping (Bool) -> Void) {
        let context = LAContext()
        context.touchIDAuthenticationAllowableReuseDuration = 10
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: why) { ok, _ in DispatchQueue.main.async { done(ok) } }
    }
}

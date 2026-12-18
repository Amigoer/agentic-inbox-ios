import Foundation
import Security

/// Where the server is and the Cloudflare Access service token that lets the app through.
/// Everything is kept in the Keychain, on this device only.
struct Credentials: Codable, Equatable {
  var server: URL
  var clientId: String
  var clientSecret: String

  /// The server's address as typed, cleaned up: https added when missing, no path, no slash.
  static func serverURL(from text: String) -> URL? {
    var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { return nil }
    if !value.contains("://") { value = "https://" + value }
    guard var parts = URLComponents(string: value), let host = parts.host, !host.isEmpty,
      parts.scheme == "https"
    else { return nil }
    parts.path = ""
    parts.query = nil
    parts.fragment = nil
    return parts.url
  }

  #if DEBUG
    /// `AGENTIC_INBOX_SERVER`, `AGENTIC_INBOX_CLIENT_ID` and `AGENTIC_INBOX_CLIENT_SECRET`, as
    /// `simctl launch` passes them when each is set with a `SIMCTL_CHILD_` prefix.
    static func fromEnvironment() -> Credentials? {
      let env = ProcessInfo.processInfo.environment
      guard let server = env["AGENTIC_INBOX_SERVER"].flatMap(serverURL(from:)),
        let id = env["AGENTIC_INBOX_CLIENT_ID"], !id.isEmpty,
        let secret = env["AGENTIC_INBOX_CLIENT_SECRET"], !secret.isEmpty
      else { return nil }
      return Credentials(server: server, clientId: id, clientSecret: secret)
    }
  #endif
}

enum Keychain {
  private static let service = "agentic-inbox"
  private static let account = "credentials"

  static func load() -> Credentials? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data
    else { return nil }
    return try? JSONDecoder().decode(Credentials.self, from: data)
  }

  @discardableResult
  static func save(_ credentials: Credentials) -> Bool {
    guard let data = try? JSONEncoder().encode(credentials) else { return false }
    delete()
    let item: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      kSecValueData as String: data,
    ]
    return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
  }

  static func delete() {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    SecItemDelete(query as CFDictionary)
  }
}

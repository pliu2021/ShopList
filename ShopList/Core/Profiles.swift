import Foundation
import Security

enum Vault {
  private static func query(_ id: String) -> JSONObject {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "ShopList.Assistant.v1", kSecAttrAccount as String: id,
    ]
  }
  static func get<T: Decodable>(_ id: String, as type: T.Type) throws -> T? {
    var q = query(id)
    q[kSecReturnData as String] = true
    var value: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &value)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = value as? Data else { throw RemoteError.vault }
    return try JSONDecoder().decode(T.self, from: data)
  }
  static func set<T: Encodable>(_ id: String, _ value: T) throws {
    let q = query(id)
    let change: JSONObject = [
      kSecValueData as String: try JSONEncoder().encode(value),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(q as CFDictionary, change as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(q.merging(change) { _, v in v } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw RemoteError.vault }
  }
  static func remove(_ id: String) throws {
    let status = SecItemDelete(query(id) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw RemoteError.vault }
  }
}
enum Provider: String, CaseIterable {
  case apple, custom, chatGPT
  static var current: Self {
    Self(rawValue: UserDefaults.standard.string(forKey: "provider") ?? "") ?? .apple
  }
  static var readAllowed: Bool {
    UserDefaults.standard.bool(forKey: "shareList." + current.rawValue)
  }
  static func api() async throws -> RemoteAPI {
    let source = current
    let read = readAllowed
    switch source {
    case .apple: throw RemoteError.configuration
    case .custom:
      guard let endpoint = try Vault.get("endpoint", as: Endpoint.self) else {
        throw RemoteError.configuration
      }
      return RemoteAPI(endpoint: endpoint, allowRead: read)
    case .chatGPT:
      let model = UserDefaults.standard.string(forKey: "chatGPT.model") ?? ""
      return try await ChatAccount.shared.api(model: model, allowRead: read)
    }
  }
}

import CryptoKit
import Foundation

extension Data {
  var sha256Hex: String { SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined() }
}

extension String {
  var sha256Hex: String { Data(utf8).sha256Hex }
}

enum SafeAssetName {
  static func valid(_ name: String) -> Bool {
    guard !name.isEmpty, name.count <= 128, !name.hasPrefix("."),
      name.range(of: #"^[A-Za-z0-9_-]+\.(pdf|jpg)$"#, options: .regularExpression) != nil
    else { return false }
    return true
  }
}

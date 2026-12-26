import Foundation

extension Book {
  func cart(at store: String) -> [Item] {
    visible.filter { $0.check != nil && (store.isEmpty || $0.store.isEmpty || $0.store == store) }
  }
}

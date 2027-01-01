import Foundation

struct StockEvent: Codable, Equatable {
  let name: String
  var date = Date()
  let empty: Bool
  var productKey: String? = nil
  var remainingQuantity: String? = nil
  var remainingUnit: String? = nil
  var regularConsumption: Bool? = nil
  var validQuantityObservation: Bool {
    if remainingQuantity == nil && remainingUnit == nil { return true }
    return !empty && remainingQuantity?.amount != nil && (remainingUnit?.clean.isEmpty == false)
      && (remainingUnit?.count ?? 0) <= 64
  }
}

extension Book {
  var suggestedNames: [String] {
    var seen = Set<String>()
    return (inventory ?? []).reversed().compactMap { event in
      guard seen.insert(event.name.key).inserted, event.empty,
        !history.contains(where: {
          !$0.voided && $0.date >= event.date && $0.lines.contains { $0.name.key == event.name.key }
        })
      else { return nil }
      return event.name
    }
  }
}

enum ListEdit: Sendable, Equatable {
  case add(Item)
  case quantity(UUID, String, String)
  case check(UUID, Bool)
  case remove(UUID)
  case stock(String, Bool)
}

// Tool calls are proposed against one immutable snapshot. No tool holds a database handle.
struct ListPlan: Sendable {
  let base: Book
  let edits: [ListEdit]
  enum Scope { case app, add, inventory }
  func apply(to book: inout Book, scope: Scope = .app) throws {
    guard book == base else { throw ListError.stale }
    guard (1...20).contains(edits.count) else { throw ListError.invalid }
    var draft = base
    var targets = Set<UUID>()
    for edit in edits {
      switch (scope, edit) {
      case (.app, _), (.add, .add), (.add, .stock), (.inventory, .stock): break
      default: throw ListError.invalid
      }
      switch edit {
      case .add(let item):
        guard item.valid, item.check == nil, !draft.items.contains(where: { $0.id == item.id }),
          !item.quantity.isEmpty || item.unit.isEmpty
        else { throw ListError.invalid }
        try draft.save(item)
      case .stock(let name, let empty):
        guard Item(name: name).valid else { throw ListError.invalid }
        if draft.inventory == nil { draft.inventory = [] }
        draft.inventory?.append(StockEvent(name: name, empty: empty))
      case .quantity(let id, _, _), .check(let id, _), .remove(let id):
        guard targets.insert(id).inserted, var item = base.visible.first(where: { $0.id == id }),
          let i = draft.items.firstIndex(where: { $0.id == id })
        else { throw ListError.stale }
        switch edit {
        case .quantity(_, let q, let u):
          guard q.amount != nil else { throw ListError.invalid }
          item.quantity = q
          item.unit = u
          try draft.save(item)
        case .check(_, let checked):
          draft.items[i].check = checked ? (item.check ?? UUID()) : nil
        case .remove: draft.items.remove(at: i)
        default: throw ListError.invalid
        }
      }
    }
    try draft.validate()
    book = draft
  }
}

import SwiftUI

struct Editor: View {
  var model: Model
  @State var item: Item
  @Environment(\.dismiss) var dismiss
  @State private var remove = false
  var body: some View {
    Form {
      SpokenField(L("name"), text: $item.name)
      HStack {
        SpokenField(L("quantity"), text: $item.quantity).keyboardType(.decimalPad)
        SpokenField(L("unit"), text: $item.unit)
      }
      if !item.quantity.isEmpty && item.quantity.amount == nil { Text(L("invalid")) }
      DisclosureGroup(L("details")) {
        SpokenField(L("brand"), text: $item.brand)
        SpokenField(L("store"), text: $item.store)
        HStack {
          SpokenField(L("category"), text: $item.category)
          if !model.book.categories.isEmpty {
            Menu(L("choose")) {
              ForEach(model.book.categories, id: \.self) { c in Button(c) { item.category = c } }
            }
          }
        }
        SpokenField(L("note"), text: $item.note)
      }
      Button(L("delete"), role: .destructive) { remove = true }
    }.navigationTitle(L("edit")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(L("save")) {
            item.name = item.name.clean
            item.store = item.store.clean
            item.category = item.category.clean
            item.unit = item.unit.clean
            if model.update({ try $0.save(item) }) { dismiss() }
          }.disabled(!item.valid)
        }
      }
      .alert(item.summary, isPresented: $remove) {
        Button(L("delete"), role: .destructive) {
          if model.update({ $0.items.removeAll { $0.id == item.id } }) { dismiss() }
        }
        Button(L("cancel"), role: .cancel) {}
      } message: {
        Text(L("keepHistory"))
      }
  }
}

struct TransactionForm: View {
  var model: Model
  @State var sale: Purchase
  var editing = false
  @State private var cancel = false
  @Environment(\.dismiss) var dismiss
  var valid: Bool {
    sale.lines.allSatisfy { line in
      guard line.valid else { return false }
      if !line.quantity.isEmpty { return true }
      if editing {
        return model.book.history.first { $0.id == sale.id }?.lines.first { $0.id == line.id }?
          .quantity.isEmpty == true
      }
      return model.book.items.first { $0.id == line.id }?.quantity.isEmpty == true
    }
  }
  var body: some View {
    Form {
      SpokenField(L("store"), text: $sale.store)
      DatePicker(L("date"), selection: $sale.date, in: ...Date())
      Section(L("actual")) {
        ForEach($sale.lines) { $line in
          VStack(alignment: .leading) {
            Text([line.name, line.brand].filter { !$0.isEmpty }.joined(separator: " · "))
            HStack {
              SpokenField(L("quantity"), text: $line.quantity).keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
              Text(line.unit)
            }
          }
        }
        if !valid { Text(L("invalid")) }
      }
      Text(L("missing")).foregroundStyle(.secondary)
      Button(L(editing ? "save" : "confirm")) { commit() }.disabled(!valid)
      if editing { Button(L("void"), role: .destructive) { cancel = true } }
    }.navigationTitle(L(editing ? "edit" : "checkout")).navigationBarTitleDisplayMode(.inline)
      .alert(L("void"), isPresented: $cancel) {
        Button(L("void"), role: .destructive) {
          if var original = model.book.history.first(where: { $0.id == sale.id }) {
            original.voided = true
            if model.update({ try $0.correct(original) }) { dismiss() }
          }
        }
        Button(L("cancel"), role: .cancel) {}
      } message: {
        Text(L("recalc") + "\n" + sale.lines.map(\.name).joined(separator: ", "))
      }
  }
  func commit() {
    if model.update({ book in
      if editing { try book.correct(sale) } else { try book.checkout(sale) }
    }) {
      dismiss()
    }
  }
}
struct History: View {
  var model: Model
  @State private var query = ""
  var body: some View {
    List {
      ForEach(model.book.history.filter { !$0.voided }.sorted { $0.date > $1.date }) { p in
        let detail = p.lines.map(\.summary).joined(separator: ", ")
        let title = p.date.formatted() + " " + p.store
        if query.isEmpty || (title + " " + detail).localizedCaseInsensitiveContains(query) {
          NavigationLink {
            TransactionForm(model: model, sale: p, editing: true)
          } label: {
            VStack(alignment: .leading) {
              Text(title).font(.headline)
              Text(detail)
              Text(L("missing")).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
    }.navigationTitle(L("history"))
      .safeAreaInset(edge: .top) {
        if !model.book.history.isEmpty {
          SpokenField(L("search"), text: $query).textFieldStyle(.roundedBorder).padding(.horizontal)
        }
      }
      .overlay {
        if !model.book.history.contains(where: { !$0.voided }) {
          ContentUnavailableView(L("noHistory"), systemImage: "clock")
        }
      }
  }
}
struct Sharing: View {
  var rows: [Item]
  @State private var selection: Set<UUID> = []
  var preview: String {
    rows.filter { selection.contains($0.id) }.map(\.summary).joined(separator: "\n")
  }
  var body: some View {
    List {
      ForEach(rows) { item in
        Button {
          if !selection.insert(item.id).inserted { selection.remove(item.id) }
        } label: {
          Label(
            item.summary,
            systemImage: selection.contains(item.id) ? "checkmark.circle.fill" : "circle"
          ).frame(minHeight: 44)
        }
      }
      if !selection.isEmpty {
        Section(L("preview")) {
          Text(preview)
          ShareLink(item: preview) { Label(L("share"), systemImage: "square.and.arrow.up") }
        }
      }
    }.navigationTitle(L("share"))
  }
}

import SwiftUI

/// A peer of the shopping list, using only existing persisted stock observations.
struct InventoryView: View {
  @Bindable var model: Model
  @State private var query = ""
  @State private var editing: InventoryDraft?

  var body: some View {
    let rows = model.book.inventoryOverview()
    let visible = query.clean.isEmpty ? rows : rows.filter { $0.name.localizedCaseInsensitiveContains(query.clean) }
    List {
      ForEach(visible) { row in
        Button { editing = InventoryDraft(row: row) } label: {
          VStack(alignment: .leading, spacing: 5) {
            Text(row.name).font(.title2).foregroundStyle(.primary)
            if let quantity = row.quantity {
              HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(quantity.formatted()).font(.title3.monospacedDigit().weight(.medium))
                  .foregroundStyle(quantity == 0 ? Color.secondary : Color.teal)
                if quantity == 0 { Text(L("stock.zero")).foregroundStyle(.secondary) }
                else if !row.unit.isEmpty { Text(row.unit).foregroundStyle(.secondary) }
              }
              if let date = row.observation?.date {
                Text(L("stock.counted") + " · " + date.formatted(date: .abbreviated, time: .shortened))
                  .font(.caption).foregroundStyle(.secondary)
              }
            } else {
              Text(L(row.needsRecount ? "stock.recount" : "stock.unknown"))
                .font(.subheadline).foregroundStyle(.secondary)
              if let date = row.observation?.date {
                Text(L("stock.counted") + " · " + date.formatted(date: .abbreviated, time: .shortened))
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 8)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stock.row." + row.name)
        .contextMenu {
          Button(L("edit"), systemImage: "pencil") { editing = InventoryDraft(row: row) }
          if let quantity = row.quantity, quantity > 0 {
            Button(L("stock.deduct"), systemImage: "minus.circle") { editing = InventoryDraft(row: row, deduct: true) }
          }
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 22, bottom: 0, trailing: 22))
        .listRowSeparator(.hidden)
      }
      if visible.isEmpty {
        Text(L(query.clean.isEmpty ? "stock.empty" : "stock.noResults"))
          .foregroundStyle(.secondary).font(.title3)
          .frame(maxWidth: .infinity, alignment: .center)
          .padding(.vertical, 32)
          .listRowSeparator(.hidden)
      }
      Text(L("stock.help")).font(.footnote).foregroundStyle(.secondary)
        .listRowSeparator(.hidden)
    }
    .listStyle(.plain)
    .navigationBarTitleDisplayMode(.inline)
    .searchable(text: $query, prompt: Text(L("stock.search")))
    .safeAreaInset(edge: .bottom) {
      Button { editing = InventoryDraft() } label: {
        Image(systemName: "plus").font(.title2.weight(.semibold)).frame(width: 44, height: 44)
      }
      .buttonStyle(.glassProminent).buttonBorderShape(.circle)
      .accessibilityLabel(L("stock.add")).accessibilityIdentifier("stock.add")
      .frame(maxWidth: .infinity).padding(.bottom, 8)
    }
    .sheet(item: $editing) { draft in
      NavigationStack { InventoryEditor(model: model, draft: draft) }
    }
  }
}

private struct InventoryDraft: Identifiable {
  let id = UUID()
  var row: InventoryOverviewRow? = nil
  var deduct = false
}

private struct InventoryEditor: View {
  @Bindable var model: Model
  let draft: InventoryDraft
  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @State private var amount: String
  @State private var unit: String
  @State private var unknown: Bool
  @State private var deduct: Bool
  @State private var failure: String? = nil

  init(model: Model, draft: InventoryDraft) {
    self.model = model
    self.draft = draft
    _name = State(initialValue: draft.row?.name ?? "")
    _amount = State(initialValue: draft.deduct ? "" : draft.row?.quantity?.description ?? "")
    _unit = State(initialValue: draft.row?.unit ?? "")
    _unknown = State(initialValue: false)
    _deduct = State(initialValue: draft.deduct)
  }
  private var canDeduct: Bool { (draft.row?.quantity ?? 0) > 0 }
  private var valid: Bool {
    guard Item(name: name.clean, unit: unit.clean).valid, unit.clean.count <= 64 else { return false }
    if unknown && !deduct { return true }
    guard let number = Book.stockAmount(amount) else { return false }
    if deduct { return number > 0 && number <= (draft.row?.quantity ?? 0) }
    return number == 0 || !unit.clean.isEmpty
  }
  var body: some View {
    Form {
      Section {
        if draft.row == nil {
          TextField(L("name"), text: $name).accessibilityIdentifier("stock.name")
        } else {
          Text(name).font(.title2)
        }
        if canDeduct {
          Picker(L("stock.operation"), selection: $deduct) {
            Text(L("stock.set")).tag(false)
            Text(L("stock.deduct")).tag(true)
          }
          .pickerStyle(.segmented)
          .onChange(of: deduct) { _, value in
            amount = value ? "" : draft.row?.quantity?.description ?? ""
            unit = draft.row?.unit ?? ""
          }
        }
        if !deduct { Toggle(L("stock.unknown"), isOn: $unknown) }
        if deduct || !unknown {
          TextField(L(deduct ? "stock.deduct" : "quantity"), text: $amount)
            .keyboardType(.decimalPad).accessibilityIdentifier("stock.quantity")
          if deduct { Text(unit).foregroundStyle(.secondary) }
          else { TextField(L("unit"), text: $unit).accessibilityIdentifier("stock.unit") }
        }
      } footer: { Text(L("stock.editHelp")) }
    }
    .navigationTitle(L(draft.row == nil ? "stock.add" : "stock.edit"))
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } }
      ToolbarItem(placement: .confirmationAction) {
        Button(L("save")) {
          do {
            if try model.transact({ book in
              try book.recordInventory(name: name, quantity: unknown && !deduct ? nil : amount,
                unit: unit, deduct: deduct, expected: draft.row)
            }) { dismiss() }
          } catch ListError.duplicate { failure = L("stock.duplicate") }
          catch ListError.stale { failure = L("changed") }
          catch { failure = L("error") }
        }
        .disabled(!valid).accessibilityIdentifier("stock.save")
      }
    }
    .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
      Button(L("ok")) { failure = nil }
    }
  }
}

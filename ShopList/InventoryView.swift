import SwiftUI
import FoundationModels

@Generable
private struct GeneratedStockEstimate {
  var id: Int
  @Guide(description: "Decimal quantity between zero and the supplied upper bound, or empty string if unknown.")
  var quantity: String
  @Guide(description: "low or medium only")
  var confidence: String
}
@Generable
private struct GeneratedStockBatch { var estimates: [GeneratedStockEstimate] }

@MainActor
@Observable final class InventoryEstimateCache {
  private struct Entry {
    let candidate: StockEstimateCandidate
    let provider: String
    let value: StockEstimate
  }
  private var entries: [String: Entry] = [:]
  private var attempt: UUID?
  private var failedUntil: Date? = nil
  private var failedProvider: String? = nil
  private(set) var loading = false
  private(set) var unavailable = false

  func result(_ candidate: StockEstimateCandidate, provider: String) -> StockEstimate? {
    guard let entry = entries[candidate.key], entry.candidate == candidate, entry.provider == provider else { return nil }
    return entry.value
  }
  func refresh(_ candidates: [StockEstimateCandidate], provider: String) async {
    // Full evidence comparison and attempt token guard both late results and model changes.
    let eligible = Array(candidates.prefix(60))
    let validKeys = Set(eligible.map(\.key))
    entries = entries.filter { validKeys.contains($0.key) && $0.value.provider == provider }
    let pending = eligible.filter { result($0, provider: provider) == nil }
    guard !pending.isEmpty else { attempt = nil; loading = false; unavailable = false; return }
    if failedProvider == provider, let failedUntil, failedUntil > Date() { return }
    let token = UUID()
    attempt = token
    loading = true
    unavailable = false
    defer { if attempt == token { loading = false } }
    do {
      try await Task.sleep(for: .milliseconds(500))
      try Task.checkCancellation()
      let api: RemoteAPI?
      #if SHOPLIST_SIMULATOR_TESTS && targetEnvironment(simulator)
      let synthetic = ProcessInfo.processInfo.environment["SHOPLIST_UI_TEST_INVENTORY"] == "1"
        && ProcessInfo.processInfo.environment["SHOPLIST_UI_TEST_ID"].flatMap(UUID.init(uuidString:)) != nil
      #else
      let synthetic = false
      #endif
      if synthetic { api = nil }
      else if Provider.current == .apple {
        guard ShoppingAssistant.appleStatus == .ready else { throw RemoteError.configuration }
        api = nil
      } else { api = try await Provider.api() }
      for start in stride(from: 0, to: pending.count, by: StockEstimation.batchSize) {
        guard attempt == token else { return }
        try Task.checkCancellation()
        let chunk = Array(pending[start..<min(start + StockEstimation.batchSize, pending.count)])
        let values: [StockEstimate]
        if synthetic {
          values = chunk.map { StockEstimate(quantity: Book.stockAmount($0.evidence.upperBound), confidence: "low") }
        } else if let api {
          values = try await api.estimateInventory(chunk)
        } else {
          let session = LanguageModelSession(instructions: StockEstimation.instructions)
          let reply = try await session.respond(to: StockEstimation.prompt(chunk), generating: GeneratedStockBatch.self,
            options: GenerationOptions(sampling: .greedy))
          values = try StockEstimation.validate(reply.content.estimates.map {
            InventoryEstimateAnswer(id: $0.id, quantity: $0.quantity, confidence: $0.confidence)
          }, for: chunk)
        }
        try Task.checkCancellation()
        guard attempt == token else { return }
        for (candidate, value) in zip(chunk, values) {
          entries[candidate.key] = Entry(candidate: candidate, provider: provider, value: value)
        }
      }
      if attempt == token { failedUntil = nil; failedProvider = nil }
    } catch {
      guard !Task.isCancelled, attempt == token else { return }
      unavailable = true
      failedUntil = Date().addingTimeInterval(300)
      failedProvider = provider
    }
  }
}

/// The only stock action is an explicit zero observation. Estimates are never stored as facts.
struct InventoryView: View {
  @Bindable var model: Model
  let cache: InventoryEstimateCache
  @AppStorage("provider") private var provider = "apple"
  @AppStorage("chatGPT.model") private var chatModel = ""
  @AppStorage("classify") private var appleEnabled = true
  @AppStorage("inventoryProviderRevision") private var providerRevision = 0
  @Environment(\.scenePhase) private var phase
  @State private var now = Date()
  @State private var query = ""
  @State private var failure = false

  private var providerKey: String { provider + ":" + chatModel + ":" + String(appleEnabled) + ":" + String(providerRevision) }
  private struct RefreshKey: Equatable { let provider: String; let candidates: [StockEstimateCandidate]; let active: Bool }
  var body: some View {
    let projected = model.book.inventoryEstimation(now: now)
    let visible = query.clean.isEmpty ? projected : projected.filter { $0.row.name.localizedCaseInsensitiveContains(query.clean) }
    // Recent movements/observations first, deterministic fallback for older stock.
    let candidates = projected.sorted { a, b in
      let left = max(a.row.lastMovement ?? .distantPast, a.row.observation?.date ?? .distantPast)
      let right = max(b.row.lastMovement ?? .distantPast, b.row.observation?.date ?? .distantPast)
      return left == right ? a.id < b.id : left > right
    }.compactMap(\.candidate)
    let key = RefreshKey(provider: providerKey, candidates: Array(candidates.prefix(60)), active: phase == .active)
    List {
      if cache.loading || cache.unavailable {
        HStack(spacing: 8) {
          if cache.loading { ProgressView() }
          Text(L(cache.loading ? "stock.estimating" : "stock.modelUnavailable"))
            .font(.footnote).foregroundStyle(.secondary)
        }.listRowSeparator(.hidden)
      }
      ForEach(visible) { projection in
        stockRow(projection)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("stock.row." + projection.row.name)
          .accessibilityAction(named: Text(L("stock.clear"))) { if !projection.cleared { clear(projection.row) } }
          .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if !projection.cleared {
              Button(role: .destructive) { clear(projection.row) } label: {
                Label(L("stock.clear"), systemImage: "trash")
              }.accessibilityIdentifier("stock.clear")
            }
          }
          .listRowInsets(EdgeInsets(top: 0, leading: 22, bottom: 0, trailing: 22))
          .listRowSeparator(.hidden)
      }
      if visible.isEmpty {
        Text(L(query.clean.isEmpty ? "stock.empty" : "stock.noResults"))
          .foregroundStyle(.secondary).font(.title3)
          .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 32)
          .listRowSeparator(.hidden)
      }
      Text(L("stock.aiHelp")).font(.footnote).foregroundStyle(.secondary).listRowSeparator(.hidden)
    }
    .listStyle(.plain)
    .navigationBarTitleDisplayMode(.inline)
    .searchable(text: $query, prompt: Text(L("stock.search")))
    .task(id: key) {
      guard key.active else { return }
      await cache.refresh(key.candidates, provider: key.provider)
      // One delayed retry for transient failures, cancel when leaving or evidence changes.
      if cache.unavailable {
        do { try await Task.sleep(for: .seconds(305)); await cache.refresh(key.candidates, provider: key.provider) } catch { }
      }
    }
    .task {
      while !Task.isCancelled {
        now = Date()
        do { try await Task.sleep(for: .seconds(60)) } catch { return }
      }
    }
    .onChange(of: model.book) { _, _ in now = Date() }
    .onChange(of: phase) { _, _ in now = Date() }
    .alert(L("error"), isPresented: $failure) { Button(L("ok")) {} }
  }
  @ViewBuilder private func stockRow(_ p: InventoryEstimateProjection) -> some View {
    let row = p.row
    VStack(alignment: .leading, spacing: 6) {
      Text(row.name).font(.title2).foregroundStyle(.primary)
      if p.cleared {
        Text("0 · " + L("stock.confirmedEmpty")).font(.title3.monospacedDigit()).foregroundStyle(.secondary)
      } else if let candidate = p.candidate, let result = cache.result(candidate, provider: providerKey), let qty = result.quantity,
                let cap = Book.stockAmount(candidate.evidence.upperBound), cap > 0 {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text("≈ " + qty.formatted()).font(.title3.monospacedDigit().weight(.medium)).foregroundStyle(.teal)
          Text(candidate.evidence.unit).foregroundStyle(.secondary)
          Spacer(minLength: 4)
          Text(L(result.confidence == "medium" ? "stock.mediumConfidence" : "stock.lowConfidence"))
            .font(.caption).foregroundStyle(.secondary)
        }
        ProgressView(value: min(1, max(0, NSDecimalNumber(decimal: qty / cap).doubleValue)))
          .tint(.teal).accessibilityLabel(L("stock.estimatedFraction"))
        Text(L("stock.estimate") + " · " + L("stock.evidenceLimit") + " " + cap.formatted() + " " + candidate.evidence.unit)
          .font(.caption).foregroundStyle(.secondary)
      } else if let quantity = row.quantity, quantity > 0, !row.unit.isEmpty {
        Text(quantity.formatted() + " " + row.unit + " · " + L("stock.counted"))
          .font(.subheadline).foregroundStyle(.secondary)
        Text(L("stock.unknown")).font(.caption).foregroundStyle(.secondary)
      } else {
        Text(L("stock.unknown")).font(.subheadline).foregroundStyle(.secondary)
      }
      if let date = row.observation?.date {
        Text(L("stock.counted") + " · " + date.formatted(date: .abbreviated, time: .shortened))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8).contentShape(Rectangle())
  }
  private func clear(_ row: InventoryOverviewRow) {
    do {
      _ = try model.transact { book in
        try book.recordInventory(name: row.name, quantity: "0", unit: "", expected: row)
      }
      now = Date()
    } catch { failure = true }
  }
}

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct SheetID: Identifiable { let id: UUID }
private struct URLBox: Identifiable { let id = UUID(); let url: URL }

struct BatchFailure: Identifiable {
  let id = UUID()
  let name: String
  let reason: String
}

struct BatchReport {
  var created = 0
  var existing = 0
  var needsReview = 0
  var draftIDs: [UUID] = []
  var existingReceiptIDs: [UUID] = []
  var failures: [BatchFailure] = []
}

func receiptKindLabel(_ kind: ReceiptLineKind) -> String {
  L("receipt.kind." + kind.rawValue)
}

func receiptIssueText(_ code: String) -> String {
  L("receipt.issue." + code)
}

func categoryDisplayName(_ key: String) -> String {
  key.isEmpty ? "" : L(key)
}

func moneyText(_ minor: Int64?, currency: String) -> String {
  guard let minor else { return L("receipt.unknownAmountShort") }
  return Money.label(minor: minor, currency: currency.isEmpty ? "EUR" : currency)
}

struct ReceiptCenterView: View {
  @Bindable var model: Model
  var cameraFirst = false
  @Environment(\.dismiss) private var dismiss

  // All sources share the existing receipt import pipeline. Alternate pickers
  // open only after the camera cover has finished dismissing.
  private enum CameraExit {
    case scan([UIImage]), photos, files, cancel, failure(String)
  }
  @State private var cameraExit: CameraExit?
  @State private var initialCameraOpened = false
  @State private var openingCamera = false
  @State private var showPhotos = false
  @State private var mode: ReceiptImportMode = .current
  @State private var mergeImages = false
  @State private var modeExplicitlyChosen = false
  @State private var photoItems: [PhotosPickerItem] = []
  @State private var showFiles = false
  @State private var showScanner = false
  @State private var showPaste = false
  @State private var busy = false
  @State private var progressText = ""
  @State private var banner: String?
  @State private var report: BatchReport?
  @State private var workingTask: Task<Void, Never>?

  @State private var reviewTarget: SheetID?
  @State private var reviewNotice: String?
  @State private var detailTarget: SheetID?

  @AppStorage("keepReceiptAssets") private var keepAssets = true
  @AppStorage("receiptAutoPost") private var autoPost = false

  var drafts: [ReceiptRecord] {
    model.book.receiptList.filter { $0.status == .draft }.sorted { $0.createdAt > $1.createdAt }
  }
  var confirmed: [ReceiptRecord] {
    model.book.receiptList.filter { $0.status == .confirmed }
      .sorted { ($0.confirmedAt ?? $0.createdAt) > ($1.confirmedAt ?? $1.createdAt) }
  }

  var sourceCaption: String {
    if Provider.current == .apple { return L("receipt.sourceApple") }
    return L("receipt.sourceOnline") + " · " + L("source." + Provider.current.rawValue)
  }

  var body: some View {
    List {
      if let banner {
        Section {
          Text(banner).font(.footnote).foregroundStyle(.secondary)
          if banner == L("receipt.error.cameraDenied") || banner == L("receipt.error.noCamera") {
            Button(L("openSettings")) {
              if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
              }
            }
          }
        }
      }

      Section {
        Picker(L("receipt.mode"), selection: Binding(
          get: { mode }, set: { mode = $0; modeExplicitlyChosen = true })) {
          Text(L("receipt.modeCurrent")).tag(ReceiptImportMode.current)
          Text(L("receipt.modeHistory")).tag(ReceiptImportMode.history)
        }
        Toggle(L("receipt.mergeImages"), isOn: $mergeImages)

        Button { openScanner() } label: {
          Label(L("receipt.scan"), systemImage: "doc.viewfinder").frame(minHeight: 44)
        }
        PhotosPicker(
          selection: $photoItems, maxSelectionCount: ReceiptLimits.maxImages, matching: .images
        ) {
          Label(L("receipt.importPhotos"), systemImage: "photo.on.rectangle")
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }.accessibilityIdentifier("receipt.photos")
        Button { showFiles = true } label: {
          Label(L("receipt.importFiles"), systemImage: "folder")
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }.accessibilityIdentifier("receipt.files")
        Button { showPaste = true } label: {
          Label(L("receipt.pasteText"), systemImage: "text.clipboard")
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
      } header: {
        Text(L("receipt.import"))
      } footer: {
        VStack(alignment: .leading, spacing: 4) {
          Text(sourceCaption).fontWeight(.medium)
          Text(L("receipt.autoImportFooter"))
          Text(L("receipt.batchDefaultHistory"))
        }
      }
      .disabled(busy)

      if busy {
        Section {
          HStack {
            ProgressView()
            Text(progressText.isEmpty ? L("receipt.processing") : progressText).font(.callout)
            Spacer()
            Button(L("cancel")) { workingTask?.cancel() }
          }.frame(minHeight: 44)
        }
      }

      if let report {
        Section(L("receipt.batchResult")) {
          Text(reportSummary(report))
          if !report.draftIDs.isEmpty {
            Button(L("receipt.reviewDrafts")) {
              reviewNotice = nil
              reviewTarget = SheetID(id: report.draftIDs[0])
            }
          }
          if !report.existingReceiptIDs.isEmpty && report.draftIDs.isEmpty {
            Button(L("receipt.openOriginal")) {
              detailTarget = SheetID(id: report.existingReceiptIDs[0])
            }
          }
          ForEach(report.failures) { f in
            VStack(alignment: .leading, spacing: 2) {
              Text(f.name).font(.footnote).lineLimit(1)
              Text(f.reason).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }

      if !drafts.isEmpty {
        Section(L("receipt.drafts")) {
          ForEach(drafts) { r in
            Button {
              reviewNotice = nil
              reviewTarget = SheetID(id: r.id)
            } label: {
              receiptSummaryRow(r, subtitle: L("receipt.draftStatus"))
            }
            .swipeActions {
              Button(L("delete"), role: .destructive) {
                _ = try? model.deleteDraftReceipt(id: r.id)
              }
            }
          }
        }
      }

      Section(L("receipt.confirmedList")) {
        if confirmed.isEmpty { Text(L("noHistory")).foregroundStyle(.secondary) }
        ForEach(confirmed) { r in
          Button { detailTarget = SheetID(id: r.id) } label: {
            receiptSummaryRow(
              r, subtitle: r.datePrecision == "unknown" ? L("receipt.dateUnknown") : L("receipt.confirmedStatus"))
          }
        }
      }

      Section {
        Toggle(L("receipt.keepOriginals"), isOn: $keepAssets)
        Toggle(L("receipt.autoPost"), isOn: $autoPost)
        NavigationLink(L("receipt.aliases")) { AliasListView(model: model) }
      } header: {
        Text(L("details"))
      } footer: {
        Text(L("receipt.keepFooter") + "\n" + L("receipt.autoPostFooter"))
      }
    }
    .navigationTitle(L("receipts")).navigationBarTitleDisplayMode(.inline)
    .overlay {
      if cameraFirst && (!initialCameraOpened || openingCamera) {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color(uiColor: .systemBackground))
      }
    }
    .task {
      guard cameraFirst, !initialCameraOpened else { return }
      initialCameraOpened = true
      openScanner()
    }
    .onAppear {
      if !busy { ReceiptAssetStore.pruneOrphans(referenced: Set(model.book.receiptList.map(\.assetName))) }
    }
    .onChange(of: photoItems) { _, items in
      guard !items.isEmpty else { return }
      photoItems = []
      let selection = ReceiptImportSelection.resolve(count: items.count, requestedMode: mode,
        modeExplicitlyChosen: modeExplicitlyChosen, mergeImages: mergeImages)
      runImport {
        var datas: [Data] = []
        var r = BatchReport()
        for item in items {
          if Task.isCancelled { report = r; return }
          if let data = try? await item.loadTransferable(type: Data.self) {
            datas.append(data)
          } else {
            r.failures.append(BatchFailure(name: L("receipt.importPhotos"), reason: L("receipt.error.format")))
          }
        }
        if datas.isEmpty && r.failures.isEmpty { throw ReceiptInputError.emptyFile }
        if selection.mergeImages && !r.failures.isEmpty { report = r; return }
        if !datas.isEmpty {
          let entries = datas.enumerated().map { (name: L("receipt.importPhotos") + " \($0.offset + 1)", data: $0.element) }
          let notice = await processImageEntries(entries, selection: selection, into: &r)
          report = r
          if datas.count == 1 || selection.mergeImages { openResult(r, notice: notice) }
        } else {
          report = r
        }
      }
    }
    .fileImporter(
      isPresented: $showFiles, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: true
    ) { result in
      switch result {
      case .success(let urls): importFiles(urls)
      case .failure: banner = L("receipt.error.format")
      }
    }
    .photosPicker(isPresented: $showPhotos, selection: $photoItems,
      maxSelectionCount: ReceiptLimits.maxImages, matching: .images)
    .fullScreenCover(isPresented: $showScanner, onDismiss: cameraDidDismiss) {
      // Keep native scanning, crop correction and multi-page capture. The
      // compact source button lives above the scanner without covering its
      // own capture, flash or cancellation controls.
      VStack(spacing: 0) {
        HStack {
          Spacer()
          Menu {
            Button(L("receipt.importPhotos"), systemImage: "photo.on.rectangle") {
              cameraExit = .photos
              showScanner = false
            }.accessibilityIdentifier("receipt.cameraPhotos")
            Button(L("receipt.importFiles"), systemImage: "folder") {
              cameraExit = .files
              showScanner = false
            }.accessibilityIdentifier("receipt.cameraFiles")
          } label: {
            Label(L("receipt.chooseSource"), systemImage: "photo.on.rectangle")
              .font(.subheadline.weight(.medium))
              .padding(.horizontal, 12).frame(minHeight: 44)
          }
          .buttonStyle(.glass)
          .accessibilityIdentifier("receipt.cameraSources")
          Spacer()
        }
        .padding(.vertical, 4)
        .background(.black)
        .environment(\.colorScheme, .dark)
        DocumentScannerView(
          onComplete: { images in
            cameraExit = .scan(images)
            showScanner = false
          },
          onCancel: {
            cameraExit = .cancel
            showScanner = false
          },
          onError: { error in
            cameraExit = .failure(describeReceiptError(error))
            showScanner = false
          })
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .background(.black)
      .preferredColorScheme(.dark)
    }
    .sheet(item: $reviewTarget) { target in
      ReceiptReviewView(model: model, receiptID: target.id, initialNotice: reviewNotice)
    }
    .sheet(item: $detailTarget) { target in
      ReceiptDetailView(model: model, receiptID: target.id)
    }
    .sheet(isPresented: $showPaste) {
      PasteReceiptSheet { text in importPastedText(text) }
    }
    .onDisappear { workingTask?.cancel() }
  }

  func reportSummary(_ r: BatchReport) -> String {
    [
      L("receipt.batchNew") + " \(r.created)",
      L("receipt.batchExisting") + " \(r.existing)",
      L("receipt.batchReview") + " \(r.needsReview)",
      L("receipt.batchFailed") + " \(r.failures.count)",
    ].joined(separator: " · ")
  }

  func receiptSummaryRow(_ r: ReceiptRecord, subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(r.store.isEmpty ? L("store") : r.store).font(.headline).foregroundStyle(.primary)
        Spacer()
        if let total = r.declaredTotalMinor, !r.currency.isEmpty {
          Text(Money.label(minor: total, currency: r.currency)).font(.subheadline).foregroundStyle(.primary)
        }
      }
      Text(subtitle + " · \(r.lines.filter { $0.kind == .product }.count) " + L("receipt.itemsUnit"))
        .font(.caption).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
  }

  func openScanner() {
    guard ReceiptCameraAccess.scannerSupported else {
      banner = L("receipt.error.noCamera")
      return
    }
    openingCamera = true
    Task {
      let allowed = await ReceiptCameraAccess.requestPermission()
      openingCamera = false
      if allowed { showScanner = true } else { banner = L("receipt.error.cameraDenied") }
    }
  }

  private func cameraDidDismiss() {
    let exit = cameraExit
    cameraExit = nil
    switch exit {
    case .scan(let images):
      let chosenMode = mode
      runImport {
        let bundle = try await ReceiptMedia.prepareScannedPages(images: images)
        var r = BatchReport()
        let notice = await processBundles([bundle], mode: chosenMode, into: &r)
        report = r
        openResult(r, notice: notice)
      }
    case .photos:
      showPhotos = true
    case .files:
      showFiles = true
    case .failure(let message):
      banner = message
    case .cancel, nil:
      if cameraFirst { dismiss() }
    }
  }

  private func runImport(_ body: @escaping @MainActor () async throws -> Void) {
    guard !busy else { return }
    busy = true
    banner = nil
    workingTask = Task { @MainActor in
      do { try await body() } catch is CancellationError {} catch {
        banner = describeReceiptError(error)
      }
      ReceiptAssetStore.pruneOrphans(
        referenced: Set(model.book.receiptList.map(\.assetName).filter { !$0.isEmpty }))
      busy = false
      progressText = ""
    }
  }

  func openResult(_ r: BatchReport, notice: String?) {
    if r.draftIDs.count == 1 {
      reviewNotice = notice
      reviewTarget = SheetID(id: r.draftIDs[0])
    } else if r.draftIDs.isEmpty, r.existing > 0, let original = r.existingReceiptIDs.first {
      detailTarget = SheetID(id: original)
    }
  }

  func importFiles(_ urls: [URL]) {
    let selection = ReceiptImportSelection.resolve(count: urls.count, requestedMode: mode,
      modeExplicitlyChosen: modeExplicitlyChosen, mergeImages: mergeImages)
    let chosenMode = selection.mode
    runImport {
      var r = BatchReport()
      var imageDatas: [(name: String, data: Data)] = []
      for url in urls {
        try Task.checkCancellation()
        do {
          let data = try await Task.detached(priority: .userInitiated) {
            try ReceiptMedia.readImportedFile(url)
          }.value
          if ReceiptMedia.isPDF(data, url: url) {
            progressText = L("receipt.processing") + " · " + url.lastPathComponent
            let bundle = try await ReceiptMedia.preparePDF(data: data)
            let notice = await processBundles([bundle], mode: chosenMode, into: &r)
            if urls.count == 1, r.draftIDs.count == 1 {
              reviewNotice = notice
              reviewTarget = SheetID(id: r.draftIDs[0])
            } else if urls.count == 1, r.draftIDs.isEmpty, let original = r.existingReceiptIDs.first {
              detailTarget = SheetID(id: original)
            }
          } else {
            imageDatas.append((url.lastPathComponent, data))
          }
        } catch is CancellationError {
          report = r
          return
        } catch {
          r.failures.append(BatchFailure(name: url.lastPathComponent, reason: describeReceiptError(error)))
        }
      }
      if !imageDatas.isEmpty {
        if selection.mergeImages && !r.failures.isEmpty {
          // A merged receipt must include every selected source; do not silently submit a partial one.
          report = r
          return
        }
        let notice = await processImageEntries(imageDatas, selection: selection, into: &r)
        if urls.count == 1 || (selection.mergeImages && r.draftIDs.count <= 1) {
          openResult(r, notice: notice)
        }
      }
      report = r
    }
  }

  private func processImageEntries(_ entries: [(name: String, data: Data)],
    selection: ReceiptImportSelection, into r: inout BatchReport) async -> String? {
    var firstNotice: String?
    // Explicit merged scans are all-or-nothing. Independent imports are isolated so a corrupt image
    // cannot wipe out otherwise usable historical receipts.
    let groups = selection.mergeImages ? [entries] : entries.map { [$0] }
    for group in groups {
      if Task.isCancelled { break }
      do {
        let bundles = try await ReceiptMedia.prepareImages(datas: group.map(\.data),
          mergedPages: selection.mergeImages)
        let notice = await processBundles(bundles, mode: selection.mode, into: &r)
        if firstNotice == nil { firstNotice = notice }
      } catch is CancellationError { break } catch {
        for entry in group {
          r.failures.append(BatchFailure(name: entry.name, reason: describeReceiptError(error)))
        }
      }
    }
    return firstNotice
  }

  private func processBundles(
    _ bundles: [PreparedReceiptBundle], mode chosenMode: ReceiptImportMode,
    into r: inout BatchReport
  ) async -> String? {
    var firstNotice: String?
    for (i, bundle) in bundles.enumerated() {
      if Task.isCancelled { return firstNotice }
      progressText = L("receipt.processing") + " · \(i + 1)/\(bundles.count)"
      do {
        // Check before creating an asset or sending any page to a model.
        if let match = ReceiptEngine.exactImportMatch(contentHash: bundle.assetData.sha256Hex,
          sourceHash: bundle.sourceContentHash, in: model.book) {
          r.existing += 1
          if match.status == .draft {
            if !r.draftIDs.contains(match.id) { r.draftIDs.append(match.id) }
          } else if !r.existingReceiptIDs.contains(match.id) {
            r.existingReceiptIDs.append(match.id)
          }
          continue
        }
        let outcome = try await ReceiptModelRunner.parse(
          bundle: bundle, mode: chosenMode, model: model)
        if let n = outcome.notice, firstNotice == nil { firstNotice = n }
        let parsed = outcome.receipt

        if !parsed.contentHash.isEmpty,
          let existingDraft = drafts.first(where: {
            $0.contentHash == parsed.contentHash && $0.id != parsed.id
          }) {
          ReceiptAssetStore.delete(parsed.assetName)
          r.existing += 1
          if !r.draftIDs.contains(existingDraft.id) { r.draftIDs.append(existingDraft.id) }
          continue
        }

        let dup = ReceiptEngine.duplicates(of: parsed, in: model.book)
        if dup.isHard {
          ReceiptAssetStore.delete(parsed.assetName)
          r.existing += 1
          r.existingReceiptIDs += dup.receiptIDs
          continue
        }

        try model.saveReceiptDraft(parsed)
        r.created += 1
        r.draftIDs.append(parsed.id)
        if !ReceiptEngine.review(parsed, in: model.book).canConfirm { r.needsReview += 1 }
      } catch is CancellationError {
        return firstNotice
      } catch {
        r.failures.append(
          BatchFailure(name: L("receipt.import"), reason: describeReceiptError(error)))
      }
    }
    return firstNotice
  }

  func importPastedText(_ text: String) {
    guard !text.clean.isEmpty else { return }
    let lines = text.components(separatedBy: .newlines).map {
      OCRLineInput(text: $0, confidence: 1, box: nil)
    }
    let doc = OCRDocumentInput(pages: [OCRPageInput(pageIndex: 0, lines: lines, isTextLayer: true)])
    var r = ReceiptParser.parse(
      document: doc, mode: mode, sourceKind: .text, contentHash: text.sha256Hex,
      book: model.book, labelForConcept: { L("concept." + $0.key) })
    r.keepAsset = false
    do {
      try model.saveReceiptDraft(r)
      reviewNotice = nil
      reviewTarget = SheetID(id: r.id)
    } catch { banner = describeReceiptError(error) }
  }
}

private struct PasteReceiptSheet: View {
  let onSubmit: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var text = ""
  var body: some View {
    NavigationStack {
      TextEditor(text: $text).padding(.horizontal, 8)
        .navigationTitle(L("receipt.pasteText")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(L("cancel")) { dismiss() }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button(L("receipt.parseText")) {
              let value = text
              dismiss()
              onSubmit(value)
            }.disabled(text.clean.isEmpty)
          }
        }
    }
  }
}

struct ReceiptReviewView: View {
  var model: Model
  let receiptID: UUID
  @Environment(\.dismiss) private var dismiss

  @State private var draft: ReceiptRecord
  @State private var totalInput = ""
  @State private var itemCountInput = ""
  @State private var notice: String?
  @State private var supplementID: UUID?
  @State private var allowSemantic = false
  @State private var editingLine: ReceiptLine?
  @State private var linkedPurchase: Purchase?
  @State private var previewURL: URLBox?
  @State private var saveTask: Task<Void, Never>?
  @State private var reparseTask: Task<Void, Never>?
  @State private var isBusy = false
  @State private var confirmReparse = false
  @State private var reparseLocally = false
  @State private var didAutoPost = false
  @AppStorage("receiptAutoPost") private var autoPost = false

  init(model: Model, receiptID: UUID, initialNotice: String? = nil) {
    self.model = model
    self.receiptID = receiptID
    let loaded = model.book.receipt(receiptID) ?? ReceiptRecord()
    _draft = State(initialValue: loaded)
    _totalInput = State(
      initialValue: loaded.declaredTotalMinor.map {
        Money.string(minor: $0, currency: loaded.currency.isEmpty ? "EUR" : loaded.currency)
      } ?? "")
    _itemCountInput = State(initialValue: loaded.declaredItemCount.map(String.init) ?? "")
    _notice = State(initialValue: initialNotice)
  }

  var review: ReceiptReview { ReceiptEngine.review(draft, in: model.book) }

  var currencyCode: String { draft.currency.isEmpty ? "EUR" : draft.currency }

  var body: some View {
    NavigationStack {
      Form {
        if let notice {
          Section { Text(notice).font(.footnote).foregroundStyle(.orange) }
        }

        reconciliationSection
        metadataSection
        planSection
        actionsSection
        linesSection
        bottomSection
      }
      .navigationTitle(L("receipt.reviewTitle")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L("close")) {
            saveTask?.cancel()
            persistDraftNow()
            dismiss()
          }
        }
      }
      .onChange(of: draft) { _, _ in scheduleSave() }
      .onDisappear {
        reparseTask?.cancel()
        saveTask?.cancel()
        persistDraftNow()
      }
      .alert(L("receipt.reparseConfirm"), isPresented: $confirmReparse) {
        Button(L("cancel"), role: .cancel) {}
        Button(L("receipt.reparseReplace"), role: .destructive) { runReparse(model: reparseLocally) }
      } message: { Text(L("receipt.reparseReplaceMessage")) }
      .task {
        if autoPost, !didAutoPost, draft.mode == .current, review.autoPostEligible,
          review.duplicate.kind == .none {
          didAutoPost = true
          commit()
        }
      }
      .sheet(item: $editingLine) { line in
        ReceiptLineEditor(line: line, currency: currencyCode) { updated in
          guard let i = draft.lines.firstIndex(where: { $0.id == updated.id }) else { return }
          draft.lines[i] = updated
          draft.lines[i].crossChecked = updated.amountMinor != nil
          saveTask?.cancel()
          persistDraftNow()
        }
      }
      .sheet(item: $linkedPurchase) { p in
        NavigationStack {
          TransactionForm(model: model, sale: p, editing: true)
            .toolbar {
              ToolbarItem(placement: .cancellationAction) {
                Button(L("close")) { linkedPurchase = nil }
              }
            }
        }
      }
      .sheet(item: $previewURL) { box in
        NavigationStack {
          QuickLookPreview(url: box.url)
            .navigationTitle(L("receipt.original"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .cancellationAction) {
                Button(L("close")) { previewURL = nil }
              }
            }
        }
      }
    }
  }

  var reconciliationSection: some View {
    let recon = review.reconciliation
    return Section {
      HStack {
        Text(L("receipt.expectedTotal"))
        Spacer()
        Text(moneyText(recon.expectedTotalMinor, currency: currencyCode)).font(.headline)
      }
      HStack {
        Text(L("receipt.difference"))
        Spacer()
        if let diff = recon.differenceMinor {
          Text(Money.string(minor: diff, currency: currencyCode) + " " + currencyCode)
            .foregroundStyle(diff == 0 ? .green : .red).fontWeight(.semibold)
        } else {
          Text("—").foregroundStyle(.secondary)
        }
      }
      if !recon.blockers.isEmpty {
        ForEach(recon.blockers, id: \.self) { code in
          Label(receiptIssueText(code), systemImage: "exclamationmark.triangle.fill")
            .font(.footnote).foregroundStyle(.red)
        }
      }
      ForEach(recon.warnings, id: \.self) { code in
        Label(receiptIssueText(code), systemImage: "info.circle")
          .font(.footnote).foregroundStyle(.orange)
      }

      if review.duplicate.isHard {
        Label(L("receipt.duplicateHard"), systemImage: "checkmark.shield")
          .font(.footnote).foregroundStyle(.green)
      } else if review.duplicate.kind == .semantic {
        Label(L("receipt.duplicateSemantic"), systemImage: "exclamationmark.circle")
          .font(.footnote).foregroundStyle(.orange)
        Toggle(L("receipt.allowSemantic"), isOn: $allowSemantic).font(.footnote)
      }

      Label(
        review.autoPostEligible ? L("receipt.shadowReady") : L("receipt.shadowNotReady"),
        systemImage: review.autoPostEligible ? "checkmark.circle" : "clock.badge"
      ).font(.caption).foregroundStyle(.secondary)
    } header: {
      Text(L("receipt.reconciliation"))
    } footer: {
      Text(L("receipt.crossCheckHelp"))
    }
  }

  var metadataSection: some View {
    Section(L("details")) {
      HStack {
        TextField(L("store"), text: Binding(
          get: { draft.store }, set: { draft.store = $0 }))
        if !draft.store.isEmpty {
          Button { draft.store = "" } label: { Image(systemName: "xmark.circle.fill") }
            .buttonStyle(.plain).foregroundStyle(.secondary)
        }
      }
      HStack {
        TextField(L("receipt.currency"), text: Binding(
          get: { draft.currency },
          set: { new in
            draft.currency = String(new.uppercased().prefix(3))
            if let t = draft.declaredTotalMinor {
              totalInput = Money.string(minor: t, currency: currencyCode)
            }
          }))
        .keyboardType(.asciiCapable).textInputAutocapitalization(.characters)
        Menu(L("choose")) {
          ForEach(Money.currencies, id: \.self) { code in
            Button(code) {
              draft.currency = code
              if let t = draft.declaredTotalMinor {
                totalInput = Money.string(minor: t, currency: code)
              }
            }
          }
        }
      }
      HStack {
        TextField(L("receipt.declaredTotal"), text: $totalInput)
          .keyboardType(.decimalPad)
        Text(draft.currency).foregroundStyle(.secondary)
      }
      if !totalInput.clean.isEmpty,
        Money.minor(totalInput, currency: currencyCode) == nil {
        Text(L("receipt.invalidAmount")).font(.caption).foregroundStyle(.red)
      }
      HStack {
        Text(L("receipt.declaredItemCount")).foregroundStyle(.secondary)
        TextField(L("receipt.unknownShort"), text: $itemCountInput)
          .keyboardType(.numberPad).multilineTextAlignment(.trailing)
          .onChange(of: itemCountInput) { _, new in draft.declaredItemCount = Int(new) }
      }
      .onAppear { itemCountInput = draft.declaredItemCount.map(String.init) ?? "" }

      Toggle(L("receipt.dateKnown"), isOn: Binding(
        get: { draft.purchasedAt != nil },
        set: { known in
          if known {
            if draft.purchasedAt == nil {
              draft.purchasedAt = Date()
              draft.datePrecision = "datetime"
            }
          } else {
            draft.purchasedAt = nil
            draft.datePrecision = "unknown"
          }
        }))
      if let date = draft.purchasedAt {
        DatePicker(
          L("date"),
          selection: Binding(
            get: { date },
            set: { newValue in draft.purchasedAt = newValue; draft.datePrecision = "datetime" }),
          in: ...Date(), displayedComponents: [.date, .hourAndMinute])
      }
      TextField(L("receipt.reference"), text: Binding(
        get: { draft.reference }, set: { draft.reference = $0 }))

      Picker(L("receipt.mode"), selection: Binding(
        get: { draft.mode }, set: { draft.mode = $0 })) {
        Text(L("receipt.modeCurrent")).tag(ReceiptImportMode.current)
        Text(L("receipt.modeHistory")).tag(ReceiptImportMode.history)
      }

      if !review.duplicate.isHard {
        Picker(L("receipt.linkMode"), selection: $supplementID) {
          Text(L("receipt.newPurchase")).tag(Optional<UUID>.none)
          ForEach(review.supplementCandidates, id: \.self) { pid in
            Text(purchaseOptionLabel(pid)).tag(Optional<UUID>.some(pid))
          }
        }
      }
    }
  }

  var planSection: some View {
    Section {
      if draft.mode == .history {
        Text(L("receipt.historyNoList")).font(.footnote).foregroundStyle(.secondary)
      } else if supplementID != nil {
        Text(L("receipt.supplementHint")).font(.footnote).foregroundStyle(.secondary)
      } else if review.allocations.isEmpty {
        Text(L("receipt.noAutoAlloc")).font(.footnote).foregroundStyle(.secondary)
      } else {
        ForEach(review.allocations.keys.sorted { $0.uuidString < $1.uuidString }, id: \.self) { itemID in
          if let item = model.book.items.first(where: { $0.id == itemID }),
            let deduct = review.allocations[itemID], let target = item.quantity.amount {
            let remain = max(Decimal(0), target - deduct)
            Text("\(item.name): \(item.quantity) \(item.unit) → \(remain.description) \(item.unit)")
              .font(.footnote)
          }
        }
      }
      Text(L("receipt.packageNotQtyHint")).font(.caption).foregroundStyle(.secondary)
    } header: {
      Text(L("receipt.listEffect"))
    }
  }

  var actionsSection: some View {
    Section {
      Button {
        openPreview()
      } label: {
        Label(L("receipt.viewOriginal"), systemImage: "doc.text.magnifyingglass")
      }.disabled(draft.assetName.isEmpty)
      if draft.assetName.isEmpty {
        Text(L("receipt.noOriginal")).font(.caption).foregroundStyle(.secondary)
      }
      Button {
        reparseLocally = false
        confirmReparse = true
      } label: {
        Label(L("receipt.reparseModel"), systemImage: "sparkles")
      }.disabled(isBusy || draft.assetName.isEmpty)
      Button {
        reparseLocally = true
        confirmReparse = true
      } label: {
        Label(L("receipt.reparseLocal"), systemImage: "text.viewfinder")
      }.disabled(isBusy || draft.assetName.isEmpty)
    } footer: {
      if Provider.current == .apple {
        Text(L("receipt.sourceApple"))
      }
    }
  }

  var linesSection: some View {
    Section {
      ForEach(draft.lines) { line in
        Button { editingLine = line } label: {
          lineRow(line)
        }
        .buttonStyle(.plain)
        .contextMenu {
          Button(L("edit"), systemImage: "pencil") { editingLine = line }
          Button(L("receipt.splitLine"), systemImage: "scissors") { splitLine(line.id) }
            .disabled(draft.lines.count >= 2000)
          if draft.lines.last?.id != line.id {
            Button(L("receipt.mergeNext"), systemImage: "arrow.down.to.line") { mergeLine(line.id) }
          }
          Button(
            line.include ? L("receipt.excludeLine") : L("receipt.includeLine"),
            systemImage: line.include ? "eye.slash" : "eye"
          ) {
            guard let i = draft.lines.firstIndex(where: { $0.id == line.id }) else { return }
            draft.lines[i].include.toggle()
            persistDraftNow()
          }
          Button(L("delete"), systemImage: "trash", role: .destructive) {
            draft.lines.removeAll { $0.id == line.id }
            persistDraftNow()
          }
        }
      }
      .onDelete { offsets in
        draft.lines.remove(atOffsets: offsets)
        persistDraftNow()
      }
      Button {
        let line = ReceiptLine(rawText: "", kind: .product, name: "", amountMinor: nil)
        draft.lines.append(line)
        editingLine = line
      } label: {
        Label(L("receipt.addLine"), systemImage: "plus.circle")
      }
    } header: {
      Text(L("receipt.lines"))
    }
  }

  func lineRow(_ line: ReceiptLine) -> some View {
    let recon = review.reconciliation
    return VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(receiptKindLabel(line.kind)).font(.caption2)
          .padding(.horizontal, 6).padding(.vertical, 2)
          .background(line.kind == .product ? Color.teal.opacity(0.15) : Color.secondary.opacity(0.12), in: Capsule())
        Text(line.displayName.isEmpty ? L("receipt.unnamedLine") : line.displayName)
          .font(.body).foregroundStyle(line.include ? .primary : .secondary)
          .strikethrough(!line.include)
        Spacer()
        if let amt = line.amountMinor {
          VStack(alignment: .trailing, spacing: 1) {
            Text(Money.string(minor: amt, currency: currencyCode)).font(.body.monospacedDigit())
              .foregroundStyle(.primary)
            if line.kind == .product, let net = recon.netByLineID[line.id], net != amt {
              Text(L("receipt.netShort") + " " + Money.string(minor: net, currency: currencyCode))
                .font(.caption2).foregroundStyle(.secondary)
            }
          }
        } else if line.kind != .other || line.include {
          Text(L("receipt.fillAmount")).font(.caption).foregroundStyle(.red)
        }
      }
      let meta = metaDescription(line)
      if !meta.isEmpty { Text(meta).font(.caption).foregroundStyle(.secondary) }
      HStack(spacing: 8) {
        if recon.duplicateDiscountIDs.contains(line.id) {
          Text(L("receipt.discountDedup")).font(.caption2).foregroundStyle(.secondary)
        }
        if line.kind == .product && !line.crossChecked {
          Label(L("receipt.notCrossChecked"), systemImage: "eye.trianglebadge.exclamationmark")
            .font(.caption2).foregroundStyle(.orange)
        }
        if line.kind == .product && line.productKey.isEmpty {
          Text(L("receipt.unknownProductOK")).font(.caption2).foregroundStyle(.secondary)
        }
      }
    }.padding(.vertical, 3)
  }

  func metaDescription(_ line: ReceiptLine) -> String {
    var parts: [String] = []
    if !line.quantity.isEmpty {
      parts.append(line.quantity + (line.unit.isEmpty ? "" : " " + line.unit))
    }
    if !line.packageAmount.isEmpty {
      parts.append(L("receipt.packageLabel") + " " + line.packageAmount + " " + line.packageUnit)
    }
    if !line.unitPriceText.isEmpty { parts.append(L("receipt.unitPriceLabel") + " " + line.unitPriceText) }
    if !line.category.isEmpty { parts.append(categoryDisplayName(line.category)) }
    return parts.joined(separator: " · ")
  }

  var bottomSection: some View {
    Section {
      if review.duplicate.isHard, let pid = review.duplicate.purchaseIDs.first,
        let sale = model.book.history.first(where: { $0.id == pid }) {
        Button(L("receipt.openOriginal")) { linkedPurchase = sale }
          .buttonStyle(.borderedProminent).frame(maxWidth: .infinity)
      } else {
        Button {
          commit()
        } label: {
          Text(L("receipt.confirmImport")).font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).disabled(!canAttemptCommit || isBusy).frame(minHeight: 44)
      }
      Button(L("receipt.saveDraft")) {
        saveTask?.cancel()
        persistDraftNow()
        dismiss()
      }.disabled(isBusy)
    }
  }

  var canAttemptCommit: Bool {
    if draft.status == .confirmed { return false }
    if !review.canConfirm { return false }
    if review.duplicate.kind == .semantic && !allowSemantic { return false }
    if !totalInput.clean.isEmpty, Money.minor(totalInput, currency: currencyCode) == nil { return false }
    return true
  }

  func scheduleSave() {
    saveTask?.cancel()
    let snapshot = draft
    saveTask = Task { @MainActor in
      do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
      guard !Task.isCancelled else { return }
      guard snapshot.status == .draft, model.book.receipt(receiptID)?.status == .draft else { return }
      _ = try? model.saveReceiptDraft(snapshot)
    }
  }

  func persistDraftNow() {
    guard draft.status == .draft, model.book.receipt(receiptID)?.status == .draft else { return }
    // Persist pending typed amounts before committing or leaving.
    syncAmountsFromInputs()
    _ = try? model.saveReceiptDraft(draft)
  }

  func syncAmountsFromInputs() {
    draft.declaredTotalMinor = totalInput.clean.isEmpty
      ? nil : Money.minor(totalInput, currency: currencyCode).map { abs($0) }
    draft.declaredItemCount = itemCountInput.clean.isEmpty ? nil : Int(itemCountInput.clean)
  }

  func commit() {
    guard !isBusy else { return }
    saveTask?.cancel()
    syncAmountsFromInputs()
    isBusy = true
    defer { isBusy = false }
    do {
      try model.saveReceiptDraft(draft)
      _ = try model.commitReceiptDraft(
        id: receiptID, allowSemanticDuplicate: allowSemantic, supplementPurchaseID: supplementID)
      dismiss()
    } catch {
      notice = describeReceiptError(error)
    }
  }

  func openPreview() {
    if let url = ReceiptAssetStore.url(for: draft.assetName, createDirectory: false) {
      previewURL = URLBox(url: url)
    } else {
      notice = L("receipt.error.noAsset")
    }
  }

  func purchaseOptionLabel(_ pid: UUID) -> String {
    guard let p = model.book.history.first(where: { $0.id == pid }) else { return String(pid.uuidString.prefix(8)) }
    return p.date.formatted(.dateTime.month().day()) + " · " + p.store + " · "
      + p.lines.prefix(2).map(\.summary).joined(separator: ", ")
  }

  func splitLine(_ id: UUID) {
    do {
      try model.saveReceiptDraft(draft)
      try model.transact(remember: false) { try $0.splitReceiptLine(receiptID: receiptID, lineID: id) }
      reloadFromBook()
      notice = L("receipt.splitHint")
    } catch { notice = describeReceiptError(error) }
  }

  func mergeLine(_ id: UUID) {
    do {
      try model.saveReceiptDraft(draft)
      try model.transact(remember: false) { try $0.mergeReceiptLineWithNext(receiptID: receiptID, lineID: id) }
      reloadFromBook()
    } catch { notice = describeReceiptError(error) }
  }

  func reloadFromBook() {
    if let fresh = model.book.receipt(receiptID) {
      draft = fresh
      totalInput = fresh.declaredTotalMinor.map {
        Money.string(minor: $0, currency: fresh.currency.isEmpty ? "EUR" : fresh.currency)
      } ?? ""
      itemCountInput = fresh.declaredItemCount.map(String.init) ?? ""
    }
  }

  func runReparse(model useLocal: Bool) {
    reparseTask?.cancel()
    saveTask?.cancel()
    syncAmountsFromInputs()
    let original = draft
    do { try model.saveReceiptDraft(original) } catch {
      notice = describeReceiptError(error)
      return
    }
    isBusy = true
    reparseTask = Task { @MainActor in
      defer { isBusy = false }
      do {
        let outcome = try await model.reparseAsset(receipt: original, localOnly: useLocal)
        guard !Task.isCancelled else { return }
        syncAmountsFromInputs()
        guard draft == original, model.book.receipt(receiptID) == original else { throw ListError.stale }
        saveTask?.cancel()
        try model.saveReceiptDraft(outcome.receipt)
        reloadFromBook()
        notice = outcome.notice
      } catch is CancellationError {} catch {
        notice = describeReceiptError(error)
      }
    }
  }
}

struct ReceiptLineEditor: View {
  let currency: String
  var onSave: (ReceiptLine) -> Void
  @Environment(\.dismiss) private var dismiss

  @State var line: ReceiptLine
  @State private var amountText: String
  @State private var unitPriceInput: String

  init(line: ReceiptLine, currency: String, onSave: @escaping (ReceiptLine) -> Void) {
    self.currency = currency
    self.onSave = onSave
    _line = State(initialValue: line)
    _amountText = State(initialValue: line.amountMinor.map { Money.string(minor: $0, currency: currency) } ?? "")
    _unitPriceInput = State(initialValue: line.unitPriceText)
  }

  var parsedAmount: Int64? {
    guard !amountText.clean.isEmpty else { return nil }
    return Money.minor(amountText, currency: currency).map { abs($0) }
  }

  var amountValid: Bool {
    amountText.clean.isEmpty || Money.minor(amountText, currency: currency) != nil
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Toggle(L("receipt.includeLine"), isOn: $line.include)
          Picker(L("receipt.kind"), selection: $line.kind) {
            ForEach(ReceiptLineKind.allCases, id: \.self) { k in
              Text(receiptKindLabel(k)).tag(k)
            }
          }
        }

        Section(L("name")) {
          TextField(L("receipt.rawLabel"), text: $line.name)
          TextField(L("receipt.canonicalName"), text: $line.canonicalName)
          Menu(L("receipt.chooseConcept")) {
            Button(L("receipt.noConcept")) { line.productKey = ""; line.userEdited = true }
            Divider()
            ForEach(ProductMemory.concepts, id: \.key) { concept in
              Button(L("concept." + concept.key)) {
                line.canonicalName = L("concept." + concept.key)
                line.productKey = concept.key
                line.category = concept.category
                line.userEdited = true
              }
            }
          }
        }

        Section(L("quantity")) {
          HStack {
            TextField(L("quantity"), text: $line.quantity).keyboardType(.decimalPad)
            TextField(L("unit"), text: $line.unit)
          }
          HStack {
            Text(L("receipt.packageLabel")).foregroundStyle(.secondary)
            TextField(L("quantity"), text: $line.packageAmount).keyboardType(.decimalPad)
            TextField(L("unit"), text: $line.packageUnit)
          }
        }

        Section {
          TextField(L("receipt.amount"), text: $amountText).keyboardType(.decimalPad)
          TextField(L("receipt.unitPriceLabel"), text: $unitPriceInput).keyboardType(.decimalPad)
          if !amountValid { Text(L("receipt.invalidAmount")).font(.caption).foregroundStyle(.red) }
          if line.quantity.isEmpty && !line.packageAmount.isEmpty {
            Text(L("receipt.packageNotQtyHint")).font(.caption).foregroundStyle(.secondary)
          }
        } header: {
          Text(L("receipt.moneyFields"))
        }

        Section {
          if line.kind == .discount {
            Toggle(L("receipt.linkPrevDiscount"), isOn: $line.discountLinkedToPrevious)
            Toggle(L("receipt.couponDetail"), isOn: $line.couponDetail)
          }
          if line.kind == .tax {
            Toggle(L("receipt.taxIncluded"), isOn: $line.taxIncluded)
          }
          if line.kind == .product {
            Picker(L("category"), selection: Binding(
              get: { line.category }, set: { line.category = $0 })) {
              Text(L("general")).tag("")
              ForEach(ProductMemory.categories, id: \.self) { key in
                Text(categoryDisplayName(key)).tag(key)
              }
            }
          }
        }

        Section { Text(line.rawText).font(.caption).foregroundStyle(.secondary) } header: {
          Text(L("receipt.rawTextLabel"))
        }
      }
      .navigationTitle(L("edit")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L("cancel")) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(L("save")) {
            var updated = line
            updated.name = updated.name.clean.isEmpty ? updated.canonicalName.clean : updated.name.clean
            if updated.canonicalName.clean.isEmpty { updated.canonicalName = updated.name }
            updated.amountMinor = parsedAmount
            updated.unitPriceText = unitPriceInput.clean.replacingOccurrences(of: ",", with: ".")
            updated.userEdited = true
            onSave(updated)
            dismiss()
          }.disabled(!amountValid || (line.kind == .product && line.name.clean.isEmpty && line.canonicalName.clean.isEmpty))
        }
      }
    }
  }
}

struct ReceiptDetailView: View {
  var model: Model
  let receiptID: UUID
  @Environment(\.dismiss) private var dismiss
  @State private var previewURL: URLBox?
  @State private var purchaseToEdit: Purchase?
  @State private var reidentifyLine: ReceiptLine?
  @State private var confirmDeleteAsset = false
  @State private var errorText: String?

  var receipt: ReceiptRecord? { model.book.receipt(receiptID) }

  var body: some View {
    NavigationStack {
      Group {
        if let r = receipt {
          List {
            if let errorText { Section { Text(errorText).font(.caption).foregroundStyle(.red) } }
            Section {
              LabeledContent(L("store"), value: r.store.isEmpty ? "—" : r.store)
              LabeledContent(L("receipt.currency"), value: r.currency)
              LabeledContent(L("receipt.declaredTotal"), value: moneyText(r.declaredTotalMinor, currency: r.currency))
              if !r.reference.isEmpty { LabeledContent(L("receipt.reference"), value: r.reference) }
              LabeledContent(L("date"), value: r.purchasedAt?.formatted() ?? L("receipt.dateUnknown"))
              if let pid = r.purchaseID, let sale = model.book.history.first(where: { $0.id == pid }) {
                Button {
                  purchaseToEdit = sale
                } label: {
                  HStack {
                    Text(sale.voided ? L("receipt.purchaseVoided") : L("receipt.viewPurchase"))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                  }
                }
              }
            }

            Section {
              if !r.assetName.isEmpty, ReceiptAssetStore.load(r.assetName) != nil {
                Button(L("receipt.viewOriginal")) {
                  if let url = ReceiptAssetStore.url(for: r.assetName, createDirectory: false) {
                    previewURL = URLBox(url: url)
                  }
                }
                Button(L("receipt.deleteOriginal"), role: .destructive) { confirmDeleteAsset = true }
              } else {
                Text(L("receipt.originalDeletedNote")).font(.caption).foregroundStyle(.secondary)
              }
              if !r.rawText.isEmpty {
                Button(L("receipt.deleteRawText"), role: .destructive) {
                  do { try model.clearReceiptRawText(receiptID: r.id); errorText = nil }
                  catch { errorText = describeReceiptError(error) }
                }
              }
            } footer: {
              Text(L("receipt.deleteOriginalFooter"))
            }

            Section(L("receipt.productLines")) {
              ForEach(r.lines.filter { $0.kind == .product }) { line in
                Button { reidentifyLine = line } label: {
                  HStack {
                    VStack(alignment: .leading, spacing: 2) {
                      Text(line.displayName).foregroundStyle(.primary)
                      Text(metaText(line)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(moneyText(line.amountMinor, currency: r.currency)).foregroundStyle(.primary)
                  }
                }
              }
            }

            let others = r.lines.filter { $0.kind != .product }
            if !others.isEmpty {
              Section(L("receipt.otherLines")) {
                ForEach(others) { line in
                  HStack {
                    VStack(alignment: .leading, spacing: 2) {
                      Text(line.displayName).font(.callout)
                      Text(receiptKindLabel(line.kind)).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(moneyText(line.amountMinor, currency: r.currency)).font(.callout)
                  }
                }
              }
            }

            if !r.rawText.isEmpty {
              Section(L("receipt.rawTextLabel")) {
                Text(r.rawText).font(.caption2).textSelection(.enabled)
              }
            }
          }
        } else {
          ContentUnavailableView(L("unavailable"), systemImage: "doc")
        }
      }
      .navigationTitle(L("receipt.detailTitle")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } }
      }
      .sheet(item: $previewURL) { box in
        NavigationStack {
          QuickLookPreview(url: box.url)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("close")) { previewURL = nil } } }
        }
      }
      .sheet(item: $purchaseToEdit) { p in
        NavigationStack {
          TransactionForm(model: model, sale: p, editing: true)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("close")) { purchaseToEdit = nil } } }
        }
      }
      .sheet(item: $reidentifyLine) { line in
        ReidentifySheet(model: model, receiptID: receiptID, line: line)
      }
      .alert(L("receipt.deleteOriginal"), isPresented: $confirmDeleteAsset) {
        Button(L("delete"), role: .destructive) {
          do { try model.deleteReceiptOriginal(receiptID: receiptID) }
          catch { errorText = describeReceiptError(error) }
        }
        Button(L("cancel"), role: .cancel) {}
      } message: {
        Text(L("receipt.deleteOriginalFooter"))
      }
    }
  }

  func metaText(_ line: ReceiptLine) -> String {
    var parts: [String] = []
    if !line.quantity.isEmpty { parts.append(line.quantity + " " + line.unit) }
    if !line.packageAmount.isEmpty { parts.append(line.packageAmount + " " + line.packageUnit) }
    if line.productKey.isEmpty { parts.append(L("receipt.tapToIdentify")) }
    return parts.joined(separator: " · ")
  }
}

private struct ReidentifySheet: View {
  var model: Model
  let receiptID: UUID
  let line: ReceiptLine
  @Environment(\.dismiss) private var dismiss
  @State private var name: String

  init(model: Model, receiptID: UUID, line: ReceiptLine) {
    self.model = model
    self.receiptID = receiptID
    self.line = line
    _name = State(initialValue: line.displayName)
  }

  var body: some View {
    NavigationStack {
      Form {
        TextField(L("receipt.canonicalName"), text: $name)
        Menu(L("receipt.chooseConcept")) {
          Button(L("receipt.noConcept")) { name = line.name }
          ForEach(ProductMemory.concepts, id: \.key) { concept in
            Button(L("concept." + concept.key)) { name = L("concept." + concept.key) }
          }
        }
        Text(L("receipt.reidentifyFooter")).font(.caption).foregroundStyle(.secondary)
      }
      .navigationTitle(L("edit")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(L("save")) {
            _ = try? model.transact { book in
              let key = ProductMemory.concepts.first { L("concept." + $0.key) == name.clean }?.key ?? ""
              try book.reidentifyReceiptLine(
                receiptID: receiptID, lineID: line.id, canonicalName: name, productKey: key)
            }
            dismiss()
          }.disabled(name.clean.isEmpty)
        }
      }
    }
  }
}

struct AliasListView: View {
  var model: Model
  var body: some View {
    List {
      if model.book.aliasList.isEmpty {
        Text(L("receipt.noAliases")).foregroundStyle(.secondary)
      }
      ForEach(model.book.aliasList.sorted { $0.updatedAt > $1.updatedAt }) { alias in
        VStack(alignment: .leading, spacing: 3) {
          Text(alias.rawName + " → " + alias.canonicalName).font(.body)
          Text(alias.store.isEmpty ? L("receipt.globalScope") : L("store") + ": " + alias.store)
            .font(.caption).foregroundStyle(.secondary)
        }.frame(minHeight: 40)
        .swipeActions {
          Button(L("delete"), role: .destructive) { try? model.removeProductAlias(id: alias.id) }
        }
      }
    }.navigationTitle(L("receipt.aliases"))
  }
}

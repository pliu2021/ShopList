import SwiftUI
import UniformTypeIdentifiers

struct Archive: FileDocument {
  static var readableContentTypes: [UTType] { [.data] }
  let bytes: Data
  init(_ book: Book) throws { bytes = try book.export() }
  init(bytes: Data) { self.bytes = bytes }
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else { throw ListError.corrupt }
    bytes = data
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: bytes)
  }
}
struct Backup: View {
  var model: Model
  @State private var document: Archive?
  @State private var exporting = false
  @State private var importing = false
  @State private var candidate: Book?
  @State private var candidateAssets: [String: Data] = [:]
  @State private var omittedCount = 0
  @AppStorage("backupIncludeAssets") private var includeAssets = true
  @State private var confirm = false
  @State private var clearing = false
  @State private var done = false
  var body: some View {
    Form {
      Section {
        Text(L("sensitive"))
        Text(L("release.backupPrivacy")).font(.footnote).foregroundStyle(.secondary)
        Toggle(L("receipt.includeAssetsInBackup"), isOn: $includeAssets)
        Button(L("export")) {
          do {
            let encoded = try BackupArchive.encode(book: model.book, includeAssets: includeAssets) { name in
              ReceiptAssetStore.load(name)
            }
            document = Archive(bytes: encoded.data)
            omittedCount = encoded.omitted.count
            exporting = true
          } catch { model.failed = true }
        }
        if omittedCount > 0 {
          Text(L("receipt.omittedAssets") + " \(omittedCount)")
            .font(.caption).foregroundStyle(.secondary)
        }
        Button(L("restore")) { importing = true }
        Button(L("clear"), role: .destructive) { clearing = true }
      } header: {
        Text(summary(model.book))
      }
      if let candidate {
        Section(L("preview")) {
          Text(summary(candidate))
          Button(L("replace"), role: .destructive) { confirm = true }
        }
      }
      if done { Text(L("done")) }
    }.navigationTitle(L("backup"))
      .fileExporter(
        isPresented: $exporting, document: document, contentType: .data,
        defaultFilename: "ShopList.shoplist"
      ) { result in
        if case .failure = result { model.failed = true }
      }
      .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
        candidate = nil
        candidateAssets = [:]
        done = false
        do {
          let url = try result.get()
          let scoped = url.startAccessingSecurityScopedResource()
          defer { if scoped { url.stopAccessingSecurityScopedResource() } }
          let meta = try url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
          ])
          guard meta.isRegularFile == true, meta.isSymbolicLink != true, let size = meta.fileSize,
            size <= BackupArchive.maxBytes
          else { throw ListError.corrupt }
          let data = try Data(contentsOf: url, options: [.mappedIfSafe])
          if BackupArchive.isArchive(data) {
            let decoded = try BackupArchive.decode(data)
            candidate = decoded.book
            candidateAssets = decoded.assets
          } else {
            guard data.count <= Book.limit else { throw ListError.corrupt }
            candidate = try Book.read(data)
          }
        } catch { model.failed = true }
      }
      .alert(L("replace"), isPresented: $confirm) {
        Button(L("replace"), role: .destructive) { if let candidate { apply(candidate) } }
        Button(L("cancel"), role: .cancel) {}
      } message: {
        Text(L("overwrite"))
      }
      .alert(L("clear"), isPresented: $clearing) {
        Button(L("clear"), role: .destructive) { clear() }
        Button(L("cancel"), role: .cancel) {}
      } message: {
        Text(summary(model.book) + "\n" + L("overwrite"))
      }
  }
  func summary(_ b: Book) -> String {
    L("list") + " · \(b.visible.count)  " + L("history")
      + " · \(b.history.filter{!$0.voided}.count)  " + L("receipts") + " · \(b.receiptList.count)"
      + "\n" + L("reminder.plans") + " · \(b.planList.count)  " + L("reminder.places") + " · \(b.placeList.count)"
  }
  func clear() {
    // Never reuse attachments from a previously previewed archive.
    do {
      try model.clearShoppingData()
      candidate = nil
      candidateAssets = [:]
      document = nil
      done = true
    } catch { model.failed = true }
  }
  func apply(_ value: Book) {
    do {
      try model.restoreArchive(ArchiveContents(book: value, assets: candidateAssets))
      candidate = nil
      candidateAssets = [:]
      document = nil
      done = true
    } catch { model.failed = true }
  }
}

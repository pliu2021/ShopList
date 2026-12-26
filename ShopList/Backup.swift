import SwiftUI
import UniformTypeIdentifiers

struct Archive: FileDocument {
  static var readableContentTypes: [UTType] { [.data] }
  let bytes: Data
  init(_ book: Book) throws { bytes = try book.export() }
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
  @State private var confirm = false
  @State private var clearing = false
  @State private var done = false
  var body: some View {
    Form {
      Section {
        Text(L("sensitive"))
        Button(L("export")) {
          do {
            document = try Archive(model.book)
            exporting = true
          } catch { model.failed = true }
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
        done = false
        do {
          let url = try result.get()
          let scoped = url.startAccessingSecurityScopedResource()
          defer { if scoped { url.stopAccessingSecurityScopedResource() } }
          let meta = try url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
          ])
          guard meta.isRegularFile == true, meta.isSymbolicLink != true, let size = meta.fileSize,
            size <= Book.limit
          else { throw ListError.corrupt }
          candidate = try Book.read(Data(contentsOf: url))
        } catch { model.failed = true }
      }
      .alert(L("replace"), isPresented: $confirm) {
        Button(L("replace"), role: .destructive) { if let candidate { apply(candidate) } }
        Button(L("cancel"), role: .cancel) {}
      } message: {
        Text(L("overwrite"))
      }
      .alert(L("clear"), isPresented: $clearing) {
        Button(L("clear"), role: .destructive) { apply(Book()) }
        Button(L("cancel"), role: .cancel) {}
      } message: {
        Text(summary(model.book) + "\n" + L("overwrite"))
      }
  }
  func summary(_ b: Book) -> String {
    L("list") + " · \(b.visible.count)  " + L("history")
      + " · \(b.history.filter{!$0.voided}.count)"
  }
  func apply(_ value: Book) {
    if model.update(remember: false, { $0 = value }) {
      candidate = nil
      document = nil
      done = true
      UserDefaults.standard.removeObject(forKey: "filter")
    }
  }
}

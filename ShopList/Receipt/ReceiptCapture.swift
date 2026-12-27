import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UIKit
import UniformTypeIdentifiers
import Vision

enum ReceiptInputError: Error, Equatable {
  case encryptedPDF, tooManyPages, emptyFile, fileTooLarge, unsupportedFile, cameraUnavailable
  case permissionDenied, assetMissing
}

enum ReceiptLimits {
  static let maxFileBytes = 40 * 1024 * 1024
  static let maxPages = 40
  static let maxImages = 30
  static let maxImageDimension = 2400
}

struct PreparedReceiptBundle: Sendable {
  var assetData: Data
  var assetKind: String // "pdf" or "jpg"
  var sourceKind: ReceiptSourceKind
  var visionPages: [ReceiptVisionPage]
  var localDocument: OCRDocumentInput
  var sourceContentHash: String
}

enum ReceiptAssetStore {
  static func directory(create: Bool = true) throws -> URL {
    let dir = URL.applicationSupportDirectory.appending(path: "Receipts", directoryHint: .isDirectory)
    if create {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    return dir
  }

  static func url(for name: String, createDirectory: Bool = true) -> URL? {
    guard SafeAssetName.valid(name), let dir = try? directory(create: createDirectory) else {
      return nil
    }
    return dir.appending(path: name)
  }

  static func save(_ data: Data, name: String) throws -> URL {
    guard let url = url(for: name) else { throw ListError.invalid }
    try data.write(to: url, options: .atomic)
    return url
  }

  static func load(_ name: String) -> Data? {
    guard let url = url(for: name, createDirectory: false) else { return nil }
    guard let meta = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
      meta.isRegularFile == true, meta.isSymbolicLink != true,
      let size = meta.fileSize, size > 0, size <= ReceiptLimits.maxFileBytes
    else { return nil }
    return try? Data(contentsOf: url, options: [.mappedIfSafe])
  }

  static func exists(_ name: String) -> Bool { load(name) != nil }

  static func delete(_ name: String) {
    guard let url = url(for: name, createDirectory: false) else { return }
    try? FileManager.default.removeItem(at: url)
  }

  // Removes unreferenced receipt files left by cancelled imports; keeps anything referenced by Book.
  @discardableResult
  static func pruneOrphans(referenced: Set<String>) -> Bool {
    guard let dir = try? directory(create: false) else { return false }
    let fm = FileManager.default
    guard fm.fileExists(atPath: dir.path) else { return true }
    guard let files = try? fm.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return false }
    var success = true
    for url in files where SafeAssetName.valid(url.lastPathComponent) && !referenced.contains(url.lastPathComponent) {
      do { try fm.removeItem(at: url) } catch { success = false }
    }
    return success
  }
}

enum ReceiptOCR {
  static func recognize(cgImage: CGImage, pageIndex: Int) async throws -> [OCRLineInput] {
    try Task.checkCancellation()
    var req = RecognizeTextRequest(.revision3)
    req.recognitionLevel = .accurate
    req.usesLanguageCorrection = true
    req.minimumTextHeightFraction = 0.008
    let requested = [
      Locale.Language(identifier: "fr-FR"), Locale.Language(identifier: "zh-Hans"),
      Locale.Language(identifier: "en-US"),
    ]
    let supported = req.supportedRecognitionLanguages
    let matched = requested.filter { candidate in
      supported.contains { lang in
        guard lang.languageCode == candidate.languageCode else { return false }
        if candidate.maximalIdentifier.hasPrefix("zh") {
          return lang.maximalIdentifier.hasPrefix("zh-Hans")
        }
        return true
      }
    }
    if !matched.isEmpty { req.recognitionLanguages = matched }

    let observations = try await req.perform(on: cgImage, orientation: nil)
    try Task.checkCancellation()
    var lines: [OCRLineInput] = []
    for (i, obs) in observations.enumerated() {
      let candidate = obs.topCandidates(1).first
      let text = (candidate?.string ?? "").clean
      guard !text.isEmpty else { continue }
      let bb = obs.boundingBox.cgRect
      let box = OCRBox(
        x: Double(bb.minX), y: Double(1 - bb.maxY),
        width: Double(bb.width), height: Double(bb.height))
      let conf = candidate.map { Double($0.confidence) } ?? Double(obs.confidence)
      lines.append(
        OCRLineInput(
          text: text, confidence: conf, box: box, page: pageIndex, index: i))
    }
    return lines
  }

  static func localText(from lines: [OCRLineInput], pageIndex: Int, isTextLayer: Bool) -> String {
    let page = OCRPageInput(pageIndex: pageIndex, lines: lines, isTextLayer: isTextLayer)
    return ReceiptParser.reconstructRows(OCRDocumentInput(pages: [page])).map(\.text)
      .joined(separator: "\n")
  }
}

enum ReceiptMedia {
  static func preparePDF(data: Data) async throws -> PreparedReceiptBundle {
    guard !data.isEmpty else { throw ReceiptInputError.emptyFile }
    guard data.count <= ReceiptLimits.maxFileBytes else { throw ReceiptInputError.fileTooLarge }
    guard let pdf = PDFDocument(data: data) else { throw ReceiptInputError.unsupportedFile }
    if pdf.isEncrypted {
      _ = pdf.unlock(withPassword: "")
      if pdf.isEncrypted { throw ReceiptInputError.encryptedPDF }
    }
    guard pdf.pageCount > 0 else { throw ReceiptInputError.unsupportedFile }
    guard pdf.pageCount <= ReceiptLimits.maxPages else { throw ReceiptInputError.tooManyPages }

    var visionPages: [ReceiptVisionPage] = []
    var localPages: [OCRPageInput] = []
    for pageIndex in 0..<pdf.pageCount {
      try Task.checkCancellation()
      let (cg, pdfLines, isRich) = try renderPDFPage(pdf, index: pageIndex)
      let jpeg = compressJPEG(cg)
      // Scanned PDFs (sparse text layer) get on-device Vision OCR for local cross-check & fallback.
      let localLines: [OCRLineInput]
      let isTextLayer: Bool
      if isRich {
        localLines = pdfLines
        isTextLayer = true
      } else {
        localLines = (try? await ReceiptOCR.recognize(cgImage: cg, pageIndex: pageIndex)) ?? pdfLines
        isTextLayer = false
      }
      let localText = ReceiptOCR.localText(
        from: localLines, pageIndex: pageIndex, isTextLayer: isTextLayer)
      visionPages.append(
        ReceiptVisionPage(pageIndex: pageIndex, jpegData: jpeg, localText: localText))
      localPages.append(
        OCRPageInput(pageIndex: pageIndex, lines: localLines, isTextLayer: isTextLayer))
    }
    return PreparedReceiptBundle(
      assetData: data, assetKind: "pdf", sourceKind: .pdf, visionPages: visionPages,
      localDocument: OCRDocumentInput(pages: localPages), sourceContentHash: data.sha256Hex)
  }

  // Loads image files from URLs or photo picker data. Each image becomes its own bundle (one ticket
  // per file) unless mergedPages is requested, in which case they become one multi-page PDF receipt.
  static func prepareImages(datas: [Data], mergedPages: Bool) async throws -> [PreparedReceiptBundle] {
    guard !datas.isEmpty else { throw ReceiptInputError.emptyFile }
    guard datas.count <= ReceiptLimits.maxImages else { throw ReceiptInputError.tooManyPages }
    var pages: [(cg: CGImage, jpeg: Data, ocr: [OCRLineInput])] = []
    for (i, data) in datas.enumerated() {
      try Task.checkCancellation()
      guard !data.isEmpty else { throw ReceiptInputError.emptyFile }
      guard data.count <= ReceiptLimits.maxFileBytes else { throw ReceiptInputError.fileTooLarge }
      guard let cg = downsampledImage(data: data, maxDimension: ReceiptLimits.maxImageDimension) else {
        throw ReceiptInputError.unsupportedFile
      }
      let jpeg = compressJPEG(cg)
      let ocr = (try? await ReceiptOCR.recognize(cgImage: cg, pageIndex: i)) ?? []
      pages.append((cg, jpeg, ocr))
    }

    if pages.count == 1 {
      let p = pages[0]
      let localText = ReceiptOCR.localText(from: p.ocr, pageIndex: 0, isTextLayer: false)
      return [
        PreparedReceiptBundle(
          assetData: p.jpeg, assetKind: "jpg", sourceKind: .image,
          visionPages: [ReceiptVisionPage(pageIndex: 0, jpegData: p.jpeg, localText: localText)],
          localDocument: OCRDocumentInput(pages: [
            OCRPageInput(pageIndex: 0, lines: p.ocr, isTextLayer: false)
          ]), sourceContentHash: datas[0].sha256Hex)
      ]
    }

    if mergedPages {
      let pdfData = makePDF(from: pages.map(\.jpeg))
      var visionPages: [ReceiptVisionPage] = []
      var localPages: [OCRPageInput] = []
      for (i, p) in pages.enumerated() {
        let localText = ReceiptOCR.localText(from: p.ocr, pageIndex: i, isTextLayer: false)
        visionPages.append(
          ReceiptVisionPage(pageIndex: i, jpegData: p.jpeg, localText: localText))
        localPages.append(OCRPageInput(pageIndex: i, lines: p.ocr, isTextLayer: false))
      }
      return [
        PreparedReceiptBundle(
          assetData: pdfData, assetKind: "pdf", sourceKind: .photo, visionPages: visionPages,
          localDocument: OCRDocumentInput(pages: localPages), sourceContentHash: ReceiptEngine.sourceHash(for: datas))
      ]
    } else {
      return pages.enumerated().map { index, p in
        let localText = ReceiptOCR.localText(from: p.ocr, pageIndex: 0, isTextLayer: false)
        return PreparedReceiptBundle(
          assetData: p.jpeg, assetKind: "jpg", sourceKind: .image,
          visionPages: [ReceiptVisionPage(pageIndex: 0, jpegData: p.jpeg, localText: localText)],
          localDocument: OCRDocumentInput(pages: [
            OCRPageInput(pageIndex: 0, lines: p.ocr, isTextLayer: false)
          ]), sourceContentHash: datas[index].sha256Hex)
      }
    }
  }

  static func renderPDFPage(_ pdf: PDFDocument, index pageIndex: Int) throws
    -> (CGImage, [OCRLineInput], Bool)
  {
    guard let page = pdf.page(at: pageIndex) else { throw ReceiptInputError.unsupportedFile }
    let media = page.bounds(for: .mediaBox)
    let scale = min(3.0, Double(ReceiptLimits.maxImageDimension) / Double(max(media.width, media.height)))
    let w = max(1, Int((media.width * scale).rounded()))
    let h = max(1, Int((media.height * scale).rounded()))
    guard let ctx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw ReceiptInputError.unsupportedFile }
    ctx.interpolationQuality = .high
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.saveGState()
    ctx.translateBy(x: -media.minX * scale, y: -media.minY * scale)
    ctx.scaleBy(x: scale, y: scale)
    page.draw(with: .mediaBox, to: ctx)
    ctx.restoreGState()
    guard let cg = ctx.makeImage() else { throw ReceiptInputError.unsupportedFile }

    let s = page.string ?? ""
    var loc = 0
    var pdfLines: [OCRLineInput] = []
    for (i, rawLine) in s.components(separatedBy: .newlines).enumerated() where !rawLine.isEmpty {
      let len = (rawLine as NSString).length
      if len > 0, let sel = page.selection(for: NSRange(location: loc, length: len)) {
        let rect = sel.bounds(for: page)
        let box = OCRBox(
          x: Double((rect.minX - media.minX) / media.width),
          y: Double((media.maxY - rect.maxY) / media.height),
          width: Double(rect.width / media.width),
          height: Double(rect.height / media.height))
        pdfLines.append(OCRLineInput(text: rawLine, confidence: 1, box: box, page: pageIndex, index: i))
      } else {
        pdfLines.append(OCRLineInput(text: rawLine, confidence: 1, box: nil, page: pageIndex, index: i))
      }
      loc += len + 1
    }
    let nonSpaceChars = s.unicodeScalars.filter { !$0.properties.isWhitespace }.count
    return (cg, pdfLines, nonSpaceChars >= 20)
  }

  static func prepareScannedPages(images: [UIImage]) async throws -> PreparedReceiptBundle {
    let datas = images.compactMap { $0.jpegData(compressionQuality: 0.95) }
    guard datas.count == images.count else { throw ReceiptInputError.unsupportedFile }
    let bundles = try await prepareImages(datas: datas, mergedPages: true)
    guard var bundle = bundles.first else { throw ReceiptInputError.emptyFile }
    bundle.sourceKind = .scan
    return bundle
  }

  static func downsampledImage(data: Data, maxDimension: Int) -> CGImage? {
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
    let thumbOptions: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxDimension,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
  }

  static func compressJPEG(_ image: CGImage) -> Data {
    let ui = UIImage(cgImage: image)
    for quality in [0.86, 0.74, 0.62, 0.5, 0.4] {
      if let data = ui.jpegData(compressionQuality: quality), data.count <= 1_500_000 {
        return data
      }
    }
    return ui.jpegData(compressionQuality: 0.4) ?? Data()
  }

  static func makePDF(from jpegs: [Data]) -> Data {
    let doc = PDFDocument()
    for (i, data) in jpegs.enumerated() {
      if let img = UIImage(data: data), let page = PDFPage(image: img) {
        doc.insert(page, at: i)
      }
    }
    return doc.dataRepresentation() ?? Data()
  }

  // Reads a security-scoped URL safely (regular file, not symlink, bounded size, relative safety).
  static func readImportedFile(_ url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
    guard values.isRegularFile == true, values.isSymbolicLink != true,
      let size = values.fileSize, size > 0
    else { throw ReceiptInputError.emptyFile }
    guard size <= ReceiptLimits.maxFileBytes else { throw ReceiptInputError.fileTooLarge }
    return try Data(contentsOf: url, options: [.mappedIfSafe])
  }

  static func isPDF(_ data: Data, url: URL? = nil) -> Bool {
    if let ext = url?.pathExtension.lowercased(), ext == "pdf" { return true }
    return data.prefix(5) == Data("%PDF-".utf8)
  }
}

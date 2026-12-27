import AVFoundation
import QuickLook
import SwiftUI
import UIKit
import VisionKit

struct QuickLookPreview: UIViewControllerRepresentable {
  let url: URL

  func makeCoordinator() -> Coordinator { Coordinator(url: url) }

  func makeUIViewController(context: Context) -> QLPreviewController {
    let controller = QLPreviewController()
    controller.dataSource = context.coordinator
    return controller
  }

  func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
    context.coordinator.url = url
    uiViewController.dataSource = context.coordinator
    uiViewController.reloadData()
  }

  final class Coordinator: NSObject, QLPreviewControllerDataSource {
    var url: URL
    init(url: URL) { self.url = url }
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
      url as NSURL
    }
  }
}

struct DocumentScannerView: UIViewControllerRepresentable {
  let onComplete: ([UIImage]) -> Void
  let onCancel: () -> Void
  let onError: (Error) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

  func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
    let vc = VNDocumentCameraViewController()
    vc.delegate = context.coordinator
    return vc
  }

  func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

  final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate, @unchecked Sendable {
    let parent: DocumentScannerView
    init(parent: DocumentScannerView) { self.parent = parent }

    func documentCameraViewController(
      _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
    ) {
      let images = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
      MainActor.assumeIsolated { parent.onComplete(images) }
    }

    func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
      MainActor.assumeIsolated { parent.onCancel() }
    }

    func documentCameraViewController(
      _ controller: VNDocumentCameraViewController, didFailWithError error: any Error
    ) {
      MainActor.assumeIsolated { parent.onError(error) }
    }
  }
}

@MainActor enum ReceiptCameraAccess {
  static var scannerSupported: Bool { VNDocumentCameraViewController.isSupported }

  static func requestPermission() async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: return true
    case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
    default: return false
    }
  }
}

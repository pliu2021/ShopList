@preconcurrency import AVFoundation
import QuickLook
import SwiftUI
import UIKit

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

// A receipt photograph is captured directly through AVFoundation. Session
// configuration, start/stop and capture are confined to a serial queue; the
// SwiftUI interface and state changes remain on the main actor.
private final class ReceiptPhotoEngine: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
  let session = AVCaptureSession()
  private let queue = DispatchQueue(label: "ShopList.receipt-camera")
  private let output = AVCapturePhotoOutput()
  private var configured = false
  private var pending: (id: Int64, complete: @Sendable (Data?) -> Void)?

  func start(_ complete: @escaping @Sendable (Bool) -> Void) {
    queue.async {
      if !self.configured {
        self.configured = self.configure()
      }
      guard self.configured else { complete(false); return }
      if !self.session.isRunning { self.session.startRunning() }
      complete(self.session.isRunning)
    }
  }

  private func configure() -> Bool {
    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
      let input = try? AVCaptureDeviceInput(device: device)
    else { return false }
    session.beginConfiguration()
    defer { session.commitConfiguration() }
    if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
    guard session.canAddInput(input) else { return false }
    session.addInput(input)
    guard session.canAddOutput(output) else {
      session.removeInput(input)
      return false
    }
    session.addOutput(output)
    return true
  }

  func stop() {
    queue.async {
      self.pending = nil
      if self.session.isRunning { self.session.stopRunning() }
    }
  }

  func capture(rotation: CGFloat, complete: @escaping @Sendable (Data?) -> Void) {
    queue.async {
      guard self.session.isRunning, self.pending == nil else { complete(nil); return }
      if let connection = self.output.connection(with: .video),
        connection.isVideoRotationAngleSupported(rotation) {
        connection.videoRotationAngle = rotation
      }
      let settings = self.output.availablePhotoCodecTypes.contains(.jpeg)
        ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        : AVCapturePhotoSettings()
      self.pending = (settings.uniqueID, complete)
      self.output.capturePhoto(with: settings, delegate: self)
    }
  }

  func photoOutput(_ output: AVCapturePhotoOutput,
    didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
    let id = photo.resolvedSettings.uniqueID
    let data = error == nil ? photo.fileDataRepresentation() : nil
    queue.async {
      // Ignore late frames from a previous or cancelled capture.
      guard let pending = self.pending, pending.id == id else { return }
      self.pending = nil
      pending.complete(data)
    }
  }

  func photoOutput(_ output: AVCapturePhotoOutput,
    didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: (any Error)?) {
    let id = resolvedSettings.uniqueID
    queue.async {
      guard let pending = self.pending, pending.id == id else { return }
      self.pending = nil
      pending.complete(nil)
    }
  }
}

@MainActor private func receiptCameraRotation(_ orientation: UIInterfaceOrientation?) -> CGFloat {
  switch orientation {
  case .landscapeRight: return 0
  case .landscapeLeft: return 180
  case .portraitUpsideDown: return 270
  default: return 90
  }
}

@MainActor private final class ReceiptPhotoCamera: ObservableObject {
  enum Status { case starting, ready, denied, unavailable }
  @Published private(set) var status: Status = .starting
  @Published private(set) var capturing = false
  @Published private(set) var failed = false
  private let engine = ReceiptPhotoEngine()
  private var generation = UUID()
  var session: AVCaptureSession { engine.session }

  func start() async {
    let id = UUID()
    generation = id
    status = .starting
    failed = false
    #if targetEnvironment(simulator)
    status = .unavailable
    #else
    guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    else { status = .unavailable; return }
    let allowed: Bool
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: allowed = true
    case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
    default: allowed = false
    }
    guard !Task.isCancelled, generation == id else { return }
    guard allowed else { status = .denied; return }
    let started: Bool = await withCheckedContinuation { continuation in
      engine.start { continuation.resume(returning: $0) }
    }
    guard !Task.isCancelled, generation == id else { return }
    status = started ? .ready : .unavailable
    #endif
  }

  func stop() {
    generation = UUID()
    capturing = false
    engine.stop()
  }

  func capture(onPhoto: @escaping @MainActor (Data) -> Void) {
    guard status == .ready, !capturing else { return }
    capturing = true
    failed = false
    let id = generation
    let orientation = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first(where: { $0.activationState == .foregroundActive })?.interfaceOrientation
    engine.capture(rotation: receiptCameraRotation(orientation)) { [weak self] data in
      Task { @MainActor in
        guard let self, self.generation == id else { return }
        self.capturing = false
        guard let data, !data.isEmpty else { self.failed = true; return }
        onPhoto(data)
      }
    }
  }
}

private struct ReceiptCameraPreview: UIViewRepresentable {
  let session: AVCaptureSession

  final class Preview: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var cameraLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override func layoutSubviews() {
      super.layoutSubviews()
      let angle = receiptCameraRotation(window?.windowScene?.interfaceOrientation)
      if let connection = cameraLayer.connection, connection.isVideoRotationAngleSupported(angle) {
        connection.videoRotationAngle = angle
      }
    }
  }

  func makeUIView(context: Context) -> Preview {
    let view = Preview()
    view.cameraLayer.videoGravity = .resizeAspectFill
    view.cameraLayer.session = session
    return view
  }

  func updateUIView(_ uiView: Preview, context: Context) {
    if uiView.cameraLayer.session !== session { uiView.cameraLayer.session = session }
    uiView.setNeedsLayout()
  }

  static func dismantleUIView(_ uiView: Preview, coordinator: ()) {
    uiView.cameraLayer.session = nil
  }
}

/// Direct full-screen camera surface. Photos and PDF files remain available
/// even if camera permission is denied or the simulator has no rear camera.
@MainActor struct ReceiptDirectCameraView: View {
  let pickerPresented: Bool
  let notice: String?
  let onPhoto: @MainActor (Data) -> Void
  let onPhotos: () -> Void
  let onFiles: () -> Void
  let onCancel: () -> Void
  @StateObject private var camera = ReceiptPhotoCamera()
  @Environment(\.scenePhase) private var phase
  private var active: Bool { phase != .background && !pickerPresented }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Button(action: onCancel) {
          Image(systemName: "xmark").font(.body.weight(.semibold))
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("close"))
        .accessibilityIdentifier("receipt.cameraCancel")
        Spacer()
        Text(L("receipt.scan")).font(.headline)
        Spacer()
        Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
      }.padding(.horizontal, 12).padding(.bottom, 8)
      ZStack {
        Color.black
        if camera.status == .ready {
          ReceiptCameraPreview(session: camera.session).clipped()
        } else if camera.status == .starting {
          ProgressView().tint(.white).accessibilityLabel(L("preparing"))
        } else {
          VStack(spacing: 12) {
            Image(systemName: "camera.fill").font(.system(size: 34))
            Text(L(camera.status == .denied ? "receipt.error.cameraDenied" : "receipt.error.noCamera"))
              .font(.body).foregroundStyle(.white.opacity(0.85))
              .multilineTextAlignment(.center)
            if camera.status == .denied {
              Button(L("openSettings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                  UIApplication.shared.open(url)
                }
              }.buttonStyle(.bordered)
            }
          }.padding(24)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityIdentifier("receipt.directCamera")
      if let notice {
        Text(notice).font(.footnote).foregroundStyle(.white.opacity(0.8))
          .padding(8)
      } else if camera.failed {
        Text(L("receipt.error.format")).font(.footnote).foregroundStyle(.white.opacity(0.8))
          .padding(8)
      }
      HStack(spacing: 20) {
        Button(action: onPhotos) {
          VStack(spacing: 6) {
            Image(systemName: "photo.on.rectangle").font(.title2)
            Text(L("receipt.importPhotos")).font(.caption2).multilineTextAlignment(.center)
          }.frame(maxWidth: .infinity, minHeight: 60)
        }
        .accessibilityIdentifier("receipt.photos")
        .disabled(camera.capturing)
        Button { camera.capture(onPhoto: onPhoto) } label: {
          ZStack {
            Circle().strokeBorder(.white, lineWidth: 3).frame(width: 78, height: 78)
            Circle().fill(.white).frame(width: 64, height: 64)
            if camera.capturing { ProgressView().tint(.black) }
          }
        }
        .accessibilityLabel(L("receipt.scan"))
        .accessibilityIdentifier("receipt.cameraCapture")
        .disabled(camera.status != .ready || camera.capturing || pickerPresented)
        .opacity(camera.status == .ready ? 1 : 0.4)
        Button(action: onFiles) {
          VStack(spacing: 6) {
            Image(systemName: "document").font(.title2)
            Text("PDF").font(.caption2)
          }.frame(maxWidth: .infinity, minHeight: 60)
        }
        .accessibilityLabel(L("receipt.importFiles"))
        .accessibilityIdentifier("receipt.files")
        .disabled(camera.capturing)
      }
      .buttonStyle(.plain)
      .padding(.horizontal, 16).padding(.vertical, 16)
    }
    .foregroundStyle(.white)
    .background(Color.black.ignoresSafeArea())
    .environment(\.colorScheme, .dark)
    .task(id: active) {
      if active { await camera.start() }
      else { camera.stop() }
    }
    .onDisappear { camera.stop() }
  }
}

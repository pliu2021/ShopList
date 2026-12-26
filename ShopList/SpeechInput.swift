import AVFoundation
import Foundation
import Observation
import Speech

// Only the audio tap appends buffers. Remove it before ending the request.
private final class AudioSink: @unchecked Sendable {
  let request = SFSpeechAudioBufferRecognitionRequest()
  func install(on node: AVAudioInputNode, format: AVAudioFormat) {
    node.installTap(onBus: 0, bufferSize: 1024, format: format) { [self] buffer, _ in
      request.append(buffer)
    }
  }
}

@MainActor @Observable final class SpeechInput {
  private var analyzer: SpeechAnalyzer?
  private var audio: DictationAudio?
  private var reader: Task<Void, Never>?
  private var transcript = Transcript()
  private var engine: AVAudioEngine?
  private var task: SFSpeechRecognitionTask?
  private var recognizer: SFSpeechRecognizer?
  private var sink: AudioSink?
  private var token: UUID?
  private var timeout: Task<Void, Never>?
  private(set) var listening = false
  private(set) var failure: String?
  var active: Bool { token != nil }

  func start(locale: String, receive: @escaping @MainActor (String) -> Void) async {
    cancel()
    failure = nil
    let id = UUID()
    token = id
    transcript = Transcript()
    let language = Locale(identifier: locale)
    let allowed = await withCheckedContinuation { continuation in
      SFSpeechRecognizer.requestAuthorization { @Sendable status in
        continuation.resume(returning: status == .authorized)
      }
    }
    guard token == id, !Task.isCancelled else { return }
    guard allowed else {
      fail("micDenied")
      return
    }
    let mic = await AVAudioApplication.requestRecordPermission()
    guard token == id, !Task.isCancelled else { return }
    guard mic else {
      fail("micDenied")
      return
    }
    do {
      let module = DictationTranscriber(locale: language, preset: .progressiveLongDictation)
      var target: AVAudioFormat?
      if await AssetInventory.status(forModules: [module]) == .installed {
        target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
      }
      guard token == id, !Task.isCancelled else { return }
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement)
      try session.setActive(true)
      let engine = AVAudioEngine()
      self.engine = engine
      let node = engine.inputNode
      let format = node.outputFormat(forBus: 0)
      guard format.channelCount > 0, format.sampleRate > 0 else {
        fail("noSpeech")
        return
      }
      if let target, let audio = DictationAudio(from: format, to: target) {
        let analyzer = SpeechAnalyzer(modules: [module])
        self.analyzer = analyzer
        try await analyzer.start(inputSequence: audio.inputs.stream)
        guard token == id else { return }
        self.audio = audio
        reader = Task { [weak self] in
          do {
            for try await part in module.results {
              guard let self, self.token == id else { return }
              receive(self.transcript.update(String(part.text.characters),
                start: part.range.start.seconds, end: part.range.end.seconds))
            }
            if self?.token == id { self?.cancel() }
          } catch {
            if self?.token == id { self?.fail("noSpeech") }
          }
        }
        audio.install(on: node, format: format)
      } else {
        // Keep local dictation available on phones without the long-form asset.
        guard let recognizer = SFSpeechRecognizer(locale: language),
          recognizer.supportsOnDeviceRecognition, recognizer.isAvailable
        else { fail("noSpeech"); return }
        self.recognizer = recognizer
        let sink = AudioSink()
        sink.request.requiresOnDeviceRecognition = true
        sink.request.shouldReportPartialResults = true
        sink.request.taskHint = .dictation
        self.sink = sink
        sink.install(on: node, format: format)
        task = recognizer.recognitionTask(with: sink.request) { @Sendable [weak self] result, error in
          let text = result?.bestTranscription.formattedString
          let segments = result?.bestTranscription.segments
          let start = segments?.first?.timestamp ?? 0
          let end = segments?.last.map { $0.timestamp + $0.duration } ?? 0
          let final = result?.isFinal == true
          let failed = error != nil
          Task { @MainActor in
            guard let self, self.token == id else { return }
            if let text, !text.isEmpty {
              receive(self.transcript.update(text, start: start, end: max(end, start + 0.001)))
            }
            if final { self.cancel() } else if failed { self.fail("noSpeech") }
          }
        }
      }
      engine.prepare()
      try engine.start()
      listening = true
      timeout = Task { [weak self] in
        try? await Task.sleep(for: .seconds(50))
        guard !Task.isCancelled, self?.token == id else { return }
        self?.finish()
      }
    } catch { if token == id { fail("noSpeech") } }
  }
  private func fail(_ key: String) {
    cancel()
    failure = key
  }
  private func stopAudio() {
    if let engine {
      engine.stop()
      if sink != nil || audio != nil { engine.inputNode.removeTap(onBus: 0) }
      audio?.inputs.continuation.finish()
      audio = nil
      sink?.request.endAudio()
      self.engine = nil
      sink = nil
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    listening = false
  }
  func finish() {
    guard listening, let id = token else {
      cancel()
      return
    }
    stopAudio()
    if let analyzer {
      Task { [weak self] in
        do { try await analyzer.finalizeAndFinishThroughEndOfInput() }
        catch { if self?.token == id { self?.fail("noSpeech") } }
      }
    }
    timeout?.cancel()
    timeout = Task { [weak self] in
      try? await Task.sleep(for: .seconds(5))
      guard !Task.isCancelled, self?.token == id else { return }
      self?.cancel()
    }
  }
  func cancel() {
    token = nil
    timeout?.cancel()
    timeout = nil
    stopAudio()
    reader?.cancel()
    reader = nil
    if let analyzer {
      self.analyzer = nil
      Task { await analyzer.cancelAndFinishNow() }
    }
    task?.cancel()
    task = nil
    recognizer = nil
  }
}

import AVFoundation
import Speech

// The tap owns the converter. Each output buffer is passed to the analyzer only once.
final class DictationAudio: @unchecked Sendable {
  private let converter: AVAudioConverter
  let inputs = AsyncStream<AnalyzerInput>.makeStream()

  init?(from source: AVAudioFormat, to target: AVAudioFormat) {
    guard let converter = AVAudioConverter(from: source, to: target) else { return nil }
    self.converter = converter
    converter.primeMethod = .none
  }

  private final class Input: @unchecked Sendable {
    var buffer: AVAudioPCMBuffer?
    init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
  }

  func install(on node: AVAudioInputNode, format: AVAudioFormat) {
    node.installTap(onBus: 0, bufferSize: 1024, format: format) { [self] buffer, _ in
      let target = converter.outputFormat
      let frames = ceil(Double(buffer.frameLength) * target.sampleRate / format.sampleRate)
      guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(frames) + 32)
      else { return }
      let input = Input(buffer)
      let status = converter.convert(to: output, error: nil) { _, flag in
        defer { input.buffer = nil }
        flag.pointee = input.buffer == nil ? .noDataNow : .haveData
        return input.buffer
      }
      if status != .error, output.frameLength > 0 {
        inputs.continuation.yield(AnalyzerInput(buffer: output))
      }
    }
  }
}

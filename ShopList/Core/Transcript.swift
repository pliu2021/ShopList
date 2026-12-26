import Foundation

// Each hypothesis replaces the audio interval it describes, not the entire recording.
struct Transcript {
  private struct Piece {
    let start: Double
    let end: Double
    let text: String
  }
  private var pieces: [Piece] = []

  mutating func update(_ text: String, start: Double, end: Double) -> String {
    guard start.isFinite, end.isFinite, end > start else { return value }
    pieces.removeAll { $0.start < end && $0.end > start }
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !clean.isEmpty {
      pieces.append(Piece(start: start, end: end, text: clean))
      pieces.sort { $0.start < $1.start }
    }
    return value
  }

  var value: String { pieces.map(\.text).joined(separator: " ") }
}

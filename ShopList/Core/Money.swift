import Foundation

enum Money {
  static let currencies = ["EUR", "CNY", "USD", "GBP", "CHF", "JPY", "CAD", "AUD"]

  static func exponent(_ currency: String) -> Int {
    switch currency.uppercased() {
    case "JPY", "KRW": return 0
    case "KWD", "BHD", "TND", "OMR", "JOD": return 3
    default: return 2
    }
  }

  static func validCurrency(_ code: String) -> Bool {
    code.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil
  }

  // Parses an exact decimal amount into minor units. Fractional digits beyond the currency
  // exponent are rejected (never rounded silently); missing trailing digits are zero-padded.
  static func minor(_ input: String, currency: String) -> Int64? {
    guard validCurrency(currency) else { return nil }
    var s = input.clean
    s = s.replacingOccurrences(of: "\u{00A0}", with: " ")
      .replacingOccurrences(of: "\u{202F}", with: " ")
    if s.hasPrefix("(") && s.hasSuffix(")") {
      s = "-" + String(s.dropFirst().dropLast()).clean
    }
    s = s.replacingOccurrences(
      of: #"(?i)\b(EUR|CNY|RMB|USD|GBP|CHF|JPY|CAD|AUD|KRW)\b"#, with: "", options: .regularExpression)
    s = s.replacingOccurrences(of: #"[€$£¥￥]"#, with: "", options: .regularExpression)
    s = s.replacingOccurrences(of: #"(?<=\d)[ '’](?=\d{3}(\D|$))"#, with: "", options: .regularExpression)
    s = s.replacingOccurrences(of: " ", with: "").clean
    guard !s.isEmpty else { return nil }

    var negative = false
    if s.hasPrefix("-") {
      negative = true
      s.removeFirst()
    } else if s.hasPrefix("+") {
      s.removeFirst()
    }
    guard !s.isEmpty else { return nil }

    let dots = s.filter { $0 == "." }.count
    let commas = s.filter { $0 == "," }.count
    var integerPart = s
    var fractionPart = ""
    if dots > 0 && commas > 0 {
      guard dots == 1 || commas == 1 else {
        // Both separators repeated: rightmost is decimal if unambiguous.
        guard let lastDot = s.lastIndex(of: "."), let lastComma = s.lastIndex(of: ",") else { return nil }
        let decimalSep: Character = lastDot > lastComma ? "." : ","
        let other: Character = decimalSep == "." ? "," : "."
        s = s.replacingOccurrences(of: String(other), with: "")
        let parts = s.split(separator: decimalSep, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        integerPart = String(parts[0])
        fractionPart = String(parts[1])
        return assemble(integerPart, fractionPart, negative: negative, currency: currency)
      }
      let decimalSep: Character = s.lastIndex(of: ".")! > s.lastIndex(of: ",")! ? "." : ","
      let other = decimalSep == "." ? "," : "."
      s = s.replacingOccurrences(of: String(other), with: "")
      let parts = s.split(separator: decimalSep, omittingEmptySubsequences: false)
      guard parts.count == 2 else { return nil }
      integerPart = String(parts[0])
      fractionPart = String(parts[1])
    } else if dots == 1 || commas == 1 {
      let sep: Character = dots == 1 ? "." : ","
      let parts = s.split(separator: sep, omittingEmptySubsequences: false)
      guard parts.count == 2 else { return nil }
      integerPart = String(parts[0])
      fractionPart = String(parts[1])
    } else if dots > 1 || commas > 1 {
      let sep: Character = dots > 1 ? "." : ","
      s = s.replacingOccurrences(of: String(sep), with: "")
      integerPart = s
    }
    return assemble(integerPart, fractionPart, negative: negative, currency: currency)
  }

  private static func assemble(
    _ integerPart: String, _ fractionPart: String, negative: Bool, currency: String
  ) -> Int64? {
    guard integerPart.allSatisfy(\.isNumber), fractionPart.allSatisfy(\.isNumber) else { return nil }
    let intDigits = integerPart.isEmpty ? "0" : integerPart
    guard intDigits.count <= 12 else { return nil }
    let exp = exponent(currency)
    guard fractionPart.count <= exp else { return nil }
    let padded = fractionPart + String(repeating: "0", count: exp - fractionPart.count)
    guard let whole = Int64(intDigits), let frac = Int64(padded.isEmpty ? "0" : padded) else {
      return nil
    }
    var scale: Int64 = 1
    for _ in 0..<exp { scale *= 10 }
    guard whole <= (Int64.max - frac) / max(1, scale) else { return nil }
    let total = whole * scale + frac
    return negative ? -total : total
  }

  static func string(minor: Int64, currency: String) -> String {
    let exp = exponent(currency)
    let negative = minor < 0
    let magnitude = negative ? (minor == Int64.min ? Int64.max : -minor) : minor
    var scale: Int64 = 1
    for _ in 0..<exp { scale *= 10 }
    let whole = scale > 0 ? magnitude / scale : magnitude
    let frac = scale > 0 ? magnitude % scale : 0
    var text = String(whole)
    if exp > 0 {
      var fraction = String(frac)
      while fraction.count < exp { fraction = "0" + fraction }
      text += "." + fraction
    }
    return (negative ? "-" : "") + text
  }

  static func label(minor: Int64, currency: String) -> String {
    string(minor: minor, currency: currency) + " " + currency.uppercased()
  }
}

struct UnitMeasure: Sendable {
  let family: String
  let factor: Decimal
  let canonical: String
}

enum UnitConvert {
  static func info(_ raw: String) -> UnitMeasure? {
    var key = raw.key
    while key.hasSuffix(".") { key.removeLast() }
    switch key {
    case "l", "升", "公升", "litre", "litres", "liter", "liters":
      return UnitMeasure(family: "volume", factor: 1000, canonical: "L")
    case "ml", "毫升":
      return UnitMeasure(family: "volume", factor: 1, canonical: "mL")
    case "cl", "厘升": return UnitMeasure(family: "volume", factor: 10, canonical: "mL")
    case "dl", "分升": return UnitMeasure(family: "volume", factor: 100, canonical: "mL")
    case "kg", "公斤", "千克": return UnitMeasure(family: "mass", factor: 1000, canonical: "kg")
    case "g", "克": return UnitMeasure(family: "mass", factor: 1, canonical: "g")
    case "mg", "毫克":
      return UnitMeasure(
        family: "mass",
        factor: Decimal(string: "0.001", locale: Locale(identifier: "en_US_POSIX"))!,
        canonical: "g")
    case "个", "件", "只", "颗", "枚", "unit", "units", "unité", "unités", "piece", "pieces", "pièce", "pièces", "pc", "pcs", "x", "":
      return UnitMeasure(family: "count:piece", factor: 1, canonical: "个")
    case "瓶", "bottle", "bottles", "flacon", "bouteille", "bouteilles":
      return UnitMeasure(family: "count:bottle", factor: 1, canonical: "瓶")
    case "盒", "box", "boxes", "boîte", "boîtes":
      return UnitMeasure(family: "count:box", factor: 1, canonical: "盒")
    case "包", "pack", "packs", "组", "paquet", "paquets":
      return UnitMeasure(family: "count:pack", factor: 1, canonical: "包")
    case "袋", "bag", "bags", "sachet", "sachets":
      return UnitMeasure(family: "count:bag", factor: 1, canonical: "袋")
    case "卷", "roll", "rolls", "rouleau", "rouleaux":
      return UnitMeasure(family: "count:roll", factor: 1, canonical: "卷")
    default: return nil
    }
  }

  static func comparableScale(_ quantity: Decimal, unit: String) -> (Decimal, String)? {
    guard !unit.clean.isEmpty, let u = info(unit) else { return nil }
    switch u.family {
    case "volume": return (quantity * u.factor / 1000, "L")
    case "mass": return (quantity * u.factor / 1000, "kg")
    case "count:piece": return (quantity, "pc")
    case "count:bottle": return (quantity, "bottle")
    case "count:box": return (quantity, "box")
    case "count:pack": return (quantity, "pack")
    case "count:bag": return (quantity, "bag")
    case "count:roll": return (quantity, "roll")
    default: return nil
    }
  }

  static func isCountUnit(_ unit: String) -> Bool {
    info(unit)?.family.hasPrefix("count:") ?? true
  }

  static func convert(_ quantity: Decimal, from: String, to: String) -> Decimal? {
    guard let a = info(from), let b = info(to), a.family == b.family else { return nil }
    return quantity * a.factor / b.factor
  }

  // Explicit purchase quantity combined with net package content when applicable.
  // Package size alone is never turned into an explicit purchase quantity.
  static func lineMeasure(quantity: String, unit: String, packageAmount: String, packageUnit: String)
    -> (Decimal, String)?
  {
    guard let q = quantity.amount else { return nil }
    if !packageUnit.isEmpty, let p = packageAmount.amount, isCountUnit(unit) {
      return (q * p, packageUnit)
    }
    return (q, unit)
  }
}

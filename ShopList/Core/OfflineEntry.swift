import Foundation

// Deliberately small grammar. No network, no guessed amounts, no destructive
// action. Ambiguous phrases stay in preview or are rejected for literal edit.
enum OfflineEntry {
  private static let number = #"(?:[0-9]{1,9}(?:[.,][0-9]{1,6})?|[一二两三四五六七八九十]{1,3})"#
  private static let units = #"kilograms?|kilogrammes?|kg|公斤|千克|grams?|grammes?|g|克|litres?|liters?|l|升|millilitres?|milliliters?|ml|毫升|pièces?|pieces?|unités?|units?|pcs?|个|件|只|颗|枚|bouteilles?|bottles?|瓶|boîtes?|box(?:es)?|盒|paquets?|packs?|包|sachets?|bags?|袋|rouleaux?|rolls?|卷"#

  private static func groups(_ pattern: String, _ text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
      let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    else { return nil }
    return (0..<match.numberOfRanges).map { i in
      Range(match.range(at: i), in: text).map { String(text[$0]) } ?? ""
    }
  }
  private static func replace(_ pattern: String, _ text: String, _ replacement: String) -> String {
    text.replacingOccurrences(of: pattern, with: replacement, options: [.regularExpression, .caseInsensitive])
  }
  private static func safe(_ text: String) -> Bool {
    guard text.count <= 4000, !text.clean.isEmpty, !text.contains("?"), !text.contains("？"),
      !text.contains("://"), !text.contains("@") else { return false }
    let blocked = #"(?i)\b(delete|remove|clear|erase|cancel|pay|buy now|purchase now|refund|reset|show|list all|don.t buy|do not buy|ne pas acheter|how many|how much|supprimer|effacer|annuler|payer|rembourser|réinitialiser|combien|afficher)\b|删除|清空|取消|支付|退款|重置|查询|多少|剩下多少|不买|不要买"#
    return text.range(of: blocked, options: .regularExpression) == nil
  }
  private static func split(_ input: String) throws -> [String] {
    guard safe(input) else { throw ListError.reviewRequired }
    var text = input.folding(options: [.widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    text = replace(#"\b(?:and|et)\b|(?<=[\p{Han}])和(?=[\p{Han}0-9])|、|；|;|\r?\n|(?<!\d),|,(?!\d)|，"#, text, "\n")
    let parts = text.components(separatedBy: .newlines).map(\.clean).filter { !$0.isEmpty }
    guard (1...20).contains(parts.count) else { throw ListError.reviewRequired }
    return parts
  }
  private static func quantity(_ raw: String) -> String? {
    if let decimal = raw.amount { return decimal.description }
    let digits: [Character: Int] = ["一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9]
    if raw == "十" { return "10" }
    if raw.count == 1, let first = raw.first, let n = digits[first] { return String(n) }
    if raw.filter({ $0 == "十" }).count == 1 {
      let halves = raw.components(separatedBy: "十")
      if halves.count == 2, halves[0].count <= 1, halves[1].count <= 1 {
        let tens = halves[0].isEmpty ? 1 : halves[0].first.flatMap { digits[$0] }
        let ones = halves[1].isEmpty ? 0 : halves[1].first.flatMap { digits[$0] }
        if let tens, let ones { return String(tens * 10 + ones) }
      }
    }
    return nil
  }
  private static func unit(_ raw: String) -> String {
    let n = ProductMemory.normalize(raw)
    if n.hasPrefix("kilo") { return "kg" }
    if n.hasPrefix("gram") { return "g" }
    if n.hasPrefix("milli") { return "mL" }
    if n.hasPrefix("lit") { return "L" }
    if ["bouteille", "bouteilles"].contains(n) { return "bouteille" }
    if ["bottle", "bottles"].contains(n) { return "bottle" }
    if ["boite", "boites"].contains(n) { return "boîte" }
    if ["box", "boxes"].contains(n) { return "box" }
    if ["paquet", "paquets"].contains(n) { return "paquet" }
    if ["pack", "packs"].contains(n) { return "pack" }
    if ["sachet", "sachets"].contains(n) { return "sachet" }
    if ["bag", "bags"].contains(n) { return "bag" }
    if ["rouleau", "rouleaux"].contains(n) { return "rouleau" }
    if ["roll", "rolls"].contains(n) { return "roll" }
    if ["piece", "pieces", "unit", "units", "unite", "unites", "pc", "pcs"].contains(n) { return "pc" }
    if ["个", "件", "只", "颗", "枚"].contains(n) { return raw }
    return UnitConvert.info(raw)?.canonical ?? raw
  }
  private static func stripAddPrefix(_ text: String) -> String {
    replace(#"^(?:please\s+(?:buy|add|get)|buy|add|get|i\s+need|acheter|ajouter|je\s+veux|j['’]ai\s+besoin\s+de)\s+|^(?:请帮我买|帮我买|我需要|需要购买|加上|添加|买)"#, text, "").clean
  }
  static func item(_ raw: String, store: String = "") throws -> Item {
    let text = stripAddPrefix(raw)
    guard safe(text) else { throw ListError.reviewRequired }
    var name = text, amount = "", measure = ""
    // Explicit quantity + known unit, including Chinese no-space syntax.
    if let m = groups("^(" + number + ")\\s*(" + units + ")(?:\\s+(?:(?:of|de)\\s+|d['’]\\s*)|\\s+|(?=[\\p{Han}])|(?<=[\\p{Han}])|\\s*[:×x]\\s*)(.+)$", text),
      let q = quantity(m[1]), !m[3].clean.isEmpty {
      (name, amount, measure) = (m[3].clean, q, unit(m[2]))
    } else if let m = groups("^(.+?)\\s+(" + number + ")\\s*(" + units + ")$", text),
      let q = quantity(m[2]) {
      (name, amount, measure) = (m[1].clean, q, unit(m[3]))
    } else if let m = groups("^([0-9]{1,9})\\s*[x×]?\\s+([^0-9].+)$", text),
      let q = quantity(m[1]) {
      (name, amount, measure) = (m[2].clean, q, "pc")
    } else if let m = groups("^(.+?)\\s*[x×]\\s*([0-9]{1,9})$", text),
      let q = quantity(m[2]) {
      (name, amount, measure) = (m[1].clean, q, "pc")
    }
    // Preserve unparsed literal names; never manufacture a quantity.
    guard safe(name), name.range(of: #"^[+-]?\d+(?:[.,]\d+)?$"#, options: .regularExpression) == nil,
      name.range(of: #"^[+-]?\d+\s*(?:l|ml|kg|g)$"#, options: [.regularExpression,.caseInsensitive]) == nil
    else { throw ListError.reviewRequired }
    let match = ProductMemory.resolve(rawName: name)
    let item = Item(name: name, quantity: amount, unit: measure, category: match.ambiguous ? "" : match.category, store: store)
    guard item.valid else { throw ListError.reviewRequired }
    return item
  }
  static func add(_ input: String, book: Book, store: String = "") throws -> ListPlan {
    let items = try split(input).map { try item($0, store: store) }
    let plan = ListPlan(base: book, edits: items.map { .add($0) })
    var candidate = book
    try plan.apply(to: &candidate, scope: .add)
    return plan
  }
  static func inventory(_ input: String, book: Book) throws -> ListPlan {
    let patterns: [(String, Bool)] = [
      (#"^(?:out of|we are out of|no more|il n['’]y a plus de|plus de)\s+(.+)$"#, true),
      (#"^(.+?)\s+(?:is finished|is empty|used up|épuisé|épuisée|terminé|terminée)$"#, true),
      (#"^(.+?)(?:喝完了|吃完了|用完了|没有了|没了)$"#, true),
      (#"^(?:没有|没了|用完了)\s*(.+)$"#, true),
      (#"^(?:still have plenty of|plenty of|encore beaucoup de|beaucoup de)\s+(.+)$"#, false),
      (#"^(?:还有很多|还有不少)\s*(.+)$"#, false),
      (#"^(.+?)(?:还有很多|还有不少)$"#, false),
    ]
    let edits = try split(input).map { part -> ListEdit in
      for (pattern, empty) in patterns {
        if let m = groups(pattern, part), safe(m[1]), Item(name: m[1].clean).valid {
          return .stock(m[1].clean, empty)
        }
      }
      throw ListError.reviewRequired
    }
    let plan = ListPlan(base: book, edits: edits)
    var candidate = book
    try plan.apply(to: &candidate, scope: .inventory)
    return plan
  }
}

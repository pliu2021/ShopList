import Foundation

struct ProductConcept: Sendable {
  let key: String
  let category: String
  let synonyms: [String]
}

struct ProductAlias: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var rawName: String
  var normalizedName: String
  var canonicalName: String
  var productKey: String
  var category: String = ""
  var store: String = ""
  var verifiedByUser: Bool = true
  var updatedAt: Date = Date()

  var valid: Bool {
    !rawName.clean.isEmpty && !normalizedName.isEmpty && !canonicalName.clean.isEmpty
      && !productKey.clean.isEmpty
      && rawName.count <= 256 && canonicalName.count <= 256 && store.count <= 256
      && category.count <= 256 && productKey.count <= 128
      && ![rawName, canonicalName, store, category].contains { $0.contains(where: \.isNewline) }
  }
}

enum MatchSource: String, Codable, Sendable {
  case storeAlias, globalAlias, lexicon, none
}

struct ProductMatch: Equatable, Sendable {
  var productKey: String = ""
  var canonicalName: String = ""
  var category: String = ""
  var source: MatchSource = .none
  var ambiguous: Bool = false
}

enum ProductMemory {
  static let categories = [
    "dairy", "produce", "bakery", "pantry", "drinks", "household", "meat",
  ]

  static let concepts: [ProductConcept] = [
    ProductConcept(
      key: "milk.semi", category: "dairy",
      synonyms: [
        "lait demi ecreme", "lait demi ecr", "lait 1/2 ecreme", "lait 1/2 ecr", "lait 1 2 ecr",
        "lait 1 2 ecreme", "半脱脂牛奶", "低脂牛奶", "semi skimmed milk", "semiskimmed milk",
      ]),
    ProductConcept(
      key: "milk.whole", category: "dairy",
      synonyms: ["lait entier", "whole milk", "全脂牛奶"]),
    ProductConcept(
      key: "milk.skim", category: "dairy",
      synonyms: ["lait ecreme", "lait ecr", "skimmed milk", "skim milk", "脱脂牛奶"]),
    ProductConcept(
      key: "milk.oat", category: "drinks",
      synonyms: ["oat milk", "oatmilk", "燕麦奶", "燕麦饮", "lait d'avoine", "boisson d'avoine", "lait avoine"]),
    ProductConcept(
      key: "milk.lactoseFree", category: "dairy",
      synonyms: ["lactose free milk", "lait sans lactose", "无乳糖牛奶", "无乳糖奶"]),
    ProductConcept(
      key: "milk", category: "dairy",
      synonyms: ["milk", "牛奶", "鲜奶", "lait"]),
    ProductConcept(
      key: "eggs", category: "dairy",
      synonyms: ["eggs", "egg", "鸡蛋", "oeufs", "oeuf"]),
    ProductConcept(key: "butter", category: "dairy", synonyms: ["butter", "黄油", "beurre"]),
    ProductConcept(
      key: "baguette", category: "bakery",
      synonyms: ["baguette tradition", "baguette", "法棍"]),
    ProductConcept(key: "bread", category: "bakery", synonyms: ["bread", "面包", "pain"]),
    ProductConcept(key: "flour", category: "pantry", synonyms: ["flour", "面粉", "farine"]),
    ProductConcept(key: "sugar", category: "pantry", synonyms: ["sugar", "白糖", "食糖", "sucre"]),
    ProductConcept(
      key: "soy.milk.unsweetened", category: "drinks",
      synonyms: [
        "无糖豆浆", "无糖豆奶", "unsweetened soy milk", "soy milk unsweetened",
        "boisson de soja sans sucre", "soja sans sucre",
      ]),
    ProductConcept(
      key: "soy.milk", category: "drinks",
      synonyms: ["soy milk", "soymilk", "豆浆", "豆奶", "boisson de soja"]),
    ProductConcept(key: "coffee", category: "pantry", synonyms: ["coffee", "咖啡", "cafe"]),
    ProductConcept(
      key: "tea", category: "pantry",
      synonyms: ["tea", "红茶", "绿茶", "茶叶", "the vert", "the noir"]),
    ProductConcept(key: "rice", category: "pantry", synonyms: ["rice", "大米", "riz"]),
    ProductConcept(key: "pasta", category: "pantry", synonyms: ["pasta", "意面", "意大利面", "pates"]),
    ProductConcept(
      key: "tomato.cherry", category: "produce",
      synonyms: ["tomates cerises", "tomate cerise", "cherry tomatoes", "cherry tomato", "樱桃番茄", "圣女果"]),
    ProductConcept(
      key: "tomato", category: "produce",
      synonyms: ["tomatoes", "tomato", "tomates", "tomate", "番茄", "西红柿"]),
    ProductConcept(
      key: "carrot", category: "produce",
      synonyms: ["carottes", "carotte", "carrots", "carrot", "胡萝卜"]),
    ProductConcept(
      key: "greenBeans", category: "produce",
      synonyms: ["haricots verts", "haricots vert", "haricot vert", "green beans", "green bean", "四季豆"]),
    ProductConcept(
      key: "redBeans", category: "produce",
      synonyms: ["haricots rouges", "haricots rouge", "haricot rouge", "red kidney beans", "red beans", "红腰豆", "红豆"]),
    ProductConcept(
      key: "potato", category: "produce",
      synonyms: ["pommes de terre", "pomme de terre", "potatoes", "potato", "土豆", "马铃薯"]),
    ProductConcept(key: "onion", category: "produce", synonyms: ["oignons", "oignon", "onions", "onion", "洋葱"]),
    ProductConcept(
      key: "banana", category: "produce", synonyms: ["bananas", "banana", "bananes", "banane", "香蕉"]),
    ProductConcept(
      key: "apple", category: "produce", synonyms: ["apples", "apple", "pommes", "pomme", "苹果"]),
    ProductConcept(
      key: "orange", category: "produce", synonyms: ["oranges", "orange", "橙子", "香橙"]),
    ProductConcept(key: "beef", category: "meat", synonyms: ["beef", "牛肉", "bœuf", "boeuf"]),
    ProductConcept(key: "chicken", category: "meat", synonyms: ["chicken", "鸡肉", "poulet"]),
    ProductConcept(key: "pork", category: "meat", synonyms: ["pork", "猪肉", "porc"]),
    ProductConcept(key: "salmon", category: "meat", synonyms: ["salmon", "三文鱼", "saumon"]),
    ProductConcept(
      key: "orangeJuice", category: "drinks",
      synonyms: ["orange juice", "jus d'orange", "橙汁"]),
    ProductConcept(
      key: "juice", category: "drinks", synonyms: ["fruit juice", "juice", "果汁", "jus de fruit"]),
    ProductConcept(
      key: "smoothie", category: "drinks", synonyms: ["smoothie", "果昔", "innocent"]),
    ProductConcept(
      key: "water", category: "drinks",
      synonyms: ["eau minerale", "mineral water", "饮用水", "矿泉水", "water", "eau"]),
    ProductConcept(key: "yogurt", category: "dairy", synonyms: ["yogurt", "yoghurt", "酸奶", "yaourt"]),
    ProductConcept(key: "cheese", category: "dairy", synonyms: ["cheese", "奶酪", "芝士", "fromage"]),
    ProductConcept(
      key: "oliveOil", category: "pantry",
      synonyms: ["olive oil", "橄榄油", "huile d'olive"]),
    ProductConcept(
      key: "oil", category: "pantry", synonyms: ["cooking oil", "食用油", "植物油", "huile", "oil"]),
    ProductConcept(key: "wine", category: "drinks", synonyms: ["wine", "葡萄酒", "红酒", "vin"]),
    ProductConcept(key: "beer", category: "drinks", synonyms: ["beer", "啤酒", "bière"]),
    ProductConcept(
      key: "detergent", category: "household",
      synonyms: ["洗衣液", "laundry detergent", "detergent", "lessive"]),
    ProductConcept(
      key: "dishSoap", category: "household",
      synonyms: ["洗洁精", "dish soap", "washing up liquid", "liquide vaisselle"]),
    ProductConcept(
      key: "toiletPaper", category: "household",
      synonyms: ["卫生纸", "卷纸", "toilet paper", "papier toilette"]),
    ProductConcept(
      key: "paperTowels", category: "household",
      synonyms: ["厨房纸巾", "厨房纸", "paper towels", "paper towel", "essuie tout"]),
    ProductConcept(key: "shampoo", category: "household", synonyms: ["洗发水", "shampoo", "shampoing"]),
    ProductConcept(
      key: "toothpaste", category: "household", synonyms: ["牙膏", "toothpaste", "dentifrice"]),
    ProductConcept(key: "soap", category: "household", synonyms: ["香皂", "肥皂", "soap", "savon"]),
    ProductConcept(
      key: "broth", category: "pantry",
      synonyms: ["高汤块", "高汤", "浓汤宝", "bouillon", "stock cubes", "stock cube"]),
  ]

  static let conceptMap: [String: ProductConcept] = Dictionary(uniqueKeysWithValues: concepts.map { ($0.key, $0) })
  private static let normalizedConcepts = concepts.map { concept in
    (concept: concept, phrases: concept.synonyms.map(normalize))
  }

  static func normalize(_ text: String) -> String {
    var value = text
      .replacingOccurrences(of: "œ", with: "oe")
      .replacingOccurrences(of: "Œ", with: "OE")
      .replacingOccurrences(of: "æ", with: "ae")
      .replacingOccurrences(of: "Æ", with: "AE")
    value = value.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
      locale: Locale(identifier: "en_US_POSIX"))
    var scalars = String.UnicodeScalarView()
    for scalar in value.unicodeScalars {
      if CharacterSet.alphanumerics.contains(scalar) { scalars.append(scalar) } else { scalars.append(" ") }
    }
    return String(scalars).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  static func storeKey(_ store: String) -> String { normalize(store) }

  static func cleanLabel(_ raw: String) -> String {
    var s = raw.clean
    while s.hasPrefix("*") || s.hasPrefix("•") || s.hasPrefix("- ") {
      s = String(s.dropFirst(s.hasPrefix("- ") ? 2 : 1)).clean
    }
    return s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  private static func containsPhrase(_ phrase: String, in haystack: String) -> Bool {
    guard !phrase.isEmpty, !haystack.isEmpty else { return false }
    if phrase == haystack { return true }
    let isCJK = phrase.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
    if isCJK { return haystack.contains(phrase) }
    let p = phrase.split(separator: " ").map(String.init)
    let h = haystack.split(separator: " ").map(String.init)
    guard p.count <= h.count else { return false }
    for start in 0...(h.count - p.count) where Array(h[start..<(start + p.count)]) == p {
      return true
    }
    return false
  }

  private static func phraseScore(_ phrase: String) -> Int {
    phrase.split(separator: " ").count * 100 + phrase.count
  }

  static func resolve(
    rawName: String, store: String = "", aliases: [ProductAlias] = [],
    labelForConcept: (ProductConcept) -> String = { $0.key }
  ) -> ProductMatch {
    let cleaned = cleanLabel(rawName)
    let norm = normalize(cleaned)
    guard !norm.isEmpty else {
      return ProductMatch(canonicalName: cleaned, ambiguous: true)
    }
    let storeNorm = storeKey(store)

    let verified = aliases.filter { alias in
      alias.verifiedByUser && !alias.normalizedName.isEmpty
        && (alias.store.isEmpty || (!storeNorm.isEmpty && storeKey(alias.store) == storeNorm))
    }
    let matchingStore = verified.filter {
      !$0.store.isEmpty && containsPhrase($0.normalizedName, in: norm)
    }
    let matchingGlobal = verified.filter {
      $0.store.isEmpty && containsPhrase($0.normalizedName, in: norm)
    }

    for (pool, source) in [(matchingStore, MatchSource.storeAlias), (matchingGlobal, .globalAlias)]
    where !pool.isEmpty {
      let scored = pool.map { (alias: $0, score: phraseScore($0.normalizedName) * 10) }.sorted {
        $0.score == $1.score
          ? $0.alias.updatedAt > $1.alias.updatedAt : $0.score > $1.score
      }
      let bestScore = scored[0].score
      let top = scored.prefix { $0.score == bestScore }.map(\.alias)
      let distinctKeys = Set(top.map(\.productKey))
      if distinctKeys.count > 1 {
        return ProductMatch(
          canonicalName: cleaned, source: source, ambiguous: true)
      }
      if let best = top.first {
        return ProductMatch(
          productKey: best.productKey, canonicalName: best.canonicalName, category: best.category,
          source: source)
      }
    }

    var bestConcept: ProductConcept?
    var bestScore = 0
    var tied = false
    for entry in normalizedConcepts {
      let concept = entry.concept
      for phrase in entry.phrases {
        guard containsPhrase(phrase, in: norm) else { continue }
        let score = phraseScore(phrase)
        if score > bestScore {
          bestScore = score
          bestConcept = concept
          tied = false
        } else if score == bestScore, bestConcept?.key != concept.key {
          tied = true
        }
      }
    }
    if !tied, let concept = bestConcept {
      return ProductMatch(
        productKey: concept.key, canonicalName: labelForConcept(concept),
        category: concept.category, source: .lexicon)
    }
    return ProductMatch(canonicalName: cleaned, ambiguous: tied)
  }

  // Deterministic guard against mapping oat drinks to dairy milk, or sugar-free to regular.
  static func compatible(rawName: String, with conceptKey: String) -> Bool {
    let norm = normalize(rawName)
    let oat = containsPhrase("oat milk", in: norm) || containsPhrase("avoine", in: norm)
      || containsPhrase("燕麦", in: norm)
    if oat, conceptKey.hasPrefix("milk"), conceptKey != "milk.oat" { return false }
    let lactoseFree = containsPhrase("sans lactose", in: norm)
      || containsPhrase("lactose free", in: norm) || containsPhrase("无乳糖", in: norm)
    if lactoseFree, conceptKey.hasPrefix("milk"), conceptKey != "milk.lactoseFree" { return false }
    let sugarFree = containsPhrase("sans sucre", in: norm) || containsPhrase("unsweetened", in: norm)
      || containsPhrase("无糖", in: norm)
    if sugarFree, conceptKey == "soy.milk" { return false }
    return true
  }

  static func userProductKey(for canonicalName: String, explicitKey: String = "") -> String {
    if !explicitKey.clean.isEmpty { return explicitKey.clean }
    if conceptMap[canonicalName.clean] != nil { return canonicalName.clean }
    let local = resolve(rawName: canonicalName)
    if local.source == .lexicon { return local.productKey }
    return "custom:" + normalize(canonicalName)
  }

  static func upsertAlias(
    in book: inout Book, rawName: String, canonicalName: String, productKey: String = "",
    category: String = "", storeScope: String = ""
  ) throws {
    let raw = rawName.clean
    let canonical = canonicalName.clean
    let norm = normalize(raw)
    let key = userProductKey(for: canonical, explicitKey: productKey)
    let scopeStore = storeScope.clean
    guard !raw.isEmpty, !canonical.isEmpty, !norm.isEmpty, !key.isEmpty,
      raw.count <= 256, canonical.count <= 256, scopeStore.count <= 256
    else { throw ListError.invalid }

    var list = book.aliases ?? []
    if let i = list.firstIndex(where: {
      $0.normalizedName == norm && storeKey($0.store) == storeKey(scopeStore)
    }) {
      list[i].rawName = raw
      list[i].canonicalName = canonical
      list[i].productKey = key
      list[i].category = category
      list[i].verifiedByUser = true
      list[i].updatedAt = Date()
    } else {
      list.append(
        ProductAlias(
          rawName: raw, normalizedName: norm, canonicalName: canonical, productKey: key,
          category: category, store: scopeStore))
    }
    guard list.count <= 50_000 else { throw ListError.invalid }
    book.aliases = list
  }

  static func userAliasesKey(in book: Book) -> Set<String> {
    Set((book.aliases ?? []).map(\.productKey))
  }
}

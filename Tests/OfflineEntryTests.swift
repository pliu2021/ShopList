import Foundation
import Testing
@testable import ShopCore

struct PhraseCase: Sendable {
  let input: String
  let name: String
  let quantity: String
  let unit: String
  init(_ input: String, _ name: String, _ quantity: String = "", _ unit: String = "") {
    self.input = input; self.name = name; self.quantity = quantity; self.unit = unit
  }
}
let chinesePhrases: [PhraseCase] = [
  .init("买2升牛奶","牛奶","2","L"), .init("添加500毫升果汁","果汁","500","mL"),
  .init("1公斤大米","大米","1","kg"), .init("200克黄油","黄油","200","g"),
  .init("两瓶矿泉水","矿泉水","2","瓶"), .init("三盒鸡蛋","鸡蛋","3","盒"),
  .init("六个苹果","苹果","6","个"), .init("十个橙子","橙子","10","个"),
  .init("十二个番茄","番茄","12","个"), .init("二十个鸡蛋","鸡蛋","20","个"),
  .init("3包咖啡","咖啡","3","包"), .init("1袋面粉","面粉","1","袋"),
  .init("2卷卫生纸","卫生纸","2","卷"), .init("1.5升牛奶","牛奶","1.5","L"),
  .init("1,5公斤土豆","土豆","1.5","kg"), .init("帮我买4个香蕉","香蕉","4","个"),
  .init("我需要2瓶洗衣液","洗衣液","2","瓶"), .init("请帮我买1盒酸奶","酸奶","1","盒"),
  .init("加上1升燕麦奶","燕麦奶","1","L"), .init("需要购买300克猪肉","猪肉","300","g"),
  .init("三文鱼","三文鱼"), .init("五香粉","五香粉"), .init("鸡肉","鸡肉"),
  .init("半脱脂牛奶","半脱脂牛奶"), .init("无糖豆奶","无糖豆奶"),
  .init("洗发水","洗发水"), .init("咖啡 2kg","咖啡","2","kg"),
  .init("牛奶 × 2","牛奶","2","pc"), .init("2 kg 牛肉","牛肉","2","kg"),
  .init("牛奶 2 L","牛奶","2","L")
]
let englishPhrases: [PhraseCase] = [
  .init("buy 2 L milk","milk","2","L"), .init("500 ml juice","juice","500","mL"),
  .init("1 kg of rice","rice","1","kg"), .init("200 g butter","butter","200","g"),
  .init("2 bottles of water","water","2","bottle"), .init("3 boxes eggs","eggs","3","box"),
  .init("6 apples","apples","6","pc"), .init("10 oranges","oranges","10","pc"),
  .init("12 pcs tomatoes","tomatoes","12","pc"), .init("20 pieces eggs","eggs","20","pc"),
  .init("3 packs coffee","coffee","3","pack"), .init("1 bag flour","flour","1","bag"),
  .init("2 rolls toilet paper","toilet paper","2","roll"), .init("1.5 litres milk","milk","1.5","L"),
  .init("1,5 kg potatoes","potatoes","1.5","kg"), .init("please buy 4 bananas","bananas","4","pc"),
  .init("I need 2 bottles detergent","detergent","2","bottle"), .init("add 1 box yogurt","yogurt","1","box"),
  .init("get 1 liter oat milk","oat milk","1","L"), .init("300 grams pork","pork","300","g"),
  .init("salmon","salmon"), .init("spice mix","spice mix"), .init("chicken","chicken"),
  .init("semi skimmed milk","semi skimmed milk"), .init("unsweetened soy milk","unsweetened soy milk"),
  .init("shampoo","shampoo"), .init("coffee 2 kg","coffee","2","kg"),
  .init("milk × 2","milk","2","pc"), .init("2 kg beef","beef","2","kg"),
  .init("milk 2 l","milk","2","L")
]
let frenchPhrases: [PhraseCase] = [
  .init("acheter 2 L de lait","lait","2","L"), .init("500 ml de jus","jus","500","mL"),
  .init("1 kg de riz","riz","1","kg"), .init("200 g de beurre","beurre","200","g"),
  .init("2 bouteilles d’eau","eau","2","bouteille"), .init("3 boîtes d'œufs","œufs","3","boîte"),
  .init("6 pommes","pommes","6","pc"), .init("10 oranges","oranges","10","pc"),
  .init("12 pièces de tomates","tomates","12","pc"), .init("20 unités œufs","œufs","20","pc"),
  .init("3 paquets de café","café","3","paquet"), .init("1 sachet de farine","farine","1","sachet"),
  .init("2 rouleaux de papier toilette","papier toilette","2","rouleau"), .init("1,5 litres de lait","lait","1.5","L"),
  .init("1,5 kg de pommes de terre","pommes de terre","1.5","kg"), .init("ajouter 4 bananes","bananes","4","pc"),
  .init("je veux 2 bouteilles de lessive","lessive","2","bouteille"), .init("ajouter 1 boîte de yaourt","yaourt","1","boîte"),
  .init("1 litre de boisson d'avoine","boisson d'avoine","1","L"), .init("300 grammes de porc","porc","300","g"),
  .init("saumon","saumon"), .init("épices","épices"), .init("poulet","poulet"),
  .init("lait demi-écrémé","lait demi-écrémé"), .init("soja sans sucre","soja sans sucre"),
  .init("shampoing","shampoing"), .init("café 2 kg","café","2","kg"),
  .init("lait × 2","lait","2","pc"), .init("2 kg de bœuf","bœuf","2","kg"),
  .init("lait 2 L","lait","2","L")
]
@Test(arguments: chinesePhrases + englishPhrases + frenchPhrases)
func offlinePhrase(_ phrase: PhraseCase) throws {
  let item = try OfflineEntry.item(phrase.input)
  #expect(item.name == phrase.name)
  #expect(item.quantity == phrase.quantity)
  #expect(item.unit == phrase.unit)
}
@Test func offlineBatchAndReviewSafety() throws {
  var b = Book()
  let plan = try OfflineEntry.add("买2升牛奶、6个鸡蛋\n1,5 kg de pommes, 2 bottles water", book: b)
  #expect(plan.edits.count == 4)
  #expect(b.visible.isEmpty)
  try plan.apply(to: &b, scope: .add)
  #expect(b.visible.count == 4)
  for phrase in ["delete all history","清空购物清单","supprimer le lait","how many eggs?","https://example.com","不买牛奶"] {
    #expect(throws: ListError.self) { try OfflineEntry.add(phrase, book: b) }
  }
  let stock = try OfflineEntry.inventory("牛奶用完了；encore beaucoup de café", book: b)
  try stock.apply(to: &b, scope: .inventory)
  #expect(b.inventory?.count == 2)
  #expect(b.history.isEmpty)
  #expect(throws: ListError.self) { try OfflineEntry.inventory("milk", book: b) }
}
@Test func equivalentLocalizedUnits() {
  let milk = Item(name: "Milk", quantity: "1", unit: "litre")
  #expect(milk.merged(with: Item(name: "Milk", quantity: "500", unit: "mL"))?.quantity == "1.5")
  #expect(UnitConvert.convert(2, from: "bouteilles", to: "瓶") == 2)
  #expect(UnitConvert.convert(2, from: "bouteilles", to: "boîtes") == nil)
}

@Test func quantityUnitAndPrepositionBoundaries() throws {
  for (input, name, unit) in [
    ("2 bottles detergent", "detergent", "bottle"),
    ("1 box yogurt", "yogurt", "box"),
    ("2 bottles of detergent", "detergent", "bottle"),
    ("3 boîtes de détergent", "détergent", "boîte"),
    ("2 bouteilles d’eau", "eau", "bouteille"),
    ("2 L offer", "offer", "L"),
  ] {
    let item = try OfflineEntry.item(input)
    #expect(item.name == name)
    #expect(item.unit == unit)
  }
}

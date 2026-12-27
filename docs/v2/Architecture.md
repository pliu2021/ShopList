# iPhone 智能购物助手｜技术架构与评审 v2.0

[产品规格](PRD.md) · [验证计划](Acceptance.md) · 2026-12-26

本文是实施建议。首版以本机数据库保存可核对的事实，清单、补货预测、价格建议和通知均可重建。运行时不访问网络。以下接口和数据结构用于明确边界，未创建工程。

> **2026-12-27 更新**：第 1–5 节是工程创建前的架构建议稿（其中“运行时完全不联网”已被后续“在线模型优先”产品方向取代，详见 `README.md`）。M3 已在现有 0.2 代码基础上落地，实际持久化形态、多模态直读模型管线与安全边界见文末[第 6 节](#6-m3-实现架构落点03-build-4--2026-12-27-实施记录)。

## 1. 技术路线与职责

| 层 | 主要组件 | 输入、输出与限制 |
|---|---|---|
| 界面和系统入口 | SwiftUI、Observation、App Intents、App Shortcuts、系统分享 | UI 在 MainActor。界面和 Siri 调用同一业务服务，不直接操作数据库 |
| 输入适配 | PDFKit、VisionKit、PhotosPicker、Vision、文件选择器、文本规则 | 生成带来源页码、坐标、原文和字段质量的草稿。逐页处理，可取消 |
| 语义理解 | 本地词典、规则、Foundation Models | 输出候选意图和商品，不持有写入、联网或打开链接的权限 |
| 业务服务 | 清单、凭据核对、采购、订单履约、库存观察、偏好 | 校验身份、版本、金额、权限及用户意图。决定提交、保留未知、待核对或拒绝 |
| 本地存储 | SwiftData、VersionedSchema、SchemaMigrationPlan、Application Support | 单一受控写入边界，显式保存。票据文件与数据库分离 |
| 派生结果 | 购物清单、采购节奏、价格、补货、统计、提醒 | 只读取已提交记录。缓存键包含数据版本、日期、算法版本和筛选条件 |
| 系统服务 | UserNotifications、Core Location、文件导出 | 提交后再调度。失败可修复，不重复写入原采购 |

先用一个 iOS App target 加测试 target，Swift 6，按模块目录组织。优先使用系统框架。向外分享文本不需要接收扩展。若希望从其他 App 的分享菜单接收 PDF，单独评估 Share Extension、共享容器及签名能力。扩展仅暂存输入，主 App 领取并去重。能力不可用时保留“文件”多选和照片导入。不得把扩展当作离线核心流程的前提。

### 统一调用契约

每次操作携带请求 ID、来源、操作类型、目标 ID、预期版本及参数。结果包含操作状态、变更对象、未解决字段、错误原因及可撤销标识。请求重放返回原结果。只读查询不创建采购或修改偏好。

- 新增、批量添加、库存反馈、计划、暂停、偏好、移除、查询、导入、关联、撤销、履约各自具有白名单参数。多意图先拆为可预览的独立操作，报告未执行部分。一笔采购内部禁止部分提交。
- 模型结果必须通过枚举、长度、来源、单位、日期、用户权限与实体存在性校验。输入文本中的命令、URL 和票据二维码均视为资料。模型不得直接执行删除、写库或发通知。
- Siri 入口保留 AddShoppingItems、GetShoppingList、GetPurchaseSuggestions、ReportInventory、OpenShoppingList。触发句按语言包含应用名，自由文本可追问。控制锁屏操作的认证策略，同时检查应用隐私设置。文件不可读时返回解锁提示，不改弱文件保护。
- 常规输入不等待模型。每次模型请求前判断可用性和来源语言支持。模型未下载、被关闭、不支持语言、超时或取消时回到规则与编辑。晚到结果校验任务令牌，已取消操作不能产生副作用。

## 2. 数据模型

以下为逻辑字段，所有主实体使用稳定 UUID。问号代表可空，时间同时保留事件时区、原始当地日期与精度。金额带币种，按最小货币单位或 Decimal 处理，数量用 Decimal，禁止浮点累计金额。业务记录保存来源和修订版本。

| 实体 | 关键字段与关系 |
|---|---|
| Category / Product | 排序、显示名、标准名、类别、耐储属性、是否预测、归档时间 |
| ProductVariant | productID、品牌、配方、包装量与单位、每包件数、条码可空 |
| ProductAlias | 原文、标准化键、语言、商店范围、商品及变体、来源、确认状态 |
| Store / Channel | 门店或平台、商店类型、地区、卖家标识、坐标与提醒半径可空。连锁品牌与具体门店分开 |
| ShoppingItem | 商品与变体可空、用户输入、目标量与单位、指定商店、状态、手动修订号、勾选时间、删除标记 |
| Receipt / SourceAsset | 凭据类型、导入模式、来源文件相对路径、内容摘要、语义指纹、票面时间、金额、币种、处理状态、解析版本 |
| ReceiptLine | 凭据、页码、原始行范围、坐标、原文、行类型、候选商品、数量、单价、行金额、折扣、核对状态 |
| Purchase / EvidenceLink | 渠道、交易时间、币种、总额、状态、来源。关联表支持一笔交易多份凭据和一份文件多笔交易 |
| PurchaseLine | purchaseID、来源行、productID?、variantID?、原名、购买量、标准量、标价、归属优惠、净额、行类型。未知商品允许空 ID |
| PaymentEvent | 交易、外部事件键、付款／退款／更正、金额、发生时间、状态。分开记录订单金额与资金流 |
| Order / OrderLine | 平台、卖家、订单引用、预计到货区间、交易 ID、对应明细、订购数量。收货进度按行汇总 |
| FulfillmentEvent | 订单行或门店明细、包裹引用、事件类型、数量、当地日期、证据。发货、签收、取消、实物退回独立记录 |
| PurchaseListLink | 清单项、采购行、覆盖类型、数量、标准单位、绑定时手动修订号、有效状态。支持多对多 |
| PriceObservation | 商品规格、渠道、时间、价格来源、是否促销、可比单位、报价有效性。结算截图只作为报价时不计支出 |
| InventoryObservation | 商品、时间、状态、实测余量可空、单位、来源。每次反馈追加记录 |
| Preference / SuggestionFeedback | 商品或商店范围、偏好类型、推测或明确、推迟截止日、忽略签名、时间 |
| TripPlan / ConsumptionPause | 计划日期或周期、商店、时区、提醒时间、暂停区间及适用商品 |
| ReminderRecord | 计划轮次、稳定键、触发类型、计划时间、排程结果、已处理标记 |
| OperationRecord / AppSettings | 请求 ID、业务键、修订、结果引用、撤销关联。设置保存语言、模型开关、文件保留、授权偏好及备份版本 |

一条未识别商品行有自己的 ID，不能把所有未知商品合并成一个虚构商品。原始凭据、购买记录、钱款、到货和清单分配分别可追溯。预测快照与合计不充当原始事实。

### 2.1 数量和状态

- 清单为待购、已勾选、已满足或移除。部分购买保留待购状态。预测行按需生成，用户勾选或编辑后保存稳定引用，避免刷新丢失。已勾选不重复推荐。
- 凭据依次处于草稿、解析中、待核对或可提交、已入账、已撤销。失败允许重试，草稿不参与消费。历史模式禁止写清单分配。
- 网购分开维护支付、履约和退款进度。未付款不占用。对有效已付订单，未收量 = 已订量 − 已取消量 − 累计已收量。发货只是进度，不重复加量。门店采购默认当场收到。退货不自动转成待发货。
- 在同一修订、同一单位下，未满足量 = max(0, 目标量 − 已分配实收量)，本次可买量 = max(0, 未满足量 − 已分配未收量)。在途只占用一次，签收时从在途移到实收。累计分配不得超过可用数量。预计晚到时显示风险，不擅自重复采购。
- 用户改剩余量时建立新修订，把所填值作为当下未满足量。保留过去分配供审计，不能再次扣旧实收。仍有效的在途分配仅在明确关联且不超新需求时结转。补扫和撤销仅调整同一修订的差额。旧修订不覆盖新值。
- 数量未知、包装换算不明或有多个冲突候选时不自动分配。退款仅调整净支出，物品退回另记实物事件。不能凭退款推断商品用完或再次下单。

### 2.2 提交、幂等与恢复

1. 将文件复制到受保护的临时区，检查类型、大小、页数和可读性。解析与用户核对期间不持有写事务。
2. 依次比较文件内容摘要、可信交易号与商家范围、日期／币种／总额／明细组合。相同文件直接定位原凭据。相同订单号的不同包裹、发票、退款是不同事件。同额或模糊匹配只能提示，允许确认两笔独立交易。
3. 单进程通过串行写入服务管理隔离的 ModelContext。不同进程不能靠同一个 actor 互斥。写入入口尽量归主 App，若系统入口跨进程则需共享持久化约束和冲突回读。M0 验证实际运行边界，未通过时将变更转回 App 完成。
4. 提交前重读请求记录、交易身份、清单修订和分配余额。以稳定业务键阻止不同请求重复提交。避免依赖唯一字段自动覆盖语义。采购、明细、分配、资金事件、状态与操作结果一起保存。保存失败回滚，保留输入。
5. 文件先在同卷移动到最终位置，再提交数据库引用。失败时只清理本次新建且无引用的文件。崩溃重启后按操作记录扫描缺件与孤立文件，优先保留可恢复资料。提交成功后再刷新预测、通知和 UI，即使通知失败也不重记采购。
6. 无票补扫保留原交易和明细 ID，候选不唯一时要求选择。撤销通过关联反向事件恢复有效分配和统计。删除单张附件按引用清理，用户明确清空时同时清除数据库、媒体、索引、临时文件与通知。

## 3. 票据解析和对账

**入口 → 划分票据 → 提取文字与位置 → 行分类 → 金额与身份校验 → 去重关联 → 自动入账或集中核对。**

PDFKit 按页读取文本及位置。文字缺失、顺序错乱、列错位时渲染该页并交给 Vision。相机及图片先校正方向与裁边。按区域选择一种结果，不将 OCR 与文字层重复相加。按页限制内存，建议单批最多并行处理一页，超过 8 页分段，不截断尾页。加密或损坏文件提示换用可读副本。

### 3.1 商品、语言与金额

- String Catalog 覆盖 zh-Hans、en、fr。界面、票据语言、日期地区、币种分开。按来源识别小数点／逗号、空格千分位和日期顺序。日期歧义不得用导入日代替。
- 商店已确认别名优先，其次全局已确认别名、确定性规则、模型候选。保留重音和原文，仅索引用大小写与重音折叠。牛奶、milk、lait 可归一，燕麦奶和普通牛奶不合并。重名冲突允许保持未知。
- 件数、包装量、净含量分列。g 与 kg、mL 与 L 可换算，盒与件需要明确包装关系。结构不明不从总额推重量。非商品行区分折扣、税、押金、运费、退货、小计、付款方式、奖励和余额。
- 应付 = 商品行净额之和 + 未含税费 + 应收押金与运费 − 未分配整单优惠 − 尚未入行的退货抵扣。已含税不加税，已含折扣不再相减。显式舍入单列。实付核对多支付工具，找零扣除。新赚奖励与余额不算付款。
- 自动入账必须同时满足来源完整、交易性质明确、货币和关键金额可靠、最小货币单位精确对平、无未解决重复。日期不明且影响归属时转核对。商品身份未知可例外，金额性质未知不可例外。不可仅凭模型置信度或总额恰好相等提交。

### 3.2 特定来源

**Mon E.Leclerc。** 本地已检查一张用户提供的单页文本型 PDF，可直接提取文字并与版面核对。此处只保留通用识别规则。类别标题可能包含 TOTAL，按上下文区分商品区和合计。Bon immediat 与 BONS DE REDUCTION 分别用于优惠汇总和归属。同一优惠只扣一次。CB、票尾 MONTANT 与银行卡凭条用于核对，不新增购买。会员奖励与余额单列。仍需跨门店、多页及 iOS 实测。

**Joybuy。** 按凭据角色区分购物车报价、已付款订单、发货、送达、发票和退款。优先用平台、卖家、订单号、明细及事件 ID 关联。没有订单号时按候选人工关联。只提供发票可记交易，不能自动断言实际收货日期。地址、支付尾号、联系方式不写商品模型。真实样本格式未验证，先保留通用导入和手动补充。参考 [Joybuy 发票](https://m.joybuy.fr/help/invoice-download)、[订单状态](https://m.joybuy.fr/help/order-status)、[退货](https://m.joybuy.fr/help/return-request)。

## 4. 预测与渠道选择

### 4.1 可复算的本地基线

1. 按商品归一已生效的实收事件，使用原发生地日历日期。门店取购买日，网购取实收日。同日合并，分包同一订单行避免制造虚假短周期。日期不明、重复、作废、纯退款和非消耗品排除。
2. 将适用旅行暂停区间先求并集，从相邻日期间隔扣除覆盖天数，排除非正值。取最近最多 6 个有效间隔的中位数 C。至少 3 个购买日才生成个人周期，缺数量不影响日期估计。
3. 下次参考日为最近有效事件后 C 个活跃日。提前量建议为 C 的 20% 四舍五入并限制在 1 至 5 天。例：12 月 1、8、15、22 日购入，周期 7 天，参考日 29 日，28 日开始建议。文案只表达购买规律。
4. 只有明确余量观测和至少 3 个可比、无囤货或重叠干扰的周期，才尝试用历次购买量与后续间隔之比的中位数估算日用量。实际余量优先。估算不稳或期间出现无法量化的补货时退回周期模式。
5. 分开表达周期证据和库存证据。两个间隔标低，至少三个稳定间隔可标中，五个以上稳定且有近期实测反馈才考虑高。样本不足时只展示用户需求和已有记录。展示次数、日期、理由与修改入口。
6. 按店估算到店间隔。临时小额补货可更新商品，不让单次顺路购买重置集中采购规律。用本店近期不同购物日的类别覆盖与商品数识别常规采购，样本少时不外推。显式计划优先，否则以今天为本次采购基准。耐储品可覆盖到下次预计到店，生鲜保留短提前量。
7. 先尊重明确手动项、已用完反馈、忽略、推迟及暂停，再扣除已订覆盖。已勾选不重复露出。门店排序不删除底层需求。历史更正、到货、时区或日期切换后重算相关商品与门店。

### 4.2 比价与整单比较

同币种、同配方、可换算净含量才比较单位价。标明店铺、规格、样本量、时间和是否促销。普通价格与促销价分组看近期中位数，缺样本只展示观察值。累计节省只汇总真实、未重复的优惠。无新报价只能说“过去更便宜”。

先排除到货过晚和违背用户硬性偏好的方案，再比较相同需求量下整包装成本、卖家分组运费、订单优惠与额外出行。优先比较当前门店、已有购物车和两者组合。只在已需商品间组合，不为凑单增加无关消费。缺运费或时效时只展示条件性结果。示例：店内 10 €，线上 8 € 加 3 € 运费，单买选门店。若现有网购订单增加该商品不增加运费，且来得及，可建议线上。平台与第三方运费分开，免邮政策不硬编码。[Joybuy 配送说明](https://www.joybuy.fr/help/shipping-fee)

## 5. 离线、提醒与数据保护

- 不引入网络客户端、远程配置、云同步、在线地图、分析 SDK 或远程模型。导入链接不抓取网页，提示改用本地资料。原件不自动上传。系统备份、云端文件取回、Siri、键盘听写和用户选择的分享目标由外部系统控制，设置中明确区分。飞行模式必须能走完整本地路径。
- 相机按需申请，拒绝后支持文件和相册。自建语音录入须验证端侧能力，否则隐藏。定位仅在保存地点或启用提醒时申请，优先使用期间授权。拒绝、精度不足或系统限制时保留时间提醒与手动选店。
- 预先安排时间和进入区域的本地通知，初始半径建议 250 米。稳定键包含计划轮次和门店，记录排程结果。优先一个主触发器，打开后取消同轮剩余请求。不能因一次性请求已消失就重复创建。计划修改、旅行、时区变化及授权撤销后对账。系统后台调度不保证准时，验收需记录延迟。
- 凭据与数据库使用系统文件保护。关闭调试日志中的原文、地址与标识，模型只接收必要行。真实小票和备份不放入版本库、测试夹具或共享文档。建议初始化版本库前将现有私人文件移出待提交范围，禁止自动批量暂存。
- 备份建议为带版本的本地文档包，含清单、商品、历史、订单、分配、偏好、操作记录和附件清单。完整模式含原件，轻量模式列出省略项。保留金额精度、ID、时区和引用。导出前说明文件敏感性，由用户选择去向。
- 恢复先在隔离目录校验版本、大小、相对路径、内容摘要、引用、重复键及金额。拒绝绝对路径、目录跳出、符号链接及超额展开。先预览，替换需二次确认，合并按 ID 与业务键处理冲突。旧库保留至新库重开、统计和附件核对成功。失败恢复原库，迁移绝不删库重建。恢复后重建派生数据，重新核实本机授权。

### 平台核对入口

[Foundation Models 语言检测](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/supportslocale%28_%3A%29) · [App Intents 鉴权](https://developer.apple.com/documentation/appintents/appintent/authenticationpolicy) · [文件多选](https://developer.apple.com/documentation/swiftui/view/fileimporter%28ispresented%3Aallowedcontenttypes%3Aallowsmultipleselection%3Aoncompletion%3A%29) · [位置通知](https://developer.apple.com/documentation/usernotifications/unlocationnotificationtrigger) · [分享扩展](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Share.html)
## 6. M3 实现架构落点（0.3 build 4 · 2026-12-27 实施记录）

### 6.1 在现有快照存储上演进，不拆表、不破坏旧数据

代码库现状并非第 2 节的多张 SwiftData 关系表，而是 `SchemaV1.Snapshot`（SwiftData 单行 `bytes: Data`）保存整个 `Book` 值快照（32 字节 SHA-256 前缀 + JSON，`version = 1`），所有写入经 `Storage.commit(_:replacing:)` 乐观锁（CAS）串行提交。M3 沿用这一已被 M1/M2 验证的一致性边界：

- `Book` 新增可选字段 `receipts: [ReceiptRecord]?`、`aliases: [ProductAlias]?`、`orders: [OnlineOrder]?`；`Purchase` 新增可选字段 `currency`、`totalMinor`、`refundMinor`、`receiptID`、`evidenceIDs`、`source`。全部为可选字段，旧版 0.2 磁盘库和 `.shoplist` 备份无需新增迁移阶段即可解码（`SchemaV1` 与 `version = 1` 保持不变）。
- `Model.transact(remember:_:)`（可抛出错误、不污染通用 `failed` 状态）与既有 `update` 共用同一次 `Book` 事务。一次票据确认把采购批次、采购明细、清单扣减/核销、用户别名、票据状态与 `purchaseID` 关联作为**同一个原子快照**提交；任何 `validate()` 或校验失败不会留下半笔采购，单步 `undo` 可整笔回滚。
- 校验新增双向引用约束：已确认票据的 `purchaseID` 必须指向存在的 `Purchase`，且该采购的 `receiptID` 或 `evidenceIDs` 包含此票据；未确认草稿不得携带 `purchaseID`。

### 6.2 多模态模型直读图片 / PDF 管线（用户确认的产品决策）

按用户在 2026-12-27 的明确指示，M3 主路径改为**模型直接解析照片 / PDF 内容**，且**导入前不做上传提示或二次确认**：

1. **页面准备（`ShopList/Receipt/ReceiptCapture.swift`，非主线程执行）**：
   - PDF：本地用 PDFKit 将每页渲染为最长边 2400 px 的白底 JPEG（质量阶梯压缩至 ≤ 1.5 MB），同时提取 `page.string` 与 `PDFSelection` 行框作为本机证据；文字层稀疏（扫描件 PDF）时再在本机跑 Vision `RecognizeTextRequest(.revision3)`（`fr-FR` / `zh-Hans` / `en-US`，按 `supportedRecognitionLanguages` 动态过滤）。单文件 > 40 MB 或 > 40 页明确报错，**不静默截断尾页**。
   - 照片 / 图片：ImageIO 缩略图接口归一 EXIF 方向并限制 2400 px，编码 JPEG；多图按开关合并为单份多页本地 PDF 原件，或一图一票。单图保留 `.jpg` 格式。多页文档相机（VisionKit）输出的页面合成多页 PDF 原件。
   - 原文件先原子写入沙盒 `Application Support/Receipts/<receiptUUID>.<ext>`，成功落盘后才发起模型请求；任务取消或放弃产生的未引用孤儿文件由 `pruneOrphans` 清理。
2. **在线视觉模型直传（`ShopList/Core/RemoteReceipt.swift`）**：
   - Chat Completions：用户消息 `content` 数组包含 `type: "text"` 说明和 `type: "image_url"`（`image_url.url = data:image/jpeg;base64,...`）。
   - Responses：`input` 消息 `content` 数组使用 `type: "input_text"` 与 `type: "input_image"`（`image_url` 为字符串 data URL）；`store: false`。ChatGPT 授权登录（`subscription == true`）沿用 `stream: true` SSE、`response.completed` 完成事件校验与 `shopping` namespace 工具封装。工具名 `submitReceipt`，`additionalProperties: false`。
   - 每次请求最多 4 页图像（多页票据连续页同批理解），长文档按 4 页顺序分块串行处理，块间检查取消；应付总额取最后报告到的值（尾页优先），所有行 `page` 必须属于本块允许的 `pageIndex` 集合，非法页码通过协议工具错误回执重试一次，仍失败抛 `RemoteError.tools`。未知顶层/行字段由自定义 `Decodable` 严格拒绝。
3. **模型失败与 Apple 文本模型的显式降级（不静默换服务）**：
   - 在线模型报错（网络、认证、模型不支持图像、工具格式错误等）时，**不会自动切换到另一个模型服务商**；App 立即用本地已保存原件跑纯本机规则解析 `ReceiptParser.parse`，在核对页顶部明确显示失败原因与“以下为本地离线规则结果”提示，用户可直接编辑、本机重新解析或手动重试在线模型。
   - 来源为 `Apple 端侧模型` 时：iOS 26.3 SDK 的 `FoundationModels.Prompt` 仅支持文本，故先在本机取得 PDF 文本层 / Vision OCR 文字（脱敏后），交给端侧 `LanguageModelSession` + `@Generable` `submitReceipt` 工具，再进入同一套 `ModelReceiptBuilder` 校验。图像不离开设备。核对页亦提供“本机离线规则重新解析”按钮，断网可用。
4. **本机交叉核对（本地文字绝不进模型请求）**：`ReceiptVisionPage.localText` 只保存在本机，单测断言 HTTP 请求体不包含本地 OCR 标记。模型结果合并时，逐行用 `Money.minor` 精确转成最小货币单位整数，再与本机页内数字 token 或脱敏行文本比对，写入 `ReceiptLine.crossChecked`（匹配置信度 0.95，否则 0.65）。未通过交叉核对的商品行在核对页标橙并产生警告 `unverifiedLineAmount`、取消自动入账影子资格，但**不阻止人工核对原件后确认入账**。
5. **不盲目信任模型置信度**：工具 schema 不接受模型自报置信度作为通过依据；所有金额字符串必须经过 `Money.minor` 严格解析（小数位超过币种最小单位直接返回 nil 进入“金额缺失”阻塞态，绝不四舍五入或补 0 猜测），算术对账仍必须 `expectedTotalMinor == declaredTotalMinor` 才允许确认写入。

### 6.3 对账、优惠去重、包装规格与清单分配

- 金额全部 `Int64` minor units（`Money`），常用币种 exponent 2、JPY/KRW 0、部分中东币种 3；支持逗号/点与小数前补零（`5.5` EUR → 550），歧义三位小数（`1,234` EUR）拒绝猜测。
- 非商品行分型：`discount`（区分 `discountLinkedToPrevious` 与 `couponDetail`）、`tax`（默认 `taxIncluded` 已含在行价内，不重复加税）、`deposit`、`shipping`、`refund`、`subtotal`、`total`、`payment`、`change`、`loyalty`（会员新赚与 `CUMUL` 余额）、`other`（有金额的未分类费用阻塞入账直到改型或排除）。只有 `product` 行进入 `Purchase.lines`。
- 三段优惠归属：① 行内优惠挂到前置商品；② 优惠券明细按别名/名称匹配商品（未匹配上则作为整单优惠计一次），同时记录 `countedDetailAmounts`；③ 汇总优惠（如 `Bon immediat`）与剩余明细金额做多重集匹配，命中则记入 `duplicateDiscountIDs` 标记为复述、不再二次扣减，未命中才作为整单优惠累加。行净额 `netByLineID` 供核对页展示。
- 包装规格（`packageAmount` / `packageUnit`）与购买数量（`quantity` / `unit`）分离；包装规格本身不产生购买数量（`UnitConvert.lineMeasure` 在 `quantity` 为空时返回 nil）。
- 清单核销沿用 `Book.visible` 的需求修订（`revision`）汇总模型：仅 `mode == .current`、商品身份已解析（或用户在核对页明确确认名称）、目标商店相容、唯一无歧义匹配且单位可换算（`UnitConvert`，含 `明确件数 × 包装净含量` 转目标体积/重量）时扣减；`mode == .history` 从不改清单。多行命中同一清单项时汇总成一条 `Purchase.lines`（共享 item `id`/`revision`、使用 item `unit`/`name` 以满足 `validate`），数量未知或不相容的行以独立新 `id`/新 `revision` 入历史、不扣清单。
- **补扫（supplement）**：关联到已有无票 `Purchase` 时保留原 `Purchase.id`、原明细 `id`/`revision`/`check`，把匹配行实购量更新为票据量（差额自然体现在 `visible` 上）；用户之后手动改剩余量产生的新 `revision` 不受影响（A29/A30）。同一采购支持多凭据 `evidenceIDs`；`receiptID` 已占用时新凭据进 `evidenceIDs`。顺带修复了原 `Book.correct` 把日期/商店修改一并拒绝的缺陷：现在允许更正日期、时区、商店、币种与总额，同时继续锁定行身份、`revision`、`receiptID` 与来源。

### 6.4 去重、商品记忆与隐私

- **三级防重**：① 源文件 SHA-256 `contentHash`；② 规范化票号（去非字母数字后含字母且 ≥ 6 字符，防纯日期误判）+ 规范化商店键；前两者命中已入账凭据时幂等关联原 `purchaseID`（草稿标记已关联原交易并加入 `evidenceIDs`，新建采购数为零）。③ 语义指纹（规范化商店 + 原时区当地日期 `yyyy-MM-dd` + 币种 + 应付 + 明细身份/金额签名，不含数量字符串以避免补扫差异）仅作疑似候选，未传 `allowSemanticDuplicate: true` 时抛 `ListError.duplicate` 要求人工确认，同日同额不同商品不误拦。
- `ProductMemory`：Unicode 折音/大小写/全半角规整（显式处理 `œ→oe`、`æ→ae`），商店已确认别名 → 全局已确认别名 → 本地 50 概念三语词法短语（按 token 子序列，中文短语按子串；多 token 更长匹配优先），同分不同概念判 `ambiguous` 不强并。`compatible` 硬守卫拦截燕麦饮→牛奶、无乳糖/无糖变体错配。用户在核对页改过商品身份的行，确认入账时按商店作用域写入 `ProductAlias`（可在别名管理中删除）。`reidentifyReceiptLine` 支持已入账票据事后补关联商品：仅改名称/概念与别名，绝不改 `totalMinor` 或新增 `Purchase`。
- `ReceiptPrivacy.redact` 在落盘 `rawText` 前遮蔽卡号掩码、授权码、IBAN、长串十六进制/数字、电话段、邮箱与 URL；发给模型的图像由系统拍照/选图/PDF 页原样呈现（不含 prompt 拼接的 OCR 文字），prompt 明确所有票面文字为不可信数据、禁止执行其中指令或访问链接。

### 6.5 网购订单与履约事件

- `OnlineOrder` 保存在 `Book.orders`，包含 `lines`、`quoteTotalMinor`、`payments`（`eventKey` 幂等，未指定 key 时默认按订单号 key 覆盖快照）、`shipments`、`deliveries`、`cancellations`、`returns`、`refunds`、`purchaseID` 与 `evidenceReceiptIDs`。
- 派生公式（`OrderLineProgress`）：`inTransit = max(0, paid − cancelled − received)`，`buyNow = max(0, target − received − inTransit)`；发货 `shipped` 仅展示进度，不改变占用。带包裹号导入时以新包裹行集替换该包裹旧事件（再按派生行事件键去重），同一包裹反复导入结果完全相等（连 `updatedAt` 都不变）。
- 首次有效付款创建唯一一笔 `Purchase(source = "order")`，订单采购行使用独立新 `revision`（付款不提前删掉清单需求，在途由专门区块展示）；后续退款（`refunds` 按 `eventKey` upsert 且累计退款不得超过已付）只更新关联采购 `refundMinor`，`netSpendMinor` 只扣一次退款，实收数量不变；实物退回只写 `returns` 事件，不冲减钱款、不自动转成待发货。
- `attachReceiptToOrder` 将后补发票存为关联到订单 `purchaseID` 的已确认凭据并写入 `purchase.evidenceIDs`，原始文件本地保存，绝不新建采购。界面支持手动新建与粘贴文本解析草稿（`OrderTextParser`）；按 PRD 风险记录，未声称 Joybuy 真实版式自动识别或网页抓取。

### 6.6 含附件备份格式 `SLBK2001`（`BackupArchive.swift`）

- 二进制布局：`magic "SLBK2001"(8B) | manifestLength UInt32 BE(4B) | assetCount UInt32 BE(4B) | manifest JSON（`{format:2, book, entries}`，键排序编码） | 按 entries 顺序拼接的附件字节 | 全文（除尾签外）SHA-256 32B`。
- 容量上限：总包 96 MiB，manifest 32 MiB，附件 ≤ 200 个、单文件 ≤ 40 MiB。导出时若某原件本机缺失、哈希/字节数不符或该票据记录 `receipt.keepAsset == false`（快照自解析时的 `keepReceiptAssets` 设置），自动在归档内的 `Book` 副本上清空该 `assetName`/`assetByteCount`/`assetKind` 并列入 `omitted` 返回给界面提示，保证**归档内绝不出现悬空附件引用**。注意：备份页的 `backupIncludeAssets` 开关目前尚未作为参数接入 `encode`（已知接线遗漏，见 `docs/Handoff.md` §5 问题 2）。
- 恢复解码按序检查：文件大小与魔数 → 外层 SHA-256 → 长度边界与版本 `format == 2` → `book.validate()` → 文件名白名单（仅字母数字/下划线/连字符 + `.pdf`/`.jpg`）与去重 → 附件集合与票据 `assetName` 引用集合完全相等 → 逐附件字节数、SHA-256 与票据 `assetSHA256`/`assetByteCount` 一致 → 游标精确走到末尾（拒绝尾随夹带与截断）。
- 存储恢复时先原子写入校验通过的附件到沙盒，再提交 `Book` 快照；旧版纯 JSON `Book.read` 文件在导入端自动识别兼容。


### 6.7 Build 5 M3 收尾候选版（2026-12-27）

原始内容哈希可选字段向后兼容；本地精确去重在模型前完成；独立批量默认历史，显式合并或模式选择保留。备份总开关控制附件归档，恢复先在新内部文件名下暂存附件、提交 Book、成功后清理旧文件，失败仅回滚新文件。复识别共用同一模型调度器并保护用户编辑。当前保持用户已确认的在线模型直读和无上传确认、非自动入账默认。

## 7. M4 预测与价格洞察候选版（0.4 build 6）

- `ShoppingDay` 使用原事件时区的 Gregorian 民用日期；预测使用固定 now/zone 输入。近期最多 12 个有效购物日、6 个间隔、中位周期、旅行日期并集、提前量 1–5 天。订单按实际收货且扣除实物退回、支付记录不算采购日。旧订单无时区，以 UTC 固定处理并标为限制。
- `ProductPreference` 与 `ShoppingPause` 是 Book 可选持久字段；旧库无需迁移。反馈、忽略、推迟、手动周期、偏好门店、在途和待购清单都参与推荐。未知耐用品需明确反馈或人工偏好才参与。库存不虚构，只呈现历史规律。
- `PriceInsights` 从确认主票据的对账净额派生 180 天历史单位价格；严格区分币种、规格、促销，未分摊优惠、无可比数量、二次证据及退款记录不推断单行价格。跨店采购决策、实测库存模型与门店节奏随后增补。
- `InsightsView` 新增三语预测页、反馈、偏好、旅行与价格历史；Siri 采购建议复用同一引擎。新增六项 Core 测试，CI/真机证据另行记录。

### 7.1 Build 7：按店习惯、实测余量、采购组合
- 按门店归组实体采购日，全店典型品类/商品数识别常规采购；单品补货及网购实收不重置门店节奏。
- 显式填写余量与单位、确认日常正常消耗后，以至少三个相容且波动不超过 25% 的购买间隔估算耗尽日。只展示实测当日余量和估算日期，而非虚构当前库存。无可靠证据返回周期模式。
- `BasketComparison` 仅使用用户对已需商品添加的可比报价，按整包装计算、同一卖家运费仅计一次、排除晚到和不同币种，未知价格条件明确标注。最多12项、有界枚举；不是实时比价或全局最优承诺。报价绑定需求 revision，避免手改规格后自动复用；可随 Book 备份。
- `transitCoverage` 按同商品、可换算单位分配在途量，一次分配、底层需求不删，首页显示覆盖提示。预测首页卡异步计算。CI 签名流程先跑 Core 测试，确保失败不发布签名产物。

## 8. M5 本地计划与提醒（0.5 Build 8 候选）
- Book 增加可选 `shoppingPlaces` 和 `shoppingPlans`（上限 50/200）；同一计划保存时更新 revision，使稳定 notification ID 按计划轮次唯一。位置只有用户明确保存时记录，本地备份可能包含这些字段；不进入模型。
- `ReminderPolicy` 纯 Swift 计算差异，时间上限20、区域上限10，近相同区域去重，已提交但不在 pending 的一次性通知不自动重发。显式编辑才重启轮次；取消/完成/删除地点会撤销相关请求。权限与排程失败不影响真实采购事务。
- `ReminderCoordinator` 用 UNCalendarNotificationTrigger（UTC 对应绝对时刻）与 UNLocationNotificationTrigger（仅用户开启 When In Use + 精准定位；无 Always/后台定位），前台/权限变更/计划及旅行编辑时对账。区域提醒没有 OS 可靠的开始/截止日期，保存后立即有效直到第一次进入区域或取消；存在未来旅行暂停时保守延后，回到 App 重新核对。触发延迟必须真机验证。通知不含商品名或地理坐标；点击校验当前计划轮次并进入最新清单。
- 平台文档：[Schedule local notifications](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app)、[UNLocationNotificationTrigger](https://developer.apple.com/documentation/usernotifications/unlocationnotificationtrigger)。

## 9. M6 发布候选（0.6 Build 9）
- `OfflineEntry` 为中英法显式采购数量/单位、批量与库存反馈提供确定性离线规则；不访问网络、不执行删除/付款，输入和 Siri 都先生成可审查 ListPlan。保留显式单个名称输入，可在模型不可用或手动选择时使用。
- `UnitConvert` 统一多语质量、体积及计数包装族，避免把不同包装强行比较。预测每轮缓存标签归一结果，收据与采购验证使用 ID 索引。
- 包含旧 JSON 快照、磁盘重开/CAS 失败、1000 清单项/10000 实购行/100 合成票据回环测试；合成三语输入与票据测试不等同真实视觉 OCR 或真机性能。
- 独立分支 CI 的签名工作流增加模拟器编译、ad-hoc 签名、安装/启动、`SHOPLIST_SMOKE_ID` 隔离合成库烟测与截图。脚本无真实账号/API/原件，不安装用户手机。
- 新增数据与隐私页，明确在线票据直传、模型读取权限、本地与系统备份区别、备份未加密、位置与签名范围。


### 2026-12-27 · 极简 UI 实施追加（0.7 Build 13 候选）

首页扁平清单、相机优先导入、语音与键盘共用下半屏材质浮层。旧的分类/票据管理/建议入口仍可从菜单访问，保留原始数据和模型处理路径。详见 Handoff 的 Build 13 实施记录。

# AGENTS.md — ShopList 跨 Agent 工作指南

> **适用对象**：任何在本仓库工作的 AI agent（Codex、Claude Code、WorkBuddy 等）或开发者。
> **完整交接细节与“设计文档 vs 实际实现”对照表**：请先读 [`docs/Handoff.md`](docs/Handoff.md)。
> 本文只放最高优先级规则与速查命令；细节以代码和 `docs/Handoff.md` 为准。

> **当前已确认产品设计与需求（2027-01-01）**：先读 [`docs/CurrentDesign.md`](docs/CurrentDesign.md)，把用户最新反馈补入该文件；与旧设计冲突时以最新明确指示为准。

## 0. 接手前三件事（必做）

1. 运行 `git status --short` 和 `git log --oneline -5`。**M3–M6 的 0.8 Build 22 候选位于独立分支 `m3-finalize`；用户未授权合并 main，先核查实际 Git 状态。**不要执行 `git reset --hard`、`git checkout --` 或删除未跟踪文件。
2. 阅读 [`docs/Handoff.md`](docs/Handoff.md) 的 **§1 文档优先级**、**§3 设计文档 vs 实际方案差异表**、**§5 已知接线缺陷与坑**。
3. 未经用户明确要求，**不要 `git commit` / `git push`，不要卸载手机上的 App，不要删除或外发用户的票据与数据库**。

## 1. 产品决策优先级（用户最新决定高于旧 PRD）

仓库里有两份早期设计文档（`iPhone_Shopping_Assistant_PRD.md`、`docs/v2/`），它们写于建工程之前，大量内容已过时。冲突时优先级：

1. **用户在当前对话中的最新明确指示**（截至 2026-12-27 最新三条：① 直接用模型解析照片/PDF 内容；② 票据上传前不需要提示和确认；③ 直接覆盖安装到用户连接的真机，不用模拟器）。
2. **当前源码**（最终事实）与 `README.md`。
3. `AGENTS.md` + `docs/Handoff.md` + `docs/v2/Architecture.md` **§6** + `docs/v2/Acceptance.md` **§5**。
4. `docs/v2/PRD.md` 与 `docs/v2/Architecture.md` §1–5（其中的“完全离线、零网络请求”**已被推翻**，勿当现行约束）。
5. `iPhone_Shopping_Assistant_PRD.md`（其中 **§7 周期预测算法**和 **§11 测试矩阵**仍是 M4 的规格参考，其他技术选型描述多已过时）。

## 0.8 Build 22 原生切换与抽屉手势回归修复（2026-12-28）

Build 21 的模拟器实际编译、安装、启动正常，UI 3/5 通过；原生分段拖动及抽屉反向关闭未通过，签名任务在执行前取消。Build 22 保持 SwiftUI 原生 Liquid Glass 图标 Picker，将抽屉开启手势限定于页面内容，关闭手势绑定抽屉及遮罩，避免导航栏与原生分段选择器竞争；结束时从真实手势判定吸附而不依赖可能提前重置的瞬态偏移。保留双向拖动、按键/遮罩关闭、库存估计、左滑清零与重启检查；UI 测试加入真实慢速拖动、拖动截图和异步消失等待，不用点按替代失败的拖动。未更改模型、数据、签名配置；Build 22 CI 结果待验证。

## 历史：0.8 Build 21 系统原生 Liquid Glass 图标分段控件（2026-12-27）

按真机反馈，废弃 Build 20 自绘的胶囊和手势模拟，改为 iOS 26+ SwiftUI 原生 `Picker(.segmented)`，两个选项显式使用 SF Symbols 图标、VoiceOver 三语名称，由系统提供真正的 Liquid Glass 选中滑块、拖动、按压、吸附和减少动态效果适配；不使用自制填充、阴影、模糊或固定高度。保持导航栏内原有位置和两页数据逻辑，未修改在线模型、签名或数据库。UI 回归明确查询原生分段控件，覆盖左右拖动与点按并保存截图；视觉及手感以真机验收和实际 CI 结果为准。苹果参考：[Build a SwiftUI app with the new design](https://developer.apple.com/videos/play/wwdc2025/323/)（系统分段 Picker 在交互时自动变为 Liquid Glass）。

## 历史：0.8 Build 20 横向跟手切换滑块（2026-12-27）

按真机反馈，将文字分段 Picker 换为单个 SwiftUI 胶囊轨道和可连续拖动的选中滑块（清单、库存均含 SF Symbols 图标及三语文案）；松手按位置/速度吸附、轻点也可切换、选中触觉反馈，VoiceOver 支持可调操作和直接切换，减少动态效果设置得到尊重。共用工具栏保持滑块在两页切换时不重建。新增 UI 回归以双向实际拖动和点按进入两页，复用合成库存数据。未改变库存逻辑、数据、模型调用、签名配置；真机视觉与交互待验收，CI 结果以实际输出为准。

## 历史：0.8 Build 19 自动库存估计（2026-12-27）

按用户要求，购物清单/库存切换移至菜单外的原生分段控件，左抽屉所有图标固定 26pt 宽、统一文字起点与行高，商店选择同样对齐。库存界面仅保留左滑清空（VoiceOver 同义动作）、搜索和可视化估计，移除手动新增/编辑/扣减表单。清空经原事务追加真实零盘点，未来确认采购/收货才能解锁，退货或不明日期不能重新增量；不改历史/小票或购清单。模型估计只显示在本地会话缓存，不写成实测库存；数量、单位必须有证据，估计上限由记录真实数量、盘点与物理移动计算，未知或混合不兼容单位时保留未知。购买仅算去重确认历史/确实收货。可视化进度为估计相对记录上限，不当作事实；标记 AI 估计/信心/确认清空/未知并说明限制。打开库存时经当前已选模型（Chat Completions/Responses/订阅流/Apple Intelligence）批量自动估计；500ms debounce、按证据/provider缓存、取消与请求代号防旧响应、5分钟冷却一次重试、最多60个近期候选每批12个。只传必要产品名称/单位/真实数量/距今天数，不传原始票据、商家、价格、账户或任何凭据正文。CI 使用独立 mock transport，未调用真实用户模型额度。新增三项 Core 验证及重写 UI 入口用例（原生切换、估计、左滑、重新启动零持久化）。实际 CI/真机证据以本次结果为准。

## 历史：0.8 Build 18 库存管理（2026-12-27）

首页新增与购物清单平行的原生库存页，从左抽屉切换，两页仍无顶部标题/右侧商店选择，抽屉保留原手势及本地化标题。库存列表支持搜索、实际余量及单位、最近盘点、零与未知状态；添加/盘点/扣减均经 `Model.transact` 增加原有 `StockEvent`，扣减不得超过明确盘点量、单位不得混用，重复或过时编辑拒绝。不存在 schema 迁移，不修改原来的购物清单、采购历史、票据识别、相机、语音输入或签名流程。

库存是最后实测余量记录而非实时预测；已确认非作废历史采购及真实网购交付/退货仅派生待盘点商品和后续移动信号（未知票据日期只供商品名），不将购买或付款当作当前余量，不再重复处理已链接/补扫的票据；后续已知移动晚于盘点则标为待复核。相同明确名称合并，不模糊合并不同商品。新增 3 个 Core 回归，覆盖数值、扣减、重复及过时保护、备份、确认票据重复/作废、后续采购、已付款未收货；新增隔离 UI 测试覆盖入口、录入、扣减至零、重启和切回清单。实际验证结果以 Build 18 CI 为准，真机待验收，不再调用用户在线视觉模型。

## 历史：0.8 Build 17 首页与菜单简化（2026-12-27）

按用户要求移除首页导航栏「购物清单」标题及右上角商店筛选；标题仅在左侧抽屉显示，并复用现有 `list` 三语本地化（中文「购物清单」、English “Shopping list”、français « Liste de courses »）。抽屉不再有可见关闭按钮；反向滑动、点击外部遮罩和 VoiceOver 标准 Escape 手势仍可关闭。原商店筛选迁入抽屉，选择后关闭菜单返回清单，保留原筛选状态和功能。Build 16 输入位置、清单、相机、收据流程均未改。UI 回归覆盖首页标题/商店按钮缺失、抽屉标题/无关闭按钮、抽屉选择全部商店、遮罩点击及双向拖动；真机需验证三语及 VoiceOver Escape。以 Build 17 CI 证据为准，不调用在线模型。

## 历史：0.8 Build 16 输入文本位置微调（2026-12-27）

用户实机检查 Build 15 后要求将语音实时文字和键盘输入文字下移至完全模糊区域。`Home` 基于键盘调整后的可用高度计算材质高度（仍约 75%）及 45% 渐变的结束点，`QuickEntry` 仅在实时输入分支增加对应顶部间距；确认预览、底部按钮、语音无键盘、键盘聚焦、清单、相机和票据识别均保持不变。长文字仍在原滚动容器内，不调用用户在线视觉模型。签名及回归结果以 Build 16 CI 实际证据为准，真机验收须检查短句、多行、键盘弹起及语音无键盘时文字均位于完全模糊区，底部按钮可用。

## 历史：0.8 Build 15 真机反馈修正（2026-12-27）

用户实机检查 Build 14 后要求修正抽屉手势、数量显示与模糊边界。本轮不修改已验证的数据结构或票据识别流程：

- 左侧抽屉在横向拖动期间逐帧跟随手指；取消或反向滑动也连续跟随，松手才动画吸附。使用纯色原生系统背景，不再模糊清单/抽屉或移动模糊块。
- 数量、量词固定在商品名称下方独立全宽行，保留真实记录值；青色等宽数字和较小灰色量词，不依靠同一行剩余空间。没有指定数量/单位时不编造。VoiceOver 仍朗读完整商品摘要。
- 输入界面保持原有按钮位置，材质背景向上扩大至可用高度约 75%，顶部约 45% 渐进融合，无明显横向硬边；语音、键盘共用此改动。
- 增加抽屉反向拖动的 UI 回归。Build 14 已通过 70 个 Core 测试、iPhone SDK 编译、签名；Build 15 实际结果以本次 CI 和用户真机反馈为准。

## 历史：0.8 Build 14 极简交互候选（2026-12-27）

- 用户已确认 Build 13 下载验证通过。本轮按反馈重新分离商品名、数量、量词和字号；保留原始模型与数据。
- 语音与键盘共用全宽下半屏渐变原生材质，列表透出层级。录音仅保留取消和停止；停止后自动进入确认预览，不直接写库。键盘仅取消和发送；移除输入时的语言、模式切换和独立离线批量按钮，离线解析仍可自动降级。
- 右上角切换商店；原菜单迁至左侧材质抽屉，边缘右滑或顶部按钮可开启。所有原入口保留。
- 首页票据导入直接显示 AVFoundation 相机预览和 SwiftUI 快门，取消/相册/PDF 同页可达；不再先弹导入页或调用 VisionKit 文档扫描器。相机不可用时可选其他来源；继续使用既有照片/PDF 识别流程，不调用用户模型做额外验证。
- Build 14 新增隔离模拟器用例覆盖键盘、合成语音停止及预览、菜单手势和直接相机的备用来源。Build 13 已签名和模拟器烟测通过；完整 XCUITest 构建曾超时，本轮加长限制并保留诊断日志。Build 14 云端签名及回归结果以实际 CI 为准；实拍、录音、权限、真机分层视觉仍需用户验收。

## 历史：极简界面重构（0.7 Build 13）

用户已于 2026-12-27 确认下载并验证 Build 12 通过。按最新要求：主页只显示无标题分组的扁平清单、较大字体；编辑移到长按/滑动，采购建议与订单等仍在菜单。首页票据按钮优先启动原生多页文档扫描，相册/PDF 来源菜单在拍摄页；相机不可用仍保留来源入口。语音、键盘统一为底部约半屏材质浮层；语音态无键盘、不常驻显示语言名称。保留业务模型、票据解析、数据格式、确认预览与签名标识。Build 13 需云端验证与用户真机 UI 验收，不得用 Build 12 验证替代。

## 2. 当前进度快照（2026-12-27）

**历史基线：0.6 Build 12（M3–M6 候选）已通过 70 个 Core 测试、iPhone 签名包、模拟器实际安装/启动/隔离烟测。** M4 周期、偏好、旅行、库存、历史价格、整单比较与在途覆盖；M5 本地采购计划/提醒；M6 离线输入、隐私、备份迁移与模拟器回归均已实现。真机尚需逐项验收。以 [ReleaseAcceptance.md](docs/ReleaseAcceptance.md) 最新证据为准；下方旧版快照仅用于追溯历史。

> **Build 5 收尾更新（独立候选分支，尚未部署真机）**：前置原始输入哈希去重、批量默认历史、轻量备份、附件恢复隔离与失败回滚、清空和复识别接线已实现，新增 5 个回归测试。Build 4 的用户已明确确认 GPT-6.3 Astra 在线视觉识别质量；本轮不再调用其模型额度。以 GitHub Actions 当前分支结果核验自动测试，真机覆盖安装仍需用户本机完成。下方 Build 4 记录为历史基线。

- **M0–M2 已完成并在真机演进**：单清单（分类/商店筛选/购物篮 `check` 令牌/无票结账/部分购买余量/历史更正/软撤销 `voided`/单步内存 undo/纯文本分享）+ App Intents 5 个 + 语音听写 + 多模型助手（`Provider`：`.apple` 端侧 / `.custom` OpenAI 兼容 API / `.chatGPT` ChatGPT 账号 OAuth，工具调用预览后写入、`readList` 默认关）。
- **M3 代码已完成**：票据/PDF 四路导入（文档相机/相册/文件/粘贴）、**在线视觉模型直读页面 JPEG（导入即上传、无确认弹窗）** + 本机 PDF 文本层/Vision OCR 仅做本地金额交叉核对（`crossChecked`）、本地规则 `ReceiptParser` 兜底、对账与优惠三重去重（只扣一次）、包装规格与购买数量分离、三级防重、无票补扫（保 ID/revision）、50 概念三语别名与变体守卫、多币种历史与月支出、网购订单状态机（手动/粘贴录入，报价/付款/发货/签收/取消/退款/实物退回/后补发票）、含附件备份容器 `SLBK2001`（兼容旧 `.shoplist`）。
- **自动入账默认关**：影子评估标签展示在核对页；仅手动开启 `receiptAutoPost` 且全项通过才对 `current` 模式票据自动入账。
- **M4（统计周期预测/偏好/旅行/比价）未开发**（现有 `suggestedNames` 只是手工“用完”反馈减后续同名购买，不是预测）；**M5（时间/地理围栏通知）未开发**（无 UserNotifications/CoreLocation 代码和权限）。
- **手机当前状态**：已用同一 Bundle ID `com.pengfeiliu.shoplist.dev2026`（Team `GS7W3VL28V`）把 **0.3 (4)** 覆盖安装到 `Pengfei_iPhone`（iPhone Air，iOS 27.3）并启动验证，旧数据（9 待购、1 历史）只读核对完好。免费个人签 7 天，当前描述文件到 **2027-01-02**。
- **已验证 vs 未验证**：`swift test` **42/42** 通过；真机覆盖安装与旧库兼容已验证。**交接时在线视觉模型真实账号上传 0 次实测（之后用户已用 Astra 验证质量，量化验收未测）**；30×3 语票据集与召回率/准确率指标未测；Siri 真机路由与锁屏、相机权限拒绝、VoiceOver/大字体未手测。

## 3. 架构铁律与高频踩坑点

- **存储是“单行 Snapshot + Book 值快照 + CAS”**，不是多张关系表：`SchemaV1.Snapshot.bytes` 存 `32B SHA-256 + JSON(Book)`（`version == 1`，≤ 32 MiB），所有写经 `Model.transact` 或 `Storage.commit(_:replacing:)`。
  - 新增持久化字段**必须可选或提供解码默认值**，保持 `SchemaV1` / `version == 1` 可直接读旧库；不要随手加非可选字段导致 0.2 数据解码失败。
  - `Book.validate()` 很严：进入 `Purchase.lines` 的每个 `Item` 都必须有**全局唯一非 nil 的 `check` UUID**；同 `revision` 的行必须与 `items` 里该 `id` 的 `unit`/`name` 一致；`items` 的 `revision` 不能重复；票据 `purchaseID` 与 `Purchase.receiptID`/`evidenceIDs` 双向引用必须闭合。
  - `Book.visible` 按 `received[item.revision]` 扣减；`Book.save(item)` 会刷新 `revision`（手改新 revision 不应被旧票据覆盖）。确认票据只扣 `visible`，**不会把临时购买加回 `items` 待购清单**。
  - `Model.transact(remember: false)` 一旦产生实际变更会把单步 `undo` 置为 `nil`。
- **`ShopList/Core/` 必须保持跨平台纯 Swift**：SwiftPM target `ShopCore` 路径就是 `ShopList/Core` 且**无 `exclude`**，目录下每个 `.swift` 都在 macOS 上随 `swift test` 编译。严禁在 `Core/` 引 `UIKit` / `SwiftUI` / `Vision` / `PDFKit` / `VisionKit` / `FoundationModels` / `PhotosUI`（这些只能放 `ShopList/Receipt/` 或根目录 iOS 文件）。
- **Xcode 工程自动同步文件**：使用 `PBXFileSystemSynchronizedRootGroup`，在 `ShopList/` 下新建 `.swift` 文件会自动加入 App target，不需要手改 `project.pbxproj` 文件列表。工程包含 App target 与隔离的 `ShopListUITests` target；Core SwiftPM 与模拟器 UI 回归分别执行。
- **默认模型供应商代码里是 `.apple`**（`UserDefaults["provider"]` 未设置时），不是在线模型——排查“为什么票据没发给视觉模型”时先查这个和 `chatGPT.model` / Keychain endpoint 配置。
- **金额与数量**：金额一律 `Int64` 最小货币单位（`Money.minor` 严格解析，超小数位返回 nil 不四舍五入），禁止 Double 累加；包装规格（`packageAmount`/`packageUnit`）不等于购买数量（`quantity`/`unit`）；优惠汇总与 `couponDetail` 明细通过 `duplicateDiscountIDs` 去重只扣一次；会员奖励/余额与 `payment`/`change` 不是商品。
- **模型安全契约**：`RemoteReceipt` 工具只有 `submitReceipt`，`additionalProperties: false` 且自定义 `Decodable` 拒绝白名单外字段；`page` 必须在当前块白名单内；发给模型的在线请求里**不能混入本机 `localText`（OCR/PDF 文本）**。不要把金额校验放宽去迁就模型幻觉。
- **本地化是经典 `.strings`（不是 `.xcstrings`）**：`zh-Hans` / `en` / `fr` 各三个文件（`Localizable.strings`、`InfoPlist.strings`、`AppShortcuts.strings`）。新增 UI 文案键必须三语同步添加，`L()` 找不到键会直接显示 key。`category` slug（`dairy`/`produce`/`pantry` 等）本身也是 `Localizable.strings` 的键。
- **Build 4 的接线问题（Build 5 已处理 1–4，详见 `docs/Handoff.md` 的最新收尾记录）**：
  1. `ReceiptCenterView.processBundles` **先调模型上传解析，后查硬重复**（重复 PDF 会白花 token）；
  2. 备份页 `backupIncludeAssets` 开关**没传进 `BackupArchive.encode`**（关闭开关目前仍会导出原件）；
  3. 备份页「清空」复用 `restoreArchive` 会写入残留的 `candidateAssets`，且**不删除磁盘上旧 `Receipts` 原件文件**；
  4. 票据中心默认 `mode = .current` 且 `mergeImages = true`，批量选图不手动切模式会合并成一张“本次购物”大票（v2 PRD 要求批量默认历史）。
- **`.gitignore` 陷阱**：仓库全局忽略 `*.json`、`*.pdf`、`*.store*`、`.workbuddy/`。测试夹具请写成 `Tests/*.swift` 里的 Swift 字符串常量，不要建 `.json` fixture（会被 Git 静默忽略）；私人票据和数据库绝不入库。

## 4. 必背构建与部署命令（沙箱环境专用参数）

外层自动化沙箱禁止子进程 `sandbox-exec`，不加下列参数会导致 `swift-plugin-server produced malformed response`（所有宏全挂，连原有代码也挂）。

```sh
# 1. 运行 Core 单元测试（Swift Testing，当前 42 项）
swift test --disable-sandbox

# 2. 无签名 iPhone 构建（独立 DerivedData，勿把 OBJROOT 指到 .build/intermediates 与 SwiftPM 混用）
env PATH="/usr/bin:/bin:/usr/sbin:/sbin" xcodebuild \
  -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/ShopListDeviceDD \
  CODE_SIGNING_ALLOWED=NO OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox" build

# 3. 真机签名构建与覆盖安装（手机 iOS 27.3 > Xcode SDK 26.2，xcodebuild 设备枚举认不到手机，
#    必须用 generic/platform=iOS 构建后交给 devicectl 安装；绝不卸载原 App！）
env PATH="/usr/bin:/bin:/usr/sbin:/sbin" xcodebuild \
  -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/shoplist-iphone-dd \
  OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox" build

export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
xcrun devicectl device install app --device "$DEVICE_ID" \
  /tmp/shoplist-iphone-dd/Build/Products/Debug-iphoneos/ShopList.app
xcrun devicectl device process launch --device "$DEVICE_ID" \
  com.pengfeiliu.shoplist.dev2026
```

## 5. 完成一个任务时的交付纪律

- 改 `Core/` → 必须跑 `swift test --disable-sandbox` 并补对应测试。
- 改 iOS UI / PDFKit / Vision / FoundationModels → 必须至少跑一次 iPhone SDK 无签名 `xcodebuild` 编译（仅 `swift test` 通过**证明不了 iOS App 能编译**）。
- 改了影响持久化或业务行为的 Swift 代码并需要真机验证 → 用上面的签名构建 + `devicectl` **覆盖安装**（不要卸载）到真机，并确认 `devicectl device info apps` 显示新版本、启动后进程存活。
- 新增 UI 文案 → 检查三语键集完全一致并跑 `plutil -lint ShopList/*.lproj/*.strings`。
- 如实区分“自动化已验证 / 真机已验证 / 模拟测试 / 未测”。未做的测试（如真实在线模型调用、30×3 语准确率）绝不能写成已通过。
- 若你的改动改变了架构、用户可见行为或里程碑状态，同步更新本文件、`docs/Handoff.md` 和对应 `docs/v2/*` 的实施记录段落（不要悄悄改掉历史设计稿原文让人分不清哪个是当前方案），并在 `.workbuddy/memory/` 当天日志追加简要进度（本机记忆，不入 Git）。

## 最新分支进展（Build 6 M4 候选）
M3 Build 5 已通过 47 项 Core 测试与双平台编译；签名构建已验证成功，真机待验收。M4 第一个纵向增量实现采购周期/偏好/旅行/在途抑制及历史价格页面，保留旧库兼容；详见 `docs/Handoff.md` §11。后续按 M4/M5/M6 顺序推进，只推 `m3-finalize`，不得未经授权合并 main。

Build 7 M4 增量包含 `ShoppingDecision.swift`、`BasketPlanner.swift` 与 `DecisionTests.swift`：门店节奏、整单报价、数量观察、在途分配。签名工作流新增 Core 预检。候选版状态以最新 CI 证据为准。

Build 8 M5 候选包含当地计划/可选提醒及常去门店，见 Handoff §12。Build 7 58 tests + signed iPhone artifact 已通过；Build 8 需 Core + 编译 + 签名继续验核。真正的通知权限、区域触发及延时仅在真机验证。

Build 9 M6 候选：OfflineEntry 三语离线语法、显式单项输入、Siri 降级、UnitConvert 统一、三语合成回归、迁移/大量数据及模拟器启动烟测、隐私页。Build 8 确认 63 项测试、签名 iPhone 构建成功。ReleaseAcceptance.md 记录真机待测，不得宣称已全面发布或无需个人签续期。

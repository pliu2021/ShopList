# ShopList · AI 购物清单 / AI Shopping List / Liste de courses IA

![iOS](https://img.shields.io/badge/iOS-26.0%2B-black) ![Swift](https://img.shields.io/badge/Swift-6-orange) ![Models](https://img.shields.io/badge/Models-ChatGPT%20%7C%20Custom%20API%20%7C%20On--device-blue) ![License](https://img.shields.io/badge/license-MIT-green)

**语言 / Language / Langue：** [简体中文](#zh) · [English](#en) · [Français](#fr)

### Release candidate / 发布候选 / Version candidate
| M3–M6 · 0.6 (Build 12) | Evidence / 证据 |
| --- | --- |
| 70 Core tests; 90 trilingual cases; 30 synthetic text-layer receipts | [Signed CI](https://github.com/pliu2021/ShopList/actions/runs/52043282834) |
| Signed .ipa and .app.zip (Personal Team; profile expires 2027-01-02 15:52 Paris) | [Artifact](https://github.com/pliu2021/ShopList/actions/runs/52043282834/artifacts/17949760490) |
| Simulator build, install, launch, local storage/offline/backup smoke | [Simulator evidence](https://github.com/pliu2021/ShopList/actions/runs/52043282998/artifacts/17949915027) |
| XCUITest runner compiled and actual UI flow started; timed out after keyboard input, no full-flow pass claimed | [UI run and evidence](https://github.com/pliu2021/ShopList/actions/runs/52043282998) |
| Physical iPhone acceptance, test scope and installation | [Release acceptance / 验收清单](docs/ReleaseAcceptance.md) |

Use the same Bundle ID and signing team for existing installations; never uninstall to update. Signing is for the registered test device only, not public App Store distribution.


---

<a id="zh"></a>

> 当前分支：**0.6 (Build 12)，M3–M6 发布候选**。核心、签名真机包以及实际 iPhone 模拟器烟测已通过；真机完整验收尚未完成。详见 [发布验收与部署](docs/ReleaseAcceptance.md)。


## 简体中文

**ShopList 是一款由在线大模型驱动的三语 iPhone 购物清单应用（简体中文 / English / Français）。** 用语音或键盘随手说一句话，由你选择的在线模型理解意图、生成清单变更，确认后一键写入。

**不依赖 Apple Intelligence，国行 iPhone 也能完整使用 AI 功能。** 只要配置好 ChatGPT 账户授权或自定义 API Key，无论设备是否支持 Apple 端侧模型，都能获得完整的自然语言购物助手体验。Apple 端侧模型（Foundation Models）仅作为可选模型来源之一保留。

### ✨ 核心亮点

- **在线模型优先，不受国行设备限制**：语义理解在云端大模型完成，天然绕开国行 iPhone 不支持 Apple Intelligence 本地模型的问题。模型理解自然语言、数量、单位和商店语境，应用负责确定性的权限校验与数据落库。
- **两种灵活的 ChatGPT / 在线模型接入方式**：
  - **ChatGPT 账户授权登录（Continue with ChatGPT）**：在系统浏览器中登录授权符合资格的 ChatGPT 账户，自动拉取该账户可用的模型列表供你选择，使用套餐额度运行，**无需手动申请或粘贴 API Key**。走 OpenAI Responses 流式接口（`store: false`），支持令牌自动刷新。
  - **自定义 API（自带 API Key）**：完整支持 **Chat Completions** 与 **Responses** 两种协议及 **Function Calling（工具调用）**。可以直接填写 OpenAI 官方 API（如 `https://api.openai.com/v1` + API Key + 模型 ID）使用 ChatGPT API，也可以接入任何兼容上述协议与工具调用的第三方或自建模型服务。内置「测试连接与工具调用」，保存前即可验证连通性与工具调用能力。
- **语音 + 键盘双输入，覆盖中 / 英 / 法三语**：
  - 支持普通话、英语、法语输入，识别后的文字可在发送前编辑修改。
  - 语音转文字使用 iOS 系统听写能力（`SpeechAnalyzer` / `SFSpeechRecognizer` 本机听写），**不依赖 Apple Intelligence 大模型**；只要系统已安装对应语言的本地听写资源即可使用。转写文本随后交给你配置的在线模型理解（使用键盘输入则无需语音识别资源）。
- **先预览、后写入，安全可控**：模型通过工具提交批量变更（新增、改量、勾选/取消勾选、移除、报告用完/充足），**必须经你在预览界面确认后才写入数据库**。预览后若清单已被修改，会拒绝过期的提交。历史、付款、清空、导出等敏感操作完全不向模型开放。
- **Siri 与快捷指令**：内置 5 个 App Intents（添加商品、朗读清单、库存反馈、查看补货建议、打开应用）与三语触发短语。接入在线模型后，Siri 也能调用同样的云端理解能力。写入类指令需要系统认证并确认预览。
- **购物与结账体验**：按商店筛选清单、点商品入篮、向右拖动底部购物车无票结账；支持部分购买、在采购历史中更正实购量（剩余量自动回到待购清单）和本次运行内的单步撤销。
- **小票 / PDF 直读模型解析与本机对账（M3）**：首页底部新增票据入口，支持多页文档相机扫描、相册多图、PDF / 图片文件多选与粘贴文本。**使用 ChatGPT 或自定义 API 时，选好票据后直接把照片或本机渲染的 PDF 页面图像交给当前视觉模型解析，导入前不做弹窗提示或二次确认**（请勿用于不愿上传的票据）。模型返回商店、票号、日期、币种、应付总额、票面件数与逐行明细；本机同步提取 PDF 文本层 / 本机 Vision OCR **仅在本地交叉核对金额**（这些本地文字不放进模型请求）。核对页支持原件缩放对照、逐行编辑/增删/拆分/合并/排除、对账差额提示、草稿退出自动保存，以及一键撤销整笔入账。
- **防重、补扫与多语商品别名**：金额以最小货币单位整数精确计算与对账，即时优惠汇总与 `BONS DE REDUCTION` 明细自动去重只扣一次，会员奖励/余额与银行卡凭条不作为商品；包装规格（如 1L）与购买数量分开。文件 SHA-256 与商店+票号精确防重（重复导入直接关联原交易，不改金额与库存），语义指纹疑似重复需显式勾选确认；可将补扫关联到已有无票采购（保留原采购与明细 ID、只更新差额、不覆盖后续手动改量）。内置商店特定别名 → 全局已确认别名 → 50 个常见商品概念三语词法词典的匹配链，燕麦奶/牛奶、无糖/含糖等变体不盲并；未知商品身份可正常入历史，后关联不增加支出。
- **网购订单、在途与含附件备份（M3 基础闭环）**：「网购订单」支持手动或粘贴文字录入（不抓网页、不自动下单）：报价不占需求，付款只建一笔采购，发货只记进度，签收/取消按包裹或事件编号幂等去重，实时算出已收、在途与仍可买；退款只减钱款，实物退回只记实物事件；后补发票直接关联原交易 `evidenceIDs` 不重复计费；首页展示在途概览。采购历史支持币种、实付净额、币种筛选与本月分币种净支出汇总（未知金额单独计数、不按零计）。备份默认导出包含票据原件的完整归档（魔数版本头、总长度、整体与逐附件 SHA-256、文件名白名单与引用一致性校验），仍可读取旧版 `.shoplist` 备份（可关闭「包含原件」导出仅结构化数据的轻量备份）。
- **智能补货、偏好和采购决策（M4）**：按有效购买日推导可解释周期，合并同日记录、扣除旅行暂停；支持实测余量、推迟、忽略、手动周期、偏好门店、在途覆盖。只有足够一致的可比样本和明确实测库存才估算耗尽时间；不虚构物理库存。按店节奏、历史单位价与手工报价整单比较（包装/运费/币种/到货）均在本机运行，不查询实时价格。
- **采购计划与提醒（M5）**：保存常去门店、定时或到店一次性通知、旅行暂停、权限拒绝降级与取消。通知不含商品名或坐标；真实地理围栏触发及延时需在 iPhone 验证。
- **三语离线输入（M6）**：无需在线模型即可解析明确商品、数量与单位，批量输入及 Siri 降级，先预览后确认；保留单个名称输入模式。
- **本地存储与备份**：清单和采购历史保存在本机 SwiftData（单行快照 `Book`，快照上限 32 MiB；含附件归档容器上限 96 MiB），覆盖恢复前展示条目与票据数量并二次确认。

> **跨 Agent / 多工具交接**：当前进展、实际方案与早期设计文档的差异清单、未修接线缺陷与真机部署指南见 [`AGENTS.md`](AGENTS.md) 与 [`docs/Handoff.md`](docs/Handoff.md)。

### 🚀 快速上手

1. **环境要求**：iOS 26.0+，Xcode 26+，Swift 6。使用在线模型时，手机需能正常访问你所配置的模型服务商。
2. **下载与签名运行**：

   ```sh
   git clone https://github.com/pliu2021/ShopList.git
   cd ShopList
   open ShopList.xcodeproj
   ```

   在 target **ShopList → Signing & Capabilities** 中选择你自己的 **Team**，并将 **Bundle Identifier** 改为你的唯一标识（仓库内为开发配置，不能直接用于他人签名）。连接已开启「开发者模式」并信任的 iPhone 运行即可。
3. **首次使用：可选配置在线模型（离线输入无需设置）**：
   - 应用内模型来源默认为「Apple 端侧模型」，在未支持 Apple Intelligence 的设备上显示不可用。
   - 打开右上角「⋯」→「购物助手」→「模型来源」，选择 **ChatGPT**（按提示在浏览器完成授权并选择模型）或 **自定义 API**（选择 Chat Completions 或 Responses，填写 HTTPS 基础地址或完整接口地址、API Key 和模型 ID）。
   - 建议先点「测试连接与工具调用」（发送虚构的「两瓶水」请求，不读写本机清单，可能消耗少量额度），通过后点击右上角「保存」。保存后 App 和快捷指令共用该模型来源，请求失败时不会自动切换到其他服务。

> 自定义 API 地址说明：若填写以 `/v1` 结尾的基础地址，会自动追加 `/chat/completions` 或 `/responses`；也可直接粘贴与所选协议一致的完整接口地址。不会自动补 `/v1`。更换接口地址时需要重新填写 API Key（防止旧密钥泄露给新域名）。

### 🔒 隐私与安全

- **数据存在本机**：清单与采购记录保存在本机 SwiftData，无自建服务器、无账号体系、无广告与遥测。
- **凭据只进钥匙串**：API Key、OAuth 令牌均保存在 iOS 钥匙串（`ThisDeviceOnly`，不随 iCloud 同步、不写入购物备份）。更换设备需重新配置。退出 ChatGPT 会删除本机令牌并尝试撤销服务端会话。
- **数据外发边界（含 M3 票据上传规则）**：使用在线模型时，服务商会收到你提交的原文或语音转写文本。**清单读取权限（`readList`）默认关闭**——开启后模型也只能按页查询当前商品行（每页 20 条）。**在「票据与导入」中使用在线模型来源拍照、选相册图片或选 PDF 后，票据照片 / 渲染页面图像会立即直接发给所选模型解析，流程中不弹上传确认框**；本机交叉核对用的 OCR 文字不会放进该请求。录音、备注、采购历史与备份文件不会发送给模型。若来源选「Apple 端侧模型」（仅支持文字），会先在本机提取文字再交模型，图片不出本机。
- **网络安全加固**：自定义接口强制 HTTPS，禁止 URL 内嵌账号密码，拒绝自动重定向，使用无 Cookie/无缓存的临时会话，响应体上限 4 MiB。ChatGPT 登录使用 PKCE、nonce 与 JWKS 签名校验。本应用不读取桌面端 Codex 的登录凭据。
- **备份未加密**：导出的备份文件包含已撤销交易、备注以及（完整备份模式下）票据原件图像，本身未加密，请妥善保管。备份恢复为整体覆盖（先预览条目/票据数量再确认），暂不支持合并恢复。

### 🛠 命令行构建与测试

核心逻辑位于 `ShopList/Core`，同时作为本地 Swift Package（`Package.swift`）供 macOS 单元测试直接复用：

```sh
# 运行核心逻辑、票据/订单与在线协议测试（当前 70 个 Core 测试函数通过）
swift test --disable-sandbox

# 无签名构建 iPhone Debug 包（独立 DerivedData，避免与 SwiftPM 的 .build 缓存混用）
xcodebuild -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/ShopListDeviceDD \
  CODE_SIGNING_ALLOWED=NO build
```

无签名构建产物位于 `/tmp/ShopListDeviceDD/Build/Products/Debug-iphoneos/ShopList.app`。

> 嵌套沙箱环境说明：若外部环境禁止进程再调用 `sandbox-exec`（常见于自动化沙箱），`swift test` 需加 `--disable-sandbox`，`xcodebuild` 需额外加 `OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox"`。否则 Swift 编译器为宏插件创建的 `sandbox-exec` 子进程会失败，表现为所有 `@Observable` / `@Model` / `@Generable` 宏报 `swift-plugin-server produced malformed response`。

### 📱 真机覆盖安装（保留原数据）

前提：手机已用**相同 Bundle ID 与签名 Team** 安装过旧版（本仓库默认 `com.pengfeiliu.shoplist.dev2026` / Team `GS7W3VL28V`，他人 fork 请先在 Xcode 中改成自己的 Team 并先用 Xcode 跑通一次以生成描述文件）。**绝对不要先卸载旧 App**，直接覆盖安装：

```sh
# 1. 连接并信任 iPhone，查询设备标识（devicectl 列表中的 Identifier）
xcrun devicectl list devices

# 2. 签名构建（若 xcodebuild 因设备系统高于 Xcode SDK 而列不出设备，用 generic 目标构建再用 devicectl 安装）
xcodebuild -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/ShopListDeviceDD \
  OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox" build

# 3. 覆盖安装（不卸载，保留沙盒容器与数据）并启动
xcrun devicectl device install app --device <设备 Identifier> \
  /tmp/ShopListDeviceDD/Build/Products/Debug-iphoneos/ShopList.app
xcrun devicectl device process launch --device <设备 Identifier> com.pengfeiliu.shoplist.dev2026
```

免费个人团队（Personal Team）签发的描述文件 **7 天到期**。到期前用同一 Bundle ID 与 Team 重新构建并执行上面的覆盖安装命令即可续期且保留数据。

### 🗂 项目结构

```text
ShopList/                 iOS 应用源码（SwiftUI）
  Assistant.swift         模型编排与进程内工具（readList / editList）
  ProviderSettings.swift  模型来源、自定义 API 配置与连接测试
  ChatLogin.swift         ChatGPT 浏览器授权登录界面
  Core/Remote.swift       在线 API 协议实现（Chat Completions / Responses、流式与工具循环）
  Core/ChatAccount.swift  ChatGPT OAuth 令牌管理、刷新与模型列表拉取
  SpeechInput.swift       iOS 本机语音听写转文字
  Intents.swift           5 个 App Intents 与三语快捷指令
  Core/                   纯 Swift 核心：清单、CAS 快照存储、金额/单位、票据解析/对账、商品别名、订单履约、RemoteReceipt 多模态工具、附件备份、权限校验
  Receipt/                iOS 票据与订单适配与界面（PDFKit 渲染、Vision OCR、文档相机、QuickLook、核对页、订单详情、模型调度）
  *.lproj/                简体中文、English、Français 本地化资源
Tests/                    Swift Package 单元测试
docs/v2/                  v2 产品规格、技术架构与验收矩阵（中文）
```

### 📌 当前状态与已知限制

当前为 **0.6 (Build 12，M3–M6 发布候选)**。70 个 Core 测试函数已通过（含 90 条三语输入、30 张合成文本层票据、磁盘往返和大量数据），iPhone 签名及模拟器烟测已通过；设备性能、真实视觉模型量化、Siri、相机、权限及区域通知须真机验收。

已在本机完成的验证：
- `swift test --disable-sandbox`：**42/42 通过**（Xcode 26.3 / Swift 6.2.4，macOS 15 Intel）。
- 本机样张 PDF 双路径实测：PDF 文本层+坐标、渲染成图后 Vision OCR 两条本机路径均得到 11 件商品、票面 11 件一致、优惠只扣一次且应付对平（合成夹具之外的版面规则验证）。
- 构建与真机安装：iPhone SDK 与模拟器 SDK Debug 构建均 **0 错误 0 警告**；已在连接的 **iPhone Air（iOS 27.3）** 上用同一 Bundle ID / Team 通过 `devicectl` 直接覆盖安装并启动成功；只读导出沙盒数据库验证 0.2 原有清单与历史完整加载并通过校验（模拟器因本机 iOS 26.3 模拟器镜像首次迁移失败未作为验收依据，按用户决定直接以真机验收）。

补充说明：工程代码里 `Provider.current` 在未手动设置时的默认值是 `apple`（Apple 端侧模型）；若要票据直接由在线视觉模型看图解析，请先进入菜单「购物助手」（模型来源设置）选择 **ChatGPT** 或 **自定义 API**（支持图片输入的模型）。代码层面的其他已知接线遗漏见 [`docs/Handoff.md`](docs/Handoff.md) §5。

仍需真机或真实服务商进一步验证 / 尚未实现的范围：
- **在线视觉模型实账联通与抽取准确率**：多模态请求/流式响应已由模拟协议测试覆盖，但未用真实 ChatGPT 额度或第三方 API Key 发起真实上传；不同模型的视觉能力与工具调用格式差异需在「票据与导入」里实测（模型不支持图片时会显示错误并给本地离线结果）。
- **真机交互手测**：相机权限允许/拒绝分支、多页文档相机扫描实物、拍照模糊/倾斜长票、QuickLook 手势缩放、VoiceOver/大字体、锁屏保护下读取原件需在你的 iPhone 上手测。
- **未做的自动化能力**：Joybuy 真实订单版式尚未做专门自动解析（用订单页的「手动新建 / 粘贴订单文字」录入）；自动入账默认只做影子评估并展示资格标签，需在票据设置里手动开启且只作用于全部核对通过的本次购物票据；M4/M5 已实现；不等于实时价格抓取或真机地域触发已验证。单次 PDF 上限 40 页 / 40 MB、单批图片 30 张，超限明确报错不截断尾页。

📖 相关文档（中文）：[v2 产品规格](docs/v2/PRD.md) · [技术架构](docs/v2/Architecture.md) · [验收矩阵](docs/v2/Acceptance.md) · [原始 PRD v1.0](iPhone_Shopping_Assistant_PRD.md)

---

<a id="en"></a>

> Current branch: **0.6 (Build 12), M3–M6 release candidate**. Core tests, signed iPhone build and simulator smoke have passed; full physical-device acceptance is pending. See [release acceptance and deployment](docs/ReleaseAcceptance.md).


## English

**ShopList is a trilingual AI shopping list for iPhone (简体中文 / English / Français) powered by online LLMs.** Type a sentence or dictate it by voice, let your chosen online model understand what you mean and propose list changes, then confirm to apply.

**No Apple Intelligence required — works out of the box on mainland China iPhones.** Because semantic understanding runs on ChatGPT or any OpenAI-compatible online API, full AI features work even on devices that cannot use Apple's on-device Foundation Models. Apple Intelligence remains available strictly as an optional model provider.

### ✨ Highlights

- **Online-model first, not gated by Apple Intelligence**: Natural-language intent, quantities, units, and store context are handled by cloud models, while the app enforces deterministic permission checks and persistence. Ideal for iPhones without Apple Intelligence (including mainland China models).
- **Two flexible ways to connect ChatGPT and other online models**:
  - **ChatGPT account sign-in (Continue with ChatGPT)**: Authorize an eligible ChatGPT account in the system browser. ShopList automatically fetches your available models and uses your plan's quota — **no API key to create or paste**. Uses the OpenAI Responses streaming API (`store: false`) with automatic token refresh.
  - **Custom API (Bring your own API key)**: Full support for both **Chat Completions** and **Responses** protocols with **function/tool calling**. Point it directly at the official OpenAI API (`https://api.openai.com/v1` + your API key + model ID) to use the ChatGPT API, or use any third-party / self-hosted endpoint compatible with those APIs and tool calling. The built-in **Test connection and tools** button verifies connectivity and tool calls before you save.
- **Voice and keyboard input in three languages**:
  - Supports Mandarin, English, and French, with editable transcriptions before sending.
  - Speech-to-text uses iOS on-device dictation (`SpeechAnalyzer` / `SFSpeechRecognizer`), **independent of Apple Intelligence LLMs**, as long as the on-device dictation asset for that language is installed. The resulting text is then sent to your configured online model (typing requires no speech assets).
- **Preview before write, strict permissions**: The model proposes batches of changes via tools (add, set quantity, check/uncheck, remove, report empty/plenty). **Nothing is written to the database until you review and confirm the preview.** If the list changed while you were reviewing, stale plans are rejected. Payment, history, clear-all, and export are never exposed to the model.
- **Siri & Shortcuts**: Five App Intents (add items, read list, report inventory, restock suggestions, open app) with trilingual trigger phrases — all benefiting from your configured online model. Write intents require authentication and confirmation.
- **In-store shopping & checkout**: Filter by store, tap items into the basket, drag the bottom cart to check out without a receipt. Partial purchases and later quantity corrections in history return unpurchased remainders to your to-buy list. Single-step undo is available within the current session.
- **Direct model vision parsing for receipts & PDFs, with on-device cross-check (M3)**: A new receipt button sits at the bottom of Home. Use the multi-page document camera, multi-select Photos, pick PDF/image files, or paste text. **With ChatGPT or a custom API, page images (photos or locally rendered PDF pages) go straight to your selected vision model right when you import — no pre-upload alert or confirmation dialog** (do not use online sources for receipts you do not want uploaded). The model returns store, reference, date, currency, payable total, item count and structured lines. The app simultaneously extracts PDF text / local Vision OCR **only on-device to cross-check line amounts** (that OCR text is never placed in the model request). The review screen offers zoomable original preview, per-line edit/add/split/merge/exclude, reconciliation differences, automatic draft persistence across restarts, and one-tap undo after posting.
- **Dedup, receipt supplementation & trilingual aliases**: Exact minor-unit integer money math reconciles every receipt; immediate-discount summaries and `BONS DE REDUCTION` coupon details are deduplicated so discounts apply once, and loyalty rewards/balances and card slips never become items. Package size (1 L) stays separate from purchased quantity. Exact SHA-256 and store+reference duplicates link to the original purchase idempotently; semantic fingerprints require explicit confirmation. Receipts can supplement an existing receiptless purchase while keeping original IDs, applying only deltas, and preserving later manual edits. Matching follows store-verified alias → global verified alias → 50-concept trilingual lexicon; oat vs dairy milk and sugar-free variants are not blindly merged. Unknown product identities still post to history with their amounts and can be linked later without adding spend.
- **Online orders, in-transit visibility & attachment backups (M3 baseline)**: **Online orders** are entered manually or from pasted text (no scraping, no auto-ordering). Quotes never reserve demand; payment creates a single purchase; shipments track progress only; deliveries and cancellations deduplicate by package/event key and compute received, in-transit and still-to-buy quantities. Refunds adjust money only, physical returns record physical events only, and later invoices attach to the existing transaction via `evidenceIDs` without double-counting spend. The home screen shows in-transit orders. History supports currency, net amounts, currency filtering and monthly net spend per currency (unknown amounts counted separately, never as zero). Backups default to a full archive with receipt originals (versioned magic header, length checks, whole-file and per-asset SHA-256, filename allowlist and reference integrity checks), with continued support for legacy `.shoplist` files. The include-originals switch also supports metadata-only backups.
- **Restock insights and shopping decisions (M4)**: Explainable cycles from verified purchase dates, same-day deduplication and travel pauses. Measured quantity feedback, snooze, ignore, manual cycles, preferred stores, transit coverage. Depletion estimates require measured stock and consistent comparable observations. Store cadence, historical unit prices and a manually quoted basket comparison consider packaging, shipping, currencies and delivery; no live-price claims.
- **Shopping plans and reminders (M5)**: Saved stores, one-shot time/arrival notifications, travel pause, cancellation and authorization fallback. Generic notification content; physical geofence delivery still needs iPhone verification.
- **Trilingual offline entry (M6)**: Explicit names, quantities and units, batch entries and Siri fallback without a model; preview then confirm. Literal single-item mode remains available.
- **Local storage & backup**: Lists and history live in on-device SwiftData (single `Book` snapshot capped at 32 MiB; attachment archive container capped at 96 MiB). Backups are unencrypted, with item/receipt-count preview and confirmation before overwrite.

> **Cross-agent / multi-tool handoff**: Current progress, as-built vs design-doc divergences, known wiring gaps and device deployment runbook live in [`AGENTS.md`](AGENTS.md) and [`docs/Handoff.md`](docs/Handoff.md) (in Chinese).

### 🚀 Getting Started

1. **Requirements**: iOS 26.0+, Xcode 26+, Swift 6. Online models require network access from your phone to your chosen provider.
2. **Build & run on device**:

   ```sh
   git clone https://github.com/pliu2021/ShopList.git
   cd ShopList
   open ShopList.xcodeproj
   ```

   In **ShopList target → Signing & Capabilities**, select your own **Team** and change **Bundle Identifier** to a unique value you can register (the repo ships with development settings). Run on a trusted iPhone with Developer Mode enabled.
3. **First launch — optionally choose an online model (offline entry needs no setup)**:
   - The model source defaults to **Apple on-device model**, which reports unavailable on devices without Apple Intelligence.
   - Open `⋯` (top right) → **Shopping assistant** → **Provider**, and pick **ChatGPT** (authorize in browser and choose a model) or **Custom API** (choose Chat Completions or Responses, enter the HTTPS base/endpoint URL, API key, and model ID).
   - Tap **Test connection and tools** (sends a fictional "two bottles of water" request without touching your real list; may use a small amount of quota), then tap **Save**. The app and Shortcuts share this source and never silently fall back to another provider on failure.

> Custom API URL rules: a base URL such as `https://api.openai.com/v1` automatically gets `/chat/completions` or `/responses` appended; you may also paste the full endpoint URL matching the selected protocol. `/v1` is never added automatically. Changing the URL requires re-entering the API key so credentials are never leaked to a new host.

### 🔒 Privacy & Security

- **Local-first data**: Lists and purchases stay in local SwiftData. No developer-run backend, no accounts, no ads, no telemetry.
- **Keychain-only credentials**: API keys and OAuth tokens are stored in the iOS Keychain (`ThisDeviceOnly` — never synced via iCloud and never included in shopping backups). Reconfigure on a new device. Signing out of ChatGPT removes local tokens and attempts server-side revocation.
- **Data sharing boundaries (including M3 receipt uploads)**: Online providers receive the text you submit or your voice **transcript**. **List read access (`readList`) is off by default** — when enabled, it only reads paginated list rows (20 per page). **When importing in Receipts & import with an online model source, your receipt photos / rendered PDF pages are sent immediately and directly to that model to be parsed, with no upload confirmation prompt in the flow.** Local OCR text used for cross-checking is not included in that request. Audio, notes, purchase history and backups are not sent to the model. With **Apple on-device** selected (text-only), text is extracted locally first and images never leave the device.
- **Hardened networking**: HTTPS-only endpoints, credentials forbidden in URLs, redirects blocked, ephemeral sessions without cookies or caching, 4 MiB response cap. ChatGPT OAuth uses PKCE, nonce, and JWKS signature verification. The app never reads desktop Codex credentials.
- **Unencrypted backups**: Exported backups contain voided transactions, notes and (in full-backup mode) receipt original images and are not encrypted — keep them somewhere safe. Restore overwrites local data after showing item and receipt counts (no merge restore yet).

### 🛠 Command-Line Build & Test

Core logic in `ShopList/Core` is also exposed as a local Swift Package (`Package.swift`) so tests run directly on macOS:

```sh
# Run core, receipt/order & online protocol tests (70 Core test functions, all passing)
swift test --disable-sandbox

# Build unsigned iPhone Debug app (isolated DerivedData, separate from SwiftPM's .build)
xcodebuild -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/ShopListDeviceDD \
  CODE_SIGNING_ALLOWED=NO build
```

Output: `/tmp/ShopListDeviceDD/Build/Products/Debug-iphoneos/ShopList.app`.

> Nested-sandbox environments: if an outer sandbox blocks child `sandbox-exec` calls (common in automation harnesses), pass `--disable-sandbox` to `swift test` and `OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox"` to `xcodebuild`. Otherwise the compiler's macro-plugin `sandbox-exec` fails to launch and every `@Observable` / `@Model` / `@Generable` macro fails with `swift-plugin-server produced malformed response`.

### 📱 Overwrite-install on a physical iPhone (keeps data)

Prerequisite: the phone already has an older build signed with the **same Bundle ID and Team** (repo default `com.pengfeiliu.shoplist.dev2026` / Team `GS7W3VL28V`; forks must set their own Team in Xcode and run once from Xcode to create a provisioning profile). **Never uninstall the old app first** — overwrite directly:

```sh
# 1. Connect & trust the iPhone; find its Identifier in devicectl output
xcrun devicectl list devices

# 2. Signed build (if the device OS is newer than Xcode's SDK so xcodebuild omits it, use generic + devicectl)
xcodebuild -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/ShopListDeviceDD \
  OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox" build

# 3. Overwrite-install (no uninstall, sandbox container preserved) and launch
xcrun devicectl device install app --device <Device Identifier> \
  /tmp/ShopListDeviceDD/Build/Products/Debug-iphoneos/ShopList.app
xcrun devicectl device process launch --device <Device Identifier> com.pengfeiliu.shoplist.dev2026
```

Personal Team profiles expire after **7 days**. Rebuild and run the same overwrite-install command before expiry to renew without losing data.

### 🗂 Project Structure

```text
ShopList/                 iOS app source (SwiftUI)
  Assistant.swift         Model orchestration & in-process tools (readList / editList)
  ProviderSettings.swift  Model source UI, custom API config & connection test
  ChatLogin.swift         ChatGPT browser sign-in UI
  Core/Remote.swift       Online API protocols (Chat Completions / Responses, streaming, tool loop)
  Core/ChatAccount.swift  ChatGPT OAuth tokens, refresh & model catalog
  SpeechInput.swift       iOS on-device speech transcription
  Intents.swift           5 App Intents & trilingual App Shortcuts
  Core/                   Pure Swift core: list, CAS snapshot storage, money/units, receipt parser/reconciliation, aliases, order fulfillment, multimodal receipt tools, backup archive, permissions
  Receipt/                iOS receipt/order adapters & UI (PDFKit rendering, Vision OCR, document scanner, QuickLook, review UI, order screens, model runner)
  *.lproj/                Simplified Chinese, English, and French localizations
Tests/                    Swift Package unit tests
docs/v2/                  v2 PRD, architecture & acceptance matrix (in Chinese)
```

### 📌 Status & Known Limitations

Current version: **0.6 (Build 12 — M3–M6 release candidate)**. 70 Core test functions pass, including 90 trilingual input cases, 30 synthetic text-layer receipts and migration/large-fixture round trips. Signed iPhone build and simulator smoke pass. Actual-device performance, quantitative vision recognition, Siri, camera, authorization and region delivery remain device acceptance items.

Verified locally in this round:
- `swift test --disable-sandbox`: **42/42 passing** (Xcode 26.3 / Swift 6.2.4, macOS 15 Intel).
- Local sample PDF on both local paths: PDF text layer + bounds and rendered-page Vision OCR both yielded exactly 11 items, matching printed item count, discount applied once, and balanced payable.
- Build & physical install: both iOS device and simulator Debug builds succeeded with **0 errors, 0 warnings**. Overwrite-installed and launched on a connected **iPhone Air (iOS 27.3)** with the same Bundle ID / Team via `devicectl`; a read-only pull of the app container database confirmed existing 0.2 list and history data loaded and validated intact. (The host's iOS 26.3 simulator image failed first-boot data migration, so per user decision acceptance ran directly on the physical phone.)

Additional note: in code, `Provider.current` defaults to `apple` (Apple on-device model) until changed. To have an online vision model read receipt images directly, first choose **ChatGPT** or **Custom API** (a vision-capable model ID) in **Assistant / model settings**. See [`docs/Handoff.md`](docs/Handoff.md) §5 for other known wiring gaps.

Still requiring on-device or live-provider verification / not yet implemented:
- **Live vision-model connectivity & extraction quality**: Multimodal request/response shapes are covered by mocked protocol tests, but no real ChatGPT quota or third-party API key was used for live uploads. Vision capability and tool-calling support vary by model — test with a non-sensitive sample receipt in **Receipts & import** (if the model rejects images, an error notice is shown alongside a local offline parse you can review).
- **Hands-on device checks**: Camera permission allow/deny paths, multi-page physical scanning, blurry/tilted/long paper receipts, QuickLook pinch zoom, VoiceOver / large text, and lock-screen data protection need manual testing on your iPhone.
- **Not automated / not built yet**: Joybuy-specific automatic layout parsing is not claimed (use manual or paste-text order entry). Auto-post runs in shadow evaluation by default; enabling it in receipt settings only auto-posts current-trip receipts passing every check. M4/M5 are implemented; live price scraping and physical region-trigger testing are not claimed. Per-import limits (40 pages / 40 MB per PDF, 30 images) fail explicitly rather than truncating tail pages.

📖 Design docs (in Chinese): [v2 PRD](docs/v2/PRD.md) · [Architecture](docs/v2/Architecture.md) · [Acceptance Matrix](docs/v2/Acceptance.md) · [Original PRD v1.0](iPhone_Shopping_Assistant_PRD.md)

---

<a id="fr"></a>

> Branche actuelle : **0.6 (Build 12), version candidate M3–M6**. Tests Core, build iPhone signé et test de lancement sur simulateur validés ; recette complète sur iPhone réel à effectuer. Voir [recette et déploiement](docs/ReleaseAcceptance.md).


## Français

**ShopList est une liste de courses intelligente et trilingue pour iPhone (简体中文 / English / Français), propulsée par des modèles de langage en ligne.** Dictez ou tapez une phrase : le modèle en ligne de votre choix comprend votre intention et propose des modifications à la liste, que vous validez ensuite.

**Sans Apple Intelligence : fonctionne pleinement sur les iPhone vendus en Chine continentale.** L'analyse sémantique reposant sur ChatGPT ou toute API en ligne compatible OpenAI, toutes les fonctions d'IA marchent même sur les appareils dépourvus de Foundation Models. Le modèle local d'Apple reste proposé uniquement comme source optionnelle.

### ✨ Points forts

- **Priorité aux modèles en ligne, indépendance face à Apple Intelligence** : l'intention, les quantités, les unités et le contexte du magasin sont interprétés par des modèles cloud, tandis que l'application applique des règles de validation et de persistance déterministes. Idéal pour les iPhone sans Apple Intelligence (y compris les modèles de Chine continentale).
- **Deux façons souples de connecter ChatGPT et d'autres modèles en ligne** :
  - **Connexion par compte ChatGPT (Continue with ChatGPT)** : autorisez un compte ChatGPT éligible dans le navigateur système. ShopList récupère automatiquement les modèles disponibles sur votre compte et utilise le quota de votre abonnement — **aucune clé API à créer ni à copier**. Utilise l'API OpenAI Responses en streaming (`store: false`) avec renouvellement automatique du jeton.
  - **API personnalisée (votre propre clé API)** : prise en charge complète des protocoles **Chat Completions** et **Responses**, ainsi que du **Function Calling (appel d'outils)**. Indiquez directement l'API officielle OpenAI (`https://api.openai.com/v1` + votre clé API + l'identifiant du modèle) pour utiliser l'API ChatGPT, ou tout service tiers / auto-hébergé compatible avec ces API et les outils. Un bouton **Tester la connexion et les outils** vérifie la connexion et l'appel d'outils avant l'enregistrement.
- **Saisie vocale et clavier en trois langues** :
  - Chinois mandarin, anglais et français pris en charge, avec possibilité de corriger la transcription avant l'envoi.
  - La reconnaissance vocale utilise la dictée locale d'iOS (`SpeechAnalyzer` / `SFSpeechRecognizer`), **indépendante des grands modèles Apple Intelligence**, dès lors que les ressources de dictée locale de la langue sont installées. Le texte transcrit est ensuite envoyé à votre modèle en ligne (la saisie au clavier ne nécessite aucune ressource vocale).
- **Aperçu avant écriture, permissions strictes** : le modèle propose des lots de modifications via des outils (ajouter, modifier la quantité, cocher/décocher, retirer, signaler épuisé / suffisant). **Rien n'est écrit en base de données sans votre confirmation sur l'aperçu.** Si la liste a changé entre-temps, la requête obsolète est refusée. Le paiement, l'historique, la réinitialisation et l'export ne sont jamais accessibles au modèle.
- **Siri et Raccourcis** : cinq App Intents (ajouter des articles, lire la liste, signaler le stock, suggestions de réapprovisionnement, ouvrir l'app) avec des phrases de déclenchement trilingues — le tout profitant de votre modèle en ligne configuré. Les intentions d'écriture exigent une authentification et une confirmation.
- **Courses et caisse simplifiées** : filtrez par magasin, touchez un article pour le mettre au panier, faites glisser le panier en bas pour valider l'achat sans ticket. Les achats partiels et la correction ultérieure des quantités dans l'historique remettent automatiquement le solde non acheté sur la liste à faire. Annulation en un geste pendant la session en cours.
- **Lecture directe par modèle des tickets et PDF, avec contre-vérification locale (M3)** : nouveau bouton de ticket en bas de l’accueil. Caméra de documents multipage, sélection multiple dans Photos, fichiers PDF/images ou texte collé. **Avec ChatGPT ou une API personnalisée, les images (photos ou pages PDF rendues sur l’appareil) partent directement vers votre modèle de vision dès l’import, sans alerte ni confirmation avant envoi** (n’utilisez pas le mode en ligne pour des tickets que vous ne souhaitez pas envoyer). Le modèle renvoie magasin, n° de ticket, date, devise, total à payer, nombre d’articles et lignes structurées. Le texte PDF / l’OCR local Vision est extrait en parallèle **uniquement sur l’appareil pour recouper les montants** (jamais joint à la requête du modèle). L’écran de vérification offre aperçu zoomable de l’original, édition/ajout/scission/fusion/exclusion par ligne, écart de rapprochement, sauvegarde automatique des brouillons et annulation en un geste.
- **Anti-doublons, complément de ticket et alias trilingues** : montants exacts en unités monétaires mineures ; la remise immédiate et le détail `BONS DE REDUCTION` ne sont déduits qu’une fois ; cagnote et reçus bancaires ne deviennent jamais des produits ; conditionnement (1 L) séparé de la quantité achetée. Doublons exacts (SHA-256 ou magasin+n°) rattachés à l’achat d’origine sans changer le montant ; empreintes sémantiques à confirmer explicitement. Un ticket peut compléter un achat sans ticket existant en conservant ses identifiants et les modifications manuelles ultérieures. Correspondance par alias magasin → alias global confirmé → lexique trilingue de 50 concepts ; lait d’avoine/lait ou sans sucre non fusionnés à tort. Une ligne au produit inconnu entre en historique sans montant inventé et peut être rattachée plus tard sans dépense supplémentaire.
- **Commandes en ligne, suivi en transit et sauvegardes avec originaux (base M3)** : les commandes se saisissent à la main ou par texte collé (aucun scraping, aucune commande auto). Un devis ne réserve rien ; le paiement crée une seule dépense ; l’expédition ne fait que suivre ; réceptions et annulations sont dédupliquées par colis/événement pour calculer reçu, en transit et reste à acheter. Remboursement = argent uniquement ; retour physique = événement physique uniquement ; une facture reçue après coup se rattache à la transaction existante sans doubler la dépense. L’accueil affiche les commandes en transit. L’historique gère devises, montants nets, filtre par devise et dépenses nettes mensuelles par devise (montants inconnus comptés à part). Sauvegarde complète avec originaux par défaut (en-tête versionné, tailles contrôlées, SHA-256 global et par fichier, noms de fichiers en liste blanche, références vérifiées), rétrocompatibilité `.shoplist` conservée ; le réglage permet aussi une sauvegarde sans originaux.
- **Conseils et décisions d’achat (M4)** : cycles explicables selon les achats confirmés, dates regroupées et pauses voyage ; quantité mesurée, report, préférences, couverture en transit. Estimation de l’épuisement seulement avec stock mesuré et cycles comparables cohérents. Rythme par magasin, prix unitaires historiques et comparaison des offres saisies (paquets, livraison, devises, délais), sans prétendre fournir des prix en direct.
- **Plans et rappels (M5)** : magasins enregistrés, notifications horaires ou à l’arrivée, pause voyage, annulation et alternatives sans autorisation. Notification générique ; géorepérage à vérifier sur iPhone réel.
- **Saisie hors ligne trilingue (M6)** : articles, quantités et unités explicites, saisie multiple et Siri de secours sans modèle ; aperçu avant validation. Saisie littérale disponible.
- **Stockage local et sauvegardes** : listes et historiques conservés dans SwiftData sur l'appareil (instantané `Book` limité à 32 Mio ; archive avec pièces jointes limitée à 96 Mio). Sauvegardes non chiffrées avec aperçu des nombres d'éléments et confirmation avant écrasement.

> **Passation entre agents / outils** : progression actuelle, écarts entre spécifications initiales et code réel, défauts de câblage connus et déploiement sur iPhone sont documentés dans [`AGENTS.md`](AGENTS.md) et [`docs/Handoff.md`](docs/Handoff.md).

### 🚀 Démarrage rapide

1. **Prérequis** : iOS 26.0+, Xcode 26+, Swift 6. Les modèles en ligne nécessitent que votre iPhone puisse joindre le fournisseur choisi.
2. **Compiler et lancer sur iPhone** :

   ```sh
   git clone https://github.com/pliu2021/ShopList.git
   cd ShopList
   open ShopList.xcodeproj
   ```

   Dans **cible ShopList → Signing & Capabilities**, sélectionnez votre propre **Team** et remplacez le **Bundle Identifier** par un identifiant unique à vous (le projet contient une configuration de développement). Exécutez sur un iPhone de confiance avec le mode Développeur activé.
3. **Premier lancement — modèle en ligne facultatif (saisie hors ligne sans configuration)** :
   - Par défaut, la source de modèle est le **modèle local Apple**, indiqué comme indisponible sur les appareils sans Apple Intelligence.
   - Ouvrez « ⋯ » (en haut à droite) → **Assistant de courses** → **Fournisseur**, puis choisissez **ChatGPT** (autorisez dans le navigateur et sélectionnez un modèle) ou **API personnalisée** (choisissez Chat Completions ou Responses, saisissez l'URL HTTPS de base ou complète, la clé API et l'identifiant du modèle).
   - Touchez **Tester la connexion et les outils** (envoie une demande fictive de « deux bouteilles d'eau » sans lire ni modifier votre liste ; peut consommer un petit quota), puis **Enregistrer**. L'app et les Raccourcis utilisent cette même source, sans bascule automatique vers un autre service en cas d'échec.

> Adresses d'API personnalisées : une adresse de base comme `https://api.openai.com/v1` voit automatiquement `/chat/completions` ou `/responses` ajouté ; vous pouvez aussi coller l'URL complète correspondant au protocole choisi. `/v1` n'est jamais ajouté automatiquement. Tout changement d'URL impose de ressaisir la clé API afin de ne jamais envoyer un ancien secret à un nouveau domaine.

### 🔒 Confidentialité et sécurité

- **Données locales** : listes et achats restent dans SwiftData sur l'appareil. Aucun serveur dédié à l'app, aucun compte à créer, aucune publicité ni télémétrie.
- **Secrets dans le trousseau** : clés API et jetons OAuth sont stockés dans le Trousseau iOS (`ThisDeviceOnly` — jamais synchronisés via iCloud ni inclus dans les sauvegardes de courses). Reconfiguration nécessaire sur un nouvel appareil. La déconnexion de ChatGPT supprime les jetons locaux et tente leur révocation côté serveur.
- **Limites de partage (dont envoi des tickets en M3)** : le fournisseur en ligne reçoit le texte saisi ou la **transcription** de votre voix. **La lecture de la liste (`readList`) est désactivée par défaut** — une fois activée, elle ne lit que 20 lignes par page. **Dans Tickets et import, avec une source de modèle en ligne, la prise de photo, les images choisies ou les PDF sont immédiatement envoyés en pages images au modèle choisi pour analyse, sans fenêtre de confirmation avant envoi.** Le texte OCR local de recoupement n’est pas joint à cette requête. Ni audio, ni notes, ni historique d’achats, ni sauvegardes ne sont envoyés au modèle. Avec **Apple local** (modèle textuel uniquement), le texte est extrait sur l’iPhone et les images ne quittent jamais l’appareil.
- **Réseau renforcé** : HTTPS obligatoire, identifiants interdits dans les URL, redirections refusées, sessions éphémères sans cookies ni cache, réponses limitées à 4 MiB. OAuth ChatGPT avec PKCE, nonce et vérification de signature JWKS. L'app ne lit jamais les identifiants Codex de bureau.
- **Sauvegardes non chiffrées** : les sauvegardes exportées contiennent transactions annulées, notes et (en mode complet) les images originales des tickets, sans chiffrement — conservez-les en lieu sûr. La restauration écrase l’intégralité après aperçu des nombres d’articles et de tickets (pas de fusion).

### 🛠 Compilation et tests en ligne de commande

La logique métier de `ShopList/Core` est également exposée comme paquet Swift local (`Package.swift`) afin d'exécuter les tests directement sous macOS :

```sh
# Lancer les tests unitaires (logique métier, tickets, commandes — 70 fonctions de test Core validées)
swift test --disable-sandbox

# Compiler l'app iPhone Debug sans signature (DerivedData dédié, séparé du .build de SwiftPM)
xcodebuild -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/ShopListDeviceDD \
  CODE_SIGNING_ALLOWED=NO build
```

Produit généré : `/tmp/ShopListDeviceDD/Build/Products/Debug-iphoneos/ShopList.app`.

> Environnements à bac à sable imbriqué : si un bac à sable externe interdit les appels `sandbox-exec` enfants, ajoutez `--disable-sandbox` à `swift test` et `OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox"` à `xcodebuild`. Sinon le `sandbox-exec` des plugins de macros échoue et toutes les macros `@Observable` / `@Model` / `@Generable` échouent avec `swift-plugin-server produced malformed response`.

### 📱 Installation par-dessus sur iPhone réel (données conservées)

Prérequis : l’iPhone possède déjà une version installée avec le **même Bundle ID et la même Team** (dépôt par défaut `com.pengfeiliu.shoplist.dev2026` / Team `GS7W3VL28V` ; pour un fork, choisissez votre Team dans Xcode et lancez une fois depuis Xcode pour créer le profil de provisionnement). **Ne désinstallez jamais l’ancienne app** — installez directement par-dessus :

```sh
# 1. Connectez et faites confiance à l’iPhone ; relevez l’Identifier dans devicectl
xcrun devicectl list devices

# 2. Compilation signée (si l’OS de l’appareil dépasse le SDK de Xcode et n’apparaît pas dans -destination)
xcodebuild -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/ShopListDeviceDD \
  OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox" build

# 3. Installation par-dessus (sans désinstallation, conteneur de données conservé) et lancement
xcrun devicectl device install app --device <Identifier de l’appareil> \
  /tmp/ShopListDeviceDD/Build/Products/Debug-iphoneos/ShopList.app
xcrun devicectl device process launch --device <Identifier de l’appareil> com.pengfeiliu.shoplist.dev2026
```

Les profils « Personal Team » expirent au bout de **7 jours**. Relancez la compilation et la même commande d’installation par-dessus avant expiration pour renouveler sans perdre vos données.

### 🗂 Structure du projet

```text
ShopList/                 Code source iOS (SwiftUI)
  Assistant.swift         Orchestration du modèle et outils internes (readList / editList)
  ProviderSettings.swift  Interface des sources de modèle, config API et test de connexion
  ChatLogin.swift         Interface de connexion ChatGPT via navigateur
  Core/Remote.swift       Protocoles d'API en ligne (Chat Completions / Responses, streaming, outils)
  Core/ChatAccount.swift  Jetons OAuth ChatGPT, renouvellement et catalogue de modèles
  SpeechInput.swift       Transcription vocale locale d'iOS
  Intents.swift           5 App Intents et Raccourcis trilingues
  Core/                   Cœur pur Swift : liste, stockage instantané CAS, montants/unités, analyse et rapprochement de tickets, alias, commandes, outils multimodaux, sauvegarde d’archive, permissions
  Receipt/                Adaptateurs et écrans iOS tickets/commandes (rendu PDFKit, OCR Vision, caméra de documents, QuickLook, vérification, détail commande, orchestration modèle)
  *.lproj/                Ressources en chinois simplifié, anglais et français
Tests/                    Tests unitaires du paquet Swift
docs/v2/                  PRD v2, architecture et matrice d'acceptation (en chinois)
```

### 📌 État du projet et limites connues

Version actuelle : **0.6 (Build 12 — version candidate M3–M6)**. 70 fonctions de test Core passent, dont 90 saisies trilingues, 30 tickets synthétiques textuels et tests de réouverture/migration à grande échelle. Build iPhone signé et test de lancement sur simulateur validés. Mesures sur iPhone réel, reconnaissance visuelle quantitative, Siri, caméra, autorisations et notifications de lieu restent à vérifier.

Vérifié localement dans cette itération :
- `swift test --disable-sandbox` : **42/42 verts** (Xcode 26.3 / Swift 6.2.4, macOS 15 Intel).
- Échantillon PDF local testé par deux chemins : couche texte PDF + positions et OCR Vision après rendu aboutissent tous deux à 11 articles, nombre imprimé concordant, remise déduite une seule fois et total équilibré.
- Compilation et installation réelle : compilations Debug iOS appareil et simulateur **0 erreur, 0 avertissement**. Installation par-dessus et lancement réussis sur un **iPhone Air (iOS 27.3)** connecté avec le même Bundle ID / Team via `devicectl` ; lecture seule du conteneur confirmant le chargement intact des données 0.2 (liste et historique). (L’image de simulateur iOS 26.3 de l’hôte a échoué à sa première migration de données ; conformément à la décision de l’utilisateur, la validation a été faite directement sur l’iPhone réel.)

Précision : dans le code, `Provider.current` vaut `apple` (modèle local Apple) tant qu’aucune source n’a été choisie. Pour que les tickets soient lus directement en image par un modèle en ligne, choisissez d’abord **ChatGPT** ou **API personnalisée** (modèle compatible vision) dans les réglages de l’assistant. Autres défauts de câblage connus : voir [`docs/Handoff.md`](docs/Handoff.md) §5.

Encore à vérifier ou non implémenté :
- **Connexion réelle des modèles de vision et taux d’exactitude** : les formats de requêtes/réponses sont testés en simulation, mais aucun appel réel n’a été facturé sur un compte ChatGPT ou une clé tierce. Capacités vision et outils varient selon les modèles — testez dans **Tickets et import** (si le modèle refuse les images, une notice explique l’échec et propose le résultat de l’analyse locale hors ligne à vérifier).
- **Tests manuels sur iPhone** : autorisations caméra acceptées/refusées, scan multipage de vrais tickets, photos floues/inclinées/longues, zoom QuickLook, VoiceOver / grandes polices et protection de fichiers sur écran verrouillé.
- **Non automatisé / non développé** : pas d’analyseur spécifique automatique des mises en page Joybuy (saisie manuelle ou texte collé dans Commandes). La validation automatique reste en évaluation « mode ombre » par défaut (activable dans les réglages des tickets, uniquement pour les tickets « courses en cours » qui passent tous les contrôles). M4/M5 sont implémentés ; pas de prix en direct ni de validation du géorepérage sur iPhone réel. Limites par lot (40 pages / 40 Mo par PDF, 30 images) signalées explicitement sans tronquer les pages finales.

📖 Documentation de conception (en chinois) : [PRD v2](docs/v2/PRD.md) · [Architecture](docs/v2/Architecture.md) · [Matrice d'acceptation](docs/v2/Acceptance.md) · [PRD v1.0 original](iPhone_Shopping_Assistant_PRD.md)

---

## License / 许可证 / Licence

[MIT License](LICENSE) © 2026 pliu2021

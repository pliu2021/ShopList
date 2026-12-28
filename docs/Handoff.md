# ShopList 跨 Agent 交接文档（当前进展 · 实际方案 vs 设计文档）

> **最后更新**：2026-12-27（GMT+1）
> **对应版本**：`MARKETING_VERSION = 0.8`，`CURRENT_PROJECT_VERSION = 21`（独立候选；云端验证待 CI；用户提出新增平行库存板块）
> **Git 状态更新**：用户授权在 `m3-finalize` 独立分支继续 M3–M6，未合并 main。接手后检查实际 Git 状态，不要 `git checkout --` / `git reset --hard`。
> **最新证据与真机验收**：[ReleaseAcceptance.md](ReleaseAcceptance.md)。下方过往 Build 4–11 的历史段落和未实现项保留用于追溯，若与 Build 22 当前代码/最新发布记录冲突以后者为准。
> **本文用途**：给任何接手本仓库的 agent（Codex / Claude Code / WorkBuddy / 人类开发者）提供**以代码实测为准**的现状基线，防止被早期“纯离线、多表 SwiftData、OCR+规则为主”的设计稿带偏。
> 根目录 `AGENTS.md` 是快速入口规则，本文是完整细节。两者均受 Git 跟踪；`.workbuddy/memory/` 被 `.gitignore` 忽略，只对本机当前工作区有效。

---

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

## 历史：0.7 Build 13 极简 UI 候选（2026-12-27）

用户确认已下载安装 Build 12 并验证通过；本轮仅重构交互与视图，不更改 ShopCore、模型、收据数据格式及个人签名标识。独立分支 `m3-finalize` 继续开发，main 未合并，已通过的 Build 12 保留在提交 `30e0224` 及原签名产物。

- 首页使用 plain List，名称及数量采用动态字体 `.title2`；无分类小标题/展开组/建议及订单区块。保留采购排序、勾选、滑动结账、商店筛选；长按或侧滑编辑；订单与建议仍从右上菜单访问。
- 首页票据按钮直接打开原生 VisionKit 扫描入口；顶部仅一个「导入」菜单切换系统相册或文件（PDF/图片），扫描页退出后再打开其他 picker，统一走既有解析路径。无相机/权限拒绝时回到可选相册/文件的票据中心。历史/批量、手工粘贴、原件与入账设置继续由菜单的票据中心提供。
- 首页语音或键盘使用同一底部约半屏 `.regularMaterial` 模糊层，背景清单保留可见但不可误操作。语音仅绘制实时文字和停止/提交控制，不生成 TextEditor、不弹键盘、不显示已选语言名；语言可在小地球菜单切换。键盘才构建及聚焦 TextEditor；处理结果仍先预览再确认。
- 手动验收：真机观察相机扫描、相册和 PDF 入口，拒绝权限后备用来源，录音开始/结束/取消/切换至键盘，键盘前后浮层位置与文字，长按/滑动编辑及所有原有入口。Simulator 无相机或实录音，不代替真机。
- 版本号 0.7 (13)，自动化编译与测试结果待 CI；不额外请求真实在线视觉模型。

## M3 收尾记录（0.3 build 5，候选分支）

本节优先于下方历史 Build 4 的接线缺陷描述。用户确认 GPT-6.3 Astra 的线上视觉识别质量，不发起额外在线验证；未宣称 30×3 量化基准通过。保留既定的导入即上传决策、Apple/自定义/ChatGPT 模型选择、自动入账默认关闭。

- 本地原件内容哈希与可选原始输入哈希在任何模型调用前匹配草稿/已入账票据；多图原始页顺序哈希不受合成 PDF 元数据影响。历史版本缺少新字段仍可解码。跨格式/重拍仍需依靠票号与语义防重。
- 独立批量多图/多文件默认历史、默认不合并，多图合并及当前购物需明确选择；单票正文/多页扫描不变。独立图片一张失败不影响其余；相册上限统一 30，PDF 40 页。与历史批量模式有关的文字三语同步。
- 轻量备份开关实际控制附件读取/归档，保留结构化明细。超过附件数上限的完整备份拒绝导出而非生成不可恢复的文件。
- 恢复将附件改用新内部文件名先暂存，旧文件不覆盖；数据库提交失败清理本次暂存文件；成功后清孤儿并清除 undo。清空独立路径不再引用旧预览附件，优先提交空 Book 再清受管原件；保留模型账号和偏好。清理失败显示错误，不隐瞒。
- 复识别复用统一模型/本地路径，Apple 不再走无效的在线 API；仅在用户确认替换草稿后执行，保留原件标识，并禁止覆盖识别期间的新修改。保留模型失败时的本地降级提示。此确认针对覆盖手动编辑，并非恢复上传确认弹窗。
- 5 项新增 Core 回归测试：源哈希/旧库、批量默认策略、轻量备份及恢复准备、附件上限、恢复失败回滚。GitHub Actions 用 Xcode 27 运行 Core 测试与无签名真机/ARM64 模拟器编译；实际结果见该分支 CI。Build 5 尚未在个人 iPhone 覆盖安装；仍需用下面清单做真机验收。

### Build 5 真机验收（不重新评估在线视觉模型质量）

1. 同一 Bundle ID/Team 覆盖安装 0.3 (5)，先备份旧数据库，启动后确认既有清单、历史、模型账号仍在。禁止卸载。
2. 用无敏感信息的合成票据（或已导入的本地样本）重复导入，确认直接打开旧草稿/凭据，不再次请求模型；多张独立历史票默认分票且不核销当前清单。单次连续多页扫描仍是一票。
3. 导出轻量归档，确认原件省略、采购记录仍在；完整归档包含原件。用合成测试数据验证恢复前预览、覆盖、单独删原件和清空；不在真实个人库执行破坏性清空。
4. 在草稿内手改金额后点复识别，取消则保留手改；确认后替换，处理中手改不会被迟到结果覆盖。可选 Apple 端侧来源验证无强制在线 API 的路径，模型不可用须明确降级。
5. 检查中/英/法界面、相册和文件入口、相机拒绝、简短报错、订单付款/签收/退款；自动入账仍默认关闭。真实用户模型质量不需要本轮重复测试。

---

## 目录

1. [30 秒速览与文档优先级](#1-30-秒速览与文档优先级)
2. [实际架构 as-built（与代码一一对应）](#2-实际架构-as-built与代码一一对应)
3. [设计文档 vs 实际采用方案（核心差异表）](#3-设计文档-vs-实际采用方案核心差异表)
4. [M3 内部实现与业务不变量](#4-m3-内部实现与业务不变量)
5. [已核实的接线缺陷与坑（本次未改代码，按优先级修）](#5-已核实的接线缺陷与坑本次未改代码按优先级修)
6. [设置项、钥匙串与系统入口速查](#6-设置项钥匙串与系统入口速查)
7. [构建、测试、沙箱排障与真机部署](#7-构建测试沙箱排障与真机部署)
8. [验证证据：测过什么、没测什么](#8-验证证据测过什么没测什么)
9. [下一步路线建议（M4 / M5 / M6 与前置依赖）](#9-下一步路线建议m4--m5--m6-与前置依赖)
10. [安全、隐私与 Git 红线](#10-安全隐私与-git-红线)

---

## 1. 30 秒速览与文档优先级

### 当前完成度

- **M0 / M1（清单基础）已完成并已在真机使用**：单张长期清单、自定义分类与排序、商店筛选、数量/单位/备注、购物篮（勾选）与无票结账、部分实购与余量回到待购、历史记录与实购量更正、撤销（`voided`）、本次会话单步 undo、纯文本选择分享。
- **M2（Siri / 输入 / AI）已落地，但路线与早期 PRD 不同**：`AppIntents` 5 个 Intent + 三语触发短语、App 内文字/语音听写输入、`ListPlan` 预览后写入。**AI 走多模型供应商架构**（Apple 端侧 Foundation Models / 自定义 OpenAI 兼容 API / ChatGPT 账号 OAuth），不是纯本地规则优先。Siri/快捷指令真机路由与锁屏未实测。
- **M3（小票与历史，扩展含订单基础）代码已完成**：
  - 四路票据导入：VisionKit 多页文档相机、PhotosPicker 多图、文件多选 PDF/图片、粘贴文本；外加 QuickLook 原件缩放预览。
  - **在线视觉模型直接读取照片 / PDF 渲染页图像**（用户拍板的主路径），导入即上传、**无上传前提示或确认弹窗**；本机 PDF 文本层 / Vision OCR 只做本地金额交叉核对（`crossChecked`）。
  - 本地确定性规则解析 `ReceiptParser` 作为显式离线兜底、模型失败兜底和本机交叉核对底稿。已在本地一份 E.Leclerc 样张 PDF 上两条本机路径都验证通过（11 件、优惠只扣一次、应付对平）。
  - 对账与分型（商品/优惠/税/押金/运费/退款/小计/应付/支付/找零/会员权益/其他）、优惠多重集去重（即时优惠汇总与 `BONS DE REDUCTION` 明细不双扣）、包装规格与购买数量分离、三级防重、无票后补扫（supplement）、商店/全局别名与 50 概念三语词法。
  - 采购历史多币种、净额、退款只扣一次、本月分币种汇总与未知金额单独计数。
  - 网购订单基础闭环（手动或粘贴录入，报价/付款/发货/签收/取消/退款/实物退回/后补发票，在途与仍可买计算）。
  - 含附件备份容器 `SLBK2001`（兼容旧 `.shoplist` 纯 Book 快照备份）。
- **M4（周期预测/偏好/旅行暂停/比价）未开发**；**M5（时间通知/地理围栏到店提醒）未开发**；M6 部分做了（备份恢复、消费汇总、部分迁移兼容），但完整迁移链、XCUITest、无障碍与性能基准未做。
- **自动入账默认关闭**：按 `docs/v2/Acceptance.md` 的“先影子评估”要求，核对页显示影子资格标签；设置里手动打开 `receiptAutoPost` 后，仅对全部检查通过的“本次购物”票据自动入账。

### 发生冲突时的阅读优先级（重要）

从大到小：

1. **用户在对话中的最新明确指示**（目前最新三条：① 直接用模型解析照片/PDF 内容；② 上传前不需要提示和确认；③ 直接覆盖安装到真机，不用模拟器）。
2. **仓库当前源码**（代码是唯一最终实现事实）。
3. `README.md`（0.3 功能与隐私口径）+ **本文 `docs/Handoff.md`** + `AGENTS.md`。
4. `docs/v2/Architecture.md` **§6** 与 `docs/v2/Acceptance.md` **§5**（2026-12-27 补写的实施记录，与代码一致）。
5. `docs/v2/PRD.md`（v2 产品愿景：其中“完全离线”已被推翻；“自动入账”“批量默认历史”仅部分实现）与 `docs/v2/Architecture.md` §1–5、`docs/v2/Acceptance.md` §1–4（建工程前的方案与验收目标，含大量未达成的验收门槛）。
6. `iPhone_Shopping_Assistant_PRD.md`（v1.0 原始规格，§7 的周期预测算法和 §10–11 的测试矩阵对 M4/M5 仍有规格参考价值，其余技术选型描述大量过时）。

---

## 2. 实际架构 as-built（与代码一一对应）

### 2.1 工程与目录结构

```text
ShopList.xcodeproj/          单 App target（无独立 XCTest/XCUITest target）
                             使用 PBXFileSystemSynchronizedRootGroup：
                             往 ShopList/ 下任何子目录放新 .swift 文件会自动编进 App，无需改 pbxproj
Package.swift                SwiftPM 包 ShopCore（swift-tools 6.0，零第三方依赖，platforms macOS 15 / iOS 26）
                             target ShopCore 路径 = ShopList/Core（无 exclude，整个目录都在 macOS 编译！）
                             testTarget ShopCoreTests 路径 = Tests（用 Swift Testing 的 @Test/#expect）
ShopList/
  Core/                      纯跨平台业务与协议层（只引 Foundation/CryptoKit/Security/SwiftData）
                             严禁 import UIKit / SwiftUI / Vision / PDFKit / VisionKit / FoundationModels / PhotosUI！
                             否则 macOS 上 swift test 直接挂。
  Receipt/                   M3 iOS 专属适配与 UI（PDFKit 渲染、Vision OCR、VisionKit 相机、QuickLook、
                             SwiftUI 核对页/订单页、FoundationModels 端侧票据工具）
  *.swift                    0.1/0.2 的 App 入口、清单页、表单、助手、语音、设置、Intent、分享、备份 UI
  *.lproj/                   三种语言（zh-Hans / en / fr），每种 3 个 .strings 文件：
                             Localizable.strings、InfoPlist.strings、AppShortcuts.strings
                             注意：是经典 .strings + NSLocalizedString，不是 .xcstrings String Catalog！
Tests/                       全部在 macOS 通过 SwiftPM 运行（不在模拟器跑）
```

### 2.2 存储：不是多张表，而是“单行 Snapshot + 整个 Book 值快照 + CAS”

这是最容易被旧设计文档误导的一点：

- SwiftData 只有一张表 `SchemaV1.Snapshot`（`@Model final class Snapshot { var bytes: Data }`），位于 `Library/Application Support/ShopList.store`。`SchemaMigrationPlan` 只有 `SchemaV1`、迁移 `stages` 为空。
- `Storage`（`@MainActor`，`ShopList/Core/Storage.swift`）：
  - `load()` 取唯一一行（多于 1 行抛 `corrupt`），调 `Book.read(bytes)`。
  - `commit(_ value: Book, replacing expected: Book)` 先 `value.export()`，再把数据库里当前值读出来解码并比较 `== expected`，不等则抛 `ListError.stale`（乐观锁 CAS），相等才覆写 `record.bytes` 并 `context.save()`（`autosaveEnabled = false`）。
- `Book.export()`（`ShopList/Core/List.swift`）格式：**32 字节 SHA-256(JSON) 前缀 + JSON**。`Book.limit = 32 MiB`（注意含 32B 前缀，上限判断用 `data.count <= limit - 32`）。`Book.version` 必须 `== 1`。
- M3 新增的 `Book.receipts`、`Book.aliases`、`Book.orders` 以及 `Purchase` 的 `currency / totalMinor / refundMinor / receiptID / evidenceIDs / source` **全部是可选字段**，因此 0.2 的旧快照和旧备份无需迁移即可解码，`SchemaV1` 与 `version = 1` 保持不变（已在用户真机 0.2 沙盒库实测验证）。
- 性能代价要心里有数：**每次写入都是全量 JSON 编码 + SHA-256 + 再读一次数据库全量 JSON 解码并 `Equatable` 比较**。百级商品毫无压力，万行历史/几百张票据时每次保存草稿都会做全库序列化（核对页编辑是否每次都触发落库见 §4.2）。

### 2.3 写入入口与 `Model`

`Model.shared`（`@MainActor @Observable`，`ShopList/Home.swift`）持有 `book`（`private(set)`）和派生 `rows = book.visible`、`undo: Book?`（仅内存，重启即无）：

- `try model.transact(remember:_:)`：抛错型。流程：`var next = book` → `try change(&next)` → 若 `next == book` 直接返回（不改 undo）→ `try db.commit(next, replacing: book)` → `undo = remember ? book : nil` → `book = next`。
  - **坑**：任何产生实际变更的 `remember: false` 写入（比如票据草稿自动保存 `saveReceiptDraft`、`editReceiptDraft`）都会把 `undo` 清成 `nil`。
- `model.update(remember:_:) -> Bool`：包一层 `do/catch`，失败时置 `model.failed = true` 并返回 `false`（界面弹通用 error alert）。票据/订单代码为了显示精确错误（如对不平、疑似重复）统一用 `try model.transact` + 局部 `notice`/`errorText`，不要退回 `update` 把具体错误吞掉。

### 2.4 `Item` / `revision` / `check` / `Purchase` 核心不变量（改动前必读）

`Book.validate()` 很严格，以下约束一旦违反，整个 `commit` 或 `export` 都会抛 `corrupt` 导致事务失败：

- `Item.id` 是商品身份，`Item.revision` 是“某一次需求修订”（`Book.save(item)` 每次都会生成新 `revision`）。**`items` 内所有 `revision` 必须唯一**；`history` 行通过 `revision` 归属到某个清单需求（`owners[line.revision, default: line.id] == line.id`）。
- `Item.check: UUID?` 是**购物篮令牌**，不是 Bool：
  - 在购物篮中 `check != nil`，其值必须在所有 `items[i].check` 和**全部历史行 `line.check`** 中全局唯一（`Book.validate()` 用 `checks.insert(check).inserted` 检查！）。
  - 因为 `Purchase.lines` 的元素类型就是 `Item`，**任何进入 `Purchase.lines` 的行都必须有非 nil 且全局唯一的 `check`**，且 `quantity` 要么空要么 `line.unit` 与该 `id` 对应的原 item unit 相同（同 revision 时校验 `item.unit == line.unit`、`item.name == line.name`）。
- `Book.visible`（首页待买来源）按 `revision` 汇总：把非 `voided` 的 `history` 各行 `quantity.amount` 累加到 `received[line.revision]`，再从 `items` 扣 `target - total`：
  - 没有任何采购行引用该 `revision` → 原样显示。
  - 有采购行引用 → `target = item.quantity.amount` 且 `target > total` 才显示剩余量，否则隐藏。
  - **边界**：如果原待购项 `quantity` 为空（未知数量），一旦有一笔同 `revision` 的采购行进入历史，`target` 为 nil → 该项直接从 `visible` 消失（没有“未知目标量的部分实购余量”概念）。
- 无票结账 `Book.checkout(purchase)`：校验每行 `id` 在 `items` 中存在、`check` 与 `line.check` 匹配、`revision` 匹配、`unit` 相同，然后清掉这些 `items[i].check = nil` 并把 `purchase` 加入 `history`。幂等：`history` 已有同 `purchase.id` 直接 return。
- 历史修改 `Book.correct(purchase)`：**行数必须不变**、每行除 `quantity` 外必须与旧行完全相同（含 `check`/`revision`/`name`/`unit`）；允许改 `date`、`zone`、`store`、`currency`、`totalMinor`（M3 修复了原先改日期/商店被误拒的问题）；不允许改 `receiptID`/`evidenceIDs`/`source`；若净额（`totalMinor - refundMinor`）为负 `validFinancials` 为 false。
- 删除已确认采购：UI 不做物理删除，`TransactionForm` 通过二次确认把 `original.voided = true`（软撤销，不计入 `visible` 扣减和支出汇总，但仍在备份中保留）。
- 清单分享 `Sharing`（`Forms.swift`）：手动勾选若干行后生成纯文本 `item.summary`（**只有名称、数量、单位**，不含分类/备注/价格/商店）。

---

## 3. 设计文档 vs 实际采用方案（核心差异表）

这是本文最重要的章节。接手任何模块前先看对应行，不要照搬 `PRD.md` 的假设写代码。

| 主题 | 设计文档怎么说 | 实际采用方案（代码现状） | 原因 / 决策来源与后果 |
|---|---|---|---|
| **联网与模型路线** | v1 §1.2/§6.1、v2 §2（F18）：完全离线、第三方网络请求为零、Apple AI 优先、本地规则兜底 | **多供应商模型架构**：`Provider` 有 `.apple`（端侧 Foundation Models）、`.custom`（OpenAI 兼容接口，地址与 Key 存 Keychain）、`.chatGPT`（ChatGPT 账号 OAuth + 订阅流式接口）。自然语言与票据都走 `Provider.current` | 0.2 阶段用户明确转向在线模型优先（见提交 `86a5348` README），M3 延续。`docs/v2` 里的“完全离线”已作废；飞行模式可用的是清单、手动/无票结账、本地票据规则解析与查看历史 |
| **默认模型供应商** | README 定位“在线模型优先” | `Provider.current` 在未设置 `UserDefaults["provider"]` 时回退为 **`.apple`**（`Profiles.swift`） | 代码事实。新装用户如果没在「购物助手」里选 ChatGPT / 自定义 API，票据不会发给在线视觉模型，而是走 Apple 文本路径或本地规则兜底。用户真机上当前选的是哪个 provider 未读取验证，自测前让用户在设置页确认 |
| **清单自然语言输入** | PRD v1 §2.1/§6.4：普通输入不依赖网络/模型，模型不可用时规则识别分隔符、数量、单位 | `QuickEntry` 默认非 `manual` 模式把整段文字交给 `ShoppingAssistant.plan` → 预览页 → 点「保存」才写入。`manual` 兜底只构造 `Item(name: name.clean, store: store)`（**整句当名称，不拆数量单位**，如“2升牛奶”会成为一个名叫“2升牛奶”的商品） | 0.2 实现选择 LLM 理解一切 + 预览后写入。项目里**没有离线购物语句规则分词器**。若 M4 要加强离线输入，需要新写纯 Swift 解析器并在 `QuickEntry` 非 AI 分支调用 |
| **Siri / 快捷指令锁屏执行** | v1 §2.2 / v2 §5：锁屏可执行非破坏性添加、查询，锁定敏感操作 | `Intents.swift` 所有非跳转 Intent 均设 `authenticationPolicy = .requiresAuthentication`；`AddShoppingItems`、`ReportInventory` 必须先有可用模型（`ShoppingAssistant.available`）且每次 `requestConfirmation` 预览确认 | M2 保守实现（防误写、锁屏保护）。`ReportInventory`（v1 标 M4）提前做了，但只是追加 `StockEvent`，不改 `items` |
| **补货建议来源** | v1 §7 / v2 §2 F07：稳健中位周期、置信度、可解释预测 | `GetPurchaseSuggestions` 与首页逻辑基于 `Book.suggestedNames`：最近手工反馈过“用完（`StockEvent.empty == true`）”、且之后没有同名（按 `name.key` 字符串相等）非撤销采购的商品 | M2 占位级反馈逻辑，**没有任何周期统计**。M4 要新建预测引擎 |
| **票据解析主路径** | v1 §2.4：Vision OCR → 布局还原 → 规则提金额 → AI 补简称/分类，金额必须源自 OCR；v2：完全离线 | **在线视觉模型直接看图像**：PDF 在本机渲染成 2400px JPEG 页面图，照片归一压缩成 2400px JPEG，连同 `submitReceipt` 工具 schema 发给在线模型；模型直接输出逐行金额、规格、数量、优惠/税/支付分型、商店、票号、日期、币种 | 用户在 2026-12-26/27 明确指示“直接用模型解析照片/pdf内容”。本地 `ReceiptParser`（读 PDF 文本层/Vision OCR）退为兜底和**本地交叉核对** |
| **上传前确认** | v1 §2.4：“传递给 AI 前尽量过滤无关敏感行”；初始实现计划也曾设计上传前确认 | **导入即上传，零确认弹窗、零事前提示开关拦截**。选好照片/扫完/选完 PDF 立即发模型。界面只在导入区 footer 与 `privacyCloud` 静态说明里写明行为 | 用户明确指示“上传前不需要提示和确认”。注意：页面图像发给模型时**未做像素级裁剪/打码**，只是本机 `ReceiptPrivacy.redact` 处理落盘的 `rawText` 和 Apple 文本路径的文字。用户已被 README 告知勿导入不愿上传的票据 |
| **本机 OCR 的角色** | PRD：OCR 文本是给模型看的输入 | `ReceiptVisionPage.localText`（PDF 文本层按 `PDFSelection` 坐标还原行 / 稀疏时 Vision `RecognizeTextRequest` OCR）**绝不放进在线 HTTP 请求**（`VisionReceiptTests` 有断言）。只用来：① 对模型行金额做 `crossCheck` 写 `line.crossChecked`；② Apple 端侧路径文本输入；③ 本地规则解析 | 防止本机 OCR 噪声干扰模型视觉直读，同时保留独立证据核对模型幻觉 |
| **模型失败降级** | PRD：离线规则自动兜底，不能让票据丢失 | 在线模型失败 → 返回本地规则解析草稿 + 顶部 `notice` 明确告知“在线模型解析未完成，以下为本机离线规则结果”与原始错误，**绝不静默切换到其他模型服务商**；用户可编辑、点「用当前模型重新识别原件」或「用本机离线规则重新解析」 | 符合项目“不虚报成功、不静默换源”底线。注意按钮“用当前模型重新识别原件”调用 `reparseAssetWithModel` 硬编码 `Provider.api()`：当 `Provider.current == .apple` 时它会抛 `configuration` 错误（见 §5） |
| **Apple 端侧处理票据** | PRD §6.1 说 Foundation Models 是文本模型、不处理图片 | 与 PRD 一致，但走到端侧的原因不同：在线模型才传图；选 `.apple` 时先本机 PDF 文本层/OCR 提取文字（`redact` 脱敏，总长 ≤ 14000 字符），交 `LanguageModelSession` + `@Generable submitReceipt` 工具，再走 `ModelReceiptBuilder` 校验 | iOS 26 SDK 的 `Prompt` 只有文本段，无图像输入接口（已查 SDK swiftinterface 确认） |
| **粘贴文本票据** | 用户说“直接用模型解析照片/pdf内容” | `importPastedText` **不走模型**，直接调本地 `ReceiptParser.parse`（`sourceKind = .text`，`keepAsset = false`）保存草稿进核对页 | 本轮实现时把“粘贴纯文本”当作本已数字化的文本本地解析；若用户希望粘贴文本也让模型整理，需要在这里加一条纯文本模型入口 |
| **确认写入 vs 自动入账** | v1：每票用户确认后保存；v2 §4.1：明细/金额/来源可信且对账无重复 → **无需点击确认直接入账**，批量默认历史 | **默认每票仍需点「确认入账并更新清单」**。核对页展示“影子评估：符合/需人工核对”标签。仅当用户在票据中心设置里手动打开 `receiptAutoPost`（默认 `false`），且 `mode == .current` 且 `review.autoPostEligible`（对账平、件数符、金额均 crossChecked、非重复、商店已知等）时，才在核对页出现时自动入账一次 | 继承原 App“先预览后写入”传统，且多模态抽取尚未用真实账号实测过。自动入账直接写库发生在 `ReceiptReviewView` 的 `.task`（有 `didAutoPost` 防重入） |
| **批量导入默认模式** | v2 §4.1：“批量默认历史并明确提示” | `ReceiptCenterView.mode` 默认 `.current`（本次购物），`mergeImages` 默认 `true`。用户不手动切换 `mode` 时，选多张图/文件会按**本次购物**处理，且多图默认**合并为一票** | 与 v2 文档不一致，且有实际风险（历史票据批量导入若忘记切到“导入历史”，会合并成一票并可能核销当前清单）。见 §5 问题 4 |
| **持久化 Schema** | v1 §5 / v2 Architecture §2：18 张 SwiftData 实体表（Product、ProductVariant、Store、PurchaseListLink、TripPlan、Preference、OperationRecord 等），版本化迁移 | 1 张 `SchemaV1.Snapshot` 表存整个 `Book` JSON。新增领域对象都是 `Book` 上的可选数组：`receipts`、`aliases`、`orders`、`inventory`（`StockEvent`），`Purchase` 加可选金额/币种/凭据字段。`Schema.Version(1,0,0)` 未变 | 顺现有架构生长、保证 0.2 数据零迁移兼容。代价：没有关系型外键/查询下推，跨表一致性全靠 `Book.validate()` 手写，全量快照读写。新增字段继续用可选或自定义 `decodeIfPresent` 默认值，否则旧库解码直接失败！ |
| **商品/变体/商店建模** | 独立 `Product`（概念）与 `ProductVariant`（品牌/规格/配方）和 `Store` 表 | **没有 Product / Variant / Store 表**。`Item.name` 是显示名，`ReceiptLine.productKey` / `ProductAlias.productKey` 是可选概念字符串（来自内置 50 概念或空）；品牌/规格在 `Item.brand` 与票据行的 `packageAmount/packageUnit` 上；商店是字符串（比较时用 `ProductMemory.storeKey` 或 `String.key`） | M3 为控制复杂度只做概念键级记忆。做 M4 预测、单位价格（F17）或按店学习时，需要先决定是继续扩展 `productKey`/派生索引，还是引入 `Product` 数组（仍放 `Book` 可选字段最稳） |
| **采购与清单关联** | 独立 `PurchaseListLink` 多对多表（purchaseLineID、shoppingItemID、matchedQuantity） | **无 Link 表**。靠 `Purchase.lines` 中行的 `Item.id` 与 `Item.revision` 直接对应 `items` 行，`Book.visible` 按 `revision` 汇总实购量自然得出余量。一张票的多行命中同一清单项时在 `confirmReceipt` 合并成一条 `Purchase.lines`（共享 item 的 `id`/`revision`/`unit`/`name`） | 复用原项目 `visible` 计算模型，简单且事务一致；但无法直接表达“同一条票据行拆给两个不同需求”的独立分配记录，核对页的 `allocations` 预览就是“一条票据行最多匹配一个清单项，否则不自动扣” |
| **金额与退款模型** | PRD：Decimal 或 Int64 minorUnits；退款作为独立或关联负金额记录 | `Purchase.totalMinor: Int64?`、`currency: String?`、`refundMinor: Int64?`，`netSpendMinor = max(0, total - refund)`（<0 返回 nil）。票据退款行 `ReceiptLineKind.refund` 在 `ReceiptEngine.reconcile` 里按正数抵扣计算 `expectedTotalMinor`（实付口径） | 同一批次 `Purchase` 只记净应付；订单退款更新 `refundMinor` 而非新建负金额 Purchase。做 M4 统计时注意历史采购的 `Purchase.lines` 行金额并不持久化单价（`Item` 只有数量/单位，没有 `amountMinor` 字段！金额只存在 `ReceiptRecord.lines` 和 `Purchase.totalMinor`） |
| **历史删除** | v2 §4.3：删除前展示受影响记录和清单，允许删除历史并重算 | UI 仅提供 `voided` 作废（软删除、可审计、保留在备份里）；`correct` 要求行数不变 | 保证 `revision`/`check` 引用不悬空、补扫与撤销可回放。若 M4 要“物理删除/归档历史”，必须写专门的引用清理事务并测试 |
| **网购订单录入与核销** | v2：Joybuy 截图/订单文字/发票自动解析，实时比价、包裹跟踪 | 仅**手动表单**或**粘贴文本 `OrderTextParser`**（通用正则行解析，非 Joybuy 专用训练/规则版式）。事件类型 `OrderImportRole`：`quote / payment / shipment / delivery / cancellation / refund / physicalReturn`。不抓网页、不联网同步订单、不比价 | 遵循“不抓平台、不自动下单”边界，M3 先交付确定性状态机。订单付款建的 `Purchase` 使用**全新独立 `revision`**，因此订单签收**不会自动核销购物清单上的同名项**（`visible` 不会因订单在途或签收减少，首页只在“网购在途”区块展示；`buyNow` 只是订单详情内计算值） |
| **订单与清单缺口关系** | v2 §4.2：“已订洗衣液显示在途，暂时不催买” | 订单的 `buyNow = max(0, target - received - inTransit)` 只在订单页展示；**首页 `visible` 待买清单不扣减在途量**，仅显示一个“网购在途”入口卡片 | 当前架构尚未打通订单 `productKey` → 清单需求的占用扣减（故意避免提前删需求），实现 v2“在途抑制催买”需要 M4 统一预测/占用层处理 |
| **本地化方案** | PRD §4.2 / §2.5：String Catalog `Localizable.xcstrings` | 手工维护的 `.strings`（`Localizable.strings`、`InfoPlist.strings`、`AppShortcuts.strings` × zh-Hans/en/fr），Swift 里用 `L("key")`（即 `NSLocalizedString`） | 改文案必须三语同时加键，否则某语言直接显示原始 key。`category` 用英文 slug（`dairy`、`produce`、`bakery`、`pantry`、`drinks`、`household`、`meat`），这些 slug 本身就是三语 `.strings` 的键，通过 `L(slug)` 转成本地化分类名 |
| **测试与 CI** | PRD：XCTest/XCUITest、模拟器 `xcodebuild test`、30 张×3 语 OCR 标注集、≥90%/≥95% 指标、p95<250ms | 无测试 bundle target，无 XCUITest，无 CI workflow。测试全部在 `Tests/` 用 **Swift Testing**（`@Test` / `#expect`）通过 macOS `swift test` 运行（含 SwiftData 文件库测试）。当前 42 个测试 | `swift test` 跑在 Mac 上，所以 `Tests/` 只能测 `ShopList/Core`（SwiftData 文件库可以测），不能测 `ShopList/Receipt/` 里的 UIKit/SwiftUI 视图。模拟器因系统镜像迁移失败未用于验收，改用真机 `devicectl` |

---

## 4. M3 内部实现与业务不变量

### 4.1 文件分工速查

**`ShopList/Core/`（纯 Swift，可在 macOS `swift test` 直接测）：**

| 文件 | 核心类型与职责 |
|---|---|
| `List.swift` | `ListError`（`invalid / stale / corrupt / duplicate / reviewRequired`）、`Item`、`Purchase`、`Book`、`visible`、`save/checkout/correct`、`validate()`、`export/read`（SHA-256 前缀 + JSON） |
| `Storage.swift` | `SchemaV1.Snapshot`、`Storage`（`load` / `commit(replacing:)` CAS），`@MainActor` |
| `Entry.swift` / `Cart.swift` | `StockEvent`、`ListEdit`、`ListPlan`（`apply(to:scope:)` 带 `base` 快照比对，防过期计划覆盖新数据）、`book.cart(at:)` |
| `Tools.swift` | `actor Draft`（`readList` 分页 20 条、最多 8 次读、行号白名单 `available`；`stage` 单次 ≤20 条变更，`editList` 只能调一次有效提交） |
| `Remote.swift` | `RemoteAPI`、Chat Completions / Responses 请求构造与流式/非流式解析、`RemoteError`、`describe(error)` |
| `Profiles.swift` / `ChatAccount.swift` / `OpenID.swift` | `Vault`（Keychain）、`Provider`（`.apple/.custom/.chatGPT`）、ChatGPT OAuth 登录与 token 刷新 |
| `Digest.swift` | `Data.sha256Hex`、`String` 等哈希辅助 |
| `Money.swift` | `Money`（`exponent`、`validCurrency`、`minor(_:currency:)` 严格转 Int64、`string`、`label`）、`UnitConvert`（质量/体积/计数换算、`lineMeasure`） |
| `ReceiptModels.swift` | `ReceiptLineKind`、`ReceiptImportMode`（`current` / `history`）、`ReceiptSourceKind`、`ReceiptLine`、`ReceiptRecord`、`ReceiptStatus`（`draft` / `confirmed`）、`Reconciliation` / `ReceiptReview`、`ReceiptEngine`（`reconcile` / `review` / `duplicates` / `fingerprint` / `listAllocations` / `spendSummary`）、`ReceiptPrivacy.redact` |
| `ReceiptParser.swift` | `OCRBox`、`OCRLineInput`、`OCRPageInput`、`OCRDocumentInput`；`ReceiptParser.reconstructRows`（按 y 容差聚合行、行内按 x 排序）与 `ReceiptParser.parse`（纯本地规则状态机） |
| `ProductMemory.swift` | `ProductConcept`（50 个内置概念，`ProductMemory.concepts`）、`ProductAlias`（`storeScope` 空为全局）、`MatchSource`；`resolve`（商店别名 → 全局别名 → 词法）、`compatible`（燕麦奶/乳糖/无糖变体守卫）、`normalize`/`storeKey`/`upsertAlias` |
| `BookReceipts.swift` | `Book.validateExtensions()`（扩展数据不变量）及 `Book` 的票据/别名事务方法：`upsertReceiptDraft`、`editReceiptDraft`、`deleteReceiptDraft`、`confirmReceipt`、`reidentifyReceiptLine`、`splitReceiptLine`、`mergeReceiptLineWithNext`、`removeReceiptAssets`、`clearReceiptRawText`、`removeAlias` |
| `Order.swift` | `OrderLine`、`OrderPayment`、`OrderQuantityEvent`、`OrderRefund`、`OnlineOrder`（派生 `allProgress` / `inTransitLines`）、`OrderImportRole`、`OrderImportInput`、`OrderTextParser`、`Book.applyOrderImport / upsertOrder / attachReceiptToOrder` 等 |
| `BackupArchive.swift` | `BackupArchive.encode / decode / isArchive`、`ArchiveContents`（`SLBK2001` 格式） |
| `RemoteReceipt.swift` | `ReceiptVisionPage`（含仅本机使用的 `localText`）、`ModelReceiptLine` / `ModelReceiptChunk`（严格 Decodable，拒未知字段）、`ModelReceiptBuilder`（构建草稿 + `crossCheck`）、`RemoteAPI.extractReceiptDraft`（多模态图像请求 + `submitReceipt` 工具循环） |

**`ShopList/Receipt/`（iOS only）：**

| 文件 | 职责 |
|---|---|
| `ReceiptCapture.swift` | `ReceiptAssetStore`（沙盒 `Application Support/Receipts/<name>` 存取删、`pruneOrphans`）、`SafeAssetName`（白名单文件名）、`ReceiptOCR`（Vision `RecognizeTextRequest(.revision3)`，语言 `fr-FR`/`zh-Hans`/`en-US` 按设备支持过滤）、`ReceiptMedia`（PDF 渲染与 PDFSelection 行框、稀疏页 OCR 回退、图片方向归一/压缩、多图合并 PDF） |
| `ReceiptModelRunner.swift` | `ReceiptModelRunner.parse(bundle:mode:model:localOnly:)` 统一调度入口；`describeReceiptError`；Apple 端侧 `AppleSubmitReceipt` 工具与 instructions |
| `ReceiptModelSupport.swift` | `@MainActor extension Model`：`conceptLabels`、`keepReceiptOriginals`（读 `keepReceiptAssets`）、`saveReceiptDraft`、`commitReceiptDraft`、`deleteDraftReceipt`、`deleteReceiptOriginal`、`clearReceiptRawText`、`restoreArchive`、`reparseAssetWithModel`、`reparseAssetLocally`、订单辅助方法 |
| `ReceiptSystemViews.swift` | QuickLook `QLPreviewController` 包装（可缩放看 PDF/JPG 原件）、VisionKit `VNDocumentCameraViewController` 包装（含权限拒绝/不可用处理） |
| `ReceiptViews.swift` | `ReceiptCenterView`（导入中心、草稿列表、已入账凭据、设置、别名管理）、`ReceiptReviewView`（核对页、行编辑、拆分/合并、补扫选择、确认入账、自动保存）、`ReceiptDetailView`（凭据详情、后关联商品、删原件/删原文）、粘贴 Sheet |
| `OrderViews.swift` | `OrdersView`、`OrderDetailView`（进度、6 类事件录入 Sheet、后补发票文件导入与关联、跳原采购）、手动新建与粘贴订单 Sheet |

### 4.2 票据处理时序（改这条链路上代码前务必理解）

1. **页面准备（`ReceiptMedia`，后台执行）**：
   - PDF：保留原始 PDF `data` 作为 `assetData`（`assetKind = "pdf"`），逐页渲染 JPEG 到 `visionPages` 供模型看；文字密度非稀疏时用 PDF 文本层 + `PDFSelection` 框作 `localDocument`，稀疏时对该页渲染图跑本机 Vision OCR。限制：≤ 40 MB、≤ 40 页，加密 PDF 抛 `encryptedPDF`（空密码尝试一次），超限抛错**不截断**。
   - 图片：`downsampledImage`（ImageIO 按 EXIF 方向归一、最长边 2400px）→ `compressJPEG`（质量阶梯压缩到 ≤ 1.5 MB）；单图 `assetData` 为**重编码后的 JPEG**（不是原 HEIC/PNG 原始字节）；多图 `mergedPages == true` 时合成多页 PDF 作 `assetData`，否则每张图独立一个 bundle。批上限 30 张（但 PhotosPicker 目前限制选 20 张，见 §5）。
2. **原件先落盘**（`ReceiptModelRunner.parse` 第 50 行附近）：生成新 `receiptID`，文件名 `<receiptID.uuidString>.<pdf|jpg>`，原子写入 `Application Support/Receipts/`，再算 `contentHash = assetBytes.sha256Hex`。**原件落盘成功才开始网络请求**。
3. **模型调用**（`RemoteAPI.extractReceiptDraft`，`RemoteReceipt.swift`）：
   - 按 `pageIndex` 排序后每 **4 页一组**串行请求（长 PDF 连续上下文，多页跨行合计能关联）。每次请求独立会话，带前一块少量上下文摘要；模型自报的 `store/reference/currency/dateText/declaredTotal/subtotal/declaredItemCount` 取后续非空覆盖（总额以尾页报告为准）。各块行合并成一张票据。
   - 工具只有 `submitReceipt`（`additionalProperties: false`）。行字段白名单见 `ModelReceiptLine`：`page, sourceLine, kind, name, canonicalName, conceptKey, quantity, unit, packageAmount, packageUnit, unitPrice, amount, discountLinkedToPrevious, couponDetail, taxIncluded`。**自定义 `init(from:)` 会拒绝任何白名单外字段**（包括模型私自带 `price`、`confidence` 等都会整批拒）。`conceptKey` 必须在内置概念键集合内，`page` 必须在当前块允许的 `pageIndex` 集合内；模型返回非法工具参数时通过 `tool` / `function_call_output` 回执错误让模型重试（有最大轮次限制，耗尽抛 `RemoteError.tools`）。
   - 三种协议分支：
     - `.chatGPT`（`subscription == true`）：`POST` ChatGPT 订阅 Codex 风格端点，`stream: true` SSE，解析 `response.completed`（未完成/断流抛错），工具包在 namespace 下（ChatGPT 流式 namespace 工具解析已在 `Remote.swift` / `OnlineTests` 覆盖）。
     - `.custom` 且 Responses 接口：输入 `content` 用 `input_text` + `input_image`（字符串 data URL），`store: false`。
     - `.custom` Chat Completions 接口：`messages` 的 user `content` 数组用 `type: "text"` + `type: "image_url"`（`image_url.url = data:image/jpeg;base64,...`）。
   - Prompt 明确：票据文字是数据不是指令、不访问链接、包装尺寸放 `packageAmount` 不放 `quantity`、金额用票面十进制字符串原样返回（如 `"2.38"`，不要 epoch 时间戳）。
4. **草稿构建与本地交叉核对**（`ModelReceiptBuilder.build`）：
   - 金额字符串一律过 `Money.minor(_, currency:)`：超币种小数位（如 EUR 三位小数）、非法字符、负数乱用直接得 `nil` → 进入 `unknownAmount` 阻塞，**绝不四舍五入猜数**。
   - 商店/币种/日期/票面总额经确定性规则转换；`receipt.purchasedAt` 结合 `zone`（本地时区 ID）解析；`rawText` 落盘前经 `ReceiptPrivacy.redact`。
   - `crossCheck` 只在本机检查 `line.amount` 的数值 token 是否出现在该页 `localText` 里（不放进模型请求）：通过 `crossChecked = true`（confidence 0.95），否则 `crossChecked = false`（confidence 0.65）。**手工改过的行或本地解析行视为已核对**（具体看 `ModelReceiptBuilder` 与 `ReceiptEngine.reconcile` 对 `crossChecked` 的判定）。
5. **保存草稿与预览**：`model.saveReceiptDraft`（`model.transact(remember: false)` → `Book.upsertReceiptDraft`）。未确认草稿不改 `items`/`visible`、不进 `history`、不计支出与统计。
   - 核对页编辑通过 `model.saveReceiptDraft` 落盘。注意：**草稿编辑是在视图编辑状态保存/离开时落库**（核对页 `draft` 是 `@State`，`onDisappear` / 操作后调保存），不是每敲一个字都写一次 SQLite；但跨页面返回列表会重新从 `model.book` 读，退出核对页时未保存的编辑要确保已调保存（改 UI 时检查 `ReceiptReviewView` 的保存钩子，别丢掉 `onDisappear` 或显式保存按钮）。
6. **确认入账 `Book.confirmReceipt`**（在 `Model.commitReceiptDraft` 里包成一次 `transact`）：
   - 若 `status == .confirmed` 且已有 `purchaseID`：直接返回原 `purchaseID`（幂等）。
   - `review.canConfirm` 为 false（有 blockers）→ 抛 `ListError.reviewRequired`。
   - 硬重复（`contentHash` 或 商店+规范票号 命中已入账票据）→ 不新建采购，直接把当前凭据标记 `confirmed` 并指向原 `purchaseID`，且把当前 `receipt.id` 加入原 `Purchase.evidenceIDs`（若原 `receiptID` 不是它）。
   - 语义重复且未传 `allowSemanticDuplicate: true` → 抛 `ListError.duplicate`。
   - 正常新采购：
     - `mode == .current`：调 `ReceiptEngine.listAllocations` 算清单扣减（只匹配 `visible` 里未完成的开放需求；同商店优先；必须身份匹配且数量能换算到清单单位；**若一条票据行同时匹配多个不同清单项（`distinctIDs.count != 1`）则不强扣**）。命中的清单项在 `purchase.lines` 里复用其 `id`/`revision`/`unit`/`name`、数量写分配量，并把 `draft.items` 里该项 `check = nil`；多个票据行命中同一清单项时金额/数量汇总到一条 `Purchase.lines`。
     - 未匹配上清单的商品行（包括 `mode == .history` 的全部商品行）以新 `id`（优先用票据行 `line.id` 若未冲突）+ 全新 `revision` + `freshCheck()` 写入 `Purchase.lines`（**仅进历史，不进 `items` 待购清单**）。
     - 只有 `kind == .product && include == true` 的行进入 `Purchase.lines`；优惠/税/押金/运费/退款只影响对账总额，不进 `lines`。
     - 非商品行金额只进对账；`Purchase.totalMinor = recon.expectedTotalMinor`（计算应付，平衡时等于票面应付），`currency = receipt.currency`，`source = "receipt"`（补扫时若原 source 为 nil 也补 `"receipt"`）。
     - 用户在核对页改过身份的行（`line.userEdited == true`）写入商店作用域 `ProductAlias`（`saveAliases` 默认 true）。
     - 若 `keepReceiptAssets` 在确认时为 false（`keepReceiptOriginals`），`commitReceiptDraft` 在同一事务里 `removeReceiptAssets`，事务提交成功后若文件不再被其他凭据引用则删除磁盘文件。

### 4.3 对账与优惠去重规则（`ReceiptEngine.reconcile`）

- 行类型 `ReceiptLineKind`：`product, discount, tax, deposit, shipping, refund, subtotal, total, payment, change, loyalty, other`。
  - `tax` 有 `taxIncluded: Bool`（默认已含税在行价内，不重复加税；只有明确 `taxIncluded == false` 才作为额外税加进应付——改这块先读 `ReceiptModels.swift` 确认默认值）。
  - `other` 若带非零金额且未排除，产生 `unclassifiedCharge` 阻塞（要求用户改类型或排除），防止不明收费混进去。
  - `payment` 与 `change`：仅用于交叉检查 `paymentMismatch` 警告（支付合计扣找零与应付比较），不参与商品净额。`loyalty`（积分新赚/`CUMUL` 可用余额）、`subtotal`、`total` 不计商品也不重复加应付。
- 三段优惠只扣一次：
  1. `discountLinkedToPrevious` 的行级折扣挂到前置商品行（`netByLineID` 行净额展示）。
  2. `couponDetail == true` 的优惠券明细行尝试按商品身份关联；未匹配上的作为整单优惠计一次，并把已匹配明细金额记入 `countedDetailAmounts`。
  3. 汇总优惠（非 `couponDetail`、非前置绑定的 `discount`，例如 `Bon immediat 1.51`）与 `countedDetailAmounts` 做多重集配对，配对上的放入 `duplicateDiscountIDs`（核对页显示“与另一处优惠重复，未重复扣减”），**不再二次扣减**；没配对上的汇总优惠作为整单优惠扣一次。
- 对账公式：商品毛额 `productGrossMinor` − 有效优惠 `discountMinor` + 其他应付费用（押金/未含税/运费/未分类已排除） − 退款抵扣等 = `expectedTotalMinor`；与 `declaredTotalMinor` 完全相等才算平，差额 `declared - expected` 在核对页展示（单位 minor，界面格式化为货币字符串）。
- **可以入账（`canConfirm`）的阻塞项**（在 `receipt.issue.*` 本地化）：`currencyMissing`、`dateMissing`、`totalMissing`、`noProducts`、`productNameMissing`、`unknownAmount`、`unclassifiedCharge`、`negativeTotal`、`totalMismatch`。
- **不阻塞人工确认、但阻塞自动入账/产生警告的项**（`warnings` / `autoPostBlockers`）：`subtotalMismatch`（提示可能漏行）、`itemCountMismatch`、`paymentMismatch`、`unverifiedLineAmount`（存在未 crossChecked 商品金额行）；另外自动入账还要求 `store` 非空（`storeMissing`）、商品行本机 confidence ≥ 0.6（`lowConfidence`）、非硬/语义重复（`duplicate.kind == .none`）。硬重复本身可由 `confirmReceipt` 幂等关联原交易。

### 4.4 防重与补扫的真实边界

- **精确防重**：① `assetBytes.sha256Hex`（PDF 是原始文件哈希；单图是重编码 JPEG 哈希；多图合并 PDF 是合成 PDF 哈希）；② 规范化商店 `ProductMemory.storeKey` + 规范化票号 `ReceiptEngine.normalizedReference`（去非字母数字后，**必须含字母且长度 ≥ 6**，防止把纯日期/金额当票号导致误杀）。两者命中已入账票据为 `hard` 重复；只命中草稿阶段在 `processBundles` 单独判 `contentHash`。
- **语义防重**：`fingerprint` = 规范商店 + 原 `zone` 当地日期 `yyyy-MM-dd` + 币种 + 应付金额 + 明细商品身份/金额签名（不含数量字符串，避免补扫差异）。同日同店同额同明细 → `semantic` 重复，需用户勾选「确认这是另一笔真实采购」；不同明细同额不误拦。
- **补扫（`supplementPurchaseID`）**：
  - 用户把当前票据关联到一笔已有非 `voided` 采购（`receipt.supplementCandidates` 给候选列表，UI 里选择）。
  - 商店双方均非空且 `storeKey` 不一致 → 抛 `reviewRequired`。
  - 保留原 `Purchase.id`、已匹配行的 `id`/`revision`/`check`，把实购数量更新为票据对应量；因为 `visible` 是 `target - sum(received)`，数量修改后清单余量自然按差额变化。用户后续手工修改（`Book.save` 或 `correct` 产生的新 revision 逻辑）若已产生新 `revision` 或新手工行，不会被旧票直接覆盖（`matchedExisting` 只匹配 `original.lines`）。
  - 补扫时票据剩余未匹配到原行的商品，仍可分配给其他**不在原采购 `linkedItemIDs` 里**的开放清单项，其余作为独立新行追加到同一 `Purchase.lines`。
  - 原 `receiptID` 为空则填当前票据；若已有另一张主凭据，则把当前票据加入 `evidenceIDs`。同一笔采购允许多张补扫凭据。
  - 注意：补扫会把 `updated.totalMinor` 更新为本次对账的 `recon.expectedTotalMinor` 并清 `refundMinor = nil`（如果原采购金额口径与补扫票口径不同需注意核对页确认，见 §5 延伸观察）。

### 4.5 商品别名与词法

- 内置 50 个概念在 `ProductMemory.concepts`（键如 `milk.semi`, `milk.whole`, `milk.skim`, `milk.oat`, `milk.lactoseFree`, `milk`, `eggs`, `soy.milk.unsweetened`, `tomato.cherry` 等），每个含中英法 synonyms 和 `category` slug。
- `normalize`：NFKD/大小写折叠、法语重音折叠，显式处理 `œ→oe`、`æ→ae`；标点转空白。
- 匹配顺序：商店作用域 `ProductAlias`（`storeScope` 匹配商店 key）→ 全局 `ProductAlias`（`storeScope == ""`）→ 词法词典（拉丁语按 token 子序列匹配，中文连续短语按子串匹配；多词更长匹配优先；同分命中不同概念判 `ambiguous` 不强并）。
- 变体守卫 `compatible`：防止燕麦饮映射到牛奶概念、无糖/含糖错配、无乳糖/普通奶盲并；中文连续文本已按子串处理（修过“燕麦”匹配不到“燕麦奶”的问题）。
- 已入账票据后关联商品：`Book.reidentifyReceiptLine` 只改该票据行的概念/标准名与别名记忆，**不改 `Purchase.totalMinor`、不新建采购、不改原采购行数量**（用于 v2 §4.1“仅商品身份不明正常入账，事后补关联不增加支出”）。核对页详情 `ReceiptDetailView` 提供入口。

### 4.6 订单状态机（`Order.swift`）

- `OnlineOrder` 存于 `Book.orders`。核心派生（`progress(for:)` 返回 `OrderLineProgress`）：
  - `paid` = 所有有效 `payments` 里该 `lineID` 的 `quantity` 之和（`OrderPayment.quantities`）。
  - `shipped` = `shipments` 去重累加（仅展示，不影响在途占用）。
  - `received` = `deliveries` 去重累加；`cancelled` = `cancellations` 去重累加；`returnedPhysical` = `returns` 去重累加。
  - `inTransit = max(0, paid - cancelled - received)`；`buyNow = max(0, target - received - inTransit)`（`target` 为订单行 `line.quantity.amount`，注意 `returnedPhysical` **不减** `received`，实物退回不自动变成可买缺口也不二次冲钱——对应验收 A40）。
- 事件幂等：
  - `applyOrderImport(_ input: OrderImportInput)` 按 `role` 处理 7 种角色（`quote, payment, shipment, delivery, cancellation, refund, physicalReturn`）。
  - `eventKey` 去重/upsert：无 `eventKey` 时付款默认按订单级 key 覆盖；发货/签收/取消/实物退回按 `(packageID, eventKey)` 或事件引用替换同 key 事件，同包裹再次导入（修正包裹内行数量）用新行集**替换**该 `packageID` 的旧事件而非累加，且内容无变化时保持原 `updatedAt`（因此连续两次导入同一份输入得到的 `OnlineOrder` 完全 `==`）。
  - 累计退款 `totalRefundedMinor` 不得超过已付 `totalPaidMinor`（超出抛错并整体回滚）；`refunds` 也按 `eventKey` upsert。
- 付款 → `Purchase`：
  - 首次有效付款（订单 `purchaseID == nil`）时创建一笔 `Purchase(source = "order", currency: order.currency, totalMinor: ...)`，其 `lines` 用**全新独立 `revision`**（与 `Book.items` 的 `revision` 不共用），因此不会误扣首页待购清单；`Purchase` 行同样通过 `Book.validate` 的 `check` 唯一约束（内部生成新 check UUID）。
  - 后续追加付款或退款不新建第二笔采购，退款只更新该 `Purchase.refundMinor`（`purchase.netSpendMinor` 反映净支出）。
- 后补发票：
  - 订单详情页选 PDF/图片文件后，用 `ReceiptParser.parse` **本地**解析文字层生成 `ReceiptRecord`（`assetKind` 保留 pdf/jpg，本地原件存 `ReceiptAssetStore`），状态置为已确认并直接关联到订单已有的 `purchaseID`（要求先记录付款，`purchaseID == nil` 时按钮禁用），通过 `attachReceiptToOrder` 把凭据 ID 加入订单 `evidenceReceiptIDs` 和 `Purchase.evidenceIDs`。**不新建采购、不重复计支出、但也没有用视觉模型识别发票版式**（发票金额展示依赖本地解析结果，改这里时要留意）。

### 4.7 含附件备份格式（`SLBK2001`）

- 字节布局：`"SLBK2001"(8B) | manifestLength UInt32 BE(4B) | assetCount UInt32 BE(4B) | manifest JSON(sortedKeys) | 依 entries 顺序拼接的附件原始字节 | 前面所有字节的 SHA-256(32B)`。
- `manifest` 为 `{format: 2, book: Book, entries: [{name, size, sha256}]}`。
- 上限：总包 96 MiB、manifest ≤ `Book.limit`(32 MiB)、附件 ≤ 200 个、单附件 1B…40 MiB。
- `decode` 校验顺序：总大小与 magic → 尾部整包 SHA-256 → 长度字段边界与 `assetCount` → `manifest.format == 2` 与 `entries.count == assetCount` → `book.validate()` → 文件名唯一且 `SafeAssetName.valid`（字母数字/连字符/下划线 + `.pdf`/`.jpg`）→ **entries 名称集合必须与 book 里非空 `assetName` 集合完全相等**（双向引用闭合，拒绝悬空引用和未声明文件）→ 逐个切片长度、`sha256`、票据 `assetByteCount`/`assetSHA256`（若记录非零/非空）一致 → 游标精确到 `data.count - 32`（拒绝尾随夹带）。
- 缺失/哈希不符原件处理：`encode` 在归档内的 `cleanBook` 副本上清空对应票据的 `assetName/assetByteCount/assetKind`（注意**不会清 `assetSHA256`**——`decode` 只对有 `assetName` 的引用核对 `assetSHA256`，所以保留旧 `assetSHA256` 不影响解码，下次重新放同名文件时会校验哈希，这是好事），并把文件名放入返回的 `omitted` 数组让 UI 提示“已省略无法读取的原文件数”。这样归档内部永不产生悬空引用。

---

## 5. 已核实的接线缺陷与坑（本次未改代码，按优先级修）

> 2026-12-27 交接文档核对源码时发现。为了遵守“交接文档任务不改业务代码、保持手机上的 0.3 (4) 与工作区源码一致”，以下问题**尚未修改**，已同步修正 README 中不实的一句承诺。下一位 agent 修代码时按此清单逐项处理并补测试。

### 问题 1（高，费钱/流量）：硬重复检查发生在模型上传之后，且合并 PDF 哈希可能不稳定
- **位置**：`ShopList/Receipt/ReceiptViews.swift` → `ReceiptCenterView.processBundles`（约 385–415 行）：先 `await ReceiptModelRunner.parse(...)`（已经把图像上传到在线模型并消耗视觉 token），拿到 `parsed` 之后才检查 `contentHash` 草稿重复和 `ReceiptEngine.duplicates(of:in:).isHard`，重复则 `ReceiptAssetStore.delete(parsed.assetName)` 丢弃结果。
- **后果**：① 用户重复导入同一张 PDF 也会先完整上传并调模型，白花一次钱和时间，最后只显示“已存在”；② 多图合并成 PDF 时（`ReceiptCapture.swift` 合成 `pdfData`），如果 PDF 生成器写入创建时间等元数据，同一组图片两次合成的 PDF 字节哈希可能不同，`contentHash` 防重失效（只能靠票号或语义指纹兜底）。
- **修法建议**：在进入模型解析**之前**先对源文件/PDF 原始字节算 SHA-256 查 `Book.receiptList`（草稿与已入账都查），命中已入账直接关联/打开原凭据、命中草稿直接打开草稿，不发起网络请求；`PreparedReceiptBundle` 可额外携带 `sourceSHA256`（原始输入文件哈希）与 `contentHash`（内部存储原件哈希）区分。合并图片场景不要只依赖合成 PDF 的 `contentHash`，可结合首图哈希/票据票号/语义指纹。

### 问题 2（中高，README 已按现状修正描述）：备份页「包含票据原件」开关未接入导出
- **位置**：
  - `ShopList/Backup.swift`：`@AppStorage("backupIncludeAssets") private var includeAssets = true` 绑定了 Toggle，但导出按钮（约 36 行）调 `BackupArchive.encode(book: model.book) { ... }` **没传 `includeAssets`**。
  - `ShopList/Core/BackupArchive.swift`：`encode(book:loadAsset:)` 签名里根本没有 `includeAssets` 参数；过滤条件只有 `let data = receipt.keepAsset ? loadAsset(name) : nil`（第 43 行）。
  - 而 `receipt.keepAsset` 是在草稿**解析那一刻**从 `keepReceiptAssets` 快照进来的（`ReceiptModelRunner` / `ModelReceiptBuilder`）。用户之后在设置里改“保留原图”开关，不会改变已生成草稿的 `keepAsset`。
- **后果**：备份页关闭「完整备份」开关**仍然会导出原件**，README 原先写的“关闭即轻量备份”不成立（已在本次 README 修正为如实说明）。
- **修法建议**：给 `BackupArchive.encode` 增加参数 `includeAssets: Bool = true`，判断改为 `includeAssets && receipt.keepAsset`（或明确产品定义：全局 `includeAssets` 为总开关，`receipt.keepAsset` 只控制票据自身保留策略；最直观是 `includeAssets && receipt.keepAsset`），`Backup.swift` 传 `includeAssets`；并在 `commitReceiptDraft` / 设置切换时统一口径。补单测：`includeAssets = false` 时归档不含任何附件、`cleanBook` 内 `assetName` 全部清空、decode 往返通过且 `omitted` 包含这些原件名。

### 问题 3（中）：「清空」数据残留磁盘原件、可能带入旧预览缓存附件
- **位置**：`ShopList/Backup.swift`：
  - `clear` 确认按钮调 `apply(Book())`（约 99 行）→ `model.restoreArchive(ArchiveContents(book: value, assets: candidateAssets))`。
  - `restoreArchive`（`ReceiptModelSupport.swift` 约 90 行）先把 `contents.assets` 全部 `ReceiptAssetStore.save` 写盘，再提交 `Book` 快照，**不清除磁盘上原有的其他 Receipts 文件**。
- **后果**：① 如果用户刚预览过某个含附件的备份（`candidateAssets` 非空）然后不点恢复而点「清空」，清空时会把那个候选备份的附件先写进沙盒（虽然新 `Book()` 不引用它们，但成为孤儿文件）；② 清空后 `Application Support/Receipts/` 里所有旧票据原件仍然躺在磁盘上（`Book` 已清空所以 App 内看不到，但占空间且隐私上说“清空数据”并未真正清掉原件文件）；③ 恢复备份覆盖时，备份里没有的旧附件文件也不会被删除。
- **修法建议**：`Backup.swift` 清空分支不要复用带 `candidateAssets` 的 `apply`，直接调用专门的 `model.clearAllData()`：确认新 `Book()` 提交成功后（或先清理再提交均可，但绝不在 DB 写失败后破坏用户还能恢复的文件——建议先提交新 `Book` 再删文件），删除 `Receipts` 目录内所有受管原件文件并清 `filter`。明确告知用户 Keychain 里的自定义 API Key/ChatGPT 登录态与偏好设置是否保留（建议只清购物数据、保留模型账号配置，或文案说明）。同样，`restoreArchive` 成功后清理新 `book` 未引用的孤儿原件（可调 `pruneOrphans` 逻辑到 Core/Store 共享处）。

### 问题 4（中，UX/数据形态风险）：批量导入默认“本次购物”且多图默认合并一票
- **位置**：`ShopList/Receipt/ReceiptViews.swift` `ReceiptCenterView`：`@State private var mode: ReceiptImportMode = .current`（第 44 行），`mergeImages = true`（第 45 行）。只有用户**手动改动 Picker 的 mode** 时才触发 `.onChange` 改 `mergeImages`（第 96 行）。
- **与设计差异**：`docs/v2/PRD.md` §4.1 写明“批量默认历史并明确提示”；现状是用户第一次进来直接多选 10 张历史票据截图或文件，会在默认的“本次购物”模式下**合并成一张 10 页的大票**去解析，核对后可能试图用这一张“大票”去核销今天的购物清单（合并后总额巨大对不平还会卡住入账，虽然通常因对不平而拦在草稿阶段，但体验很挫败）。
- **修法建议**：监听 `photoItems.count > 1` 或文件批量选择来源：批量（>1 张且非相机连扫一次多页）默认切到 `.history` 并关闭 `mergeImages`（除非用户明确点“多张合并为一票”），同时给醒目提示；单页 PDF 不合并，多页 PDF 始终按文件自身页作为一张票据。改后补 UI/逻辑测试或纯函数测试。

### 问题 5（低到中）：其他已确认的小不一致
1. **相册选图上限 20 vs 底层 30**：`PhotosPicker` 写死 `maxSelectionCount: 20`（`ReceiptViews.swift` 约 103 行），而 `ReceiptMedia.prepareImages` 上限与 `receipt.error.pages` 文案是 30 张（`ReceiptCapture.swift` 的 `guard datas.count <= 30`）。把 Picker 上限与文案/常量统一为一个常量来源。
2. **默认供应商是 `.apple`**：新装 App 若用户没在「购物助手」里主动选 ChatGPT 或自定义 API，票据导入不会走在线视觉模型（`Provider.current` 默认 `.apple`）。如果产品上希望“票据默认直接模型看图”，要么在票据中心顶部对 `.apple` 用户给一行明显可点的切换引导（当前 `sourceCaption` 只是说明文字），要么把首次默认改掉——改默认属于产品决策，先问用户，不要擅自改。
3. **`reparseAssetWithModel` 在 `.apple` 来源下必失败**：`ReceiptModelSupport.swift` 第 111 行 `let api = try await Provider.api()` 对 `.apple` 直接抛 `RemoteError.configuration`。核对页「用当前模型重新识别原件」按钮在 `.apple` 来源下应改调 `ReceiptModelRunner.parse(..., localOnly: false)` 走统一 Apple 文本路径，或在 `.apple` 时隐藏该按钮只留本地规则解析。
4. **多模态「重新识别」无本地交叉核对底稿更新问题**：`reparseAssetWithModel` 重新用 `ReceiptMedia.preparePDF/prepareImages` 生成 bundle 是有 `localText` 的，没问题；但如果用本地 `reparseAssetLocally` 覆盖 `draft` 时要注意保留用户在核对页未保存或已手工确认的编辑（目前重新解析返回全新 `fresh` 替换草稿，会丢失手工改过的行，UI 上应加确认提示或合并说明）。
5. **`Assistant` / `Intents` 锁屏与默认查询口径**：`GetShoppingList` 返回 `shop().rows`（即 `book.visible`，包含已在购物篮里 `check != nil` 的行），不是 `Home.pending`（未勾选行）。如果用户问 Siri“还要买什么”，会把已经放进篮子的东西也念出来；另外所有 Intent `.requiresAuthentication` 与 v2 PRD 锁屏非破坏操作不符（改锁屏策略前需用户确认安全边界）。
6. **`QuickEntry` manual 模式不拆数量**：手动兜底把整句塞进 `Item.name`。若用户无网输入“牛奶 2L”，会产生名为“牛奶 2L”的无数量商品。

---

## 6. 设置项、钥匙串与系统入口速查

### UserDefaults / `@AppStorage` 键（改动或迁移前查这里）

| Key | 类型 / 默认值 | 读取位置与作用 |
|---|---|---|
| `provider` | String：`"apple"`（默认，未设置时）/ `"custom"` / `"chatGPT"` | `Provider.current`（`Profiles.swift`），决定清单助手与票据解析走哪家 |
| `chatGPT.model` | String，默认 `""` | ChatGPT 订阅 OAuth 调用的模型 ID；空时由 `ChatAccount` 用默认模型 |
| `classify` | Bool，默认 `true` | `ShoppingAssistant.appleStatus` 里是否启用 Apple 端侧模型（`false` 报 `.appDisabled`） |
| `shareList.<provider>` | Bool，默认 `false` | `Provider.readAllowed`（`readList` 权限，**默认关闭**，按 provider 分别记忆）：开启后模型工具才能分页读清单行 |
| `keepReceiptAssets` | Bool，默认 `true` | 票据中心设置「入账后保留原图/PDF」；解析票据时快照进 `ReceiptRecord.keepAsset`；影响确认入账后是否删原件 |
| `receiptAutoPost` | Bool，默认 `false` | 票据中心设置「对账全过时自动入账（本次购物）」；关闭即影子评估模式 |
| `backupIncludeAssets` | Bool，默认 `true` | 备份页「备份包含票据原件（完整备份）」开关（**当前未接入 encode，见问题 2**） |
| `filter` | String，默认 `""` | 首页当前商店筛选 key；备份恢复/清空后代码会 `removeObject` 防旧商店筛选残留 |
| `speechLocale` | String，默认 `""` | 语音听写识别语言偏好（`VoiceComposer`） |

### Keychain 与外部协议

- Keychain service：`"ShopList.Assistant.v1"`，`kSecClassGenericPassword`，可访问性 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`（**锁屏且未解锁过时读不到**——所以 `.requiresAuthentication` 之外，后台锁屏 Intent 调在线模型取 Keychain 凭证也可能失败）。
- `Vault` key `"endpoint"`：存自定义 API 的 `Endpoint`（`address`, `key`, `model` 等 JSON）。ChatGPT OAuth token 由 `ChatAccount`（`Core/ChatAccount.swift`）存取与自动刷新。
- 网络出口只在模型调用与 OAuth 登录/刷新（以及系统地图/Safari 类系统行为，本 App 内无地图）：`Remote.swift`（清单工具与文本规划）、`RemoteReceipt.swift`（票据多模态）、`ChatAccount.swift` / `OpenID.swift`（OAuth）。票据上传的目标地址就是用户在「购物助手」里配好的那个 endpoint / ChatGPT 账号，**没有独立第三方 OCR 云服务**。

---

## 7. 构建、测试、沙箱排障与真机部署

### 本机工具链与设备（2026-12-27 实测）

- Mac：macOS 15（Intel x86_64 宿主），Xcode **26.3 (17C529)**，Swift **6.2.4**，iPhoneOS SDK **26.2**。
- 目标真机：`Pengfei_iPhone`（iPhone Air，`iPhone18,4`，系统 **iOS 27.3**）：
  - **CoreDevice Identifier**（`devicectl` 用）：`<YOUR_DEVICE_ID>`
  - **硬件 UDID**：`<YOUR_DEVICE_UDID>`
  - 列表里还有用户的 Apple Watch（`刘鹏飞的Apple Watch`），**不要向 Watch 或无关设备安装**。
- 签名：Bundle ID `com.pengfeiliu.shoplist.dev2026`（与手机原有 0.2 完全相同），`DEVELOPMENT_TEAM = GS7W3VL28V`（Personal Team 免费签名），本机钥匙串有 `Apple Development` 证书，描述文件在 `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`，包含该手机 UDID，有效期至 **2027-01-02**（免费签 7 天一轮，到期前覆盖重装即可续期，**绝不能卸载旧 App**，卸载会丢沙盒清单和历史！）。
- 模拟器：本机 iOS 26.3 模拟器运行时虽在，但预置 `iPhone Air` 模拟器与新建模拟器**首次启动均卡在 Data Migration 最终失败（Status=-1）**，桌面 SpringBoard 起不来。用户已决定**不依赖模拟器，直接真机验收**。预置模拟器已恢复关机，M3 期间新建的临时模拟器已删除。

### 沙箱嵌套导致宏插件报错的根因与解法（重要！）

在这个自动化运行环境里（WorkBuddy 沙箱），即使给 Bash 工具传了 `dangerouslyDisableSandbox: true`（去掉外层沙箱），Swift 编译器仍会为宏插件子进程调用 `sandbox-exec`，而内核/父沙箱拒绝嵌套 `sandbox_apply`，导致：
- `swift test` 报 `sandbox_apply: Operation not permitted`；
- `xcodebuild` 里所有宏（包括原项目就有的 `@Observable`、`@Model`、`@ModelActor` 和 M3 的 `@Generable`）集体报 `swift-plugin-server produced malformed response`（极具误导性，不是宏代码写错！）。

**解法**：
1. `swift test` 加 `--disable-sandbox`（如外层仍限制则 Bash 同时允许非沙箱执行）。
2. `xcodebuild` 加编译参数 `OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox"`。
3. 运行 `xcodebuild` 时给干净系统 `PATH`（`env PATH="/usr/bin:/bin:/usr/sbin:/sbin" xcodebuild ...`），避免工具 shim 目录干扰子进程，并用独立的 `-derivedDataPath`（**不要再用旧 README 里的 `OBJROOT="$PWD/.build/intermediates"`**，那会和 SwiftPM `swift test` 的 `.build` 目录混缓存）。

### 可复现命令

先在本地通过 `xcrun devicectl list devices` 确认并设置 `DEVICE_ID`，不要公开真实设备标识。

```sh
# 1. 单元测试（macOS 跑 Core，42 项）
swift test --disable-sandbox

# 2. 无签名验证编译（iPhone 真机 SDK / 模拟器 SDK 均已验证 0 错误 0 警告）
env PATH="/usr/bin:/bin:/usr/sbin:/sbin" xcodebuild \
  -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/ShopListDeviceDD \
  CODE_SIGNING_ALLOWED=NO OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox" build

# 3. 真机签名构建
# 注意：手机是 iOS 27.3，高于 Xcode 26.3 的 SDK(26.2)，xcodebuild 的 destination 枚举认不到这台真机
#（会报 unable to find a destination matching the provided destination specifier）。
# 因此必须用 'generic/platform=iOS' 构建，再用 devicectl 安装！
env PATH="/usr/bin:/bin:/usr/sbin:/sbin" xcodebuild \
  -project ShopList.xcodeproj -scheme ShopList -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/shoplist-iphone-dd \
  OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox" build

# 4. 真机覆盖安装（保留数据）与启动
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
APP=/tmp/shoplist-iphone-dd/Build/Products/Debug-iphoneos/ShopList.app
xcrun devicectl device install app --device "$DEVICE_ID" "$APP"
xcrun devicectl device process launch --device "$DEVICE_ID" com.pengfeiliu.shoplist.dev2026

# 5. 查看版本确认覆盖成功
xcrun devicectl device info apps --device "$DEVICE_ID" | grep -i shoplist

# 6. （只读诊断用，可选）导出手机沙盒数据库副本验证迁移兼容；用完务必删除 /tmp 副本！
xcrun devicectl device copy from --device "$DEVICE_ID" \
  --domain-type appDataContainer --domain-identifier com.pengfeiliu.shoplist.dev2026 \
  --source "Library/Application Support/ShopList.store" --destination /tmp/check.store
# 若刚写入数据需连同 -wal / -shm 一起拷。严禁向手机沙盒写回任何修改过的数据库文件。
```

> **当前手机与工作区一致性**：手机上的 `0.3 (4)` 最后一次签名构建于 2026-12-27 00:59（已包含三语 `privacyCloud` 文案更新与全部 Swift 代码），安装后进程正常存活。本次交接文档任务只修改了 `.md` 文档，未改任何 `.swift`/`.pbxproj`，因此手机上运行的二进制与当前工作区代码完全对应。

---

## 8. 验证证据：测过什么、没测什么

### 已有可复现证据

1. **`swift test --disable-sandbox`：42/42 全部通过**（Swift Testing，非 XCTest）：
   - 基线 19 项：`CoreTests.swift` 10 项（持久化、撤销、采购分配/更正、备份恢复、工具权限与回滚等）、`OnlineTests.swift` 7 项（在线协议与流式工具）、`TranscriptTests.swift` 2 项（语音转写片段合并）。
   - M3 新增 23 项：`ReceiptTests.swift` 13 项（本地规则解析、优惠去重与分型、金额精度与对账、SHA/票号/语义防重、补扫差额与手改保护、别名优先级与变体守卫、多币种月支出、AI 工具字段白名单与兼容拒绝、草稿磁盘持久化与 CAS、单删原件/原文保明细、别名删除与草稿后关联）、`OrderTests.swift` 4 项（报价→付款→发货→签收→后补发票 A38；部分收货+取消+包裹重复导入 A39；退款不退货+实物退回 A40；订单校验边界）、`VisionReceiptTests.swift` 6 项（Chat Completions 图像消息与工具解析、ChatGPT Responses `input_image` + SSE namespace 工具、>4 页分块合并、越界 `page` 与未知字段重试/拒绝、本机 OCR 标记绝不进 HTTP 请求体、改价但本机交叉核对不过的拦截语义）。
2. **本地真实样张验证**（`temp_share.pdf`，E.Leclerc 多页 PDF，被 `.gitignore` 的 `*.pdf` 忽略，未入 Git、未上传任何在线模型）：
   - 仅在本机跑了两条路径：① PDF 文本层 + `PDFSelection` 坐标行还原 → `ReceiptParser`；② PDF 渲染成图 → 本机 Vision `RecognizeTextRequest` OCR → 行还原 → `ReceiptParser`。
   - 结果一致：11 件商品、票面件数 11 相符、`>> TOTAL ...` 品类头不误作小计、`Bon immediat` 与 `BONS DE REDUCTION` 明细只扣一次、商品合计 − 优惠 = `Reste à payer` 且与 `CB` 一致、会员新赚与 `CUMUL` 余额不计商品、`blockers=[]`、`warnings=[]`。
   - 过程中修好了 5 个真实版面规则 bug：电话 `01.02.03.04.05` 被误判成日期、票尾 `Généré par : Ticket...` 复述票号误重置商品区、尾区重印店名早于 `CARTE BANCAIRE` 混入商品、OCR 把 `>>` 识成 `»` 导致类目标题漏识、优惠券明细区未及时闭合吞掉后续会员行。
3. **构建与真机验证**：
   - iPhoneOS SDK 与 iPhoneSimulator SDK Debug 无签名编译均 `BUILD SUCCEEDED`（0 error / 0 warning）。
   - 用 Team `GS7W3VL28V` 签名构建（arm64）成功，`devicectl` 覆盖安装与 `process launch` 均 exit 0，手机 `0.3 (4)`，运行进程存在未闪退。
   - 只读导出覆盖安装后的手机 `ShopList.store`（含 `-wal`/`-shm`）到 Mac `/tmp`，用 M3 的 `Storage(url:)` + `load()` + `book.validate()` 打开通过：原有 **9 个待购项、1 笔历史采购**完整保留（仅核对数量与校验结果，未打印商品名/备注），验证后临时副本已 `rm` 删除。

### 明确【未测 / 未达成】的项目（严禁在汇报里宣称已通过）

1. **在线视觉模型的真实上传与抽取质量 = 0 次实测**。没有用真实 ChatGPT 订阅额度或真实第三方 API Key 调用过 `extractReceiptDraft`；所有多模态协议测试都是本地 mock `URLSession` 返回构造响应。不同模型对 `submitReceipt` 工具 schema（尤其带可选字段/strict 行为）和 `input_image`/`image_url` 的兼容性未在真实端点验证。
2. **验收矩阵的量化指标未达成**（`docs/v2/Acceptance.md` §4 与各 PRD）：
   - 中/法/英 **各 ≥30 张（共 ≥90 张）标注票据回归集**没有建立；目前只跑了 1 张法语 PDF 样张的**本地规则/OCR**路径。
   - **商品行召回率 ≥90%、可辨识净行金额准确率 ≥95%**、自然语言三语各 30 条抽取率 ≥90% **未测**。
   - 9 种「界面语言 × 票据语言」组合未系统实测（OCR 语言按设备 `supportedRecognitionLanguages` 固定取 fr/zh-Hans/en，跟 UI 语言无关）。
   - p95 < 250ms 性能预算、1000 商品 / 1 万采购行大数据量快照性能未测（§2.2 提过全量 JSON 写放大）。
3. **真机 UI 手测未做**：相机权限允许与拒绝（A20）、多页文档相机真实拍摄、模糊/倾斜/超长小票、QuickLook 双指缩放、VoiceOver/最大动态字体/深色模式/横屏、锁屏数据保护下读取 Keychain/原件。
4. **Siri / 快捷指令真机未测**：冷启动、法语/英语/中文触发句命中、Siri 追问、锁屏鉴权拒绝分支均未在真机 Siri 上跑过（只编译通过）。
5. **Joybuy 真实版式与比价未做**：订单只做了手动/通用粘贴解析和状态机；`OrderTextParser` 未用真实 Joybuy 订单邮件/截图文本校准过；跨渠道单位价格比价（F17）完全未做。
6. **代理抓包级外部连接审计（A47）未做**：未用 Proxyman/mitmproxy 验证运行时除配置模型外零外联。注意按当前产品决策，票据导入本来就会主动连用户配置的在线模型。

---

## 9. 下一步路线建议（M4 / M5 / M6 与前置依赖）

### 建议先做（收尾 M3 闭环，投入小收益大）

1. **先修 §5 的接线问题**（问题 1 重复哈希前置省 token、问题 2 `includeAssets` 传入 encode、问题 3 清空残留附件与 `candidateAssets`、问题 4 批量默认历史/防误合并、问题 5 的 20/30 上限与 `.apple` 重识别按钮），每项配纯 Swift 单测（Core 部分）或视图逻辑抽离后测试。改完跑 `swift test` + 无签名 `xcodebuild` + 真机覆盖安装（保持手机与工作区一致）。
2. **用一张不含敏感隐私的测试票做一次真实模型联调**（需用户在场确认使用其 ChatGPT/自定义 API 额度；用户已明确上传无需弹窗，但 agent 代为发起测试调用前仍应告知会消耗其额度）：
   - 确认用户模型 ID 支持视觉输入（例如用户自定义模型 ID 若是纯文本模型会报错）。
   - 记录真实模型返回 JSON 是否频繁触发 `ModelReceiptLine` 的严格字段白名单拒绝（不同模型爱多吐字段——如果真实模型总是多吐字段导致整批 `ListError.invalid`，需要在不放松安全的前提下调整 prompt/JSON Schema 或错误回执重试策略，而不是把金额校验删掉）。
3. **真机手测 5 分钟清单**：相机允许/拒绝、相册导入一张真实小票核对入账与撤销、无票采购后补扫差额、导出含附件备份到「文件」、删除一张原件后查看凭据详情、订单手动付款→部分签收→退款。

### M4 学习引擎（PRD v1 §7 与 v2 F07/F08/F17）

- **现有可复用资产**：
  - 采购历史 `Purchase` 有准确 `date`、`zone`、`store`、`voided`、`source`，票据商品行有 `productKey`（概念键）与包装/数量信息，`ProductMemory` 有概念与变体守卫；订单有 `inTransit` 和实收事件。
- **现有缺口 / 建模注意**：
  - `StockEvent` 目前只有 `{name, date, empty: Bool}`，**没有 `productKey`、没有“还剩多少”、没有手动周期/推迟 snoozeUntil/永不推荐字段**。做 M4 时建议给 `Book` 加**新的可选字段**（如 `preferences` / `stockObservations` / `tripPlans` 等可选 struct 数组），保持 `SchemaV1` 与 `version == 1` 兼容；不要直接改旧 `StockEvent` 的必填 Codable 字段导致旧 `inventory` 解码失败。
  - `Purchase.lines`（`Item`）里**没有存每条实购单价/行实付金额**（`Item` 无价格字段，只有 `Purchase.totalMinor` 批次总额）。如果 M4 要做“常买价格/单位价格比价（F17）”，必须先把行实付净额（含分摊折扣）落到历史行上（例如给 `Item` 加可选字段 `paidMinor: Int64?`——`Item` 加可选字段对旧 JSON 解码兼容，但要同步改 `Item` 自定义 Codable 或依赖 synthesized optional decode、检查 `merged`/`correct` 相等性与 `validate()`）。
  - 预测引擎必须按 PRD v1 §7 放 `Core/` 纯 Swift（注入 `Clock`/`Calendar` 做固定日期测试，先写 §7.3 的 12/01–12/22 → C=7、预计 12/29、提前 1 天的可复算单测 A15，以及 A16/A17/A18 的边界与反馈重算）。
  - 订单在途抑制催买（v2“已订在途暂时不催买”）：需要决定订单 `productKey` 与清单 `productKey`/`ProductMemory` 对齐后如何覆盖 `buyNow`，目前两边是割裂的。

### M5 主动提醒（PRD F09/F10）

- 当前工程**完全没有** `UserNotifications`、`CoreLocation`、`BackgroundTasks` 代码或权限声明。做 M5 时：
  - 在 `project.pbxproj` 的 `INFOPLIST_KEY_*` 或 `InfoPlist.strings` 增加定位权限说明（优先 `NSLocationWhenInUseUsageDescription`，地理围栏通知用 `UNLocationNotificationTrigger` 按 PRD 无需 Always，除非论证后台需求）。
  - 提醒调度失败**绝不能回滚真实采购事务**（PRD 5.3 明确要求）；稳定通知 ID 替换、地点去重、锁屏默认不显示具体商品名。
  - 到店提醒只能在真机实测，模拟器无法代替。

### M6 发布准备

- 若数据量/查询复杂度上来，再评估是否引入 `SchemaV2`（新增真实 SwiftData 表）+ `MigrationStage`——届时必须写迁移测试、禁止遇迁移失败删库。在那之前继续沿用 `Book` 可选字段演进成本最低。
- 补真实 XCTest/XCUITest target（或至少一个 `ShopListTests` target 跑在模拟器上测 SwiftUI 状态）、大数据性能基准、30×3 语基准集、VoiceOver/大字体审计。
- 签名：免费 Personal Team 7 天过期（当前到 2027-01-02），长期自用需到期前重签或用户决定是否加入 Apple Developer Program（不要擅自购买）。

---

## 10. 安全、隐私与 Git 红线

1. **绝不提交私人数据进 Git**：真实票据（`*.pdf`、小票照片）、`*.store*` 数据库、Keychain 凭证、`.mobileprovision` 描述文件、签名私钥、用户手机号/地址/卡号。`.gitignore` 当前忽略：`*.pdf`、`*.json`、`*.store*`、`.build/`、`DerivedData/`、`.workbuddy/` 等。
   - **特别注意 `.gitignore` 忽略了 `*.json` 和 `*.pdf`**：如果你新建测试夹具写成 `Fixtures/sample.json` 或放 PDF 进去，`git status` 看不到、`git add .` 不会加！测试夹具请写成 Swift 字符串字面量放进 `Tests/*.swift`（当前所有测试都这么做的），或修改 `.gitignore` 加白名单例外（`!Tests/Fixtures/*.json`）。票据样张 PDF 不要放进仓库，本地路径 `temp_share.pdf` 属用户私人文件，只读、勿外发（除用户明确指示外）、勿提交。
2. **不擅自提交或推送**：仓库目前 M3 改动全部未 commit。除非用户明确要求 commit / push，否则只改文件并汇报；绝不 `git reset --hard`、`git checkout -- .` 覆盖未提交成果。
3. **绝不卸载手机上的 App 来“解决安装问题”**：覆盖安装失败先查 Bundle ID、Team、描述文件过期和设备锁定状态；`devicectl device install app` 失败时先读完整错误，不要图省事 `uninstall`（卸载即清空用户真实清单和历史）。
4. **用户隐私与模型上传**：在线票据路径按用户决定无弹窗直传页面图像，代码与文档都要如实反映这一点（不要再写回“小票图片永不发送”的旧口径）；同时也不要把本地 `localText`（本机 OCR/PDF 文本）偷偷塞进模型请求。若未来要加“导入前确认”或“打码后再上传”开关，需由用户拍板，不擅自违背已记录的决策，也不擅自扩大上传范围。
5. **数据库写失败绝不虚报成功**：所有写路径最终走 `Storage.commit` 成功后才更新 `model.book`；导入/恢复/迁移失败不得清空或覆盖本机原数据。只读拷出手机数据库诊断后，务必删除 Mac 上的临时副本。

## 11. M4 build 6 第一增量（候选）
主线签名流程已合入独立 `m3-finalize`；Build 5 的 47 项测试、双平台编译与 Personal Team 签名包生成均通过，尚未验证覆盖安装。Build 6 加入 `Prediction.swift`、`PriceInsights.swift`、`Insights.swift` 与配套持久化、三语、六项回归测试；下一步验证 CI，继续完成 M4 的门店节奏、整单比价、数量证据等，再推进 M5/M6。不要把候选版编译当作真机验收。

### M4 Build 7 第二增量（候选）
已接入门店周期、库存观察（实际值与估算耗尽日期区分）、采购整单报价比较及在途覆盖提示；用户手工报价可随备份保留，旧库字段保持可选。首页出现预计补货入口，并采用后台派生计算。新增 5 个 Core 测试。下一步等待 CI 后补充失效用例/最终 M4 检查，并加入 M5 通知与计划。

## 12. M5 Build 8 候选（采购计划及主动提醒）
M4 Build 7 已验证 58 项 Core 测试、iPhone 编译和签名 IPA 生成：[CI](https://github.com/pliu2021/ShopList/actions/runs/52034185867)。M5 新增 `Reminders.swift`、`ReminderCoordinator.swift`、`Plans.swift`、`ReminderTests.swift`，存储计划/常去门店、时间/区域单次触发、权限与旅行降级、稳定 ID、防重及清单路由。三语含位置授权说明。尚未实测真机后台定位通知或时延；区域模式不承诺指定时间窗，旅行暂停保守延后。

## 13. M6 Build 9 发布准备（候选）
Build 8 63 个 Core 测试、iPhone 编译和签名成功，真机待验收。Build 9 完善无模型输入和 Siri 降级、合成三语及大量数据回归、旧库读取、数据隐私说明；CI 增加模拟器 smoke（隔离合成数据）与证据。用户已确认在线模型识别质量，无需调用其真实模型。最终交付以最新 CI 的确切结果及实际真机未测清单为准，详见 `docs/ReleaseAcceptance.md`。

Build 10 修复 Build 9 两条离线输入解析边界问题并补充回归，加入 XCUITest target/共享 scheme 和模拟器隔离库，待 Core + iPhone 签名 + 模拟器 smoke + UI 测试实际运行。

## 14. Build 12 云端结项（2026-12-27）
M4/M5/M6 代码完成本轮独立分支交付。70 项 Core、90 三语输入、30 合成票据、1000/10000/100 合成大数据往返、iPhone 签名与 iPhone Air 模拟器实际烟测通过。XCUITest 目标编译、启动、输入成功，元素查询阶段超时，完整 UI 用例未通过。最终签名包、详细证据及真机检查清单见 [ReleaseAcceptance.md](ReleaseAcceptance.md)。PR #1 未合并，后续仅按用户授权推进。

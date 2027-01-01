# ShopList 发布候选验收与部署（0.8 Build 19）
**状态：云端候选，真机尚未完成验收。** 这是分支上的增量交付，不是 App Store 发布；未合并 main。请以当前 CI 的实际证据为准。

## 0.8 Build 19 自动库存估计（2026-12-27）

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

### Build 14 真机专项验收（均待确认）

- [ ] 数量与量词独立字号；最大动态字体和 VoiceOver 下无截断。
- [ ] 录音仅取消、停止；停止自动预览，取消不修改数据；语音时不出键盘。
- [ ] 键盘仅取消、发送；键盘及下半屏模糊层不遮挡按钮，底层仍可辨认。
- [ ] 右上商店筛选，左侧滑入菜单及全部旧入口，侧滑编辑/纵向滚动不冲突。
- [ ] 首页扫描一步直达相机；拍照、相册和 PDF 保留现有处理路径，拒绝相机授权后仍可使用备用来源。

## 已有证据
- M3 Build 5：47 项 Core 测试、iPhone 与 ARM64 模拟器无签名编译、Personal Team codesign 及安装包。[CI](https://github.com/pliu2021/ShopList/actions/runs/52032936714)
- M4 Build 7：58 项 Core 测试、iPhone 编译、签名 IPA。[CI](https://github.com/pliu2021/ShopList/actions/runs/52034185867)
- M5 Build 8：63 项 Core 测试、iPhone 编译、签名 IPA。[CI](https://github.com/pliu2021/ShopList/actions/runs/52034669237)
- M6 Build 12：最终代码候选的自动化证据见下方结项记录。CI 不调用用户线上模型账户。

## 云端复现
1. GitHub Actions → iOS Signed Build → 当前分支，先运行 SwiftPM Core tests。Secrets 完整/有效时生成签名 IPA 和 .app.zip。
2. 模拟器 smoke 在独立模拟器中用合成临时 SwiftData 及离线输入，重开库并回读备份，标记 PASS 后截图。非真机实测，不代表完整 XCUITest。
3. 单测覆盖明确输入的三语合成用例和合成文本层票据；不等于扫描图像的识别率，也不等于 9 种界面/票据语言组合全实测。Astra 视觉模型实际质量由用户验证，不再使用额度。
4. 性能测试只记录 macOS runner 大量数据回环时间和大小，不能替代 iPhone Air p95 200–250ms 等设备性能指标。

## 真机覆盖安装（保留数据）
先从原 App 导出备份（如含票据及门店位置，请保存在私人位置）。下载 GitHub Actions 的 ShopList-Xcode27-signed；解压内部 `ShopList-iphoneos-signed-app.zip`。
```sh
unzip ShopList-iphoneos-signed-app.zip -d /tmp/shoplist-signed
xcrun devicectl list devices
xcrun devicectl device install app --device <DEVICE_IDENTIFIER> /tmp/shoplist-signed/ShopList.app
xcrun devicectl device process launch --device <DEVICE_IDENTIFIER> com.pengfeiliu.shoplist.dev2026
```
签名描述文件必须仍在有效期内，Team 与 Bundle ID 不变。**不得卸载旧包**。免费 Personal Team 版本需定期更新描述文件；参见 `scripts/refresh-personal-team-profile.sh`。签名不等于 App Store 发布。

## 真机验收清单（仅实测后勾选）
- [ ] 覆盖安装后确认版本、旧清单、历史、票据原件、多币种月支出与备份仍在。未通过立即停止，不清空。
- [ ] 三语界面、暗色、高对比、最大辅助手段字号与 VoiceOver；旋转、键盘与语音各自不遮挡按钮。
- [ ] 飞行模式/关闭 Apple Intelligence：手工 + 自动离线解析新增、采购确认、预测、历史、备份。
- [ ] Siri 添加/库存/清单/建议和确认取消，锁屏和重启后按系统授权准确反馈。
- [ ] 相机、相册、PDF 和导入权限拒绝；长票、缺页、取消；重复原件前置去重、补扫不重复计费。
- [ ] 模拟采购历史/数量、实测库存反馈、推迟/忽略、旅行区间重叠、按店节奏、网购实收/在途和整单报价（运费未知、晚到、规格/币种不同）。
- [ ] 通知授权/拒绝/撤销；即时未来时间提醒、编辑/取消旧请求、时区切换，点击进入最新清单。
- [ ] 实际进入门店区域、关精准定位、旅行暂停、出入区域重复：记录 OS 触发及延迟、限制和时间降级。
- [ ] 使用合成库做完整/轻量备份、截断损坏文件拒绝、清空与恢复（不对真实库做破坏性测试）。
- [ ] 实际 iPhone Air 上从启动/编辑/滚动/备份到长票峰值内存、p95 本地操作耗时，记录真实数据量与系统版本。
- [ ] 到期前刷新免费个人描述文件、签名覆盖安装。不自动购买开发者资格。

## 仍存在的明确边界
- 无实时商家价格抓取；报价由用户提供，历史价格不是实时价格。
- 采购间隔和数量推算都不是物理库存。区域提醒属一次性、无系统可靠的开始/截止窗口，暂停期间保守延后且需回前台核对。
- 所有核心数据仍是 SchemaV1 快照，新增字段可选；无不必要的跨 Schema 迁移。长期性能需真机采样。
- 自用签名产物含 provisioning profile，用户确认允许公开安装包；证书私钥、密码及真实购买资料永不公开。

## Build 10 修复与 UI 回归候选
Build 9 首轮 Core 运行失败：90 个离线短句测试中的 2 个案例产生 3 项断言问题（英文 detergent 被法语介词 de 吞掉，单数 box 未被识别）。已修正规则边界，保留原测试并增设专门回归。Build 10 加入共享 `ShopListUITest` XCUITest target，测试仅在模拟器使用隔离目录，验证离线预览、取消、保存和重新启动保留数据；CI 结果及实际截图待验证。

Build 10 的 Core 回归已成功：70 项测试函数（含参数化样例）通过；但 iOS 编译发现 QuickEntry 的 catch 内 `error` 与隐式错误变量同名，Build 11 使用 `self.error` 修复后重新验证。未把 Core 通过等同 iOS 可编译。

## Build 11 云端确认与 Build 12 修正
[Build 11 PR](https://github.com/pliu2021/ShopList/actions/runs/52037403411)的 70 个 Core 测试函数、90 条三语输入、30 张合成文本层票据、iPhone/模拟器编译均通过。模拟合成库 1000 清单项/10000 实购行/100 合成票据备份回环 0.361 秒、3,244,378 字节（macOS runner，非真机 p95）。
[Build 11 签名包](https://github.com/pliu2021/ShopList/actions/runs/52037399106)已完成签名与上传；iPhone Air 模拟器成功安装并返回 App 启动 PID，但 smoke 文件缺失，后续 XCUITest 未执行。构建日志确认 Debug 配置没有定义 DEBUG，故测试代码被条件编译排除。Build 12 将隔离测试逻辑置于显式 simulator-only 编译条件（不进入签名真机包），两处模拟器构建都添加该编译条件、捕获故障截图，重跑真实烟测和 UI 测试，不虚报成功。

### Simulator regression workflow separation (Build 12 unchanged)
Build 12's signed device artifact was generated successfully, but combined simulator/UI step ran until the 30-minute job cancellation; GitHub's cancelled job currently exposes no logs/evidence blob. This does not establish that the smoke marker or XCUITest passed. Split CI into independent `iOS Signed Build` and `iOS Simulator Regression` jobs: upload smoke proof immediately, then independently build/run the isolated UI runner with bounded timeouts. App source and Build 12 device version unchanged; no signing credentials in simulator workflow.

## 2026-12-27 03:42（巴黎时间）云端结项记录：0.6 Build 12
应用代码基线 `278a098be4b5be7528ee8de9be7992ecdbd301f8`，CI 拆分与验证提交 `ef86b4a446426bd814d410e1ecb8efdee443497b`；PR #1 为草稿，main 未改动。随后的文档更改不影响二进制。

| 检查项 | 实际证据 | 结果 |
| --- | --- | --- |
| SwiftPM Core | [签名 CI run 52043282834](https://github.com/pliu2021/ShopList/actions/runs/52043282834) | 70 个测试函数通过；包含三语 90 条输入与 30 个合成文本层票据样例 |
| 大量数据 | 同上 | 1000 清单项 / 10000 实购明细 / 100 合成票据快照，回读一致；3,244,378 bytes / 0.323174625 秒（Mac CI runner，**非 iPhone p95**） |
| iPhone SDK 编译、codesign | 同上 | Build 12 编译并签名验证通过 |
| 个人签安装包 | [ShopList-Xcode27-signed](https://github.com/pliu2021/ShopList/actions/runs/52043282834/artifacts/17949760490) | IPA + .app.zip 均上传；描述文件到 2027-01-02 15:52 巴黎时间，Artifact 7 天有效 |
| 模拟器 smoke | [独立模拟器 CI](https://github.com/pliu2021/ShopList/actions/runs/52043282998) / [截图和 marker](https://github.com/pliu2021/ShopList/actions/runs/52043282998/artifacts/17949915027) | iPhone Air 模拟器编译、安装、启动，实际 PASS offline entry storage reopen backup |
| XCUITest runner | 同上 | 编译通过，真模拟器上实际开始测试、打开键盘面板并输入 2 L Milk；等待 entry.submit 元素查询时执行卡住，15 分钟 step 超时，**没有端到端通过** |
| UI 中断证据 | [xcresult](https://github.com/pliu2021/ShopList/actions/runs/52043282998/artifacts/17950481720) | 保留；不是通过凭据。模拟器 UI 基础交互需真机再验收，不能宣称完整 UI 自动用例通过。 |

M0–M6 功能代码已完成本轮增量交付，仍称为**可安装发布候选**而不是正式经过全面真机测试的版本。保留 UI 测试以便在有稳定 Xcode/模拟器环境时复跑。云端测试不使用真实模型账户，不用真实小票，不覆盖安装用户 iPhone。签名包只适用注册设备；不要卸载旧包。如果用户发现真机故障，记录具体输入/系统状态后继续修复，不擅自删除数据。

## 0.8 Build 22 原生切换与抽屉手势回归修复（2026-12-28）

Build 21 的模拟器实际编译、安装、启动正常，UI 3/5 通过；原生分段拖动及抽屉反向关闭未通过，签名任务在执行前取消。Build 22 保持 SwiftUI 原生 Liquid Glass 图标 Picker，将抽屉开启手势限定于页面内容，关闭手势绑定抽屉及遮罩，避免导航栏与原生分段选择器竞争；结束时从真实手势判定吸附而不依赖可能提前重置的瞬态偏移。保留双向拖动、按键/遮罩关闭、库存估计、左滑清零与重启检查；UI 测试加入真实慢速拖动、拖动截图和异步消失等待，不用点按替代失败的拖动。未更改模型、数据、签名配置；Build 22 CI 结果待验证。

## 历史：0.8 Build 21 系统原生 Liquid Glass 图标分段控件（2026-12-27）

按真机反馈，废弃 Build 20 自绘的胶囊和手势模拟，改为 iOS 26+ SwiftUI 原生 `Picker(.segmented)`，两个选项显式使用 SF Symbols 图标、VoiceOver 三语名称，由系统提供真正的 Liquid Glass 选中滑块、拖动、按压、吸附和减少动态效果适配；不使用自制填充、阴影、模糊或固定高度。保持导航栏内原有位置和两页数据逻辑，未修改在线模型、签名或数据库。UI 回归明确查询原生分段控件，覆盖左右拖动与点按并保存截图；视觉及手感以真机验收和实际 CI 结果为准。苹果参考：[Build a SwiftUI app with the new design](https://developer.apple.com/videos/play/wwdc2025/323/)（系统分段 Picker 在交互时自动变为 Liquid Glass）。

## 历史：0.8 Build 20 横向跟手切换滑块（2026-12-27）

按真机反馈，将文字分段 Picker 换为单个 SwiftUI 胶囊轨道和可连续拖动的选中滑块（清单、库存均含 SF Symbols 图标及三语文案）；松手按位置/速度吸附、轻点也可切换、选中触觉反馈，VoiceOver 支持可调操作和直接切换，减少动态效果设置得到尊重。共用工具栏保持滑块在两页切换时不重建。新增 UI 回归以双向实际拖动和点按进入两页，复用合成库存数据。未改变库存逻辑、数据、模型调用、签名配置；真机视觉与交互待验收，CI 结果以实际输出为准。

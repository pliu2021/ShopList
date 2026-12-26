# ShopList · iPhone 离线购物清单

一个本地优先、支持三语的 iPhone 购物清单应用，使用 SwiftUI、SwiftData 与 Swift 6 构建。

平时用语音或键盘随手记下一句话，由模型解析为结构化清单操作，确认后写入清单；到店勾选、拖动结账，并可按商店整理采购。默认使用 Apple 端侧能力离线运行，也可按需接入自定义 API 或 ChatGPT。

![iOS](https://img.shields.io/badge/iOS-26.0%2B-black) ![Swift](https://img.shields.io/badge/Swift-6-orange) ![License](https://img.shields.io/badge/license-MIT-blue)

## 功能亮点

- **自然语言录入**：支持语音（Apple Speech 本机离线识别）和键盘输入，覆盖普通话、英语、法语。识别结果可修改，模型给出的变更会先预览，**经用户确认后才写入清单**。
- **不做规则猜测**：没有隐藏的关键词拆句或同义词替换后备逻辑——模型不可用时，可选择手动单条录入（原文作为商品名预览），也可直接编辑结构化字段。
- **模型来源可选**：
  - **Apple 端侧模型**（默认）：使用 Foundation Models，配合 Apple Speech 离线语音识别。
  - **自定义 API**：支持兼容 OpenAI Chat Completions 或 Responses 的 HTTPS 接口（需支持函数调用 / tool calling）。
  - **ChatGPT**：通过「Continue with ChatGPT」在系统浏览器中授权，使用符合资格账户的套餐额度。
- **Siri 与快捷指令**：内置 5 个 App Intents（添加商品、朗读清单、库存反馈、查看补货建议、打开应用），并提供三语触发短语。写入类指令需要系统认证并确认预览。
- **采购与结账**：按商店筛选清单；点商品入篮，向右拖动底部购物车完成无票结账；支持部分购买、事后更正实购量（剩余量回到待购清单）和本次运行内的单步撤销。
- **库存反馈与补货建议**：可记录「某物用完了」，补货建议仅依据明确用完且之后未购入的记录。
- **本地备份与恢复**：支持导出/导入备份（含已撤销交易与备注），恢复前展示条目数量并需确认覆盖，备份文件上限 32 MiB。
- **三语界面**：简体中文、English、Français，跟随系统的应用语言设置。

## 隐私与安全设计

- **本地优先**：清单与采购数据保存在本机 SwiftData 中，无自建服务器、无账号体系、无广告与遥测。
- **凭据隔离**：API 密钥与 OAuth 令牌仅保存在本机钥匙串（`ThisDeviceOnly`，不同步、不进入购物备份）。更换接口地址需重新填写密钥。
- **最小数据外发**：默认使用端侧模型，不主动联网调用第三方服务。选择在线模型时，服务商会收到你提交的文本或语音转写；**清单读取权限默认关闭**，开启后模型才能分页查询当前商品（不会自动发送录音、备注、历史、小票或备份）。
- **权限收敛**：模型通过 `readList` / `editList` 两个工具交互，不持有数据库句柄。历史、付款、清空、导出等操作未开放给模型；所有写入需用户确认，且清单在预览后发生变化时会拒绝过期请求。
- **网络安全**：自定义接口强制 HTTPS、禁止 URL 内嵌账号密码、拒绝自动重定向、不保存 Cookie，响应体上限 4 MiB。
- 本应用不会读取桌面端 Codex 的授权凭据。

## 系统要求

- iOS 26.0+ / Xcode 26+ / Swift 6
- 使用 Apple 端侧模型需设备支持 Apple Intelligence（不可用时仍可手动录入或改用其他模型来源）
- 离线语音识别需本机已下载对应语言的识别资源
- 运行单元测试：macOS 15+（核心逻辑通过本地 Swift Package 在 macOS 上测试）

## 构建与运行

### 在 Xcode 中运行（真机）

1. 克隆仓库并用 Xcode 打开 `ShopList.xcodeproj`：

   ```sh
   git clone https://github.com/pliu2021/ShopList.git
   cd ShopList
   open ShopList.xcodeproj
   ```

2. 在 target **ShopList → Signing & Capabilities** 中选择你自己的 **Team**，并将 **Bundle Identifier** 改为可注册的唯一标识（仓库内保留的是开发配置，不能直接用于你的开发者账号签名）。
3. 连接已开启「开发者模式」并信任的 iPhone，选择设备运行。

> 请勿直接卸载装有数据的旧版本，以免丢失本地清单；如需清理请先导出备份。

### 命令行构建与测试

测试 target 位于本地 Swift Package（`Package.swift`），与 iOS App 共用 `ShopList/Core` 源码：

```sh
# 运行核心逻辑单元测试（当前 19 项）
swift test

# 无签名构建 iPhone Debug 包
xcodebuild -project ShopList.xcodeproj -target ShopList -configuration Debug \
  -sdk iphoneos SYMROOT="$PWD/.build/products" OBJROOT="$PWD/.build/intermediates" \
  CODE_SIGNING_ALLOWED=NO build
```

构建产物位于 `.build/products/Debug-iphoneos/ShopList.app`。在限制嵌套沙箱的环境中运行 SwiftPM 时，可为 `swift test` 加上 `--disable-sandbox`。

## 模型设置

在 App 内打开右上角「⋯」→「购物助手」→「模型来源」。保存后，App 内输入和快捷指令共用同一模型来源；请求失败时**不会**自动切换到其他服务。

- **自定义 API 地址**：支持以 `/v1` 结尾的基础地址（会自动追加 `/chat/completions` 或 `/responses`），也可粘贴完整接口地址；不会自动补 `/v1`。
- **测试连接**：保存前可用虚构的「两瓶水」请求测试连通性与工具调用，不会读写本机清单（在线模型可能消耗少量额度）。测试成功后仍需点击「保存」。
- **清除与退出**：清空购物记录、退出 ChatGPT 账户、移除 API 配置相互独立。退出 ChatGPT 会移除本机令牌并尝试撤销服务端会话；换设备后需重新配置模型与凭据。请勿将密钥放入 URL、源码或截图。

ChatGPT 登录相关说明参考官方文档：[Sign in with ChatGPT 授权流程](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) 与 [预览限制](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)。

## 语音与快捷指令示例

| 语言 | 添加商品 | 库存反馈 | Siri 触发短语示例 |
|---|---|---|---|
| 中文 | 加两升牛奶、鸡蛋和面包 | 咖啡喝完了 | 用 ShopList 添加商品 |
| English | Add two litres of milk and eggs | We’re out of coffee | Add items to ShopList |
| Français | Ajoute deux litres de lait et pain | Il n’y a plus de café | Ajouter des articles dans ShopList |

## 项目结构

```text
ShopList/                 iOS 应用源码
  Home.swift              应用入口（@main）、首页与底部输入/购物篮交互
  Assistant.swift         进程内模型工具（readList / editList）与请求编排
  SpeechInput.swift       Apple Speech 语音识别
  VoiceComposer.swift     语音/键盘共用输入面板
  Intents.swift           5 个 App Intents 与 App Shortcuts 注册
  ChatLogin.swift         ChatGPT 浏览器授权与本地回调
  ProviderSettings.swift  模型来源与 API 配置界面
  Backup.swift            备份导入导出界面
  Core/                   核心领域逻辑（清单、结账、存储、远程协议、权限与校验）
  *.lproj/                简体中文、英语、法语本地化资源
Tests/                    Swift Package 单元测试（持久化、采购分配、备份、工具权限、在线协议模拟）
docs/v2/                  v2 产品规格、技术架构与验收矩阵
Package.swift             本地 Swift Package（ShopCore），供 macOS 测试复用核心代码
```

## 当前状态与已知限制

当前为 **0.2 开发版**，核心逻辑已有 19 项自动化测试覆盖（含磁盘持久化、采购分配、备份恢复、工具权限与回滚、在线接口协议模拟等；在线接口测试使用模拟响应，不代表真实账户已联通）。

以下内容仍需真机回归验证或尚未完成，欢迎了解现状后再试用：

- 真实设备上的 Siri、锁屏执行、语音路由与模型解析效果
- 强退、低磁盘空间、跨进程并发、三语布局与辅助功能适配
- 大列表下的 SwiftData 快照性能与跨版本迁移；恢复替换失败后的自动回退与跨进程持久撤销
- PRD 规划中的小票/订单导入（M3）、周期预测与比价（M4）、提醒（M5）等后续里程碑尚未实现（当前补货建议仅基于手动「用完」反馈）

## 文档

- [v2 产品规格](docs/v2/PRD.md)
- [技术架构与评审](docs/v2/Architecture.md)
- [里程碑与验收矩阵](docs/v2/Acceptance.md)
- [原始 PRD v1.0](iPhone_Shopping_Assistant_PRD.md)

## License

本项目基于 [MIT License](LICENSE) 开源。

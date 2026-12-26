# ShopList · AI 购物清单 / AI Shopping List / Liste de courses IA

![iOS](https://img.shields.io/badge/iOS-26.0%2B-black) ![Swift](https://img.shields.io/badge/Swift-6-orange) ![Models](https://img.shields.io/badge/Models-ChatGPT%20%7C%20Custom%20API%20%7C%20On--device-blue) ![License](https://img.shields.io/badge/license-MIT-green)

**语言 / Language / Langue：** [简体中文](#zh) · [English](#en) · [Français](#fr)

---

<a id="zh"></a>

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
- **库存反馈与补货线索**：可记录「某物用完了」，补货建议仅依据明确用完且之后未购入的记录，不虚构剩余天数。
- **本地存储与备份**：清单和采购历史保存在本机 SwiftData，支持导出/导入备份文件（上限 32 MiB，覆盖前展示条目数量并二次确认）。

### 🚀 快速上手

1. **环境要求**：iOS 26.0+，Xcode 26+，Swift 6。使用在线模型时，手机需能正常访问你所配置的模型服务商。
2. **下载与签名运行**：

   ```sh
   git clone https://github.com/pliu2021/ShopList.git
   cd ShopList
   open ShopList.xcodeproj
   ```

   在 target **ShopList → Signing & Capabilities** 中选择你自己的 **Team**，并将 **Bundle Identifier** 改为你的唯一标识（仓库内为开发配置，不能直接用于他人签名）。连接已开启「开发者模式」并信任的 iPhone 运行即可。
3. **首次使用：配置在线模型（国行 iPhone 必做）**：
   - 应用内模型来源默认为「Apple 端侧模型」，在未支持 Apple Intelligence 的设备上显示不可用。
   - 打开右上角「⋯」→「购物助手」→「模型来源」，选择 **ChatGPT**（按提示在浏览器完成授权并选择模型）或 **自定义 API**（选择 Chat Completions 或 Responses，填写 HTTPS 基础地址或完整接口地址、API Key 和模型 ID）。
   - 建议先点「测试连接与工具调用」（发送虚构的「两瓶水」请求，不读写本机清单，可能消耗少量额度），通过后点击右上角「保存」。保存后 App 和快捷指令共用该模型来源，请求失败时不会自动切换到其他服务。

> 自定义 API 地址说明：若填写以 `/v1` 结尾的基础地址，会自动追加 `/chat/completions` 或 `/responses`；也可直接粘贴与所选协议一致的完整接口地址。不会自动补 `/v1`。更换接口地址时需要重新填写 API Key（防止旧密钥泄露给新域名）。

### 🔒 隐私与安全

- **数据存在本机**：清单与采购记录保存在本机 SwiftData，无自建服务器、无账号体系、无广告与遥测。
- **凭据只进钥匙串**：API Key、OAuth 令牌均保存在 iOS 钥匙串（`ThisDeviceOnly`，不随 iCloud 同步、不写入购物备份）。更换设备需重新配置。退出 ChatGPT 会删除本机令牌并尝试撤销服务端会话。
- **最小化外发数据**：使用在线模型时，服务商会收到你提交的原文或语音转写文本。**清单读取权限（`readList`）默认关闭**——关闭时模型无法查询你的清单内容；开启后模型也只能按页查询当前商品行（每页 20 条），**永远不会自动发送录音、备注、采购历史、小票或备份文件**。
- **网络安全加固**：自定义接口强制 HTTPS，禁止 URL 内嵌账号密码，拒绝自动重定向，使用无 Cookie/无缓存的临时会话，响应体上限 4 MiB。ChatGPT 登录使用 PKCE、nonce 与 JWKS 签名校验。本应用不读取桌面端 Codex 的登录凭据。
- **备份未加密**：导出的备份文件包含已撤销交易和备注，本身未加密，请妥善保管。备份恢复为整体覆盖（先预览数量再确认），暂不支持合并恢复。

### 🛠 命令行构建与测试

核心逻辑位于 `ShopList/Core`，同时作为本地 Swift Package（`Package.swift`）供 macOS 单元测试直接复用：

```sh
# 运行核心逻辑与在线协议测试（当前 19 项全部通过）
swift test

# 无签名构建 iPhone Debug 包
xcodebuild -project ShopList.xcodeproj -target ShopList -configuration Debug \
  -sdk iphoneos SYMROOT="$PWD/.build/products" OBJROOT="$PWD/.build/intermediates" \
  CODE_SIGNING_ALLOWED=NO build
```

构建产物位于 `.build/products/Debug-iphoneos/ShopList.app`。在限制嵌套沙箱的环境中运行 SwiftPM 时，可为 `swift test` 添加 `--disable-sandbox`。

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
  Core/                   清单、采购分配、存储、备份与权限校验等核心逻辑
  *.lproj/                简体中文、English、Français 本地化资源
Tests/                    Swift Package 单元测试
docs/v2/                  v2 产品规格、技术架构与验收矩阵（中文）
```

### 📌 当前状态与已知限制

当前为 **0.2 开发版**。19 项自动化测试覆盖持久化、采购分配、备份恢复、工具权限与回滚，以及模拟响应下的在线协议和流式中断处理（模拟测试不代表真实账号已经联通，请用 App 内「测试连接与工具调用」验证你的服务商）。

仍需真机进一步验证或尚未实现的范围：真机 Siri / 锁屏执行效果、不同在线服务商的工具调用兼容性、大列表快照性能与跨版本迁移；PRD 中的小票/订单导入（M3）、统计周期预测与比价（M4）、定时与到店提醒（M5）尚未开发（当前补货建议基于手动「用完」反馈）。请勿卸载装有数据的旧版本以免丢失清单，清理前请先导出备份。

📖 相关文档（中文）：[v2 产品规格](docs/v2/PRD.md) · [技术架构](docs/v2/Architecture.md) · [验收矩阵](docs/v2/Acceptance.md) · [原始 PRD v1.0](iPhone_Shopping_Assistant_PRD.md)

---

<a id="en"></a>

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
- **Inventory feedback & restock hints**: Report items as "used up"; restock suggestions rely only on explicit out-of-stock reports not followed by a purchase — never made-up countdown days.
- **Local storage & backup**: Lists and history live in on-device SwiftData. Export/import unencrypted backups (up to 32 MiB) with item-count preview and confirmation before overwrite.

### 🚀 Getting Started

1. **Requirements**: iOS 26.0+, Xcode 26+, Swift 6. Online models require network access from your phone to your chosen provider.
2. **Build & run on device**:

   ```sh
   git clone https://github.com/pliu2021/ShopList.git
   cd ShopList
   open ShopList.xcodeproj
   ```

   In **ShopList target → Signing & Capabilities**, select your own **Team** and change **Bundle Identifier** to a unique value you can register (the repo ships with development settings). Run on a trusted iPhone with Developer Mode enabled.
3. **First launch — choose an online model (required on mainland China iPhones)**:
   - The model source defaults to **Apple on-device model**, which reports unavailable on devices without Apple Intelligence.
   - Open `⋯` (top right) → **Shopping assistant** → **Provider**, and pick **ChatGPT** (authorize in browser and choose a model) or **Custom API** (choose Chat Completions or Responses, enter the HTTPS base/endpoint URL, API key, and model ID).
   - Tap **Test connection and tools** (sends a fictional "two bottles of water" request without touching your real list; may use a small amount of quota), then tap **Save**. The app and Shortcuts share this source and never silently fall back to another provider on failure.

> Custom API URL rules: a base URL such as `https://api.openai.com/v1` automatically gets `/chat/completions` or `/responses` appended; you may also paste the full endpoint URL matching the selected protocol. `/v1` is never added automatically. Changing the URL requires re-entering the API key so credentials are never leaked to a new host.

### 🔒 Privacy & Security

- **Local-first data**: Lists and purchases stay in local SwiftData. No developer-run backend, no accounts, no ads, no telemetry.
- **Keychain-only credentials**: API keys and OAuth tokens are stored in the iOS Keychain (`ThisDeviceOnly` — never synced via iCloud and never included in shopping backups). Reconfigure on a new device. Signing out of ChatGPT removes local tokens and attempts server-side revocation.
- **Minimal data sharing**: Online providers receive the text you submit or your voice **transcript**. **List read access (`readList`) is off by default** — when off, the model cannot query your list; when enabled, it can only read paginated list rows (20 per page). **Audio recordings, notes, purchase history, receipts, and backups are never sent automatically.**
- **Hardened networking**: HTTPS-only endpoints, credentials forbidden in URLs, redirects blocked, ephemeral sessions without cookies or caching, 4 MiB response cap. ChatGPT OAuth uses PKCE, nonce, and JWKS signature verification. The app never reads desktop Codex credentials.
- **Unencrypted backups**: Exported backups contain voided transactions and notes and are not encrypted — keep them somewhere safe. Restore overwrites the whole list after showing item counts (no merge restore yet).

### 🛠 Command-Line Build & Test

Core logic in `ShopList/Core` is also exposed as a local Swift Package (`Package.swift`) so tests run directly on macOS:

```sh
# Run core & online protocol unit tests (19 tests, all passing)
swift test

# Build unsigned iPhone Debug app
xcodebuild -project ShopList.xcodeproj -target ShopList -configuration Debug \
  -sdk iphoneos SYMROOT="$PWD/.build/products" OBJROOT="$PWD/.build/intermediates" \
  CODE_SIGNING_ALLOWED=NO build
```

Output: `.build/products/Debug-iphoneos/ShopList.app`. Pass `--disable-sandbox` to `swift test` in environments that disallow nested sandboxes.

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
  Core/                   List, cart allocation, storage, backup & permission logic
  *.lproj/                Simplified Chinese, English, and French localizations
Tests/                    Swift Package unit tests
docs/v2/                  v2 PRD, architecture & acceptance matrix (in Chinese)
```

### 📌 Status & Known Limitations

Currently version **0.2 (development)**. 19 automated tests cover persistence, purchase allocation, backup/restore, tool permissions & rollback, and mocked online protocol/streaming handling (mock tests don't prove live account connectivity — use **Test connection and tools** for your provider).

Still requiring on-device verification or not yet implemented: real-device Siri / lock-screen behavior, tool-calling quirks across third-party providers, large-dataset snapshot performance and cross-version migrations. Receipt/order import (M3), statistical restock forecasting & price comparison (M4), and scheduled/geofence reminders (M5) from the PRD are not built yet (restock hints currently rely on manual "used up" reports). Do not delete a previous install containing data — export a backup first.

📖 Design docs (in Chinese): [v2 PRD](docs/v2/PRD.md) · [Architecture](docs/v2/Architecture.md) · [Acceptance Matrix](docs/v2/Acceptance.md) · [Original PRD v1.0](iPhone_Shopping_Assistant_PRD.md)

---

<a id="fr"></a>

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
- **Retour sur le stock et pistes de réappro** : signalez un article « terminé » ; les suggestions de réapprovisionnement se basent uniquement sur les articles signalés épuisés et non rachetés depuis — jamais sur des jours restants inventés.
- **Stockage local et sauvegardes** : listes et historiques conservés dans SwiftData sur l'appareil. Export/import de sauvegardes non chiffrées (32 MiB max.) avec aperçu du nombre d'éléments et confirmation avant écrasement.

### 🚀 Démarrage rapide

1. **Prérequis** : iOS 26.0+, Xcode 26+, Swift 6. Les modèles en ligne nécessitent que votre iPhone puisse joindre le fournisseur choisi.
2. **Compiler et lancer sur iPhone** :

   ```sh
   git clone https://github.com/pliu2021/ShopList.git
   cd ShopList
   open ShopList.xcodeproj
   ```

   Dans **cible ShopList → Signing & Capabilities**, sélectionnez votre propre **Team** et remplacez le **Bundle Identifier** par un identifiant unique à vous (le projet contient une configuration de développement). Exécutez sur un iPhone de confiance avec le mode Développeur activé.
3. **Premier lancement — choisir un modèle en ligne (indispensable sur les iPhone de Chine continentale)** :
   - Par défaut, la source de modèle est le **modèle local Apple**, indiqué comme indisponible sur les appareils sans Apple Intelligence.
   - Ouvrez « ⋯ » (en haut à droite) → **Assistant de courses** → **Fournisseur**, puis choisissez **ChatGPT** (autorisez dans le navigateur et sélectionnez un modèle) ou **API personnalisée** (choisissez Chat Completions ou Responses, saisissez l'URL HTTPS de base ou complète, la clé API et l'identifiant du modèle).
   - Touchez **Tester la connexion et les outils** (envoie une demande fictive de « deux bouteilles d'eau » sans lire ni modifier votre liste ; peut consommer un petit quota), puis **Enregistrer**. L'app et les Raccourcis utilisent cette même source, sans bascule automatique vers un autre service en cas d'échec.

> Adresses d'API personnalisées : une adresse de base comme `https://api.openai.com/v1` voit automatiquement `/chat/completions` ou `/responses` ajouté ; vous pouvez aussi coller l'URL complète correspondant au protocole choisi. `/v1` n'est jamais ajouté automatiquement. Tout changement d'URL impose de ressaisir la clé API afin de ne jamais envoyer un ancien secret à un nouveau domaine.

### 🔒 Confidentialité et sécurité

- **Données locales** : listes et achats restent dans SwiftData sur l'appareil. Aucun serveur dédié à l'app, aucun compte à créer, aucune publicité ni télémétrie.
- **Secrets dans le trousseau** : clés API et jetons OAuth sont stockés dans le Trousseau iOS (`ThisDeviceOnly` — jamais synchronisés via iCloud ni inclus dans les sauvegardes de courses). Reconfiguration nécessaire sur un nouvel appareil. La déconnexion de ChatGPT supprime les jetons locaux et tente leur révocation côté serveur.
- **Données minimales transmises** : le fournisseur en ligne reçoit le texte que vous saisissez ou la **transcription** de votre voix. **La lecture de la liste (`readList`) est désactivée par défaut** — lorsqu'elle est coupée, le modèle ne peut pas interroger votre liste ; lorsqu'elle est activée, il ne lit que des lignes paginées (20 par page). **Les enregistrements audio, notes, historiques d'achat, tickets de caisse et sauvegardes ne sont jamais envoyés automatiquement.**
- **Réseau renforcé** : HTTPS obligatoire, identifiants interdits dans les URL, redirections refusées, sessions éphémères sans cookies ni cache, réponses limitées à 4 MiB. OAuth ChatGPT avec PKCE, nonce et vérification de signature JWKS. L'app ne lit jamais les identifiants Codex de bureau.
- **Sauvegardes non chiffrées** : les sauvegardes exportées contiennent les transactions annulées et les notes et ne sont pas chiffrées — conservez-les en lieu sûr. La restauration écrase l'intégralité après aperçu des quantités (pas de fusion pour le moment).

### 🛠 Compilation et tests en ligne de commande

La logique métier de `ShopList/Core` est également exposée comme paquet Swift local (`Package.swift`) afin d'exécuter les tests directement sous macOS :

```sh
# Lancer les tests unitaires (logique métier et protocoles en ligne — 19 tests, tous verts)
swift test

# Compiler l'app iPhone Debug sans signature
xcodebuild -project ShopList.xcodeproj -target ShopList -configuration Debug \
  -sdk iphoneos SYMROOT="$PWD/.build/products" OBJROOT="$PWD/.build/intermediates" \
  CODE_SIGNING_ALLOWED=NO build
```

Produit généré : `.build/products/Debug-iphoneos/ShopList.app`. Ajoutez `--disable-sandbox` à `swift test` dans les environnements interdisant les bacs à sable imbriqués.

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
  Core/                   Logique de liste, achats, stockage, sauvegarde et permissions
  *.lproj/                Ressources en chinois simplifié, anglais et français
Tests/                    Tests unitaires du paquet Swift
docs/v2/                  PRD v2, architecture et matrice d'acceptation (en chinois)
```

### 📌 État du projet et limites connues

Version actuelle : **0.2 (développement)**. 19 tests automatisés couvrent la persistance, la répartition des achats, la sauvegarde/restauration, les permissions d'outils et le retour arrière, ainsi que les protocoles en ligne et l'interruption de flux sur réponses simulées (ces tests simulés ne prouvent pas la connexion à un compte réel — utilisez **Tester la connexion et les outils**).

Encore à vérifier sur appareil ou non implémenté : comportement réel de Siri et de l'écran verrouillé, compatibilité fine des outils selon les fournisseurs tiers, performances des instantanés sur de très grandes listes et migrations entre versions. L'import de tickets/commandes (M3), les prévisions statistiques de consommation et la comparaison de prix (M4), ainsi que les rappels programmés ou géolocalisés (M5) décrits dans le PRD ne sont pas encore développés (les suggestions de réappro reposent actuellement sur les signalements manuels « épuisé »). Ne désinstallez pas une ancienne version contenant des données — exportez d'abord une sauvegarde.

📖 Documentation de conception (en chinois) : [PRD v2](docs/v2/PRD.md) · [Architecture](docs/v2/Architecture.md) · [Matrice d'acceptation](docs/v2/Acceptance.md) · [PRD v1.0 original](iPhone_Shopping_Assistant_PRD.md)

---

## License / 许可证 / Licence

[MIT License](LICENSE) © 2026 pliu2021

# F4 Destination Integrations — 开发设计

> 文档类型：开发设计<br>
> 文档状态：已验收<br>
> 设计日期：2026-11-26<br>
> 对应文档：[产品设计](product-design.md)<br>
> 实现基线：`a728b70`

## 设计摘要与关键决策

在现有 `CaptureCoordinator` 的草稿保存屏障与发送状态上增加目标路由，保留 F2 成功后清草稿、失败后可重试的语义。Apple Notes 通过其脚本字典创建笔记；Todoist 通过 API v1 Quick Add 创建任务。后台设置保存默认目的地；`@destination` 仅在请求冻结前覆盖本次路由，指令只从交付副本删除，不改持久化草稿。F4 不接入 LLM 或自行解析待办日期。

## 技术决策简表

| 能力 | 当前方案 | 验证状态 |
| --- | --- | --- |
| 路由 | 后台持久化默认目的地，编辑器提供跟随光标的候选，明确确认后创建单次路由标签 | 文本输入、候选确认、转回正文和草稿恢复受回归覆盖 |
| Apple Notes | Apple Events 选择账户与文件夹并写入 HTML；macOS 26 起使用 Markdown 导入保留原生 Checklist | Apple Development 签名包通过默认／指定 iCloud 文件夹写入、权限拒绝后重试和原生 Checklist 实测 |
| Todoist | `POST /api/v1/tasks/quick`；首行作为任务文本，后续行传入描述 | 实机确认多行描述；测试账号将未识别的中文「明天」保留在任务标题 |
| Todoist 默认字段 | 后台可选默认 project 与 priority；正文显式 `#project`／`p1`～`p4` 优先 | 真实账户验证项目落点和优先级覆盖；项目重名、失效和返回 ID 不匹配由模拟 API 回归覆盖 |
| 凭据 | Todoist OAuth 授权码 + PKCE；访问／刷新 token 存 Keychain，校验实际授予的 scope | 已实现；本机探针通过交换和刷新，正式 HTTPS 回调及应用内登录纳入发布验收 |
| 失败恢复 | 复用 F1 草稿与 F2 保存屏障、发送状态；结果不明保留草稿并提示核对目标 | 已实现；实机验证权限拒绝、未连接、超限及连按 Return；跨重启交付记录属 F7 |

## 现有实现与改造范围

`CaptureState.swift` 定义 `CaptureDestination` 和 `CaptureDestinationRoute`。`CaptureCoordinator.swift` 持久化发送偏好，提交时解析路由、冻结请求、等待 `CaptureDraftStore.flush()`，并阻止重复提交。`PomeloRuntime.swift` 注入 Obsidian 与 `DestinationDelivery.swift` 中的 `AppleNotesDelivery`、`TodoistDelivery`。`ContentView.swift` 提供默认目的地、Notes 文件夹和 Todoist 设置；`CaptureEditor.swift` 和 `CapturePanelView.swift` 接入 `@` 建议与按键处理。

请求携带冻结后的目标、原草稿修订号和交付内容。编辑器只在用户确认候选时为对应的 `CaptureRun` 写入 `destination`。旧草稿缺少此字段时读作正文。路由读取结构化字段，从交付副本移除已确认标签和相邻分隔空格。不同目标并存时保留草稿并阻止外部写入。默认目标从应用数据目录读取，缺省为 Obsidian。

候选由光标前的独立 `@` 前缀驱动，显示在随光标定位的非主窗口中，编辑器保持焦点。上下方向键进入候选，Return 仅在已有选中项时确认，其余情况沿用发送。左右键继续移动光标，Escape 关闭候选，输入法 marked text 优先。TextKit 根据已确认标签的文本属性绘制随系统外观变化的圆角灰底。标签使用等宽字，保留正文颜色。Backspace 和「转为正文」清除路由属性与样式，转换支持撤销并随草稿保存。

## 接口与格式

**Notes。** 本机 `sdef /System/Applications/Notes.app` 显示 `default account`、账户的 `default folder`、账户／文件夹的 `id`、文件夹下的笔记集合，以及 `note` 的 HTML `body`、只读 `plaintext`。因此可在后台列出账户及文件夹，保存选定 account ID／folder ID；未选择则在发送时取 Notes 默认账户／文件夹。适配器以安全的 HTML 编码构造正文，映射现有 `CaptureDocument` 的 body／h1／h2、粗体／斜体、项目符号／有序列表和 Checklist；Editor 当前不支持表格、附件、下划线或高亮，F4 不补造这些格式。Notes 的 HTML 接口会把复选框降为普通列表。macOS 26 的 Markdown 导入保留原生可点击 Checklist；较早系统通过 HTML 写入勾选字符。避免把用户文本拼进 AppleScript 源码；用 Apple Event 参数传值或等价的可靠转义机制。创建后取得笔记 ID 并核对所在文件夹才视为成功；已选文件夹失效时不回退默认文件夹。配置 `NSAppleEventsUsageDescription`；若启用 App Sandbox，还需目标应用的自动化 entitlement，并复验签名包。拒绝授权、找不到可写账户／文件夹、脚本错误都返回可理解的失败。不得直接写 Notes 数据库。Apple 的 [NSAppleScript 文档](https://developer.apple.com/documentation/foundation/nsapplescript)与[自动化用途说明](https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription)说明了执行和权限要求；[Notes 用户指南](https://support.apple.com/en-mide/guide/notes/apd1955d3b21/mac)说明了格式能力，但脚本写入保真仍须实机确认。

**Todoist。** 使用 `URLSession` 向 `https://api.todoist.com/api/v1/tasks/quick` 发 JSON 请求，`Authorization: Bearer` 从 Keychain 中的 OAuth token 读取，检查 HTTP 状态及返回任务 ID。Quick Add 的 `text` 支持日期、`#project`、`@label`、优先级和结尾 ` // description`；其解析失败仍可能创建任务。多行任务按首行 + ` // ` + 后续段落传入。真实任务已确认换行保留，Markdown 混排留待发布补测。参见 [Todoist API v1](https://developer.todoist.com/api/v1/)；URL scheme 只打开预填 Quick Add，无法直接提交，不作为交付方案。请求超时或连接中断时，服务端可能已创建任务，UI 应提示“结果未确认，请先检查 Todoist”，不自动重试；401、403、明确的校验错误可安全提示配置／修改。不得把 token 或正文写进日志。

连接流程采用 Todoist [OAuth 授权码与 PKCE](https://developer.todoist.com/api/v1/)：后台发起登录，使用 `state`／PKCE 校验回调并交换 token，只在 Keychain 保存访问与刷新 token，按到期时间刷新；断开连接时清除本地凭据。需要读取项目并创建任务，申请 `data:read_write`，并检查实际授予的 scope；仅 `task:add` 不足以列出项目。官方提供面向桌面 public client 的 Client ID Metadata Document，可避免把 `client_secret` 打包进 App，应用使用 `ASWebAuthenticationSession` 的 HTTPS 回调，发布部署要求见下文。个人 API token 仅供隔离开发测试，不作为面向用户的连接方式。Apple Notes 不需要外部账户 token，使用本机 Apple Events；配置 `NSAppleEventsUsageDescription` 和正式签名所需 entitlement，用户在 macOS 自动化授权提示中批准 Pomelo 控制 Notes。

官方 [Quick Add API](https://developer.todoist.com/api/v1/) 已确认文本语法：自然语言日期、`#project`、有项目时的 `/section`、`p1`～`p4`、`+assignee`、`{deadline}`、`!reminder`、末尾 ` // description`；API 页面仍列 `@label`。较新的 [Todoist Quick Add 帮助](https://www.todoist.com/help/todoist/features/use-task-quick-add-in-todoist-va4Lhpzz)推荐 `%label`，并称 `@label` 将在 2026 年底停用，因此 UI 示例优先 `%label`，旧写法只按 Todoist 当前解析结果兼容。API 的 `meta: true` 可返回具体解析字段，用于测试与必要的结果核对；未解析语法仍可能留下任务。Quick Add 没有独立的 `project_id`、`priority` 或 `description` JSON 参数；其 `note` 参数是任务评论，不能代替 Description。相比之下，[Create Task](https://developer.todoist.com/api/v1/) 明确有 `content`、`description`、`project_id`、`priority` 等字段，但不承诺对 `content` 执行 Quick Add 的全文解析。这些接口边界已由官方文档确认，无需等测试账户才能定性。

后台设置从 Todoist API 读取可选项目并保存稳定的 project ID；默认优先级提供“遵循 Todoist 默认”及 p1～p4。发送时先识别用户显式 `#project` 与 `p1`～`p4`，仅对缺失的字段应用默认值；不得覆盖正文明确指定的值。Quick Add 请求在 `text` 中合成缺失的默认语法。发送前按已保存 ID 解析项目当前名称并检查重名或失效，创建后按返回项目 ID 确认落点。Capture 的 [Todoist 集成说明](https://sir.studio/capture/integrations/todoist)可作为设置体验参考，但它并未提供默认项目；[Apple Notes 集成](https://sir.studio/capture/integrations/apple-notes)则通过 Shortcuts，F4 的 Apple Events 方案仍需独立实测。

发送前按 Todoist [用量限制](https://www.todoist.com/help/account-and-billing/plans/usage-limits-in-todoist-e5rcSY)校验任务名 500 字符、描述 16,383 字符；另一篇 Todoist 描述说明写 16,384，因此采用较低值直至真实 API 边界实测。官方未定义“字符”的 Unicode 计数方式，客户端先保守使用 UTF-16 code unit 长度计数，并只在 Swift `Character` 边界分割过长首行；把溢出部分放到描述开头，保持原序与换行，再校验最终描述。若仍超限、分割后任务名为空或仅剩路由标记，不发请求、不截断，保留草稿并显示可理解的错误。Quick Add 的 `text` 包含描述语法，接口未列出整体输入长度上限；用接近边界的固定样本实测 400／边界响应，任何拒绝都不得误报成功。

## 异常与验证

沿用 F2 的“先保存草稿再外部写入”；成功时只清理同一草稿修订。后台默认目标在发送期间变更不改变已冻结请求，后续发送使用新值。Notes 自动化调用和 Todoist 网络请求都不得阻塞主线程；重复发送保护覆盖等待授权提示的期间。Notes 脚本完成但响应丢失、Todoist 网络结果不明及进程中断后的重复风险均不能声称幂等，F7 的持久化交付状态再解决跨重启恢复。

按 [QA 架构](../../QA_ARCHITECTURE.md) 增加默认目标持久化、任意位置的路由标签、普通文字与冲突、候选按键优先级与定位、Unicode 边界和超限拒绝、格式转换、HTTP 请求／响应与故障注入的针对性 XCTest；保留现有 Obsidian 断言。后台设置、UI 入口与草稿恢复变更加跑 `scripts/qa quick` 和 `scripts/qa smoke`，多个子系统联动完成后运行 `scripts/qa full`。实机使用隔离 Notes 文件夹和 Todoist 测试项目／账户，核对设置重启持久化、实际创建内容、原生解析、自动化授权拒绝、断网、重复提交、中文输入法及 VoiceOver。记录 QA 运行目录、失败附件与仍待验证的系统场景。

## 技术假设与验证结果

| 假设 | 验证方法 | 结果及设计影响 |
| --- | --- | --- |
| Notes HTML 可保留编辑器格式 | 在隔离文件夹写入样本并查看 Notes 内容 | HTML 保留基础格式；原生 Checklist 使用 macOS 26 的 Markdown 导入，较早系统用字符保留状态 |
| Todoist Quick Add 保留多行描述，日期按账户语法解释 | 测试账户提交样本，读取任务与描述 | 多行通过；中文「明天」在本次测试中留在标题 |
| Quick Add 命中后台默认项目，显式 `#项目` 可覆盖 | 核对真实任务落点并用模拟 API 覆盖重命名、重名和失效 | 实机验证 Inbox、含 emoji 的项目及显式项目；保存 ID 用于解析和核对落点 |
| 签名应用可通过 Apple Events 写入 Notes | 验证授权拒绝、恢复和实际写入 | Apple Development 签名版通过；发布签名组合在 F7 复验 |
| Todoist OAuth 可通过 HTTPS 回调返回 Pomelo | 部署元数据与回调并验证应用内授权及刷新 | 本机探针通过；正式回调与应用内授权在 F7 验收 |

## 实现验收记录

以下记录按验证日期保留各阶段结果；当前状态见技术决策简表及文末发布验收清单。

### 2026-11-26 目标指令解析首段

已在 `CaptureState.swift` 增加独立目标指令解析及冲突／空内容判断，并在 `CaptureDomainTests.swift` 加入任意位置、普通标签、转义、冲突与空内容回归。`scripts/qa focused CaptureDomainTests/testDestinationRouteUsesExplicitTokenAnywhereAndPreservesOtherLabels` 通过 1 项，空白处理调整后的最终结果见 `build/QA/focused.JcYh8K/Pomelo/Tests.xcresult`。首次运行在 SwiftPM／Clang 写用户缓存时被沙盒阻断，失败证据见 `build/QA/focused.j5fPMb/`；授权本机缓存写入后复跑通过。此段尚未接入协调器或真实目标适配器，不构成端到端验收。

补测大小写重复指令、邮箱与开头指令时，发现删除开头指令会留下多余空格；修正后运行 `scripts/qa quick`，37 项通过、0 失败，结果见 `build/QA/quick.VlyzEB/Pomelo/Tests.xcresult`。真实 Notes／Todoist 交付与 OAuth 仍未接入，尚无对应的实机验收结果。

### 2026-11-26 Notes 本机脚本写入探针

在当前 macOS 的 Notes 默认账户／默认文件夹中，通过 `osascript` 创建一则唯一标题的临时笔记，正文包含 HTML 标题、中文、粗体、斜体和列表。脚本返回新笔记 ID，读取 `plaintext` 得到预期的标题、正文与列表文字；随后删除测试笔记，并复查默认文件夹中同标题笔记数为 0。由此确认当前机器的 Notes 脚本接口可创建、读取和删除笔记，基本文本内容可交付；这不是 Pomelo 签名包的授权验证，也未验证视觉样式或原生 Checklist。Todoist 当前没有可用的测试连接，尚未执行真实 API 写入。

### 2026-11-27 Notes 适配器与 Todoist 连接首版

Pomelo 主窗口已可保存默认目的地、列出并选择 Notes 文件夹，发送协调器按默认值和显式 `@destination` 路由。Notes 使用结构化 Editor 内容生成 HTML，Checklist 保留勾选状态与顺序，显示为带勾选符号的列表。

在本机以实际 Swift 适配器读取文件夹并写入临时笔记。首次写入已创建笔记，但 Notes 不支持通过该返回对象读取 `container` ID。改为在目标文件夹按新笔记 ID 核对后，创建成功、读回标题、中英文、粗斜体 HTML 与勾选符号，并删除测试笔记且确认无残留。另用显式文件夹 ID 创建、按同一 ID 读回并清理，验证了选择文件夹的写入路径。初次与复验记录在 `build/QA/f4-notes-probe/`。正式签名应用的自动化授权与交互仍待实机验证。

Todoist 首版已接上 OAuth + PKCE、Keychain、刷新与 Quick Add 提交。构建设置 `POMELO_TODOIST_CLIENT_ID` 和 `POMELO_TODOIST_REDIRECT_URI` 分别注入 HTTPS Metadata Document URL 和回调 URL。实测登录需先部署 Todoist 元数据和回调域的 Apple Associated Domains 配置，并为签名应用配置相应的 `webcredentials:` entitlement。连接后再验证真实写入及账户相关行为。当前设置与错误提示先以英文提供，内联目标建议也待接入。

本轮完整回归通过 98 项托管 XCTest 和 3 项原生 smoke，产物见 `build/QA/full.wM52i9/`。最终路由与应用包配置调整后，快速回归通过 39 项，产物见 `build/QA/quick.mns7K9/`。


### 2026-11-27 Todoist 项目与优先级

后台已接入 Todoist 项目分页列表及默认优先级。请求在草稿提交时冻结这两个偏好。使用前按已保存 ID 在活动项目中查找当前名称，再将项目和优先级写入 Quick Add 的任务文本部分。显式项目和优先级各自覆盖默认值。重名、停用、失去访问权限或名称无法可靠编码的默认项目会阻止创建。服务端已创建但返回项目 ID 不符时保留草稿，并提示先去 Todoist 确认，避免重试时误建重复任务。

模拟 API 已验证分页、项目重命名、重名或失效、优先级覆盖、描述分隔和返回项目不匹配。真实 Quick Add 的项目名编码及匹配仍待授权后实测，尤其是含空格的项目名。此次使用的构建缺少公开 OAuth 元数据和回调域，当前环境也没有测试账户凭据。

本轮 `scripts/qa full` 通过 101 项托管 XCTest 和 3 项原生 smoke，产物见 `build/QA/full.x16ckq/`。

### Todoist 本机测试入口

Debug 构建可通过 `POMELO_F4_TEST_ROOT` 在独立的临时数据目录中启动。窗口提供 Todoist 测试账号 token 安全输入框。连接时先读取项目列表，成功后才保留凭据。凭据只在测试进程内存中使用，断开或退出即清除；正式 OAuth 的 Keychain 项保持独立。之后可从正常捕捉入口验证真实任务创建、项目落点和优先级。

本轮 `scripts/qa quick` 通过 42 项。双架构 Release 构建及隔离检查通过，已确认测试入口不随正式应用分发。已启动 Debug 测试窗口，真实写入等待测试账号连接。

### 2026-11-27 Todoist 真机写入

在已连接测试账号的 Pomelo Debug 窗口，使用 `@todoist` 发送唯一标记的双行草稿和显式 `p2`。Pomelo 显示发送成功。Todoist 桌面端确认任务位于 Inbox，标题不含路由或优先级指令，第二行单独显示为 Description，优先级为 P2。已完成该临时任务，使其退出活动列表。首次误选旧 Pomelo 实例写入 Obsidian 的同标记样本已从测试 vault 移走。此轮验证使用个人测试 token，指定项目写入和 OAuth 登录仍待真机验证。

### 2026-11-27 F4 实机验收补测

- Todoist 测试窗口把 Todoist 设为默认目的地，并显式选择项目列表返回的 Inbox，优先级设 P3。无目标指令的草稿连按两次 Return，只有一条任务，实际优先级 P3。该账户未把中文“明天”解析为日期，原词保留在标题。
- 含 emoji 的项目在旧构建里被本地校验拒绝，错误后草稿仍可编辑。用同名显式项目语法发送，Todoist 桌面端确认进入指定项目，显式 P1 覆盖默认 P3。已放行项目名中的 emoji，并保留返回项目 ID 核对。临时 Todoist 任务均已完成。
- 从 Pomelo 捕捉窗口通过 `@notes` 发送，Apple Notes 可读到笔记标题与中文正文；Pomelo 默认目的地仍为 Todoist。已移走测试笔记。Todoist 描述超过 16,383 时拒绝发送并保留草稿。
- 已接入 `@` 候选选项，显示在编辑器下方。方向键和 Return 选择，Escape 关闭。第一次 Return 只插入目标，下一次 Return 才发送。回归测试发现目标后附加空白在交付副本里残留，已修正。首次全套运行的失败日志见 `build/QA/full.Q3IQ4M/`。
- 新版 Debug 以同一隔离目录重启后保留 Todoist 默认目的地和未发草稿。凭据随进程退出清除，直接发送显示未连接并保留草稿。真机输入 `@to` 只显示 Todoist，按一次 Return 补全 `@todoist` 并关闭建议。测试草稿已清空。
- `scripts/qa full` 复跑通过 103 项托管 XCTest 和 3 项原生 smoke，见 `build/QA/full.aIcVJQ/`。本机没有可用的正式代码签名身份，发布包的 Notes 自动化授权仍待验。正式 Todoist OAuth 仍需回调部署。emoji 默认项目修复已通过模拟 API，真实写入等待新版测试窗口重新连接账号。

Todoist 测试账号重新连接后，用新版从默认目的地发送一则双行草稿。Todoist 桌面端确认任务落入含 emoji 的已选默认项目，默认 P3 生效，第二行存为独立 Description。随后已将临时任务标记为完成。

### 2026-11-27 Apple Development 签名包验收

新证书与本机私钥已配对，首次签名探针因缺少 Apple WWDR G3 中间证书而失败。使用开发证书所列的 Apple 签发者地址获取 G3，由 macOS 验证证书链后加入登录钥匙串，签名身份恢复有效。使用独立 Bundle ID 和临时数据目录构建 Apple Development 签名的 Debug 验收包，启用 Hardened Runtime 和 Apple Events entitlement。构建及严格签名校验通过，日志见 `build/QA/f4-notes-signing/build.log`。

从签名包的捕捉窗口发送一则含中文正文的独立样本，随后在 Notes 默认文件夹按唯一标题读回正文、删除并确认无残留。拒绝授权与授权后原草稿重试仍待切换本轮验收包的 macOS 自动化开关后实测。

签名验收包的 Notes 自动化权限关闭后，从捕捉窗口尝试发送另一则唯一标记草稿。Pomelo 显示自动化权限设置路径和 Retry，标题、路由指令与第二行正文均保留在编辑器中。Notes 默认文件夹同标题计数为 0。保留这则草稿用于重新授权后的重试。

用户同意恢复 Notes 权限后，系统自动化列表显示两个同名 Pomelo 条目。按签名验收包 Bundle ID 单独重置 Apple Events 状态，并在原捕捉窗口点击 Retry。Notes 默认文件夹出现恰好一则同标题笔记，正文与原草稿一致；成功后捕捉窗口收起，隔离数据目录无该草稿标记。已删除临时笔记并确认目标文件夹无残留。恢复及重试通过；本轮未观察到独立的 macOS 首次授权弹窗，不单独记录为弹窗验收通过。

### 2026-11-27 首次 Notes 授权与剩余接口验证

- 用新的 Bundle ID 独立签名并启动验收包。捕捉窗口首次发往 Notes 后，读回一则同标题笔记及预期中文正文，随后删除并确认无残留。macOS TCC 日志记录该 Bundle ID 从未决状态创建新的 Apple Events 授权记录，后续请求获准；证据见 `build/QA/f4-notes-signing/first-permission-tcc.log`。首次授权流程已有系统证据，未保存独立弹窗画面。
- 在 Notes 默认文件夹创建临时笔记，分别输入 HTML checkbox、列表 class／状态属性和 ARIA checkbox；回读时复选框、类及状态全部被剥离，只有普通列表／正文保留。测试笔记已清理。本机 Notes 的 Apple Events 字典没有 Checklist 写入接口；Notes 自带的 Shortcuts 动作可追加 Checklist 项、切换勾选，但尚无证据表明这条路径能由 Pomelo 自动保留混排段落中的原位置。当前交付继续以符号保留顺序与状态，原生可点击项仍未达到。
- Todoist 官方动态注册接受了 `https://localhost` 和 `http://127.0.0.1` 的一次性验收回调配置，状态码均为 201。已准备本机 loopback 验证代码，可核对 PKCE、回调 state、项目读取和 token 刷新；运行被自动审批拦截，等待用户明确同意同一测试账号的 OAuth scope。此探针与 Pomelo 正式 HTTPS 回调路径为不同的验收层，正式登录仍需配置并实测。

### 2026-11-27 Notes 原生 Markdown Checklist 验证

macOS 26.6.2 上通过 Notes「File → Import Markdown」导入一份隔离样本。Notes 的无障碍树读回标题、清单前的加粗正文、可点击的未勾选／已勾选项、清单后的标题及正文，且相对顺序与状态一致。样本被移入最近删除，导入文件夹中同标记的活动笔记已归零。此菜单需要文件选择和导入确认，并将笔记放进 Imported Notes 文件夹。

本机 Notes 的 App Intents 元数据列有 `Create Note from Markdown`，但 Shortcuts 动作库未搜到该动作，公开的 Apple Notes `Create Note` 动作在本机仅显示 Contents 和 Folder，没有 Markdown 转换选项。Apple Events 字典也没有 Markdown 导入命令。目前可复现原生清单的路径需要用户通过 Notes 导入，尚未找到可由 Pomelo 直接后台写入指定文件夹的公开接口。F4 原生 Checklist 暂不标记通过。

### 2026-11-27 原生 Checklist 已接入签名版 Pomelo

macOS 26 起，有 Checklist 的草稿写成临时 Markdown，通过系统打开文件事件交给 Notes 的原生导入。发送前先验证目标 Notes 文件夹并记录现有文件夹 ID。导入后只在新增文件夹内匹配正文一致的唯一笔记，按 ID 移动并再次核对落点；任何未确认结果都保留原草稿。临时 Markdown 只存在本机进程可访问的目录，操作结束后清理。macOS 15 和不含 Checklist 的草稿沿用 HTML。Notes 自行生成的空 Imported Notes 文件夹可能保留；应用不自动删除文件夹。

同一台 macOS 26.6.2 的 Apple Development 签名版实测到 Notes 默认文件夹和指定 iCloud 文件夹各一次，每次仅创建一则。Notes 的无障碍树确认两项均为可点击控件，分别保持未完成与已完成状态；混排样本的前后标题与粗体正文保留。两则样本均已移出活动文件夹。签名构建日志见 `build/QA/f4-notes-checklist/signed-build.log`。

最终代码运行 `scripts/qa quick`，44 项通过，产物见 `build/QA/quick.Y2cxt6/`。

### 2026-11-27 Todoist 本机 OAuth 授权验收

用户在 Todoist 官方页面为同一测试账号批准 OAuth 读写权限。本机回调探针通过 state 校验、PKCE 授权码交换、读取项目列表、刷新令牌及使用刷新后的令牌再次读取项目。探针仅在内存中持有令牌，其进程已结束。该结果验证 Todoist 的本机 OAuth 过程；Pomelo 内建的正式 HTTPS 回调、签名关联和应用内连接仍需在发布配置上实测。

### Todoist 正式 HTTPS 回调部署

使用 `scripts/prepare-todoist-oauth.py` 生成可静态托管的 OAuth 元数据、回调页和 Apple App Site Association（AASA），以及相同域名的签名权限和 Xcode 构建参数。签名 App ID 使用实际 macOS 签名中的 application identifier（包含前缀与 Bundle ID）。

```sh
python3 scripts/prepare-todoist-oauth.py \
  --host auth.example.com \
  --app-id ABCDEFGHIJ.com.elaineyxu.Pomelo \
  --output build/todoist-oauth
```

1. 将输出的 `site/` 部署到所选主机名。Todoist 的 client JSON 和 `/.well-known/apple-app-site-association` 应公开返回 HTTP 200、JSON 内容类型且无需重定向。回调使用 `/oauth/todoist/callback.html` 的精确路径。回调页无第三方资源；托管配置避免记录回调查询字符串。
2. 为签名 App ID 启用 Associated Domains。用 `build-settings.json` 的值构建发布包，包括生成的签名权限和 Hardened Runtime。核对签名 App ID、`webcredentials:<host>` 与公开 AASA 一致。
3. 在签名构建点击「Connect Todoist」，验证官方授权返回应用、项目读取、真实发送、令牌刷新和撤销授权后的草稿保留。公开元数据及回调不需要 Pomelo 服务端接收或保存 Todoist 令牌。

已用样例域名验证生成的元数据、回调路径、AASA 与签名权限一致，回调页没有脚本并设置了 `no-referrer`。使用已有的 Apple Events 签名配置构建成功，从产物读回两个正确的 HTTPS URL。正式 OAuth 的签名权限需要启用 Associated Domains 的 provisioning profile。已用本机 Apple Development 证书尝试 Xcode 自动签名，Xcode 明确指出当前 Personal Team 不支持 Associated Domains，无法生成 profile。GitHub Pages API 也未返回现有站点。应用内 OAuth 实测需要一个支持该能力的 Apple 签名团队，以及可部署静态文件的公开 HTTPS 主机名。证据见 `build/QA/f4-oauth-release/automatic-development-signing.log`。

该轮完整回归通过 104 项托管 XCTest 和 3 项原生 smoke，见 `build/QA/full.qLyT9X/`。前一轮三个窗口焦点及无障碍用例失败，证据见 `build/QA/full.K08tKt/`，单独复跑三项通过，见 `build/QA/focused.WcewRp/`。未签名的 arm64／x86_64 Release 构建及实验与测试入口隔离检查通过，见 `build/QA/f4-release.jMGPWb/isolation.json`。

合并前第一轮的焦点用例在切换窗口时收到测试样本以外的输入，证据见 `build/QA/full.vp7Okf/`。隔离复跑通过，见 `build/QA/focused.zkHa9s/`。再次运行完整套件，104 项托管 XCTest 和 3 项原生 smoke 全部通过，见 `build/QA/full.51afs3/`。

### 2026-11-27 路由标签与候选交互复验

定向测试覆盖字面 `@notes`、明确确认、Backspace 转正文、撤销、旧草稿兼容与新草稿重载。在独立 Debug 数据目录用实际鼠标点击 Apple Notes 候选并验证两次 Backspace，见 `build/QA/f4-at-native/native-pointer-check.log`。浮层的定位首轮暴露出 AppKit 的窗口边缘取整差异，产物见 `build/QA/focused.kghW8g/`。对齐窗口坐标后，浮层锚点、焦点、气泡尺寸和输入法组字优先级均通过定向复验，见 `build/QA/focused.mspJuU/`。

较早的全量运行复现既有无障碍播报用例的间歇失败，3 项原生 smoke 通过，见 `build/QA/full.VR5eIL/`、`build/QA/full.0RZVMY/` 和 `build/QA/full.K0ErpU/`。该用例隔离复跑通过，见 `build/QA/focused.bJDEOa/`。最终工作区通过 109 项托管 XCTest 和 3 项原生 smoke，见 `build/QA/full.5Izj3c/`。实际 VoiceOver 操作仍随发布实机验收复核。

标签曾以适配系统外观的实色底和等宽字形区分路由状态。深色气泡的原生测试逐次比较已确认标签和按一次 Backspace 后的正文，截图见 `build/QA/f4-at-contrast/`。该版对比度和样式恢复测试见 `build/QA/focused.QcRnda/`。

3 项原生 smoke 通过，见 `build/QA/smoke.vsFiMh/`。第一轮编辑器和协调器回归复现既有播报用例的间歇失败，其余 64 项通过，见 `build/QA/focused.C1SgTU/`。同一套件复跑 65 项全部通过，见 `build/QA/focused.i3VcLo/`。

圆角描边版本在浅色、深色和高对比度深色外观中验证了描边绘制、文字样式和取消后的像素恢复，见 `build/QA/focused.37gpQG/`。原生点选及连续 Backspace 的截图见 `build/QA/f4-at-outline/native-active.png` 和 `native-plain.png`。另一次原生点击因测试窗口未取得前台而跳过，见同目录 `Light-check.log`。完整回归的 110 项 XCTest 中，109 项通过，既有播报用例再现间歇失败，3 项原生 smoke 全部通过，见 `build/QA/full.gE6L3w/`。

行内代码版本统一使用中性灰底，深色及高对比度深色沿用同一组灰底参数。首轮高对比度深色测试未达到原先设定的加深阈值，见 `build/QA/focused.TmWvVa/`。调整后，三种外观的填充绘制、等宽字体、正文颜色和 Backspace 恢复均通过。编辑器和协调器回归中 64 项通过，既有播报用例再次间歇失败，见 `build/QA/focused.6JNY6R/`。

原生 smoke 的捕捉草稿与无效目录两项通过，快捷键设置用例因 XCUITest 失去应用连接失败，见 `build/QA/smoke.D8Lcaw/`，单独复跑通过，见 `build/QA/focused.aPgThP/`。新版隔离预览已显示已确认的 `@obsidian`，截图见 `build/QA/f4-at-shading/preview-active.png`。

最终开发验收采用行内代码样式。`scripts/qa full` 通过 110 项托管 XCTest 和 3 项原生 smoke，覆盖候选、灰底绘制、Backspace 恢复、发送和草稿保存，见 `build/QA/full.pSpkbm/`。

## 交付结论与发布验收

F4 开发范围已验收，包含本机 Notes、Todoist 测试账户写入和行内代码样式的 `@` 路由标签。以下发布验收随 F7 完成：

- 配置公开 HTTPS 回调、AASA 和支持 Associated Domains 的签名团队。在实际发布签名包中验证 Todoist 授权返回、项目读取、发送、刷新、取消和撤销授权后的草稿保留。
- 对 Todoist 补测接近标题／描述上限、Markdown 混排及超长语音转录的真实写入。
- 复验 Apple Notes 发布签名、支持的 macOS／账户组合，以及中文输入法和 VoiceOver 的实际交互。

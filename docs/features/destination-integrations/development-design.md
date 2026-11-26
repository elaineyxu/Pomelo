# F4 Destination Integrations — 开发设计

> 文档类型：开发设计  
> 文档状态：待实现  
> 设计日期：2026-11-26  
> 对应文档：[产品设计](product-design.md)

## 设计摘要与关键决策

在现有 `CaptureCoordinator` 的草稿保存屏障与发送状态上增加目标路由，保留 F2 成功后清草稿、失败后可重试的语义。Apple Notes 通过其脚本字典创建笔记；Todoist 通过 API v1 Quick Add 创建任务。后台设置保存默认目的地；`@destination` 仅在请求冻结前覆盖本次路由，指令只从交付副本删除，不改持久化草稿。F4 不接入 LLM 或自行解析待办日期。

## 技术决策简表

| 能力 | 当前方案 | 验证状态 |
| --- | --- | --- |
| 路由 | 后台持久化默认目的地，加正文任意位置独立 `@obsidian`／`@notes`／`@todoist` 指令单次覆盖；输入 `@` 时提供内联目标建议 | 待实现、待测试 |
| Apple Notes | Apple Events／Notes 脚本字典的账户、文件夹及 HTML `body`；可选后台目标位置 | 已核对本机 `sdef`；授权与格式待实机验证 |
| Todoist | `POST /api/v1/tasks/quick`，Bearer token；首行 `text`，剩余内容经 Quick Add 描述语法传入 | 官方接口已核对；中文与多行待账户实测 |
| Todoist 默认字段 | 后台可选默认 project 与 priority；正文显式 `#project`／`p1`～`p4` 优先 | 产品规则已确定；Quick Add 合成与项目失效待实测 |
| 凭据 | Todoist OAuth 授权码 + PKCE；访问／刷新 token 存 Keychain，校验实际授予的 scope | 官方流程已确认；回调与刷新待实现、实测 |
| 失败恢复 | 复用 F1 草稿与 F2 保存屏障、发送状态；结果不明保留草稿并提示核对目标 | 待实现；跨重启交付记录仍属 F7 |

## 现有实现与改造范围

`CaptureState.swift` 已定义 `CaptureSendRequest` 与单一 `CaptureDeliveryAdapter`；`CaptureCoordinator.swift` 在提交前冻结 Markdown、等待 `CaptureDraftStore.flush()`，并阻止发送中重复提交。`PomeloRuntime.swift` 当前只注入 `ObsidianDeliveryAdapter`；它的目录配置和写入逻辑保持独立。`CapturePanelView.swift` 已有发送及失败反馈，`ContentView.swift` 已有 Obsidian 目录入口，可扩展为后台默认目的地设置。需要把目标从适配器类型判断移到显式路由模型，并使失败操作按目标显示；bubble 不增加常驻目标选择器，只在编辑器输入 `@` 时出现内联建议。预计新增 `DestinationRouter`、`AppleNotesDeliveryAdapter`、`TodoistDeliveryAdapter` 及默认目标偏好／token 存储；具体文件名以实现时工程组织为准。

请求携带冻结后的目标、原草稿修订号和交付内容。路由器扫描正文中的独立目标指令，要求两侧为文本边界或空白；不匹配邮箱、较长 `@标签`、反斜杠转义的字面内容。同一目标重复出现时移除全部指令；多个不同目标并存则在外部写入前拒绝发送，保持原草稿。指令移除只作用于交付副本，清理指令旁多余空白但不压缩用户原有段落。发送前保留 Markdown 结构的解析应以 `CaptureDocument` 为源，或为现有 `MarkdownCodec` 建立受测的逆向转换；不能靠正则删除任意 Markdown 前缀。后台默认目标持久化在应用数据目录，缺省读取 Obsidian；设置变更不写入草稿，发送期间以冻结目标为准。

编辑器的目标建议由光标前当前独立 `@` token 驱动，属于输入辅助，不另存路由状态；选项确认时只替换该 token。必须先处理输入法 marked text，再决定是否显示建议或消费 Return，避免中文候选被当成目标确认／发送。建议打开时由编辑器优先消费方向键、Return 和 Escape；普通 `@标签` 无匹配时建议消失，文本原样留在草稿。键盘与 VoiceOver 均需能读到候选目标及当前选中项。

## 接口与格式

**Notes。** 本机 `sdef /System/Applications/Notes.app` 显示 `default account`、账户的 `default folder`、账户／文件夹的 `id`、文件夹下的笔记集合，以及 `note` 的 HTML `body`、只读 `plaintext`。因此可在后台列出账户及文件夹，保存选定 account ID／folder ID；未选择则在发送时取 Notes 默认账户／文件夹。适配器以安全的 HTML 编码构造正文，映射现有 `CaptureDocument` 的 body／h1／h2、粗体／斜体、项目符号／有序列表和 Checklist；Editor 当前不支持表格、附件、下划线或高亮，F4 不补造这些格式。HTML `body` 是脚本接口声明，不能由此推断 HTML 清单必定变成 Notes 原生可勾选清单；要在 iCloud／本机账户分别实测。避免把用户文本拼进 AppleScript 源码；用 Apple Event 参数传值或等价的可靠转义机制。创建后取得笔记 ID 并核对所在文件夹才视为成功；已选文件夹失效时不回退默认文件夹。配置 `NSAppleEventsUsageDescription`；若启用 App Sandbox，还需目标应用的自动化 entitlement，并复验签名包。拒绝授权、找不到可写账户／文件夹、脚本错误都返回可理解的失败。不得直接写 Notes 数据库。Apple 的 [NSAppleScript 文档](https://developer.apple.com/documentation/foundation/nsapplescript)与[自动化用途说明](https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription)说明了执行和权限要求；[Notes 用户指南](https://support.apple.com/en-mide/guide/notes/apd1955d3b21/mac)说明了格式能力，但脚本写入保真仍须实机确认。

**Todoist。** 使用 `URLSession` 向 `https://api.todoist.com/api/v1/tasks/quick` 发 JSON 请求，`Authorization: Bearer` 从 Keychain 中的 OAuth token 读取，检查 HTTP 状态及返回任务 ID。Quick Add 的 `text` 支持日期、`#project`、`@label`、优先级和结尾 ` // description`；其解析失败仍可能创建任务。多行映射先按首行 + ` // ` + 后续段落设计，必须用测试账户验证换行与 Markdown 在描述中的保留。若不能满足产品约定，切换 [Create Task](https://developer.todoist.com/api/v1/#tag/Tasks/operation/create_task_api_v1_tasks_post) 的 `content`／`description` 路径，并明确失去对日期等字段的 Quick Add 解析。参见 [Todoist API v1](https://developer.todoist.com/api/v1/)；URL scheme 只打开预填 Quick Add，无法直接提交，不作为交付方案。请求超时或连接中断时，服务端可能已创建任务，UI 应提示“结果未确认，请先检查 Todoist”，不自动重试；401、403、明确的校验错误可安全提示配置／修改。不得把 token 或正文写进日志。

连接流程采用 Todoist [OAuth 授权码与 PKCE](https://developer.todoist.com/api/v1/)：后台发起登录，使用 `state`／PKCE 校验回调并交换 token，只在 Keychain 保存访问与刷新 token，按到期时间刷新；断开连接时清除本地凭据。需要读取项目并创建任务，申请 `data:read_write`，并检查实际授予的 scope；仅 `task:add` 不足以列出项目。官方提供面向桌面 public client 的 Client ID Metadata Document，可避免把 `client_secret` 打包进 App，但要求我们控制公开 HTTPS 元数据地址及可用的 HTTPS 回调；具体托管、回到 App 的方式需在实现前确定并验证。个人 API token 仅供隔离开发测试，不作为面向用户的连接方式。Apple Notes 不需要外部账户 token，使用本机 Apple Events；配置 `NSAppleEventsUsageDescription` 和正式签名所需 entitlement，用户在 macOS 自动化授权提示中批准 Pomelo 控制 Notes。

官方 [Quick Add API](https://developer.todoist.com/api/v1/) 已确认文本语法：自然语言日期、`#project`、有项目时的 `/section`、`p1`～`p4`、`+assignee`、`{deadline}`、`!reminder`、末尾 ` // description`；API 页面仍列 `@label`。较新的 [Todoist Quick Add 帮助](https://www.todoist.com/help/todoist/features/use-task-quick-add-in-todoist-va4Lhpzz)推荐 `%label`，并称 `@label` 将在 2026 年底停用，因此 UI 示例优先 `%label`，旧写法只按 Todoist 当前解析结果兼容。API 的 `meta: true` 可返回具体解析字段，用于测试与必要的结果核对；未解析语法仍可能留下任务。Quick Add 没有独立的 `project_id`、`priority` 或 `description` JSON 参数；其 `note` 参数是任务评论，不能代替 Description。相比之下，[Create Task](https://developer.todoist.com/api/v1/) 明确有 `content`、`description`、`project_id`、`priority` 等字段，但不承诺对 `content` 执行 Quick Add 的全文解析。这些接口边界已由官方文档确认，无需等测试账户才能定性。

后台设置从 Todoist API 读取可选项目并保存稳定的 project ID；默认优先级提供“遵循 Todoist 默认”及 p1～p4。发送时先识别用户显式 `#project` 与 `p1`～`p4`，仅对缺失的字段应用默认值；不得覆盖正文明确指定的值。Quick Add 请求没有独立的 project／priority 参数，拟在 `text` 中合成缺失的默认语法，需实测项目名转义、重名项目、中文名称和返回任务字段；保存的 ID 可用于识别项目失效，但不能假定 Quick Add 能按 ID 选项目。若合成无法可靠命中选定项目，须改用能按 ID 写入的受支持 API 路径并重新验证日期原生解析，不能仅凭 HTTP 成功就清草稿。Capture 的 [Todoist 集成说明](https://sir.studio/capture/integrations/todoist)可作为设置体验参考，但它并未提供默认项目；[Apple Notes 集成](https://sir.studio/capture/integrations/apple-notes)则通过 Shortcuts，F4 的 Apple Events 方案仍需独立实测。

发送前按 Todoist [用量限制](https://www.todoist.com/help/account-and-billing/plans/usage-limits-in-todoist-e5rcSY)校验任务名 500 字符、描述 16,383 字符；另一篇 Todoist 描述说明写 16,384，因此采用较低值直至真实 API 边界实测。官方未定义“字符”的 Unicode 计数方式，客户端先保守使用 UTF-16 code unit 长度计数，并只在 Swift `Character` 边界分割过长首行；把溢出部分放到描述开头，保持原序与换行，再校验最终描述。若仍超限、分割后任务名为空或仅剩路由标记，不发请求、不截断，保留草稿并显示可理解的错误。Quick Add 的 `text` 包含描述语法，接口未列出整体输入长度上限；用接近边界的固定样本实测 400／边界响应，任何拒绝都不得误报成功。

## 异常与验证

沿用 F2 的“先保存草稿再外部写入”；成功时只清理同一草稿修订。后台默认目标在发送期间变更不改变已冻结请求，后续发送使用新值。Notes 自动化调用和 Todoist 网络请求都不得阻塞主线程；重复发送保护覆盖等待授权提示的期间。Notes 脚本完成但响应丢失、Todoist 网络结果不明及进程中断后的重复风险均不能声称幂等，F7 的持久化交付状态再解决跨重启恢复。

按 [QA 架构](../../QA_ARCHITECTURE.md) 增加默认目标持久化、任意位置路由指令／转义／冲突、内联建议的按键优先级、Unicode 边界和超限拒绝、格式转换、HTTP 请求／响应与故障注入的针对性 XCTest；保留现有 Obsidian 断言。后台设置、UI 入口与草稿恢复变更加跑 `scripts/qa quick` 和 `scripts/qa smoke`，多个子系统联动完成后运行 `scripts/qa full`。实机使用隔离 Notes 文件夹和 Todoist 测试项目／账户，核对设置重启持久化、实际创建内容、原生解析、自动化授权拒绝、断网、重复提交、中文输入法及 VoiceOver。记录 QA 运行目录、失败附件与仍待验证的系统场景。

## 高风险假设与实现顺序

| 假设 | 验证方法 | 结果及设计影响 |
| --- | --- | --- |
| Notes HTML 可保留当前编辑器的标题、强调、列表与 Checklist | 独立脚本在隔离账户／文件夹创建样本，人工查看 Notes 内容 | 待实测；不满足则收窄格式或更换可用接入路径 |
| Todoist Quick Add 能保留多行描述并解析中文日期 | 测试账户提交固定样本，读取任务与描述 | 待实测；不满足则改用 Create Task 并更新产品约定 |
| 默认 project ID 可经 Quick Add 稳定命中项目，且显式 `#项目` 可覆盖 | 测试账户建立同名、中文、重命名及已删除项目，读取实际任务 project ID | 待实测；不满足则改用 ID 写入路径并重新评估 Quick Add 解析 |
| Apple Events 可在正式签名／沙盒配置下稳定创建 Notes | 验证授权首次、拒绝、重启和发布配置 | 待实测；影响权限提示和发布配置 |
| Todoist OAuth 可在 macOS 完成 HTTPS 回调并回到 App | 准备公开元数据／回调，测试登录、取消、scope 降级、过期刷新和断开 | 待实测；未打通前不能把测试 token 路径当成正式连接 |

先完成隔离样本实测并敲定格式映射，再实现路由与适配器，最后接 UI、权限配置和分层回归。实现前不把上述假设当成已验收能力。

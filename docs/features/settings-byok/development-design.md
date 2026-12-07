# Settings & BYOK — 开发设计

> 文档类型：开发设计
> 文档状态：已验收
> 设计日期：2026-11-27
> 对应文档：[产品设计](product-design.md)
> 实现基线：`9145136`

## 设计摘要与关键决策

正式 Settings 收拢原有配置，Provider 创建与凭证管理从录音服务抽出。麦克风、预览、草稿及交付沿用现有链路，生产和回放共用 adapter。六家 Provider 均可选择，火山为默认，ElevenLabs 与北京千问标为推荐。

### 技术决策简表

| 能力 | 当前方案 | 验证状态 |
| --- | --- | --- |
| 设置窗口 | SwiftUI Settings scene，原生侧栏与分组表单 | 原生 smoke 通过，覆盖页面导航、语言、快捷键和连接状态 |
| 流式接口 | 复用 StreamingASRProvider，抽离公共类型 | 火山、Deepgram、北京千问、OpenAI、ElevenLabs 通过真实连接探测和合成短句回放 |
| 选择与能力 | 类型化 Provider／模型目录、工厂及能力描述 | 已实现，自动回归覆盖 |
| 凭证 | 按 Provider 隔离的 Keychain store，保留旧火山标识 | 已实现；故障注入回归通过 |
| 普通配置 | 版本化本地偏好，记录 providerID、modelID 与语言 | 已实现；不包含密钥 |
| 评测 | 扩展现有 replay 选择服务和模型 | 六家共用 Provider 工厂，CLI 编译通过 |
| 文字存档 | 系统 SQLite，自动导入旧 JSON | 迁移、原生导出和性能基线已验证 |

## 现有实现与改造范围

- `Pomelo/UI/ContentView.swift` 包含目的地配置和私有 VoiceSettingsView，需要拆分与重新组织，保留既有行为。
- `Pomelo/App/PomeloApp.swift` 当前只有主窗口；增加正式设置入口，保持测试宿主隔离与捕捉启动生命周期。
- `Pomelo/Platform/ASR/VolcStreamingASR.swift` 已声明 StreamingASRProvider，输入 PCM stream、hotwords、partial callback，返回最终文本。公共协议与 ASRFailure 拟抽到独立文件，方便 CLI 与各 adapter 复用。
- `Pomelo/Platform/ASR/VoiceCaptureService.swift` 当前直接创建 VolcASRProvider 并管理火山 Keychain；改为注入 provider factory、配置与 credential store。保留 activeID 防止迟到事件、词汇与替换快照，以及音频恢复机制。
- `Pomelo/Platform/Storage/ShortcutPreferencesStore.swift` 与 `Pomelo/UI/QuickCapture/ShortcutStatusView.swift` 复用快捷键持久化与冲突处理。
- `Pomelo/App/L10n.swift` 当前随 Bundle 启动语言解析；语言覆盖需统一解析，不能只改变 Settings 的 SwiftUI locale 而遗漏 AppKit 气泡文案。

拟新增 `Pomelo/UI/Settings/` 各页面与公共表单组件，以及 `Pomelo/Platform/ASR/` 下的 provider 目录、工厂、凭证 store 与候选 adapters。文件名称在实现时确定；不新增第二套录音协调器或评测框架。

## 数据、接口与状态

目录以稳定 providerID 和 modelID 标识组合，展示名称与接口字段分离。能力描述声明支持的语言、词汇提示及限制，adapter 负责映射实际协议。保持统一 16 kHz 单声道 PCM 输入；协议分片、鉴权、final 拼接与结束信号封装在 adapter 内。Provider 不支持词典时明确说明，不静默声称生效。

录音开始时验证选择、读取凭证和配置快照，再创建 provider。会话期间设置变化仅影响下一次启动。取消必须释放 socket 与 producer，既有 activeID 检查继续拦截迟到事件。超时和异常映射成统一可操作错误，保留部分转录的现有策略。

凭证状态区分未配置、已保存、读取失败；连接状态区分未验证、验证中、可用和失败，状态绑定配置版本。保存或切换配置后旧验证结果失效；取消验证或离开后迟到结果不得更新另一个 Provider。单次验证不等价永久可用。

首次升级默认沿用火山与原有 Keychain service，读取失败不视作首次安装。普通配置解析失败提示并保留原文件；不静默丢弃其他 Provider 配置。保存成功后才更新内存状态。

## 异常处理与安全

Keychain 使用可注入接口，区分不存在与系统访问失败；验证更新、删除错误及旧标识兼容。密钥不写 UserDefaults、JSON、命令行参数、日志或报告；UI 输入保存后清空。错误映射过滤服务返回中的凭证和请求体。固定服务端点，不提供未经约束的自定义 URL。

设置持久化失败就地提示，保留输入供重试。录音、验证并发按不同任务管理，连接验证使用明确选择的测试数据，不抢占当前麦克风会话。语言切换若需重启，由用户决定时机。

## 测试与验证

遵循 [QA 架构](../../QA_ARCHITECTURE.md)。新增定向回归覆盖配置迁移、无效模型、独立凭证、Keychain 故障、会话快照、验证结果过期、不同 Provider 的 partial／final／取消契约和错误映射；保留现有草稿及焦点断言。

| 验收范围 | 验证方式 |
| --- | --- |
| 设置保存与隔离、语言资源 | 托管 XCTest 与 `scripts/qa quick` |
| 入口、快捷键与重启恢复 | 扩展原生 smoke，执行 `scripts/qa smoke` |
| Provider 会话与失败保护 | 注入 transport／factory 的定向 XCTest；再做真实接口回放 |
| 多语言布局、深浅色、键盘与 VoiceOver | 原生检查覆盖布局、键盘和辅助功能属性，托管测试覆盖播报逻辑。VoiceOver 实听和导航随发布候选验收 |
| Raw ASR 横评 | 复用 [F3 评测](../streaming-asr/development-design.md#测试与验证) 和 eval/asr/eval-dashboard.md |

`scripts/asr-replay.swift` 拟支持选择 Provider 与模型，采集实际配置元数据；`scripts/asr-eval.py` 保留现有评分与数据入口。凭证从安全存储或受控环境读取，不通过参数传值。先跑现有固定音频确定 adapter 连通，再按 F3 固定真人数据与词典 A/B 横评；无账号时记录阻塞原因，不伪造 live 通过。不得用不同数据集的公开榜单代替横评。

## 实现顺序与风险

1. 建立设置骨架并迁移现有配置；完成正式入口、本地化及 UI 实机复核。
2. 抽离公共 provider 接口、工厂、配置与凭证 store；先确保火山与旧数据兼容。
3. 接 Soniox，再依序扩展百炼、Deepgram、OpenAI 候选。接入前查官方当前 API 和模型，验证所需账号、地区、PCM、结束语义、热词格式；不根据 F3 的历史快照直接编码。
4. 生产与 replay 同时接工厂，记录各家的真实连接与失败结果；完成固定集横评后更新可用目录和发布取舍。

主要假设是各家能满足统一流式会话语义。验证方法是协议 fixture 加原速真实回放，比较 partial、final、停录超时与取消释放；若不满足则在 adapter 内适配或将该模型排除。具体模型 ID、价格及官方接口本轮尚未重新核对，接入阶段验证后更新。

## 本地存档 SQLite 迁移

### 基线与改造范围

JSON 预览版基线为 `74227e2`。`CaptureCoordinator` 在主线程读取并解码完整的 `capture-archive.json`，每次新增或更新状态时再原子替换整个文件。成功发送在调用目的地之前和记录回执时各执行一次。用现有 Swift 数据类型和原子写入函数在本机测量了合成的短中英混合存档，每条约 1.1 KiB。各规模预热一次后取五次中位数，耗时仅含存档的读取、解码和写入。

| 已有记录 | 发送前的本地存档写入 |
| ---: | ---: |
| 1,000 | 26 ms |
| 5,000 | 126 ms |
| 20,000 | 561 ms |
| 50,000 | 1.47 s |

公开发布前，将 Archive 持久化迁至应用数据目录内的 SQLite 文件。草稿继续由 `CaptureDraftStore` 管理，设置继续走各自的存储。计划使用 macOS SDK 的 `SQLite3`，在 `Pomelo/Platform/Storage/` 加入存档存储层，在主线程之外串行处理数据库读写。一次事务中保持同步操作，避免其他读写插入同一事务。

### 数据结构、分页与交付

每条存档对应一行，保留 `CaptureArchiveEntry` 的 UUID、记录时间、草稿代际 ID、结构化正文、最近一次目的地与状态。正文继续编码为 `CaptureDocument` JSON，保留段落、列表、标记与历史格式。按草稿代际 ID 查询当前草稿及其发送快照，按记录时间和 ID 建复合索引，用稳定游标向后分页。同一草稿的可编辑记录可更新，已尝试发送的正文继续作为发送快照保留。

`CaptureCoordinator` 先提交正文及目的地，状态设为待确认，成功提交后才调用外部适配器。收到结果后只更新对应记录。若发送期间应用中断或回执保存失败，原正文与待确认状态留在存档，待用户核对目的地后再决定是否重发。首次保存或迁移失败时提示错误并保留草稿，修复后可再次提交。SQLite 事务覆盖本地数据。

存档页打开时查询第一页，继续滚动时读取后续页。复制和单条导出按 ID 取记录，批量导出遍历同一份读取快照，在后台分批写入 Markdown，保留当前的内容与排序。将来 Agent 和 CLI 可以复用存档查询层，访问权限和可执行操作随各自功能设计确定。

### 升级与恢复

首次打开 SQLite 库时，在同一事务中写入迁移数据和已导入标记。优先导入 `capture-archive.json`，文件缺失时沿用 `backup-inbox.json` 的旧字段映射。导入保留原 ID、日期、正文和状态，重复启动不会再次导入。源文件保留用于恢复。若解码、写入或提交失败，事务回滚，显示存档错误，并在下次启动重试。SQLite 已完成迁移后以数据库为准，数据库打不开时显示错误，避免用较早的 JSON 历史覆盖新记录。

### 实现顺序与发布验收

1. 建立 SQLite 存档存储层和一次性迁移。覆盖新安装、两种旧格式、重复启动、迁移中断、损坏源文件与磁盘写入失败，核对记录数、稳定 ID、正文格式和状态。
2. 接回捕捉、发送和重发。验证发送前已有持久化记录、成功及失败回执落到原记录、异常退出后可核对待确认项、当前草稿保持可恢复。保留 [既有测试分层](../../QA_ARCHITECTURE.md) 中对应的协调器与原生检查。
3. 接回存档分页及导出。用 20,000 和 50,000 条合成记录，在同一台 Mac、Release 构建测启动、列表首屏、翻页、发送前落盘、回执更新及批量导出。记录中位数、P95 和主线程表现，核对单条写入只触及目标记录、首屏只加载一页。SQLite 性能门槛待其基线测量后确定。发布前执行完整回归，并用真实目的地验证交付。

### 实现与验收记录

`CaptureArchiveStore` 使用系统 SQLite，数据库为应用数据目录下的 `capture-archive.sqlite3`。存储 actor 串行处理记录及迁移事务，每次列表查询加载 50 条。导出通过单独的只读连接遍历一致的读取快照，在后台分条写入同目录的临时文件，再原子替换目标文件。WAL 允许交付期间继续更新记录。现有 Send 优先持久化本机副本，外部交付适配器沿用原实现。

`build/QA/focused.hzZZhk/` 的 22 项定向测试通过，覆盖两种旧格式、导入只执行一次、失败回滚、阻塞路径恢复、日期相同时的分页、完整导出与交付顺序。首次构建的 Swift 并发隔离诊断已修正，日志见 `build/QA/focused.W75S5h/`。完整回归 `build/QA/full.dQVFkX/` 的托管测试通过 134／135 项，已有的 VoiceOver 播报合并测试再次失败。5 项原生检查全部通过，包含重启后查看存档及实际导出 Markdown。通用 Release 构建与产物隔离检查通过，arm64 和 x86_64 均链接系统 SQLite。

提交前补测通过。Obsidian 适配器在隔离 Vault 中写出原发和重发的两份 Markdown，内容一致，SQLite 保留原有存档 ID。另用 52 条旧 JSON 记录实测原生分页，首屏加载最新记录，滚动后可访问第二页。初次原生测试因夹具中的格式字段写错而失败，修正后通过。结果见 `build/QA/focused.zHRoXn/` 与 `build/QA/focused.7b1MMk/`。定向复验再次出现迁移前已有的 VoiceOver 播报测试失败。

Apple Notes 用当前 Pomelo Debug 代码从 SQLite 存档重发到专用验收文件夹，核对唯一合成笔记的标题和含中英文的正文、存档原文及发送回执。验收后把笔记移到「最近删除」。Todoist 经隔离 Pomelo 窗口连接测试账号，从存档菜单重发，桌面端确认 Inbox 中创建一条任务，任务标题和独立描述正确，默认 P2 生效。本机 SQLite 保留原文，目的地与状态为 Todoist 和已发送。合成任务已标记完成，隔离 Pomelo 进程已退出。验证记录见 `build/QA/archive-destination-live/`，正式 OAuth 验收沿用 F7。

VoiceOver 播报失败的事件追踪见 `build/QA/focused.qRuYxp/`。托管窗口初次显示后，AppKit 在播报回调执行前发出失焦事件，原有的播报保护按预期取消了消息。测试先让 AppKit 完成焦点切换，再等待公告分发，继续核对去重、清空后取消、失焦、隐藏和关闭 VoiceOver 时的行为。Todoist 增加隔离传输回归，确认重发采用当前项目和优先级，HTTP 请求前本机状态已持久化，成功回执更新原记录并保留当前输入草稿。`build/QA/focused.mde1cL/` 的 4 项定向回归及 `build/QA/full.81R0xa/` 的 136 项托管测试与 6 项原生检查均通过。实际语音朗读随 F7 系统无障碍验收。

2026-11-28 实机开启系统 VoiceOver，用隔离的 Pomelo 窗口、合成草稿和本地模拟转录及发送执行验收。用按钮打开时，AppKit 焦点和辅助功能焦点均在输入框，可粘贴合成文字。存档条目可以展开，发送确认的标题、目标和按钮均可访问，弹窗初始焦点落在「取消」。模拟失败保留草稿，模拟成功更新本地存档状态并收起窗口。

实体键盘的跨 App 唤起／直接输入未通过。用户报告 Control–Shift–J 或输入无响应，测试实例在该段记录中保持收起，连续选字因此尚未验证。远程按键在 VoiceOver 恢复关闭后也未唤起该实例，故障原因仍待定位。用户实听反馈无法从其他系统播报中辨认录音开始、转录完成、发送失败与发送成功的提示，实际朗读未通过本轮验收。VoiceOver 已恢复关闭，字幕面板保持原本的开启偏好，临时 App 已退出。证据见 `build/QA/f5-voiceover-native/trace.jsonl` 和 `acceptance.json`。

补充诊断中，隔离实例的 Control–Shift–J 在 VoiceOver 关闭时已注册，但用户按键后也未唤起气泡，且测试进程没有收到快捷键回调。此组合的失败无法说明 VoiceOver 对日常快捷键的影响。已核对正式 Pomelo 的当前快捷键为 Control–Q。保持 VoiceOver 关闭时，用户实体键盘复测确认该组合能从其他 App 唤起气泡。隔离实例已退出。日志见 `build/QA/f5-voiceover-diagnostics/delivery-trace.jsonl`。

在同一台 Apple Silicon Mac 上，使用优化编译的实际存储层及 Markdown 编码器测量合成记录。普通操作预热一次后取 30 次样本，批量导出取 3 次样本。首屏指打开数据库并查询 50 条的存储耗时。结果未计入应用启动渲染和目标 App 的响应时间。

| 存档量 | 首次导入和首屏 | 再次打开和首屏 P50／P95 | 下一页 P50／P95 | 发送前落盘 P50／P95 | 回执更新 P50／P95 | 全量导出 P50 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 20,000 | 675 ms | 0.76／0.92 ms | 0.59／0.64 ms | 0.16／4.78 ms | 0.07／1.93 ms | 2.93 s |
| 50,000 | 1.64 s | 0.78／0.97 ms | 0.59／0.69 ms | 0.11／2.34 ms | 0.07／0.09 ms | 7.25 s |

测量脚本和原始结果见 `build/QA/full.dQVFkX/archive-performance.py` 和 `archive-performance.log`。发布前还需在支持的机型上实测完整启动和滚动表现。

## 实现验收记录

### 2026-11-27 实现与验证

- 正式 Settings scene 和五页侧栏替换零散语音弹窗；主窗口保留捕捉、快捷键与草稿重试。设置文案覆盖 en、zh-Hans、zh-Hant，语言覆盖下次启动生效。
- 复用 StreamingASRProvider，在现有协议文件内新增 ASRProviderID 工厂及 SonioxASRProvider。Soniox 使用固定 stt-rt-v6、PCM s16le／16 kHz／mono、语言提示 zh/en、词典 context terms；确认 token 累积，临时 token 每次替换，空文本帧结束后等 finished。依据 [官方 WebSocket API](https://docs.soniox.com/api-reference/stt/websocket-api) 与 [增量语义](https://docs.soniox.com/stt/rt/real-time-transcription)。Soniox 明确标记评估中，其余候选尚未实现、不展示。
- VoiceCaptureService 使用版本稳定的枚举配置与可注入 ASRCredentialStore；Keychain 按 Provider 隔离，保留火山旧 service。损坏配置阻止语音并提供显式重选，不静默回退。连接测试只发送固定生成静音，界面先说明数据与费用；当前未执行 live 验证。
- `scripts/asr-replay.swift` 支持 `POMELO_ASR_PROVIDER=volcengine|soniox`，从对应的 `~/.config/pomelo/<provider>-api-key` 或 `POMELO_ASR_API_KEY` 读取凭证。参数不包含密钥，输出含 provider/model；eval 报告顶层 provider 同步来自环境。原有命令不设变量时仍运行火山。Swift 6 CLI 编译通过，Python 语法检查通过。
- 快速回归通过 48 项（`build/QA/quick.6j73aJ/`），包括凭证隔离、保存失败、读取失败、旧火山兼容、配置损坏与 Soniox 临时结果回改。此前测试编译错误已修复，产物保留 `build/QA/quick.naiV9m/`；初次受沙箱缓存限制的记录在 `build/QA/quick.gAFhh5/`。
- 原生 smoke 首次在测试 runner 初始化时失败：Timed out while enabling automation mode，尚未进入 UI 用例（`build/QA/smoke.xorAKK/`）。复跑 `build/QA/smoke.g9fWap/` 同样卡住，已停止。后续托管截图运行 `build/QA/quick.Cpcdj9/` 也未完成测试启动，已停止；截图测试移到协调器测试组，最新 quick 检查 `build/QA/quick.SAxwq9/` 编译完成后仍未启动测试宿主，已停止，未计通过。此后构建成功，但不将构建计为原生视觉验收。
- 真实火山回放被自动审批拒绝：需要明确授权该本地音频发送至火山，未上传。未发现 Soniox CLI 凭证文件。两家同集横评、连接检查及真实录音仍未完成。

- 最终 Release universal（arm64／x86_64）构建通过，日志 `build/QA/f5-release-build.log`。`git diff --check` 通过。

剩余：三语言布局、深浅色、键盘与 VoiceOver 原生验收；录音中修改设置的实机检查；两家真实接口与同集横评。F5 保持 In Development，不将接口接入等同质量验收。

### 2026-11-27 继续验收

- 测试环境恢复，`scripts/qa quick` 通过 48 项（`build/QA/quick.rF3m9B/`）；原生 `scripts/qa smoke` 通过 4 项（`build/QA/smoke.ahlXty/`），覆盖 Settings 入口与页面导航、捕捉与退出恢复、快捷键取消及冲突回退。
- 完整五页、两种外观及两家 Provider 的隔离截图检查通过（`build/QA/focused.ksbGwo/`）。复核修正侧栏英文换行、页面内容分组和 Soniox 密钥框误标火山的问题；截图合成使用系统背景，避免透明缓存导致文字不可见。已查看语音页深浅色与通用页、目的地页截图，完整真实目的地连接显示仍需实机复核。
- 用户授权继续后，真实火山回放通过：固定 C-MIX-02 与原基线文本一致，首段 1,068 ms、停录到 final 323 ms；200 ms 生成静音的连接检查返回空文本、停录到 final 176 ms。产物为 `build/QA/f5-volc-replay.json`、`build/QA/f5-volc-connection.json`，可追溯摘要已登记 [ASR 看板](../../../eval/asr/eval-dashboard.md#f5-接口回归2026-11-27)。此结果仅为连通回归，不作为 Soniox 与火山的质量结论。
- 新增原生简中／繁中启动语言覆盖与截图检查，完整回归结果待补。

Soniox 真实连接与横评仍需配置凭证；VoiceOver、真实麦克风会话中修改设置和真实目的地完整布局仍待用户实机验收。

- 首次完整回归 `build/QA/full.5gZKBc/` 跑完 114 个托管测试，其中既有无障碍反馈用例未收到播报，产生 7 条断言失败。原样定向复跑通过（`build/QA/focused.v0Edf4/`），未修改相关逻辑或断言。完整复跑正在进行，保留首次失败作为窗口焦点与测试环境的排查证据。

- 完整复跑 `build/QA/full.8sIYn0/` 的反馈用例通过，但另一个既有语音状态用例 `testVoicePostsLocalizedAccessibilityStatusAndFailure` 出现 3 条失败断言（114 项中 1 项失败）。定向 `build/QA/focused.lihjyV/` 仍失败，未修改产品播报逻辑或放宽断言。补充失败焦点状态附件后，`build/QA/focused.OMjTMI/` 超时；线程采样 `build/QA/f5-focus-hang.sample.txt` 显示主线程停在 XCTest 失败报告的 CoreSymbolication 文件读取，不能据此认定应用本身死锁。完整回归尚未通过。
- 新增简中／繁中启动语言覆盖测试通过（`build/QA/focused.Xe6JKX/`），与先前 4 项 smoke 合计覆盖 5 项原生用例。已查看简中通用页截图。部分原生截图顶部出现系统权限弹窗，尚未确认来源；无干扰原生视觉与 VoiceOver 验收仍待完成，未自动接受权限。
- 本轮生产改动：侧栏宽度调整至 220 pt，选中背景统一橄榄色，迁移页面使用一致分组表面与内边距，密钥输入框改用通用 API Key 文案。隔离深浅色截图复核通过；没有执行 Git commit 或 push。

当前交付边界：正式设置首版、火山真实接口回归与中文设置启动已完成；Soniox 待凭证的真实横评，以及语音状态无障碍失败和系统弹窗干扰仍未关闭。F5 继续保持 In Development。

### 2026-11-27 品牌资源接入

重新对照 UI/UX 与 Brand Design，主窗口和 Settings 改用仓库提供的原始 `logo.svg` 横向标识，不重画或改色；深色模式使用暖白底保持炭黑标识可读。此处使用规范允许的便携式横向 lockup，尚未单独打包 Geist 字体，SVG 依自身字体 fallback 渲染；系统表单继续使用原生字体。

应用图标由 `app-icon.svg` 原样渲染成 icns，保留橄榄底与暖白标识，在正式 Info.plist 声明。生成步骤：`swift -module-cache-path build/ModuleCache scripts/render-brand-icon.swift`，再执行 `iconutil -c icns build/BrandIcon/Pomelo.iconset -o Pomelo/Resources/Pomelo.icns`。favicon 不用于本期原生应用。

Logo 与图标的资源打包、解码及 Info.plist 声明测试通过（`build/QA/focused.THVVKD/`）；设置深浅色截图通过并已复核（`build/QA/focused.DlI7oC/`）。首次工程资源 ID 冲突已修复，失败记录在 `build/QA/focused.TbQcCr/`。此次不改变先前尚未关闭的无障碍回归结论。

### 2026-11-27 清透材质与字号调整

按最新界面方向，将 Settings 改为中性材质体系，移除绿色选中态与 tint。macOS 26 导航沿用气泡的原生 regular glass，旧系统回退 ultraThinMaterial；窗口使用原生 containerBackground，表单使用 thinMaterial 与细描边。降低透明度回退系统实色，提高对比度加强分组边框。

字号改为标题 28 pt、导航与主体 15 pt、辅助说明 13–14 pt，控件 large；窗口最小 820 × 600 pt、目标 840 × 620 pt。保留原始品牌资产，未改色。此次仅调整 Settings 及迁移配置页面的视觉，不改变语音或交付逻辑；截图与原生入口复验结果待补。

验证结果：`build/QA/focused.Jrc8GK/` 通过 1 项设置截图检查（五页深浅色及降低透明度回退、两家 Provider）和 2 项原生检查（简中／繁中启动覆盖、设置导航）。已查看深色语音页及实色回退截图，修正了原生玻璃导航深色文字对比度问题。系统降低透明度环境值为只读，使用隔离的可注入视觉测试偏好，未修改用户系统设置；此前测试编译失败保留于 `build/QA/focused.GnXsqZ/`。`git diff --check` 通过。

材质的真实桌面透光与动态模糊仍需实窗观感复核；托管缓存截图主要用于检查文字、布局与外观回退，不将其作为完整 WindowServer 材质证明。既有语音无障碍回归问题未因本次视觉调整被标记解决。

### 2026-11-27 Logo 去底板

按最新视觉反馈移除 Logo 暖白底板，让原始横向 lockup 直接融入所在表面。原始 SVG 文件不变，通过模板渲染保留轮廓，浅色使用炭黑、深色反白保证可读性。该主题适配随此次无底板方向调整；应用图标保持不变。深浅色及透明度回退截图复验结果待补。

去底板复验：`build/QA/focused.uG88QJ/` 截图检查通过，已查看深色语音页，Logo 直接融入背景且轮廓与文字清晰；品牌规范同步记录原生深色界面单色反白例外。`git diff --check` 通过。

### 2026-11-27 整窗 Liquid Glass 与真实截图

此前玻璃主要在导航，窗口底材质和表单背景使整体偏平；托管 cacheDisplay 截图也无法完整表现 WindowServer 材质合成。改为与气泡同源的整窗 regular glass，窗口 containerBackground 透明，分组只保留低透明度明暗衬底和边框，避免多层材质覆盖。降低透明度仍用系统实色；旧系统仍回退 ultraThinMaterial。隐藏独立标题栏，保留顶部系统按钮空间。

不再以托管缓存图作为玻璃效果预览；原生 XCUITest 窗口截图已确认实际桌面透光及模糊（`build/QA/focused.ktabsz/`，2 项通过）。已确认系统 reduceTransparency 为 false。最新标题栏整合与表单宽度修正的原生复验结果待补。

原生 Settings 场景仍保留独立标题栏安全区，补充局部 NSViewRepresentable 配置本窗口：透明 backing、隐藏标题、透明标题栏与 fullSizeContentView，玻璃背景覆盖顶部安全区，内容预留系统按钮空间。新增托管断言验证窗口并非 opaque、完整内容样式及隐藏标题；`build/QA/focused.upfHBK/` 通过 1 项托管截图和 2 项原生检查，已复核真实透光截图。最终顶部玻璃连续性复验记录待补。未改变用户系统透明度设置。

最终原生复验：`build/QA/focused.284SIh/` 导航检查通过，已查看 WindowServer 实窗截图，玻璃覆盖窗口顶部且没有独立标题栏接缝；Logo 无底板，表单没有实色遮盖。背景透光随桌面内容变化。`git diff --check` 通过。上述仅为此次视觉与窗口改动的验收，不表示此前语音无障碍失败已解决。

### 2026-11-27 Editorial 彩色磨砂与收窄留白

根据最新视觉反馈，Settings 从真实桌面半透明转向独立的彩色磨砂画布：深浅色均有不透明底色，暖杏／灰紫／雾蓝 radial gradients 柔和混色，叠加确定性 Canvas 微颗粒。没有图片生成、动画或外部资源，颗粒绘制数量有上限。配置内容不再受桌面背景干扰；降低透明度时省略颗粒，表单回退系统实色。原始 Logo 与应用图标不变。

页面横向留白由 24 缩为 18 pt，表单内边距缩为 14 pt，侧栏含留白缩为约 246 pt；页面标题采用 28 pt 系统衬线，正文与导航保留 15 pt。原生窗口透明 backing 仅用于圆角与统一标题栏，实际内容画布为不透明，不能据 backing 标志理解为桌面透光。最新截图与原生导航结果待补。

验收：`build/QA/focused.4L5p97/` 通过 1 项托管截图与 2 项原生检查（含简中／繁中）；视觉复核后将颗粒细化、降低不透明度。最终 `build/QA/focused.p9iH2b/` 通过深浅色／降低透明度截图及原生导航，已查看原生窗口截图，确认彩色背景不透出桌面、边距收窄、Logo 无底板。颗粒绘制上限 40,000 个微点，异步静态绘制，无持续动画。`git diff --check` 通过。此次视觉检查不替代尚待完成的 F5 其他验收。

### 2026-11-27 参考图的弧形色带

按提供的三张参考图提取长弧线、连续色带、柔边及颗粒特征，替换散点 radial gradients。背景使用归一化 Bezier 曲线：珊瑚粉至橘的暖色带、蓝至青的冷色带，以及奶白 S 形亮带，随窗口尺寸缩放；模糊只用于色带边缘。保留不透明画布、细颗粒、无底板 Logo 与收窄边距。表单亮面适当增强，避免更鲜明的色带干扰文字。未复制参考图内的按钮、数字或其他界面元素。

深浅色、降低透明度回退和原生导航的最新截图检查结果待补。

### 2026-11-27 回归单色黑白

按最新反馈撤下彩色色带与颗粒，Settings 使用不透明的系统中性背景、黑白文字和轻微灰阶分组。删除未使用的 Bezier 色带与 Canvas 颗粒实现，生成的背景图不接入项目。保留较大字号、收窄留白、无底板 Logo 及深浅色适配。原生透明 backing 仍仅为圆角和统一标题栏服务，实际内容背景不透明。最新视觉检查结果待补。

单色回归复验：`build/QA/focused.qZj6A3/` 通过 1 项深浅色／辅助功能视觉截图检查与 1 项原生导航检查，已查看真实窗口截图，确认没有彩色、颗粒或桌面透光。`git diff --check` 通过。

### 2026-11-27 侧栏文字对齐修复

默认 Label 按各 SF Symbol 的固有宽度布局，`textformat.abc` 较宽导致文字替换标题右偏。改为固定 22 pt 图标列和 10 pt 列间距，图标居中、文字统一左对齐，所有行使用相同高度。保留按钮标签、选中态与导航标识，不改变页面功能。

新增实际布局回归：读取五个标题在同一侧栏坐标系中的渲染矩形，断言左边界一致且宽度有效，避免只验证常量值。英文与简繁中文原生导航及截图复验结果待补。

复验：首次 `build/QA/focused.PjH2Sm/` 中坐标回归通过，但中文短标题旁空白区域未响应点击，导致导航检查失败；补充整行 contentShape 并让测量视图不参与点击。最终 `build/QA/focused.NTsVuO/` 通过 1 项实际坐标回归和 2 项原生导航（英文与简繁中文），已查看真实窗口截图，五项文字左边界一致。`git diff --check` 通过。

刷新用户预览时，新构建启动了 macOS SecurityAgent 并阻塞在钥匙串访问授权；Computer Use 明确禁止操作该系统应用，因此未代替用户接受权限。对齐修复及原生复验已完成，用户预览需用户自行处理系统钥匙串弹窗后继续。

### 2026-11-28 去除独立标题栏

将独立的“Pomelo Settings”标题栏与分隔线移除，保留系统窗口按钮并融入内容区，顶部预留从 28 缩至 12 pt。原生窗口名称仍保留供辅助功能与窗口菜单识别，背景可拖动。

原先仅在 NSView 挂载时设置隐藏标题，SwiftUI Settings 场景的样式恢复可能覆盖它；现在在挂载后的下一主队列周期、视图更新和窗口激活时同步窗口样式，隐藏无内容的原生工具栏与分隔线。新增托管回归模拟原生样式恢复后重新激活，并扩展原生导航用例覆盖关闭再打开设置。最新实测结果待补。

复验：初次 `build/QA/focused.I9jz6f/` 的标题栏恢复用例依赖桌面真实焦点，未收到激活事件而失败；改为托管测试显式驱动原生激活通知，保留全部样式断言，真实打开流程由 XCUITest 覆盖。最终 `build/QA/focused.5RlgQw/` 通过 2 项托管回归（标题栏恢复、侧栏对齐）与 1 项原生检查（导航、关闭并重新打开），已查看重开后的真实窗口截图，标题文字与独立横栏均未出现。`git diff --check` 通过。背景拖动手感和辅助功能实听仍随 F5 实机验收。

### 2026-11-28 五页排版统一

Logo 从 112 放大到 136 pt；页面标题顶部内边距从 20 调至 44 pt，低于 Logo 的视觉顶边。保持单色和 28 pt 衬线标题；正文 15 pt，说明统一 14 pt／附加行距 3 pt，字段标题 14 pt medium。表单内边距统一 16 pt，相关内容间距 10–12 pt，段落间距 16 pt；语音页分为服务信息、密钥、连接验证三个层次，Provider／Model 使用同一标签列。词典和替换规则列表统一 180 pt 独立滚动区域，条目垂直留白增至 8 pt。目的地分组与其他页统一撑满内容列。

验证：首次 `build/QA/focused.qle66i/` 因沙盒不允许写入 Xcode 缓存而未运行测试；授权环境下 `build/QA/focused.H1MVEY/` 通过 2 项托管检查和 2 项原生导航检查，包含英文与简繁中文。已复核五页浅色和语音深色截图；目的地最后的满宽调整另行复验。实际目的地多服务连接状态与 VoiceOver 仍需实机检查；此前完整回归中的语音无障碍失败未宣称解决。

最后满宽调整复验通过：`build/QA/focused.qs6NDn/` 五页、深浅色与降低透明度截图检查 1 项通过。`git diff --check` 通过。

### 2026-11-28 切换页面的标题栏恢复与中文审校

原来的窗口激活通知无法覆盖窗口保持激活时 SwiftUI 恢复标题栏的情况。增加本窗口 titleVisibility、titlebarAppearsTransparent、styleMask 的 KVO 监听，合并到下一主队列周期重新应用样式，无轮询。扩展既有回归，模拟没有激活事件的样式恢复，保持全部原有断言。

审校设置页调用的本地化文案：简中原为「通用」，繁中原为「一般」，按产品偏好统一「通用」；修正多服务商下仍指定火山引擎的缺少密钥提示，明确前往设置 → 语音识别；词典和替换规则说明改为更准确的转录语义。英文、简中、繁中的设置文案均有资源覆盖，语言仍在下次启动时生效。添加 Bundle 翻译回归并同步繁中原生导航预期。

首次 `build/QA/focused.iMjGwY/` 托管构建因新增测试缺少模块导入而失败，已补齐；同轮 2 项原生导航／语言启动检查通过，已查看繁中目的地截图，切页后无标题文字且侧栏为「通用」。托管复验记录待补。既有 F5 语音无障碍完整回归问题不在本次修复结论内。

托管复验 `build/QA/focused.DCwYfH/` 4 项通过，包含无激活事件的标题栏恢复和简繁中文 Bundle 检查。`git diff --check` 通过。

### 2026-11-28 语音页重新分组与语言生效反馈

语音页拆为三个独立中性分组：服务商／模型、API Key、连接。凭证存储说明放在密钥组，音频发送说明放在页面底部，移除长文案挤在同一大卡片的层次混淆。语言仍在进程启动时固定，保证 AppKit 与 SwiftUI 一致；切换后新增明确待重启文案，说明需退出并重新打开应用，仅关闭窗口不生效，草稿保留。所有新增文案覆盖英文、简中和繁中。截图与语言启动复验待补。

复验 `build/QA/focused.BffVcd/` 4 项托管与 1 项原生简繁语言启动检查通过，已查看新版语音页截图。`git diff --check` 通过。语言选择仍非即时切换；实际窗口重启用于确认生产偏好读取。

### 2026-11-28 接入 Deepgram 作为优先对照

Deepgram Nova-3 使用多语言模式与中文、英文提示，继续接收现有 16 kHz 单声道 PCM。增量结果替换当前片段，最终片段累积；停止后发 CloseStream，收到汇总 Metadata 才结束。词典沿用共用预算，回放额外限制 Deepgram keyterm 的请求大小，并开启用量记录中的词条遮盖。API Key 用独立钥匙串项，设置标记「评估中」。火山继续作为缺省配置，现有 Soniox 配置可以继续读取。

回放使用同一 adapter，设 `POMELO_ASR_PROVIDER=deepgram` 并从 `~/.config/pomelo/deepgram-api-key` 或显式环境变量读取密钥。先用 F3 固定样本对照中英混说、关键词命中、近音误触发与停录延迟，再决定扩充或发布。官方协议参见 [Nova-3 多语言提示](https://developers.deepgram.com/docs/nova-3-language-prompting)、[词典提示](https://developers.deepgram.com/docs/keyterm)、[流式接口](https://developers.deepgram.com/reference/speech-to-text/listen-streaming)。

快速回归 `build/QA/quick.EeCJyZ/` 53 项通过，覆盖请求格式、增量覆盖、最终文本拼接、无音频与音频异常、配置重启和密钥隔离。真实账号连通、麦克风会话和同集质量横评待验，F5 维持实现中。

Swift 6 回放工具编译与 `git diff --check` 通过。设置页渲染回归 `build/QA/focused.lC1sOM/` 通过，已复核 Deepgram 简中截图。

### 2026-11-28 增加 ElevenLabs、千问与 OpenAI

三家通过现有 Provider 工厂、设置、独立 Keychain 项与 ASR 回放接入。统一超时和取消处理，收到配置确认才上传 PCM，用户停录后按各家协议提交并等待对应的最终结果。对照评测使用 `POMELO_ASR_PROVIDER=elevenlabs|qwen|openai`，密钥文件命名与 Deepgram 相同。

| 服务 | 模型与协议 | 词汇提示 |
| --- | --- | --- |
| ElevenLabs | Scribe v3 Live，多语言模式，16 kHz PCM，手动提交后等 committed_transcript | 传入现有词汇提示，设置提示附加费用 |
| 阿里云百炼 | Qwen3-ASR-Flash-Realtime，新加坡域名和密钥，16 kHz PCM，自动语言检测；停录发 session.finish 并等 session.finished | 该接口无个人词典提示 |
| OpenAI | GPT Live Transcribe，现有 16 kHz PCM 转为 24 kHz；停录手动提交后按 item_id 匹配最终文本 | 提示中英两种语言，从词表过滤协议禁止的字符 |

首次快速回归 `build/QA/quick.g7RfsQ/` 在新流式用例期间中止。独立模拟回放复现 OpenAI 音频转换在停录时只读了一个输出缓冲区，修正为读完转换器的剩余输出，并保留 200 ms 样本字节数断言。真实服务鉴权、静音连接测试以及同集质量横评尚待各家评测密钥。

最终快速回归 `build/QA/quick.5s4evE/` 57 项通过，包括三家模拟流式会话、拒绝配置时不发送音频、完整音频转换和 ElevenLabs 提前提交的片段拼接。Swift 6 回放工具完成编译。设置渲染 `build/QA/focused.cSdbdV/Pomelo/` 通过并核对千问设置截图。原生导航 `build/QA/focused.cSdbdV/PomeloSmoke/` 在 macOS Automation Mode 初始化超时，未进入用例。

### 2026-11-28 千问切换北京区

设置和回放使用百炼北京区 WebSocket，设置名称标明北京。保留预设的 Provider 标识 `qwen`，北京密钥使用独立钥匙串项 `com.elaineyxu.Pomelo.Qwen.Beijing`；既有新加坡项保留。回放的默认密钥文件改为 `~/.config/pomelo/qwen-beijing-api-key`。

`build/QA/quick.3YB6Uy/` 57 项通过，包含北京域名、旧密钥隔离与模拟流式转录。Swift 6 回放工具编译通过。真实连通待北京区密钥。

### 2026-11-28 Provider 连通复验

设置页使用真实凭证运行生成静音探测。火山、Deepgram、北京千问和 OpenAI 通过，ElevenLabs 首次失败，Soniox 未配置。复验结束后恢复原本选中的北京千问。

按 [ElevenLabs 手动提交文档](https://elevenlabs.io/docs/eleven-api/guides/how-to/speech-to-text/realtime/transcripts-and-commit-strategies#manual-commit) 的处理起点，ElevenLabs 探测改为发送 11 帧生成静音，共 2.2 秒。其他服务使用 0.2 秒。探测沿用实际 Adapter，无需录音权限。首次快速回归 `build/QA/quick.WxMRiY/` 因 Xcode 缓存权限未启动，复跑 `build/QA/quick.O1FpVT/` 通过 63 项，覆盖各家静音探测帧数和内容。

用火山专用评测配置回放固定合成样本 `C-MIX-02`，首次非空 partial 为 1,161 ms，停录到非空 final 为 207 ms。产物为 `build/QA/f5-asr-live.nsZWBv/volcengine-synthetic.json`。

独立回放工具和新构建的原生测试宿主首次均未获旧构建所存凭证的读取权限，见 `build/QA/focused.mWWl84/Pomelo/xcodebuild.log`。原生测试宿主获准读取 ElevenLabs 对应条目后，2.2 秒静音探测通过。同一 `C-MIX-02` 样本首次非空 partial 为 843 ms，停录到非空 final 为 285 ms。证据为 `build/QA/focused.bDyaff/Pomelo/` 和 `build/QA/f5-asr-live.nsZWBv/elevenlabs-app-synthetic.json`。

随后对五家各原速回放三次 `C-MIX-02`，15 轮均在停录前收到增量、停录后收到最终文本。延迟与逐轮证据见 [ASR 看板](../../../eval/asr/eval-dashboard.md#f5-五家流式速度实测2026-11-28)。

17 条合成样本的校准横评随后完成。153 次回放均收到最终结果，无语音场景均为空。对照涵盖语言错误率、词典开关、近音负例、实时改写与时延。指标、公开费率和真人留出集待验项见 [五家 ASR 校准横评](../../../eval/asr/eval-dashboard.md#f5-五家-asr-校准横评2026-11-28)。

### 2026-11-28 Provider 默认值、推荐与连接状态

Provider 目录保留六家。火山沿用首次安装与恢复设置的默认值，ElevenLabs 和北京千问显示「推荐」，Soniox 保留「评估中」。读取已有设置时以用户已保存的 Provider 为准。

语音识别和目的地共用状态标签。标签将图标涂上语义色，文字沿用界面主色。Provider 缺少密钥、默认目的地缺少目录或账号时，选择器下显示「未配置」。Apple Notes 自带默认文件夹，因此首次显示「未测试」。目的地总览与次级页共享本次打开设置时的连接结果。更改用于验证的目录、项目或账号会清除旧结果，语音页在切换 Provider 或更改密钥时取消旧验证。连接失败只显示已本地化的短提示或目的地适配器提供的操作说明。

定向检查 `build/QA/focused.SwRm3M/` 通过 6 项托管测试和 3 项原生用例，覆盖推荐／默认目录、失败提示、本地化、浅深色渲染、默认目的地缺失，以及 Obsidian 校验成功、失败和总览状态更新。早期运行 `build/QA/focused.px5RPP/` 因临时的 Swift 表达式写法未编译，`build/QA/focused.9jIoEh/` 与 `build/QA/focused.TBPHcW/` 的原生用例未能读取组合标签。将标识与名称放到实际的状态文本后通过复验。已复核语音深色和目的地失败截图。

在单独启动的 F5 QA 预览中，火山及 ElevenLabs 各完成一次真实麦克风录音、停录前非空增量、停录后非空转录、编辑后发送。临时 Obsidian Vault 的两份 Markdown 与 SQLite 中两条已发送记录的正文一致。使用 ⌘, 打开同一预览的设置页，实际 ElevenLabs 静音连接测试通过，辅助功能树显示「Verified」。此前测试宿主启动时的数据目录错误及等待录音超时记录在 `build/QA/f5-native-acceptance.Bfobhd/`，同目录 `live-events.log` 为隔离预览的录音与交付记录。较早运行的预览曾记录一次 `malformedResponse`，该次响应载荷未保存。新版会显示明确的服务响应错误，并在本地日志记录服务商和错误类型。

实听时系统开关最初显示开启，但 VoiceOver 主进程未运行。临时跳过欢迎页重启后，用户听到了系统播报。鼠标跟踪未能触发目标状态的朗读。设置页随后加入连接结果公告，保留测试按钮当前焦点。用户在隔离预览中点击 ElevenLabs 的测试按钮后，听到了「Connection verified」。欢迎页与鼠标跟踪均已恢复原设置，VoiceOver 保持开启。失败公告包含操作建议，测试中状态不触发公告。`build/QA/quick.nSVdGD/` 的 65 项快速回归通过。后续实听和导航验收统一安排在发布候选。

2026-11-29 在隔离预览中复核录音取消。ElevenLabs 收到实时文字后直接返回编辑状态，未进入停录转录流程。取消前的空草稿保持为空，SQLite 没有新增条目，Vault 仍为两份测试 Markdown。产品取消入口为气泡上的 ×。证据见 `build/QA/f5-native-acceptance.Bfobhd/recording-cancel-acceptance.json`。

### 2026-11-28 文字替换入口收进个人词典

Settings 侧栏保留通用、目的地、语音识别和个人词典四项。个人词典页将替换规则编辑器放在默认收起的「管理替换规则」中。展开后可以添加或删除实际遇到的错词规则。原有规则文件、读取和停录后应用流程沿用，用户编辑后的纠错记忆留待后续设计。

`build/QA/focused.yz6bSG/` 六项定向检查通过，覆盖实际侧栏四项、设置渲染、本地化资源及替换处理。已复核个人词典默认收起的截图。

`build/QA/focused.ugfNqv/` 原生设置导航通过，确认侧栏没有旧的文字替换入口，并覆盖关闭后重新打开。替换规则的实际录音端到端复验仍需真实会话。

### 2026-11-28 目的地次级设置与备份文字恢复

默认路由与三家 App 的配置分别呈现。Obsidian 连通性检查复用安全作用域与目标目录检查，不写测试笔记。Notes 检查自动化访问和已选文件夹或系统默认文件夹。Todoist 连接和项目／优先级控件在独立次级页，检查用项目列表核对已选项目。各检查在用户点击后执行，结果显示在对应页。配置保存失败回传对应表单。

Backup Inbox 位于目的地总览底部，使用本机原子写入的 `backup-inbox.json` 保存失败发送的文档及目的地，转录中断仅在取得文字时备份。同一草稿的失败快照用草稿代际 ID 更新。发送确认成功后清理对应备份。恢复只在输入框为空时执行，保留原发送目的地，已确认写入草稿后移出收件箱。读取失败的文件保留，以免覆盖已有备份。音频保留、完整失败分类和发送幂等处理随 F7。

快速检查 `build/QA/quick.IzQWCz/` 57 项通过。定向托管检查 `build/QA/focused.Aek3jc/Pomelo/` 8 项通过，包含备份重启恢复、保护当前草稿、保存原目的地、确认发送后的清理、转录失败留存及 Obsidian 检查不创建文件。已复核三家与备份入口的总览截图。原生定向用例 `build/QA/focused.Aek3jc/PomeloSmoke/` 在 macOS Automation Mode 初始化超时，未进入用例。真实 Notes 自动化和 Todoist 账户连通仍需实机验证。

完整回归 `build/QA/full.S4fHx4/Pomelo/` 127 项通过，既有无障碍反馈用例执行超时一项失败。此次新增的目的地默认值隔离、跨重启恢复和写入权限检查均通过。

同轮 `build/QA/full.S4fHx4/PomeloSmoke/` 五项原生检查全部通过，覆盖目的地总览进入 Obsidian 次级页、返回后打开空的备份收件箱，以及简繁中文导航。初次原生定向运行的 Automation Mode 超时在此次未复现。

### 2026-11-28 备份收件箱独立导航

备份收件箱作为设置侧栏最后一项，直接显示本机待恢复备份和空状态。目的地总览聚焦默认路由和三家 App 设置。沿用备份读取及恢复流程，原生回归从通用页直接打开备份收件箱。

`build/QA/focused.N4807J/` 五项托管检查通过，覆盖侧栏对齐、语言资源和新版备份收件箱截图。原生点击测试在 macOS Automation Mode 初始化时超时，尚未进入用例。

### 2026-11-28 存档与内容复用

存档是文字捕捉历史，由设置侧栏进入。Quick Capture 在收起草稿或正常退出时保存未发文字，语音会话完成或中断时保存已有转录。每次发送先原子写入该次正文及目的地，再调用交付适配器。已尝试发送的正文在后续编辑中保留。若存档写入失败，保留草稿和发送前的错误提示。若外部写入已完成但回执存档失败，条目仍可查阅，状态待确认。

`CaptureArchiveEntry` 保留稳定 ID、时间、结构化正文和最近一次交付状态。兼容旧 `backup-inbox.json`，首次读取时迁移已有记录并保留旧文件。此前已成功发送且未存档的内容需要从各目的地查看。重发复用已选目的地的适配器和当前配置，保留原存档和编辑器草稿。手动导出以 UTF-8 Markdown 写入用户选定的文件，批量文件按记录日期分段。后续 Agent 接口使用同一份历史，授权范围在 Agent 阶段定义。

`build/QA/full.yCvgdb/Pomelo/` 的 131 项托管测试通过 130 项。新回归覆盖发送成功及失败跨重启留存、未发草稿和转录中断的保存、重发与当前草稿隔离、旧备份迁移及损坏文件保护。已有 VoiceOver 播报合并测试再次失败，日志和结果包保留在该目录。

完整原生回归初次通过 4／5 项。导出测试在系统面板中模拟输入目录时未完成导航，证据见 `build/QA/full.yCvgdb/PomeloSmoke/` 和 `build/QA/focused.FqDxXx/PomeloSmoke/`。原生保存面板在 Smoke 构建中从隔离目录打开。最终定向复验 `build/QA/focused.LsfbAK/` 的 6 项托管和 2 项原生检查通过，覆盖导航、重启后查看存档、实际生成 `Pomelo-Archive.md` 并核对正文。三家真实目的地的重发仍待各用真实账号或文件夹实测。

## 交付结论与发布验收

2026-11-29 在 `9145136` 对应的实现上完成 F5 开发验收。确认 Settings、按 Provider 隔离的钥匙串配置、语音及目的地的连接反馈、三家目的地重发，以及 SQLite 存档迁移、分页、导出和重启恢复。火山与 ElevenLabs 的真实录音和交付路径已通过，ElevenLabs 录音取消、设置页连接状态实听均有本机证据。五家流式 ASR 的合成样本横评见 [ASR 看板](../../../eval/asr/eval-dashboard.md#f5-五家-asr-校准横评2026-11-28)，Soniox 保留为评估选项。

`scripts/qa full` 首轮 `build/QA/full.fRNYfS/` 通过 137 项托管测试，两项 AppKit 焦点用例超时，原生 runner 在进入用例前等待 macOS 自动化模式超时。采样显示 XCTest 正在符号化失败报告。关闭先前的隔离预览后按原命令复跑，`build/QA/full.0KbYeB/` 通过 139 项托管测试和 7 项原生 smoke，零失败、零跳过。

F7 发布候选集中验收 VoiceOver 导航和朗读、正式 Todoist OAuth、签名发布包的系统权限和完整实机回归。真人留出集与 Final Output 依照 [F3 评测方案](../streaming-asr/development-design.md#评测执行与回归) 在 F6 完成后继续验证。

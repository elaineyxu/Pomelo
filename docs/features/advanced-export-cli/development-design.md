# F7 Advanced Export & CLI — 开发设计

> 文档类型：开发设计
> 文档状态：已验收
> 设计日期：2026-12-13
> 对应文档：[产品设计](product-design.md)
> 实现基线：`5edc64f`

## 设计摘要与关键决策

让 Archive 列表、Markdown／CSV 导出和 CLI 共用查询模型及存档读取路径。保留现有写入、记录 ID、排序和单条复制。导出使用独立的只读 SQLite 快照，CLI 通过由 Pomelo 开启和关闭的本机接口读取存档。

| 能力 | 当前方案 | 验证状态 |
| --- | --- | --- |
| 组合查询 | SQLite 下推日期、目的地、状态及游标，解码后匹配正文 | 已验证 v1 数据、日期边界及跨页组合查询；超大资料库的延迟留待实测 |
| 导出 | 复用独立只读连接及同目录原子替换，按范围逐条写入 | 托管测试及 Numbers 导入已通过 |
| CLI | 签名命令行 target 通过同用户 Unix domain socket 调用运行中的 Pomelo | 打包 CLI、IPC、双架构及签名已验证 |
| 授权 | Settings 中一次启用，默认关闭；Pomelo 在服务端检查授权 | 已验证共享读取与撤销后的错误响应 |

## 现有实现与改造范围

代码依据为本地 `origin/main` 的 `9473cff`。F7 分支已快进至该 Archive 基线。

- `Pomelo/Platform/Storage/CaptureArchiveStore.swift` 已提供 SQLite v1、WAL、按 `(created_at, id)` 倒序分页、按 ID 读取及原子 Markdown 导出。正文以编码后的 `CaptureDocument` 存储，可直接套用现有解码路径。F7 初版沿用 v1。
- `Pomelo/Domain/Capture/CaptureState.swift` 的 `CaptureArchiveEntry` 提供 Markdown 正文及五种状态。现有批量 Markdown 区段只有时间和正文，F7 批量格式补齐目的地和 ID。
- `Pomelo/App/CaptureCoordinator.swift` 管理翻页和发送后的列表更新。`Pomelo/UI/ContentView.swift` 的 `CaptureArchiveSettingsView` 提供存档列表、复制、全量和单条 Markdown 导出。沿用现有入口、保存面板、错误反馈和复制行为。

## 模块职责与文件变更

| 位置 | 改造 |
| --- | --- |
| `Pomelo/Platform/Storage/CaptureArchiveStore.swift` | 扩展查询、筛选后的分页、匹配 ID 和导出范围；复用只读连接、解码和原子落盘。 |
| `Pomelo/App/CaptureCoordinator.swift`、`Pomelo/UI/ContentView.swift`、`Pomelo/Resources/Localizable.xcstrings` | 接入筛选、选择模式、格式选择、加载错误及 CLI 设置。沿用状态本地化标签。 |
| `CaptureArchiveExportFormat`（位于存储文件） | 集中管理 Markdown 区段、CSV 编码及公式样式文本处理。 |
| `Pomelo/Platform/ArchiveCLI/`、`PomeloCLI/main.swift` | 服务绑定授权和查询；CLI 解析参数、传输请求、输出 JSON 和退出码。协议类型由 App 与 CLI 共享。 |
| `Pomelo/App/PomeloRuntime.swift`、`Pomelo.xcodeproj/project.pbxproj` | 绑定服务生命周期及 CLI 签名打包。验证 Debug、Smoke 和 Release 连接及数据隔离。 |

## 数据、接口与状态

### 查询与勾选

查询对象包含去掉首尾空白的正文子串、日期上下界、目的地条件（任意／空值／具体值）及状态。日期从本地日历转换为下界含当日起点、上界取结束日的次日起点且排除该点。按日历加一天以覆盖夏令时间边界。正文用已解码的正文文本进行字面匹配，仅折叠 ASCII 英文字母大小写。所有 SQL 值绑定参数。

游标沿用 `(created_at, id)`。有正文条件时分批扫描候选直到收集到页大小加一条命中或耗尽，下一页从最后一条返回的命中继续。查询提交后重置游标，用请求代际丢弃旧请求的迟到结果。发送回执或归档更新可能改变旧行的匹配状态，应使当前筛选结果失效并重新读取。

勾选保存为存档 ID 集合。全选读取当前条件匹配的全部 ID，不依赖列表已加载页。条件变化时按新条件交集收敛选择，期间禁用所选导出；旧查询结果不得恢复已经清掉的勾选。

### 文件导出

确认保存时冻结格式及范围（整组条件、选中 ID 与当前条件、单条 ID），在独立只读事务中以同一排序遍历结果。大量选择使用分批 ID 查询或有序扫描后按 ID 集合匹配，避免生成超长 SQL 参数列表。若确认后范围已变为空，提示并保留原文件；已选范围有记录变更而无法导出完整选集时，提示刷新选区并重试。

单条 Markdown 保留现有正文。批量 Markdown 区段保留时间、目的地、稳定 ID 和正文。CSV 使用 UTF-8，列顺序为 `id,created_at,destination,body`，时间使用含时区的 ISO 8601，目的地用稳定值，空值留空。字段整体加引号、内部引号加倍，换行保留在字段内。对公式样式开头的正文写入文本前缀；表格显示及文本往返影响需用真实导入路径验证，并在导出说明中说明前缀。单条 CSV 含表头和一行。复制仍取单条完整 Markdown。

### CLI 协议与生命周期

CLI 提供 `pomelo list`、`pomelo search [--query …] [--from YYYY-MM-DD] [--to YYYY-MM-DD] [--destination …] [--status …]` 和 `pomelo get <id>`。列表和检索接受 `--limit`（默认 50、上限 100）及 `--cursor`；`--help` 提供参数、示例和连接前提。游标绑定规范化条件，条件或版本变化时返回参数错误。单次请求使用有限大小的版本化消息及超时。每页来自一致读取，后续页可看到库更新，新一轮遍历从首屏开始。

成功时 stdout 只输出 JSON。分页返回 `items` 和 `nextCursor`，单条返回一个对象；记录包含 `id`、`createdAt`、`destination`、`status` 及 `markdown`。空结果正常退出，stderr 的结构化错误与非零退出码区分参数错误、未授权、记录不存在、App 未运行／连接失败及存档读取失败。客户端和服务端均校验输入。协议由 App 与 CLI 同步版本发布。

首版采用运行中的 Pomelo 提供连接，窗口可关闭。启用时开启只读请求入口，多 Agent 共享。签名的 CLI 随 App 分发于 `Contents/Helpers/pomelo`。Settings 提供可复制的帮助命令，README 提供 Agent 接入方式。Pomelo 未运行、路径过长或发行构建无法访问 socket 时的用户反馈和恢复流程，随实机验证收敛。

## 异常处理与安全

- Socket 使用同用户独占目录及限制权限，核对对端用户 ID。端点发现与 App 运行状态须能区分授权关闭和服务不可达。测试和发布使用独立命名空间；旧 socket 清理先验证所有者和文件类型。
- 每次读取和写回响应前由服务端核对授权。关闭时拒绝新读取并取消或丢弃尚未返回的结果。CLI 不直连 SQLite；授权开关约束 Pomelo 提供的 CLI 读取入口。
- 搜索及导出遇到存档解码或 I/O 错误时明确失败。继续沿用安全作用域、同目录临时文件、同步并原子替换；错误或取消时清理临时文件。长遍历在批次间检查取消，且限制并发 CLI 请求，避免挤占录入和导出。
- 日志仅记录请求类型、耗时和错误类别，正文、查询词及导出内容不进日志。CLI 文档将 Archive 正文描述为用户数据，供 Agent 引用。

## 测试与验证

| 验收范围 | 计划 |
| --- | --- |
| 组合条件和历史记录 | 扩展 `PomeloTests/QuickCapture/CaptureStorageTests.swift`，覆盖 v1 数据、五种状态、空目的地、中英文字面匹配、日期边界及同时间游标。 |
| 翻页、全选、状态变化与导出范围 | 托管测试覆盖超过一页、跨页选择、旧请求竞争、交集收敛、导出与 CLI 的 ID 一致，以及读快照期间有并发归档。 |
| Markdown、CSV、复制与回退 | 自动测试保留原有单条及全量断言，新增双格式、特殊字符、缺行及写入失败。通过 Native smoke 检查筛选、复制、取消保存和选择操作；在目标表格应用检查 UTF-8、多行字段及公式样式文本。 |
| CLI 和授权 | 拟新增隔离 socket 与临时存档的集成测试，覆盖两个客户端、关闭后的在途响应、无命中、非法游标、缺失 ID、服务断开及读失败。实机检查 App 窗口关闭、退出重启、安装路径和实际 Agent 调用。 |
| 工程与发行 | 按 [QA 架构](../../QA_ARCHITECTURE.md) 先执行相关 focused／quick 检查，再跑 `scripts/qa full`，并验证 Release 的双架构、签名及环境隔离。 |

## 实现验收记录

2026-12-14 已接通存档组合查询、跨页勾选、原子 Markdown／CSV 导出及本机 CLI。已通过文档链接、Xcode 工程格式及 diff 检查。首轮 Release 构建通过，CLI 含 arm64 和 x86_64。工作区产物根目录带文件提供程序附加属性，使用无资源分叉的临时副本验证完整包签名通过。

完整回归首轮的存储测试通过，包括跨页组合筛选、选中导出、CSV 特殊字段、同用户 socket 客户端授权与撤销。托管测试共 167 项，其中两个既有 AppKit 辅助功能焦点用例失败（一项超时、一项焦点断言失败），结果见 `build/QA/full.BUeanW/Pomelo/Tests.xcresult`。同轮原生 smoke 7 项全通过，覆盖 Archive 长列表、输入恢复后导出、正文搜索、空状态和全选命中。Release 隔离检查已通过，并验证 CLI 启动帮助及无效参数的退出码和 stderr JSON。

定向托管测试 24 项通过，结果见 `build/QA/focused.RePi9C/Pomelo/Tests.xcresult`。打包 CLI 由独立进程执行搜索和按 ID 读取，撤销后返回退出码 3 与结构化错误，stdout 为空。用 Numbers 打开同一轮测试附加的真实 CSV，确认表头与单条记录共两行四列，中文、逗号和多行正文留在正文列，公式样式开头显示为文字（保留文本前缀）。未改动基线的两项焦点定向复验通过，结果见 `build/QA/f7-baseline.C83sxm/FocusBaseline.xcresult`。当前分支的组合条件、打包 CLI 和 Archive 原生主路径复验通过，结果见 `build/QA/focused.WQRzLh/`。最终全量复跑的 168 项托管测试及 7 项原生 smoke 全部通过，首轮两项焦点失败均未重现。新增的应用打包 CLI 测试确认存档读取失败与服务断连分别返回 6 与 5。原生 Archive 长列表和单条导出取消通过，取消后保留当前筛选及选中数量，文件目录只保留已确认的导出。复跑证据见 `build/QA/full.J1nGsB/`。最新 Release 日志位于 `build/QA/f7-release-audit.log`，应用与 CLI 均通过双架构和签名检查，Release 隔离检查通过。

验收工作区的源文件 SHA-256 和测试计数保存在 `build/QA/full.J1nGsB/f7-tested-worktree.json`。

## 实现顺序与风险

1. 对齐 Archive 实现基线，先交付共享查询与分页，并用现有 v1 样本验证。用代表性存档测正文扫描和全选，若实测超出可接受交互延迟，再决定是否补索引。
2. 接入列表、勾选、格式编码及原子导出。以真实表格导入验证 CSV 的中文、引号、换行和公式样式文本。
3. 先验证发行构建的 socket、进程身份检查和 CLI 打包，再接上 Settings 授权及完整查询协议。完成双客户端撤销验证、实际 Agent 接入及完整 QA。

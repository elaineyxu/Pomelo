# F2 Direct Send Core — 开发设计

> 文档类型：开发设计  
> 文档状态：已验收
> 设计日期：2026-11-23  
> 对应文档：[产品设计](product-design.md)

## 设计摘要与关键决策

F2 将现有发送入口接到 Obsidian vault 文件写入。用户选定目标文件夹后，每次发送将当前 Markdown 快照写为一份新 `.md` 文件；文件写入成功才清空草稿并收起气泡。失败时显示提示，保留 F1 已有的持久化草稿供修改或再次发送。F2 不新增交付记录、Backup Inbox 或跨重启的失败状态；这些能力由 F7 扩展。

Return 与发送按钮都只负责发送。F1 已自动保存草稿，关闭气泡也会保留内容，因此不新增“Save to draft”下拉操作。应在实际界面中验证用户是否能理解关闭后仍可找回草稿。

## 技术决策简表

| 能力 | 当前方案 | 验证状态 |
| --- | --- | --- |
| Obsidian 交付 | 直接在 vault 内写入 `.md` 文件，无需启动 Obsidian 或等待同步 | 新建本地与 iCloud vault 均可写入并在 Obsidian 读取；iCloud 已确认上传，跨设备下载待验证 |
| 目录授权 | 使用 `NSOpenPanel` 选择目录，保存路径及 security-scoped bookmark | 沙盒测试副本已验证重启后可写入；发布签名待验证 |
| Markdown 与文件名 | 复用 `MarkdownCodec.encode`，正文不加元数据；文件名用发送时的本地时间 `yyyy-MM-dd HH-mm.md`，同分钟冲突从 `(2)` 开始追加序号 | 自动化测试覆盖 UTF-8 写入和同名保护；Obsidian 实机已核对标题与 Checklist |
| 草稿与文件提交 | 先确认 F1 草稿已保存，再用 `link(2)` 提交完整文件；成功后仅清空同一修订的草稿 | 自动化测试覆盖同名保护及发送完成后保留新编辑 |
| 失败与重试 | 保留 F1 草稿，显示重试或重新选择目录；交付状态持久化由 F7 实现 | 实机验证目录不可用时草稿保留，恢复目录后可重试；VoiceOver 实际播报待验证 |

## 现有实现与改造范围

| 现有文件 | F2 改造 |
| --- | --- |
| [CaptureState.swift](../../../Pomelo/Domain/Capture/CaptureState.swift) | 复用已有 `CaptureSendRequest` 和 `CaptureDeliveryAdapter`，未改变请求契约。 |
| [CaptureCoordinator.swift](../../../Pomelo/App/CaptureCoordinator.swift) | 已拦截空白、组合输入和发送中的重复触发，失败后保留草稿。接入目标配置和真实适配器；提交前等待当前草稿保存，成功后反馈再清空。 |
| [MarkdownCodec.swift](../../../Pomelo/Domain/Capture/MarkdownCodec.swift) | 已有语义 Markdown 导出；不另建格式化器。 |
| [CaptureDraftStore.swift](../../../Pomelo/Platform/Storage/CaptureDraftStore.swift) | 已有快照、原子保存和重启恢复；F2 复用，不建立另一套失败内容存储。 |
| [PomeloRuntime.swift](../../../Pomelo/App/PomeloRuntime.swift) | 正式路径已装配 Obsidian 适配器；Debug 可指定 `/private/tmp` 下的隔离数据目录，测试宿主仍不创建生产服务。 |
| [CapturePanelView.swift](../../../Pomelo/UI/QuickCapture/CapturePanelView.swift)、[ContentView.swift](../../../Pomelo/UI/ContentView.swift) | 增加最小目标位置入口、发送状态、失败提示及重试操作；不加发送按钮下拉菜单。 |
| [Localizable.xcstrings](../../../Pomelo/Resources/Localizable.xcstrings) | 增加目标位置与交付反馈的英文、简体中文、繁体中文文案。 |

[ObsidianDeliveryAdapter.swift](../../../Pomelo/Platform/Delivery/ObsidianDeliveryAdapter.swift) 已加入 Xcode target，负责目标路径的最小配置、目录选择、vault 检查及文件写入；没有另建 Destination Store。`PomeloTests/DirectSend/` 使用每次新建的临时 vault 验证写入。不修改 F1 实验代码。

## 数据与发送流程

用户通过 `NSOpenPanel` 选择 Obsidian vault 内的目标文件夹；App Support 的 JSON 保存路径与 security-scoped bookmark。重启后优先解析书签，访问期间调用 `startAccessingSecurityScopedResource()`，完成后调用 `stopAccessingSecurityScopedResource()`；旧的仅路径配置仍可读取，书签失效时需重新选择。若路径不存在或权限失效，不自动改写到其他目录。正式工程尚未启用 App Sandbox；使用独立 Bundle ID、ad hoc 签名且带 user-selected read-write entitlement 的沙盒测试副本验证了首次授权及重启后写入。发布签名配置仍需回归。

协调器提交时冻结 `CaptureSendRequest` 的 Markdown 和修订号，先等待 `CaptureDraftStore.flush()`。若草稿未能保存，则不开始外部写入，沿用 F1 的保存错误、复制与退出保护。适配器在目标目录内创建隐藏临时文件、写入并同步 UTF-8 内容，再用 `link(2)` 以不覆盖旧文件的方式提交时间命名的文件；遇到 `EEXIST` 时递增冲突序号，最后移除临时文件。写入中阻止重复发送；iCloud 同步目录的本机写入和上传状态已验证，跨设备下载仍待测。

确认文件已写入后，协调器只清空与请求草稿 ID 和修订号匹配的当前草稿，显示简短成功反馈并收起气泡。若写入明确失败，保持草稿和气泡，显示原因与再次发送／重新选择目录的操作。F2 不跨重启保存交付状态；如果进程在写入后、清空草稿前中断，重启后仅能恢复 F1 草稿，用户再次发送前需检查目标文件夹。这一限制在 F7 加入持久化交付状态时解决。

由于 F2 不建立跨目录事务，进程可能在目标文件写入后、草稿清空前中断。此时重启可能看到旧草稿，重新发送有产生重复笔记的风险；不能声称已解决重启后的幂等恢复。若实测频繁出现或无法满足 MVP 可靠性要求，应提高恢复范围并同步产品设计。

## 异常、安全与验证

| 场景 | 处理与验证 |
| --- | --- |
| 未配置、取消选择或目录失效 | 不写文件，草稿保持原样；集成测试和真实 macOS 选择器检查。 |
| 已有文件、快速重复 Return／点击 | 不覆盖旧文件；一次发送中只接受一个请求。临时 vault 测试。 |
| Markdown 与 UTF-8 | 用标题、粗斜体、列表、Checklist、中英混合样本核对文件内容和重新解析语义；无自动 frontmatter。 |
| 草稿保存失败、目标只读或磁盘写入失败 | 注入故障，验证无误报成功、草稿仍可编辑、关闭／重启沿用 F1 恢复。 |
| 写入后进程中断 | 当前没有跨重启交付记录；保留此已知限制，F7 验证完整恢复。 |
| 键盘、输入法与辅助功能 | 实机检查 Return、Shift-Return、中文候选、VoiceOver 反馈，以及关闭后恢复草稿是否清楚。 |
| 权限与隐私 | 测试仅使用隔离临时 vault；真实 vault 验收不覆盖既有文件。日志不写正文，路径只在目标位置界面显示。 |

自动化测试在隔离临时 vault 中验证 UTF-8 Markdown、重复发送不覆盖及无效目录拒绝；完整 Debug 测试套件 76 项通过。实机在 macOS 26.6.2、Obsidian 1.14.4 使用新建的本地 vault 与 iCloud Obsidian vault：文件在本机目录生成，Obsidian 能读取标题和 Checklist；macOS 将测试笔记标记为 ubiquitous 且 uploaded，未验证另一台设备的下载。沙盒副本首次选择目录后写入成功，重启时旧版仅路径配置写入失败且草稿保留；改用书签、重新授权后，重启无需再选目录即可写入。VoiceOver 开启时，输入区获焦，Return 发送成功；目录不可用时错误文字、Retry 与重新选择按钮出现在无障碍树中，恢复目录后 Retry 成功。未通过人工听辨核对实际朗读内容或顺序；测试后 VoiceOver 已恢复关闭。F7 再补交付状态持久化、Backup Inbox 和中断后的完整恢复。

## 交付结论与后续回归

F2 初版验收完成。实机验证了取消选目录保留草稿、写入后清空、同分钟文件名避让、Obsidian 读取 Markdown、目录失效后重启恢复及重试。连续 Return 只生成一则笔记，输入法组合输入由自动化测试覆盖。VoiceOver 开启时可发送和重试。最终构建在独立测试目录复验发送和重试，英文目录失效提示在浅色、深色下均完整显示。Debug 测试 76 项通过，Release 的 arm64／x86_64 构建及实验和测试入口隔离检查通过。

F7 补验跨设备下载、VoiceOver 实际播报内容与顺序、发布签名，以及交付中断后的完整恢复。

### 提交历史

以下是 `feat/direct-send-core` 截至初版验收及本地集成的提交，按时间顺序排列。

| Commit | 变更 |
| --- | --- |
| `690f711` | 新增 F2 产品设计与开发设计 |
| `22d6d58` | 将功能设计文档规则集中到 Design Guidelines |
| `5c08c02` | 接入 Obsidian 写入、交付反馈和失败后草稿保留 |
| `b64bc5d` | 文件名使用本地日期和分钟，同名时追加序号 |
| `1cb5559` | 使用安全作用域书签保留沙盒重启后的目录授权 |
| `886aef0` | 修复错误提示截断和测试数据隔离，记录初版验收 |
| `b9e1ae2` | 将 `origin/main`（`6f988f5`）集成到 F2 分支，解决 `AGENTS.md` 冲突 |

## 实现顺序

1. 已完成目标选择、正式适配器、F1 草稿保存屏障及本地 vault 写入。
2. 已完成隔离临时 vault 自动化测试和新建 Obsidian vault 的实际读取检查。
3. 已完成沙盒重启授权、失败／重试、iCloud 本地目录及 VoiceOver 控件可达性检查。发布前回归见上节。

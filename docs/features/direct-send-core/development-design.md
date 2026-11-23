# F2 Direct Send Core — 开发设计

> 文档类型：开发设计  
> 文档状态：待实现  
> 设计日期：2026-11-23  
> 对应文档：[产品设计](product-design.md)

## 设计摘要与关键决策

F2 将现有发送入口接到 Obsidian vault 文件写入。用户选定目标文件夹后，每次发送将当前 Markdown 快照写为一份新 `.md` 文件；文件写入成功才清空草稿并收起气泡。失败时显示提示，保留 F1 已有的持久化草稿供修改或再次发送。F2 不新增交付记录、Backup Inbox 或跨重启的失败状态；这些能力由 F7 扩展。

Return 与发送按钮都只负责发送。F1 已自动保存草稿，关闭气泡也会保留内容，因此不新增“Save to draft”下拉操作。应在实际界面中验证用户是否能理解关闭后仍可找回草稿。

正文复用 `MarkdownCodec.encode`，不加入标题、时间或 frontmatter。文件名不从正文提取摘要；具体命名可在实现时选用不冲突的标识，但必须确保每次发送创建独立文件，不能覆盖已有笔记。Obsidian 不需要运行，Pomelo 也不等待其同步。

## 现有实现与改造范围

| 现有文件 | F2 改造 |
| --- | --- |
| [CaptureState.swift](../../../Pomelo/Domain/Capture/CaptureState.swift) | 已有 `CaptureSendRequest` 和 `CaptureDeliveryAdapter`；保留发送请求契约，按需增加可区分确定失败与结果不明的错误。 |
| [CaptureCoordinator.swift](../../../Pomelo/App/CaptureCoordinator.swift) | 已拦截空白、组合输入和发送中的重复触发，失败后保留草稿。接入目标配置和真实适配器；提交前等待当前草稿保存，成功后反馈再清空。 |
| [MarkdownCodec.swift](../../../Pomelo/Domain/Capture/MarkdownCodec.swift) | 已有语义 Markdown 导出；不另建格式化器。 |
| [CaptureDraftStore.swift](../../../Pomelo/Platform/Storage/CaptureDraftStore.swift) | 已有快照、原子保存和重启恢复；F2 复用，不建立另一套失败内容存储。 |
| [PomeloRuntime.swift](../../../Pomelo/App/PomeloRuntime.swift) | 正式运行尚未注入交付适配器；F2 在正式路径装配，测试仍注入隔离适配器。 |
| [CapturePanelView.swift](../../../Pomelo/UI/QuickCapture/CapturePanelView.swift)、[ContentView.swift](../../../Pomelo/UI/ContentView.swift) | 增加最小目标位置入口、发送状态、失败提示及重试操作；不加发送按钮下拉菜单。 |
| [Localizable.xcstrings](../../../Pomelo/Resources/Localizable.xcstrings) | 增加目标位置与交付反馈的英文、简体中文、繁体中文文案。 |

拟新增 `Pomelo/Platform/Delivery/ObsidianDeliveryAdapter.swift` 和 `Pomelo/Platform/Storage/ObsidianDestinationStore.swift`，加入 Xcode target。测试放在 `PomeloTests/DirectSend/`。不修改 F1 实验代码。

## 数据与发送流程

用户通过 `NSOpenPanel` 选择 Obsidian vault 内的目标文件夹；保存可在重启后恢复的目录引用，展示目标路径供确认。若路径不存在或权限失效，要求重新选择，不自动改写到其他目录。当前工程未配置 App Sandbox entitlement；若发布包开启 Sandbox，目录引用需使用 security-scoped bookmark。目录选择、重启授权和同步目录写入在实际签名配置下验证，不能仅依据开发环境的路径访问结果。

协调器提交时冻结 `CaptureSendRequest` 的 Markdown 和修订号，先等待 `CaptureDraftStore.flush()`。若草稿未能保存，则不开始外部写入，沿用 F1 的保存错误、复制与退出保护。随后适配器创建新的 `.md` 文件：在目标目录内完成 UTF-8 写入，再以不覆盖已有文件的方式提交；写入中阻止重复发送。具体文件命名和提交 API 在本地卷及常见同步目录验证后确定。

确认文件已写入后，协调器只清空与请求草稿 ID 和修订号匹配的当前草稿，显示简短成功反馈并收起气泡。若写入明确失败，保持草稿和气泡，显示原因与再次发送／重新选择目录的操作。若调用结束时结果无法确认，保留草稿并提示用户先检查目标文件夹；不能自动重试或显示成功。F2 不跨重启保存“结果待确认”状态，重启后仅能恢复 F1 草稿；用户再次发送前可能需要自行确认是否已有笔记。这一限制在 F7 加入持久化交付状态时解决。

由于 F2 不建立跨目录事务，进程可能在目标文件写入后、草稿清空前中断。此时重启可能看到旧草稿，重新发送有产生重复笔记的风险。F2 应尽量缩短这个窗口，运行中明确提示不确定结果；不能声称已解决重启后的幂等恢复。若实测频繁出现或无法满足 MVP 可靠性要求，应在实现阶段提高恢复范围并同步产品设计。

## 异常、安全与验证

| 场景 | 处理与验证 |
| --- | --- |
| 未配置、取消选择或目录失效 | 不写文件，草稿保持原样；集成测试和真实 macOS 选择器检查。 |
| 已有文件、快速重复 Return／点击 | 不覆盖旧文件；一次发送中只接受一个请求。临时 vault 测试。 |
| Markdown 与 UTF-8 | 用标题、粗斜体、列表、Checklist、中英混合样本核对文件内容和重新解析语义；无自动 frontmatter。 |
| 草稿保存失败、目标只读或磁盘写入失败 | 注入故障，验证无误报成功、草稿仍可编辑、关闭／重启沿用 F1 恢复。 |
| 写入结果不明 | 注入提交后错误，验证只给检查提示、不自动重试；记录跨重启的已知限制。 |
| 键盘、输入法与辅助功能 | 实机检查 Return、Shift-Return、中文候选、VoiceOver 反馈，以及关闭后恢复草稿是否清楚。 |
| 权限与隐私 | 测试仅使用隔离临时 vault；真实 vault 验收不覆盖既有文件。日志不写正文，路径只在目标位置界面显示。 |

测试和实机验收记录系统版本、目标卷类型、App 签名及权限配置。成功率和延迟暂无基线，不编造阈值。F2 先验证基本 Direct Send；F7 再补交付状态持久化、Backup Inbox 和中断后的完整恢复。

## 实现顺序

1. 验证目录选择、重启授权和文件不覆盖写入，确定目标配置与文件命名。
2. 接入 Obsidian 适配器和正式启动路径，复用 F1 草稿保存屏障。
3. 加入发送反馈与失败操作，完成临时 vault 自动化测试及真实 Obsidian、输入法和 VoiceOver 验收。

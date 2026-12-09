# Pomelo — V1 Roadmap

> 状态：规划中  
> 对应产品定义：[PRODUCT.md](../PRODUCT.md)  
> 范围：V1（包含首个可运行 MVP）

## Goal

构建一款 **macOS 原生的轻量级 Thought Capture 工具**：用户通过一个全局快捷键唤起统一的文字／语音输入入口，将想法和待办 **Direct Send** 至已有应用，随后立即回到原本的工作中。

**MVP 里程碑：** 跑通「快捷键唤起 → 文字或语音输入 → Obsidian Direct Send」的端到端流程；先使用一个经过验证的 ASR Provider。  
**V1 交付目标：** 在 MVP 基础上支持 Apple Notes、Obsidian、Todoist，以及默认目的地、`@destination`、BYOK、默认轻度清理、可选的进一步 Polish、本地存档和必要的异常恢复。

## V1 验收标准

1. **功能正确性：** 一个可自定义的全局快捷键能够稳定唤起悬浮输入框；文字与语音共用输入入口；明确指定目的地时按指定目标发送，否则按默认目的地发送；成功交付后自动收起。
2. **语音识别质量：** 支持可用的流式 ASR，能在输入框中显示并最终确认转录文字；对中文、英文和中英混说建立固定样本集，以识别准确率、关键术语和延迟评测结果作为验收依据。
3. **文本处理质量：** 语音最终输出默认做轻度清理。轻度清理和进一步 Polish 均须保留原意，日期、人名、限制及任务意图等关键信息须有原音依据。使用固定测试集、自动评分和人工复核验证。
4. **真实应用体验：** 能在实际 macOS 使用场景中向 Apple Notes、Obsidian、Todoist 完成交付，无需手动切换到目标应用；基础快捷键、输入焦点、权限、取消及重复操作经实机验证。
5. **存档与可靠性：** 成功发送、未发送和中断时已取得的文字均在本地存档可查，重启后可复制、导出或重新发送。升级后历史完整保留，发送和浏览在长期积累的存档上仍保持响应。交付结果可核对，失败时保留可恢复的内容。

## Feature Roadmap

| ID | Feature | Scope / Deliverable | Milestone | Status | Design Docs |
| --- | --- | --- | --- | --- | --- |
| F0 | Project Foundation | 初始化 macOS 工程、基本开发环境与测试入口 | MVP | Done | [开发设计](features/project-foundation/development-design.md) |
| F1 | Quick Capture | 全局快捷键、Liquid Glass 悬浮输入框、文字输入与键盘交互；UI/UX 初版 | MVP | Done | [产品设计](features/quick-capture/product-design.md) · [开发设计](features/quick-capture/development-design.md) |
| F2 | Direct Send Core | Obsidian 默认目的地、Markdown 写入、交付反馈与失败草稿保留 | MVP | Done | [产品设计](features/direct-send-core/product-design.md) · [开发设计](features/direct-send-core/development-design.md) |
| F3 | Audio Capture & Streaming ASR | 麦克风采集、增量转录、可编辑结果；先接一个参考 Provider | MVP | Done | [产品设计](features/streaming-asr/product-design.md) · [开发设计](features/streaming-asr/development-design.md) · [评测与样本](../eval/asr/eval-dashboard.md) |
| F4 | Destination Integrations | Apple Notes、Todoist 集成；后台默认目的地设置与 `@destination` 单次覆盖 | V1 | Done | [产品设计](features/destination-integrations/product-design.md) · [开发设计](features/destination-integrations/development-design.md) |
| F5 | Settings & BYOK | 正式设置界面、快捷键、多 Provider／模型接入与横评、API Key 安全配置、语言切换、各 App 的目的地设置、SQLite 文字存档及复制、导出和重发 | V1 | Done | [产品设计](features/settings-byok/product-design.md) · [开发设计](features/settings-byok/development-design.md) |
| F6 | Optional Polish & Destination Profiles | 默认轻度清理、可选的进一步 Polish、按目标格式化、基础目标偏好与自定义 Instructions | V1 | Planned | 待创建 |
| F7 | Reliability & Release | 存档可靠性、音频与完整异常恢复、端到端测试、权限体验、UI/UX 与品牌视觉收敛、发布打包 | V1 | Planned | 待创建 |

> F1 按初版范围完成验收；偶发键盘焦点失效、VoiceOver 选区焦点衔接优化及剩余系统兼容性回归随 F7 跟进，其他语言界面验收随 F5。已知限制及后续 Release smoke test 见[交付结论](features/quick-capture/development-design.md#交付结论与后续回归)，Done 不表示这些问题已修复或通过发布验收。

> F2 按初版范围完成验收。跨设备同步、VoiceOver 实际播报和发布签名复验见 [F2 交付结论](features/direct-send-core/development-design.md#交付结论与后续回归)。

> F4 开发范围已验收，包含行内代码样式的 `@` 路由标签，以及 Apple Notes 和 Todoist 测试账户的本机写入。正式 Todoist OAuth 与剩余发布回归随 F7 完成，见 [F4 发布验收清单](features/destination-integrations/development-design.md#交付结论与发布验收)。

> F5 开发范围已验收。VoiceOver 实听与导航、正式 Todoist OAuth 和发布包系统回归随 F7 集中验证，见 [F5 交付结论](features/settings-byok/development-design.md#交付结论与发布验收)。

> 开发顺序体现主要依赖关系，不要求严格串行：F3 接入服务时可先实现最小 API Key 配置；F2 失败时沿用 F1 草稿保存并给出提示，F5 提供完整文字存档及复用入口，F7 补齐音频和异常恢复。

> F3 先用一个 Provider 跑通语音到 Obsidian 并建立可复跑的评测基线。流式转录稳定后即可启动 F4 的 Apple Notes、Todoist 最小写入。F6 根据三个 App 的实际输出确定各自的 Polish 范围，优先验证原生解析能满足哪些需求。F6 完成后完善正式 eval，分别验收 Raw ASR 和清理后的 Final Output。

> 品牌设计与 UI/UX 分开推进；品牌设计资产位于 `docs/design/assets/brand/`，在 F7 一并验收收敛。

## V1 之后

原生 Agent 使用本地存档作为上下文，按用户指令查找、归纳和处理日常捕捉内容。CLI 为外部 Agent 提供授权访问，使其能使用同一份历史；访问权限和可能的发送操作在 Agent 功能设计中明确。

## 表格规范

- **一行一个可交付 Feature：** Feature 按用户能力或独立交付范围划分，不强制与代码模块一一对应。保持 ID 稳定（`F0`、`F1`……），不因调整顺序而重编号。
- **Scope / Deliverable：** 只写这一阶段交付的核心能力；具体用户流程、非目标与验收案例放入该 Feature 的 Product Design，不在 Roadmap 重复。
- **Milestone：** 仅标记 `MVP` 或 `V1`；MVP 属于 V1 的第一个可运行里程碑。暂不按日期承诺进度。
- **Status：** 统一使用 `Planned → Designed → In Development → Testing → Done`。只有产品验收标准满足、相关测试通过、必要实机验证完成，才标记 `Done`。
- **Design Docs：** 文档创建后，将「待创建」替换成指向 `features/<feature>/product-design.md` 和 `features/<feature>/development-design.md` 的相对链接；F0 可按需要仅写开发设计。不要添加尚不存在的链接。
- **更新规则：** Feature 的 Scope、Milestone 或状态变化时更新本表；具体技术实现与实验记录写入对应 Development Design，不在 Roadmap 维护第二套细节。开发设计在该 Feature 开始前、基于当时真实代码编写。

# Pomelo — V1 Roadmap

> 状态：V1 开发与发布验收\
> 对应产品定义：[PRODUCT.md](../PRODUCT.md)  
> 范围：V1（包含首个可运行 MVP）

## Goal

构建一款 **macOS 原生的轻量级 Thought Capture 工具**：用户通过一个全局快捷键唤起统一的文字／语音输入入口，将想法和待办 **Direct Send** 至已有应用，随后立即回到原本的工作中。

**MVP 里程碑：** 跑通「快捷键唤起 → 文字或语音输入 → Obsidian Direct Send」的端到端流程；先使用一个经过验证的 ASR Provider。  
**V1 交付目标：** 在 MVP 基础上交付 Apple Notes、Obsidian、Todoist、BYOK、本地存档与可选的语音纠错定稿，并交付存档筛选导出与面向外部 Agent 的只读 CLI。发布前完成异常恢复和系统回归。

## V1 验收标准

1. **功能正确性：** 一个可自定义的全局快捷键能够稳定唤起悬浮输入框；文字与语音共用输入入口；明确指定目的地时按指定目标发送，否则按默认目的地发送；成功交付后自动收起。
2. **语音识别质量：** 支持可用的流式 ASR，能在输入框中显示并最终确认转录文字；对中文、英文和中英混说建立固定样本集，以识别准确率、关键术语和延迟评测结果作为验收依据。
3. **转录纠错：** Basic 停录后交付单路识别稿，Full 先显示初稿，再用双路转录纠错并开放编辑。保留原意和措辞，用户可跳过纠错，失败时保留原稿。以固定测试集、内容误改率、时延和实机验收为依据。
4. **真实应用体验：** 能在实际 macOS 使用场景中向 Apple Notes、Obsidian、Todoist 完成交付，无需手动切换到目标应用；基础快捷键、输入焦点、权限、取消及重复操作经实机验证。
5. **存档与可靠性：** 已取得的文字保存在本地，支持重启后查阅、复制、导出或重发。发送失败时保留可恢复的内容。
6. **Advanced Export：** 支持组合正文文字匹配、存档日期、目的地和状态。支持导出完整匹配集、勾选的记录或单条记录，提供 Markdown、CSV 与单条快速复制。
7. **CLI：** 允许用户常用的 AI Agent 在授权后按需检索、遍历及读取全部 Pomelo 存档，以已保存的正文作为上下文。

## Feature Roadmap

| ID | Feature | Scope / Deliverable | Milestone | Status | Design Docs |
| --- | --- | --- | --- | --- | --- |
| F0 | Project Foundation | 初始化 macOS 工程、基本开发环境与测试入口 | MVP | Done | [开发设计](features/project-foundation/development-design.md) |
| F1 | Quick Capture | 全局快捷键、Liquid Glass 悬浮输入框、文字输入与键盘交互；UI/UX 初版 | MVP | Done | [产品设计](features/quick-capture/product-design.md) · [开发设计](features/quick-capture/development-design.md) |
| F2 | Direct Send Core | Obsidian 默认目的地、Markdown 写入、交付反馈与失败草稿保留 | MVP | Done | [产品设计](features/direct-send-core/product-design.md) · [开发设计](features/direct-send-core/development-design.md) |
| F3 | Audio Capture & Streaming ASR | 麦克风采集、增量转录、可编辑结果；先接一个参考 Provider | MVP | Done | [产品设计](features/streaming-asr/product-design.md) · [开发设计](features/streaming-asr/development-design.md) |
| F4 | Destination Integrations | Apple Notes、Todoist 集成；后台默认目的地设置与 `@destination` 单次覆盖 | V1 | Done | [产品设计](features/destination-integrations/product-design.md) · [开发设计](features/destination-integrations/development-design.md) |
| F5 | Settings & BYOK | 正式设置与多语言界面、模型与 API Key 配置、各 App 目的地设置、SQLite 文字存档及复制、导出和重发 | V1 | Done | [产品设计](features/settings-byok/product-design.md) · [开发验收](features/settings-byok/development-design.md#交付结论与发布验收) |
| F6 | ASR Correction | Basic 单模型转录、Full 双路纠错定稿、立即编辑或发送原稿、失败回退 | V1 | Done | [产品设计](features/streaming-asr/product-design.md#e3-前台定稿扩展--主路径已验收) · [开发验收](features/streaming-asr/development-design.md#2026-12-13-e3-主路径验收结论) · [ASR 评测](../eval/asr/eval-dashboard.md) |
| F7 | Advanced Export & CLI | 存档正文检索、日期、目的地和状态筛选、按筛选结果或勾选范围导出 Markdown／CSV、单条导出与快速复制，以及供外部 Agent 按需读取存档的 CLI | V1 | Done | [产品设计](features/advanced-export-cli/product-design.md) · [开发设计](features/advanced-export-cli/development-design.md) |
| F8 | Reliability & Release | 完整异常恢复、系统权限与辅助功能回归、GitHub 预览打包 | V1 | Done | [产品设计](features/reliability-release/product-design.md) · [开发设计](features/reliability-release/development-design.md) |

> F0–F5 已进入远端 `main`。F5 的 SQLite 存档及设置已完成开发验收，系统权限归入预览发布验收，VoiceOver 实听延期至后续验证。正式 Todoist OAuth 留待签名与回调条件具备时验证。
>
> F6 收束于 Correction。原 Voice Polish、按目的地改写和自定义 Instructions 从 V1 交付范围移除。E3 直连主路径已在功能分支实机验收。OpenRouter 的 ElevenLabs Scribe 实时预览单独待验。
>
> F7、F8 沿用本地产品规划的编号。早期设计里提到的 F7 发布验收对应现表中的 F8。F5 已交付的文字存档能力可作为 Captures 的基础，CLI 随 F7 交付。Home 主动提示、内建问答与整理、任务交接及定期读取新增记录留待独立规划。发布阶段继续跟踪 [F1 系统回归](features/quick-capture/development-design.md#交付结论与后续回归)、[F2 交付回归](features/direct-send-core/development-design.md#交付结论与后续回归) 和 [F4 发布验收](features/destination-integrations/development-design.md#交付结论与发布验收)。

## 表格规范

- **一行一个可交付 Feature：** Feature 按用户能力或独立交付范围划分，不强制与代码模块一一对应。保持 ID 稳定（`F0`、`F1`……），不因调整顺序而重编号。
- **Scope / Deliverable：** 只写这一阶段交付的核心能力；具体用户流程、非目标与验收案例放入该 Feature 的 Product Design，不在 Roadmap 重复。
- **Milestone：** 仅标记 `MVP` 或 `V1`；MVP 属于 V1 的第一个可运行里程碑。暂不按日期承诺进度。
- **Status：** 统一使用 `Planned → Designed → In Development → Testing → Done`。只有产品验收标准满足、相关测试通过、必要实机验证完成，才标记 `Done`。
- **Design Docs：** 文档创建后，将「待创建」替换成指向 `features/<feature>/product-design.md` 和 `features/<feature>/development-design.md` 的相对链接；F0 可按需要仅写开发设计。不要添加尚不存在的链接。
- **更新规则：** Feature 的 Scope、Milestone 或状态变化时更新本表；具体技术实现与实验记录写入对应 Development Design，不在 Roadmap 维护第二套细节。开发设计在该 Feature 开始前、基于当时真实代码编写。

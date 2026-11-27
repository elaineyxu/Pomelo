# Pomelo - PRD

## 1. 产品定位

Pomelo 是一款 **macOS 原生的轻量级 Thought Capture 工具**，让用户通过统一的文字与语音入口，随时记录想法、灵感和待办，并直接发送到已有的 Apple Notes、Obsidian、Todoist 等应用。

Pomelo 不替代用户现有的记录与管理工具，也不另建独立的内容展示或检索系统。**核心价值是以尽可能低的摩擦完成想法的捕捉与交付，不打断手头的事情。**

## 2. 为什么做 Pomelo？

现有工具已经覆盖了部分需求，但各有侧重：

| 产品类型 | 代表产品 | Pomelo 的差异化方向 |
| --- | --- | --- |
| **语音输入工具** | Typeless、Wispr Flow、Type4Me | 这些工具主要将语音转成文字，输入到当前应用。Pomelo 聚焦**想法记录**这一特定场景，统一支持语音与键盘输入，重点在**输出端**：可直接将内容发送至选定的笔记或任务工具。 |
| **Capture / Inbox 工具** | Capture | Pomelo 以**文字内容**为核心，不追求广泛素材收集或大量 Destinations；强调更紧凑的输入界面、**无需经过 Inbox 的 Direct Send**，以及更高质量的中文／中英混说 ASR 体验。 |
| **通用效率入口** | Alfred、Raycast、Apple Shortcuts | 这些工具覆盖多种命令与自动化场景。Pomelo 只服务 Thought Capture，以**一个全局快捷键**和预先封装的集成缩短操作路径，降低学习与配置门槛。 |
| **各应用自己的 Quick Capture** | Todoist Quick Add、Apple Notes  | 原生 Quick Capture 针对单个应用优化；Pomelo 提供**跨应用的统一入口**、更强的语音输入体验，以及无需打开目标应用的直接交付。 |

**为什么做 Pomelo：** 将高质量语音／文字输入、极简 Thought Capture 和跨应用 Direct Send 融合到一个入口，让用户不必先打开、选择或管理目标应用，就能捕捉并交付想法。

## 3. 核心交互

**One shortcut → Speak or type → Send directly → Back to work.**

用户按一个可自定义的全局快捷键，唤起紧凑的悬浮输入框，在同一处打字或语音输入；语音转录流式显示，可继续编辑。用户在后台设置中选择默认目的地，按 Return 即直接发送到该目标。也可在正文任意位置输入独立的 `@notes`、`@obsidian` 或 `@todoist` 覆盖本次目的地，输入 `@` 可从候选中选择。交付成功后，窗口自动收起。

## 4. V1 核心能力

- **统一输入与 ASR：** 文字、语音共用一个快捷键和输入框；支持低延迟流式转录，重点优化中文、英文及中英混说。允许选择已适配的 ASR 模型／服务商，并通过 **BYOK** 使用自己的 API Key。
- **轻量智能处理：** V1 默认对语音结果做轻度清理，处理口头禅、无意重复和明确的自我修正，保留原意及关键事实。用户可按需使用进一步的 Polish 和 Destination 格式化（例如 Todoist 的任务表述），优先复用目标应用的原生解析能力。
- **Destination Profiles：** 为各应用设置默认项目、优先级（如适用）、格式化偏好及可选的自定义 Instructions；明确输入优先于默认值，必要时才简短确认。
- **可靠交付：** 支持 `@destination`、默认目的地与 Direct Send；首批目标为 **Apple Notes、Obsidian、Todoist**。当语音处理或交付失败时，使用隐藏的本地 **Backup Inbox** 暂存可恢复的文本或音频，并支持重试；它不是日常存档或管理界面。

具体服务商、流式能力、费用与授权方式在技术选型阶段确认。

## 5. 设计与后续方向

**视觉：** Pomelo 品牌简约、温暖、克制，以深炭黑、橄榄绿、暖白为主，用于 Logo、图标和 Settings 等界面。日常 Quick Capture 气泡则使用**中性、轻盈的 macOS Liquid Glass** 视觉，不强调品牌色；默认保持紧凑，仅在必要时展开。

**原则：** 一个快捷键、一个输入入口；只走 Direct Send（未指定目标则使用默认目的地）；AI 只在确有帮助时介入；内容的长期编辑与检索交给目标应用。

**V2 可探索：** 更多 Destinations、多媒体附件；若未来引入经用户授权的历史存档，再考虑 CLI／MCP Agent Access 或 Reflection。V1 不做完整知识管理、Web Clipper 或复杂 Agent 系统。

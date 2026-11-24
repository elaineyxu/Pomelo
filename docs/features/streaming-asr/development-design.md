# F3 Audio Capture & Streaming ASR — 开发设计

> 文档类型：开发设计<br>
> 文档状态：实现中<br>
> 设计日期：2026-11-24<br>
> 对应文档：[产品设计](product-design.md)

## 设计摘要与关键决策

F3 用一个参考 Provider 跑通「录音 → 增量预览 → 停录 → 编辑并发送」。Swift 端复用 Quick Capture 的录音状态与草稿交付，ASR harness 负责从词汇上下文到转录结果的整条路径。把 Provider 的事件和错误转换成 Pomelo 自己的协议，使同一个气泡以后能接不同 Provider、fallback 或 managed mode 混合路由。

### 技术决策简表

| 能力 | 当前方案 | 验证状态 |
| --- | --- | --- |
| Context Builder | 会话启动时读取个人词典和静态 hotwords，去重后形成词汇快照。Provider adapter 负责映射自身支持的格式和容量。 | 待实测词汇提示支持及限制 |
| ASR Router | 首轮接火山引擎豆包流式 ASR 2.0。通过统一会话协议处理音频输入、增量与最终结果、收尾、取消和错误。 | 合成录音已通过真实接口获得增量和最终文本 |
| Recognition | 麦克风和评测文件回放使用同一个音频输入边界。气泡通过会话事件接收预览和最终结果。 | 待验证分片、收尾时序与设备行为 |
| Correction & Validation | 保留原始转录，区分有效最终文本、无语音、未完成及失败。首版校验完整性，自动纠错留到后续迭代。 | 待验证空结果与部分结果，并确认编辑合并规则 |
| Feedback & Memory | 本地保存手动词典。通过会话 ID 关联原始转录及用户确认的语音文本。 | 记录范围、默认保存和清除方式待产品确认 |
| ASR eval | DeepEval 跑用例，JiWER 对齐和计分，Swift 回放记录流式事件。 | 合成样本已跑通词典 A/B，正式留出集待验证 |

## ASR Provider 选型

首轮选 **火山引擎豆包流式 ASR 2.0 小时版**。F3 要用一个 Provider 同时验证录音中出字、停录后生成可编辑文本，以及个人词典是否改善术语识别。火山的双向 WebSocket `bigmodel_async` 支持中英文实时增量和热词直传，一次接入即可验证这三条路径。小时版也方便核对短录音的实际用量与账单。火山是 F3 的参考基线，Soniox v6 是后续横评的第一对照。 [火山双向流式 API](https://docs.volcengine.com/docs/doubao-voice/bidirectional-streaming-automatic-speech-recognition-websocket?lang=zh) · [计费说明](https://docs.volcengine.com/docs/doubao-voice/model-list?lang=zh)

候选均支持实时出字。报价快照为 2026-11-24，按 **US$1 ≈ ¥6.71** 换算。 [人民币中间价](https://www.chinamoney.org.cn/english/bmkcpr/index.html?tab=2)

| Provider／模型 | 参考价（人民币／美元，每小时） | 顺序 | 公开评测 |
| --- | ---: | --- | --- |
| [火山引擎 · 豆包流式 ASR 2.0](https://docs.volcengine.com/docs/doubao-voice/billing-instructions?lang=zh) | ¥0.93／US$0.14 | 首接 | FireRedASR2S 论文测得豆包录音文件 API 在四组普通话语料平均 **3.69% CER**。该接口与 F3 的双向流式接口不同。 [论文表 2](https://arxiv.org/html/2603.10420v1#S7.T2) |
| [Soniox · stt-rt-v6](https://soniox.com/pricing) | 约 ¥0.81／US$0.12 | 第一对照 | Pipecat 实时对话样本：汇总语义 WER **0.71%**（只计影响理解的错误，未返回结果的样本不计分），句尾至最终片段中位数 **266 ms**。 [Pipecat](https://github.com/pipecat-ai/stt-benchmark#metrics-glossary) |
| [阿里云百炼 · fun-asr-realtime](https://docs.modelstudio.console.alibabacloud.com/en/model-studio/model-pricing) | ¥2.17／US$0.324 | 后续候选 | MISTT 英文流式 **5.86% WER／334 ms**。这组数据未评估中文或混说。 [MISTT](https://research.getbluejay.ai/benchmarks/mistt/models) |
| [Deepgram · Nova-3 Multilingual](https://deepgram.com/pricing) | ¥2.34／US$0.348 | 后续候选 | MISTT 的 Nova-3 Streaming 英文成绩为 **5.43% WER／103 ms**。可参考收尾速度，中文及混说效果待实测。 [MISTT](https://research.getbluejay.ai/benchmarks/mistt/models) |
| [OpenAI · gpt-live-transcribe](https://developers.openai.com/api/docs/models/gpt-live-transcribe?site_locale=en) | ¥6.85／US$1.02 | 后续候选 | MISTT 英文流式 **4.96% WER／609 ms**。VoiceCodeBench 的英文关键字段任务成功率 **67.67%**，在该榜单 2026-09-24 快照排第一。 [MISTT](https://research.getbluejay.ai/benchmarks/mistt/models) · [VoiceCodeBench](https://vals-ai.com/benchmarks/voice-code-bench) |

火山参考价按 30 小时包用满折算，后付费参考 ¥4.50／US$0.67。Soniox 按 token 计费，百炼为新加坡区价，Deepgram 的 Keyterm 单独计费。

MISTT 的延迟是强制结束语音到最终转录的中位数。Pipecat 使用语义 WER，和常规 WER 的计分规则不同。[Hugging Face Open ASR Leaderboard](https://github.com/huggingface/open_asr_leaderboard) 可参考其普通话测试集和 CER 口径。目前查到的公开资料里，缺少覆盖这五款指定接口、同一批中文和中英混说录音的流式横评。Pomelo 的选型结论仍用下文的统一用例验证。

**其他备选。** [ElevenLabs Scribe v3 Live](https://elevenlabs.io/docs/overview/models/)、[Qwen3-ASR-Flash-Realtime](https://help.aliyun.com/en/model-studio/asr-model/)、[Google Cloud Chirp 3](https://docs.cloud.google.com/speech-to-text/docs/models/chirp-3)。纯英文另留 [AssemblyAI Universal-Streaming English](https://www.assemblyai.com/docs/getting-started/models) 和 [Deepgram Flux English](https://developers.deepgram.com/docs/flux/quickstart)。

## 现有实现与改造范围

| 位置 | 现状与计划 |
| --- | --- |
| [CaptureState.swift](../../../Pomelo/Domain/Capture/CaptureState.swift) · [CaptureCoordinator.swift](../../../Pomelo/App/CaptureCoordinator.swift) | 保留 start／stop／discard，增加启动与增量预览事件。复用现有会话状态、输入法保护和草稿写入。 |
| [PomeloRuntime.swift](../../../Pomelo/App/PomeloRuntime.swift) · [CapturePanelView.swift](../../../Pomelo/UI/QuickCapture/CapturePanelView.swift) | Runtime 已接录音 adapter。气泡显示独立预览、停录状态和可操作的错误反馈。 |
| [VoiceCaptureService.swift](../../../Pomelo/Platform/ASR/VoiceCaptureService.swift) · [VolcStreamingASR.swift](../../../Pomelo/Platform/ASR/VolcStreamingASR.swift) | 采集与协议层通过 PCM 流衔接，回放复用同一 Provider adapter。主窗口的语音设置将 API Key 存入 macOS Keychain，词典存在 App 数据目录。 |

## 数据、接口与状态

- **开始。** 检查 Provider 配置和麦克风可用性，建立唯一会话，把词汇快照交给 Router。Provider 配置和凭证留在 adapter 边界，UI 只接收可用状态和可操作的错误。
- **录音。** 音频按顺序送入当前会话。增量事件更新与草稿分开的临时预览，后续事件可修订它。预览与已写入草稿的内容分开，避免重复插入或覆盖用户已有文字。
- **停录与提交。** 停止采集后等待最终结果或超时，期间暂停发送。最终文本只接受一次，输入法仍在组合时延后写入。通过原生编辑器在当前光标处插入，选区存在时从其末尾插入。录音期间可编辑原草稿。用户提交时沿用 F2 的草稿快照。
- **反馈记录。** 原始转录、校验后交给编辑器的文本和用户确认文本分开处理。带手输内容的整份草稿不能直接当成「用户确认的语音文本」。如何追踪被编辑的语音片段，以及未发送会话是否留存，随保存策略一起确认。

## 异常处理与数据保护

- **取消与并发。** 录音或收尾时关闭气泡，先使当前会话失效，再停止采集和关闭 Provider 流。按会话 ID 忽略随后到达的结果，保留原草稿。
- **连续录音。** 新会话等被取消的旧会话完成清理。首个 PCM 帧到达后才打开 WebSocket，零帧停录按空结果处理。麦克风启动失败时，当前仍有效的会话间隔 150 ms 重试一次。诊断日志记录会话 ID、设备或服务错误码。
- **失败与恢复。** 无权限、缺配置、无设备、无语音和网络超时分别反馈。识别中断时，已有草稿走现有保存机制，有用的部分文字标为不完整并可继续编辑。只有音频可用于恢复的情况，与 F7 的本地恢复路径衔接，首版暂存和保留规则待定。
- **数据使用。** Provider 凭证通过安全配置读取，日志与评测报告过滤凭证。评测只使用明确授权的样本。个人词典与转录记录的保存周期分开，后者按产品确认的本地留存规则实施。

## 测试与验证

| 验收内容 | 验证方式 |
| --- | --- |
| 会话和草稿 | 扩展现有 [CaptureCoordinatorTests](../../../PomeloTests/QuickCapture/CaptureCoordinatorTests.swift)。用替身注入重复 final、迟到事件、无语音和中断，验证停录不误发、已有草稿可恢复、取消后无回填。 |
| 流式与交付 | 固定音频走实际 Provider 路径。macOS 实机检查两种录音手势、权限、输入法、VoiceOver 与最终编辑后发送到 Obsidian。 |
| 本地化与外观 | 核对录音状态播报、错误、悬停提示和无障碍名称的三种语言资源。实机验证录音指示、收尾进度、浅色与深色、提高对比度及 Reduce Motion，其他语言的实机验收随 F5。 |
| ASR eval | 按[产品设计的 ASR 使用场景](product-design.md#asr-使用场景)收集人工校对录音。录制时用场景提示给出捕捉目的，并标注用例、题材、语言、表达方式及待检查的关键片段。按原速回放，比较同一 Provider 的词典关／开。开发样本与正式验收留出样本分开。 |

评测按语种报告关键内容正确率、CER／WER／混合字词错误率、词条命中和误命中、失败与超时，以及首段文字和停录到可编辑的 P50／P95。回放记录流水线时延，界面时延在实机测。报告给出两组差异及严重错例。数值门槛待基线测试确定。误发送、静默丢稿或取消后回填任一复现即阻断交付。框架参考 [DeepEval 自定义指标](https://deepeval.com/docs/metrics-custom) 与 [JiWER 对齐和评分](https://github.com/jitsi/jiwer/blob/master/docs/usage.md)。

F3 的质量评分以 ASR 转录和流式体验为范围。新增 Provider 可重跑固定录音和 JiWER 评分。Destination 和 Polish 有各自的验收标准，可选用这里的录音或转录文本，补做跨功能的端到端回归。

### 统一测试用例

| 用例 | 样本内容 | 重点检查 |
| --- | --- | --- |
| 记录观察或事实 | 日常随记、复述刚读到或听到的要点 | 地点、时间、不确定措辞 |
| 边想边说 | 自由构思、口述技术排查 | 停顿、自我修正、术语和缩写 |
| 口述成稿 | 文学短段、笔记正文、消息草稿 | 少见用词、专名、标点口令 |
| 记录行动项 | 含对象、日期或限制条件的短待办 | 动作、对象、期限和否定词 |
| 无语音 | 安静环境与只有背景噪声的录音 | 是否误输出文字，单独报告误出字率 |

四类口述用例使用中文、英文和句内中英混说的代表性组合，覆盖不同口音与安静／日常噪声。评测前冻结录音清单，所有候选在相同网络条件下跑同一批适用录音。英文专用模型和其他模型在同一英文子集比较。报告列出每组样本数、原始指标和错例。样本不足的组合暂不给推荐。

### F3 基线与后续模型横评

**F3 必测。** 跑完上面的统一用例，用真实火山接口验证 BYOK、流式预览、停录、词典关／开和异常恢复，产出第一份原始指标与错例报告。macOS 实机验收见上表。

**后续横评。** 从 Soniox v6 开始，同一批适用录音测六项：关键内容正确率、CER／WER／混说字词错误率、首段延迟、停录延迟、五层 harness 适配、每千次成功捕捉成本（人民币／美元）。评分分档在基线之后确定，按相同用例及语言比较。候选有实测结果后，在验收记录里补评分表。

**五层适配测试。** Context Builder 测词表容量、截断和命中。Router 测鉴权、限流和错误映射，第二个 adapter 接入时再验证同一会话契约能否复用。Recognition 测增量回改、停录 final、断线和取消后迟到事件。Correction & Validation 测原始结果、空结果和部分结果是否能稳定区分。Feedback & Memory 测会话与确认文本的关联。后续若引入独立 LLM 做纠错，固定 ASR 输出比较 LLM 与校验层的适配，重点看关键内容保真和额外延迟。

## 实现顺序与风险

1. **验证火山参考 Provider。** 用短录音实测增量事件、停录到 final、hotwords 支持和实际计费。若关键能力未通过，先核对账号、地区和接口配置，再用 Soniox 做同条件对照。
2. **打通 Router 和 Recognition。** 接麦克风与流式 adapter，先验收正常录音和收尾。再接结果校验、草稿保护、超时和取消，用固定事件测试复现竞态。
3. **接入 Context Builder 和 Feedback & Memory。** 完成词典保存和会话提示。明确编辑与留存规则后实现确认文本关联，再用评测回放跑词典 A/B，定门槛并验证留出集。

## 实现验收记录

### 2026-11-24 首轮实现验证

- **真实火山接口。** [Swift 回放](../../../scripts/asr-replay.swift) 以原速提交 16 kHz 单声道 PCM。[DeepEval 和 JiWER 评测](../../../scripts/asr-eval.py) 在五条合成用例上完成词典关／开共十次回放，覆盖四类口述、三类语言和静音。十次均收到最终响应，静音均未输出文字。混说样本开启词典后识别出 latency，英文样本的 Maya 两组均未识别成功。合成样本用于验证链路与评分，正式质量门槛待有代表性的授权录音及留出集确定。产物位于 `build/QA/F3-synthetic/`。
- **自动化。** 火山响应解析、预览与草稿隔离、最终文本去重、断线保留部分文字、取消后的迟到事件和本地化通过定向测试。最终 `scripts/qa full` 通过 83 项托管测试和 3 项原生 smoke，证据在 `build/QA/full.kL2RiU/`。此前的窗口焦点失败／超时记录保留在 `build/QA/full.eqnGeh/` 和 `build/QA/full.gYzrwy/`，该用例单独及全量复跑均通过。
- **剩余验收。** 真实麦克风、系统授权、VoiceOver、停录后编辑再送入 Obsidian 仍需实机验证。个人词典已可保存及参与识别。原始转录与用户确认文本的留存规则仍待确认，评测结果只记录专用样本。音频兜底与正式语音质量验收仍未完成。

### 2026-11-24 实机录音崩溃修复

两份 macOS 崩溃报告均显示系统音频线程执行输入回调时触发 Swift 主线程隔离断言。改为在非隔离方法中构建可跨线程调用的音频回调。后台队列 PCM 转换及两项转录与草稿回归通过（`build/QA/focused.bruaAo/`），三项原生 smoke 通过（`build/QA/smoke.UUKMw0/`）。已重启修复版，真实麦克风复验待完成。

### 2026-11-24 录音提示与光标插入

录音用波形和停止图标，停录后用原位进度指示。流式预览直接显示文字，正常完成时直接在当前光标处插入。VoiceOver 保留状态播报。31 项定向测试、6 项布局动效测试和 3 项原生 smoke 通过，产物分别在 `build/QA/focused.3gBVLA/`、`build/QA/animation.qnWmaa/` 和 `build/QA/smoke.a2FDxT/`。波形观感、VoiceOver 播报及真实补录待实机复核。

**草稿与预览同时显示。** 在 macOS 窗口注入增量事件，测得短草稿 56 pt、加预览 98 pt、两块文字过长时 280 pt，短最终文本插入后回到 56 pt。两块文字均可滚动，预览跟随最新文字，两个区域均在窗口内且无重叠。定向用例、7 项布局动效测试及 3 项原生 smoke 均通过，产物在 `build/QA/focused.YNUl8H/`、`build/QA/animation.wB5kak/` 和 `build/QA/smoke.FVrTft/`。

**长录音预览复验。** 更严格的末行断言复现了 SwiftUI 滚动在文字换行后偏离底部（`build/QA/animation.Mt1Zxg/`）。预览改用 AppKit 滚动视图，文字排版后再定位末行。草稿与预览同宽，间隔 10 pt，预览首现随 180 ms 窗口过渡淡入。复验验证首次溢出和后续增量均滚到底，气泡实测 56 → 116 → 280 → 56 pt。7 项布局动效测试及 3 项原生 smoke 通过（`build/QA/animation.DOOM8B/`、`build/QA/smoke.zCWNYV/`），真实录音的动效观感仍需复核。

**满高草稿与快速补录。** 回归复现了启动时重复聚焦及布局时重复设置尺寸引起的 AppKit 滚动（`build/QA/focused.IG9elQ/`、`build/QA/focused.KaVGsO/`）。8 项布局动效测试通过，覆盖末行完整可见、已有选区与阅读位置保留、后续预览独立滚动（`build/QA/animation.rv4TrO/`）。火山旧版零 PCM 会话 3 次均返回 `45000002`（`build/QA/F3-stress-before/zero.jsonl`）。修复后同进程连续 32 轮符合预期，语音、零 PCM、短静音及取消各 8 轮，取消后紧接着重录（`build/QA/F3-stress-after/results.txt`）。切换其他听写 App 后的真实麦克风接管仍需实机复核。

完整回归通过 88 项托管 XCTest 和 3 项原生 smoke（`build/QA/full.o2ORvb/`）。

### F3 验收对照

用户已确认近期实机试用正常。以下按[产品验收场景](product-design.md#验收场景)核对覆盖范围。

| 验收项 | 已验证 | 待确认 |
| --- | --- | --- |
| 1–2. 录音、预览、补录与交付 | 真实火山接口已跑通流式与收尾。自动化覆盖满高滚动、光标插入、最终文本去重和停录不误发。用转录事件和生产 Obsidian adapter 验证临时 vault 仅收到一份手动编辑后的 Markdown。 | 实机用两种快捷键及按钮检查三种输入语言，合并一次实际 Obsidian 交付检查。 |
| 3–4. 草稿保护、异常反馈、无障碍 | 自动化覆盖取消后迟到结果、失败保留部分文字、缺配置及空结果。验证三语资源和录音、收尾、完成、失败的无障碍播报事件。 | 麦克风授权和设备切换、当前语言的 VoiceOver 实际播报、外观和 Reduce Motion 的实机核对。完整音频恢复随 F7。 |
| 5. 个人词典与 ASR eval | 词典可保存，合成录音已跑通词典关／开和评分。 | 用授权留出录音跑正式基线并定门槛。原始转录和用户确认文本的关联、保存和清除等待产品决策。 |

**2026-11-25 自动验收。** 32 轮快速会话符合预期。静音和三种合成噪声均未出字。5 条合成录音的词典关／开共 10 次均收到最终响应，混说样本开启词典后认出 `latency`，英文待办的人名 `Maya` 两组均识别错误。8 次有语音回放的首段字 P50／P95 为 914／1,201 ms，停录到 final 为 149／219 ms，计时来自回放与 Provider，界面延迟仍需实机测量。报告在 `build/QA/F3-acceptance/`，编辑后写入真实 Markdown 文件和无障碍事件的定向结果在 `build/QA/focused.GYks7j/`。

全量回归复现了满高草稿末行偶发裁切（`build/QA/full.yQkd7A/`）。预览布局后的滚动定位和气泡内按钮的焦点处理修复后，满高用例连续通过 12 轮（`build/QA/F3-acceptance/layout-repeat.xcresult`）。最终全量回归通过 90 项托管测试与 3 项原生 smoke（`build/QA/full.PZyHW1/`）。

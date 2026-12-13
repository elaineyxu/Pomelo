# F3 Audio Capture & Streaming ASR — 开发设计

> 文档类型：开发设计<br>
> 文档状态：已验收<br>
> 设计日期：2026-11-24<br>
> 对应文档：[产品设计](product-design.md)<br>
> 实现基线：`a11c7e6`

## E3 前台定稿扩展 · 实现与验收

### 2026-12-13 E3 主路径验收结论

**已验收。** 正式 Release 的默认直连组合 Qwen 北京＋ElevenLabs Direct＋Claude Sonnet 5.5 Direct 已通过真实麦克风、可编辑定稿、静音和本地 Obsidian 交付验收。主动编辑、发送原稿、纠错失败或超时、迟到结果、关闭及重启恢复由协调器回归覆盖。正式实录定稿和交付耗时来自两次录音，单次三段关联证据来自原生 PCM 回放。[正式版实测](../../../eval/asr/runs/2026-12-13-e3-release-acceptance.json)

经用户确认，OpenRouter 的 ElevenLabs Scribe 实时识别作为独立预览线路待验。Sonnet、Gemini、Terra 经 OpenRouter 沿用此前的验收豁免。

收尾运行 `scripts/qa full`，托管 XCTest **137/137**，原生 smoke **3/3**（`build/QA/full.aDlywQ/`）。双架构 Release 构建及隔离检查通过。

### 2026-12-13 与主线 F5 整合

合入 `main` 的 `74dea83`。General 保留 E3 的 Basic、Full、各 Provider 的凭据和语言设置，Words 保留词典与替换规则，Destinations 和 Archive 沿用 F5 的详情和 SQLite 存档。既有的单模型 Provider 设置会迁移为 Basic。Qwen 北京、新加坡和其他服务继续使用各自原有的钥匙串条目。

初稿在 Refining 时可恢复。定稿更新同一草稿的存档，发送将用户最终确认的文本写入目的地并更新交付状态。回归确认空白补录后仍只交付一份正确的 Markdown，SQLite 中对应条目也已发送且正文一致。

整合版全量托管 XCTest **164/164**（`build/QA/full.C0i9vW/`），最终凭据迁移与打包等定向回归 **60/60**（`build/QA/focused.WAcBIA/`）。原生 smoke 同轮 7 项均遇到 Xcode 截图创建错误，失败产物保留。使用完整产品代码的临时副本，仅略去此次截图采集，7 项原生交互断言全部通过（`/private/tmp/pomelo-merged-native-actions.Okxd2K/NativeActions.xcresult`）。仓库中的标准截图用例保持原样。双架构 Release、隔离检查和离线 ASR 回放工具编译通过。

### 2026-12-13 线路验收范围

- **已真实验证。** 使用生产 Swift 适配器和合成输入，Qwen 新加坡、Soniox、Sonnet、Gemini、Terra 直连，以及 GLM 经 OpenRouter 均成功。OpenRouter 密钥验证返回 HTTP 200。
- **用户豁免通过。** Sonnet、Gemini、Terra 经 OpenRouter 不再要求补测。本机实际请求返回地区相关 HTTP 403，这三条按验收豁免计为通过，连接状态仍记录为未在此环境跑通。
- **智谱直连已通过。** 在 Release 版 General → API keys → Z.ai 使用钥匙串里已保存的密钥点击 Test。GLM 5.3 FlashX 用生产纠错适配器处理固定的双转录测试输入，通过输出检查，界面显示 Connection successful。该项验证直连鉴权和模型响应。
- **OpenRouter Scribe 实时识别待验。** 共享密钥检查通过，Scribe 握手返回 HTTP 403。已核对实现和探针使用的 WebSocket 地址、模型 ID 和 Bearer 鉴权与官方示例一致。OpenRouter 要求密钥所属 workspace 已启用实时预览且账户有额度。用户确认此预览识别线路单独待验，E3 主路径可以收束。[OpenRouter Scribe API](https://openrouter.ai/elevenlabs/scribe-v2-realtime#api)

- **定向回归 52/52 通过。** 覆盖前台初稿冻结、主动编辑、立即发送原稿、迟到结果、纠错失败及截止回退、主识别失败、关闭与重启草稿安全、录音失败后重试、输出 Guard 和录音配置迁移。Obsidian 写入测试使用真实文件适配器和隔离临时目录，由注入的语音结果驱动，验证 E3 定稿后补录为空时仍只写入一份正确正文（`build/QA/focused.Ap03Z3/`）。
- **全量 QA 两轮均未全绿。** 各 130/132 项托管测试与 3/3 项原生 smoke 通过。两轮均失败于 40 轮面板焦点切换用例，另外分别有长行动画和预览布局用例失败（`build/QA/full.WCTIhW/`、`build/QA/full.WKj5Mh/`）。原生 smoke 覆盖启动及隔离、文本捕捉／重启和快捷键设置。
- **Release 与计时核对通过。** 双架构 Release 构建及隔离检查通过。回归日志中，初稿、定稿和 Obsidian 写入共享同一录音 ID，发送另有请求 ID。无正文的补录不会抢占此前已插入稿件的计时归属。该回归使用注入结果，仅验证计时关联。
- **原生 Obsidian 交付复验。** 在 Smoke 版使用独立临时 vault 和输入的测试草稿。目标无效时原生面板显示失败提示并保留草稿，目录无文件写入。恢复目标后点击 Retry，显示 Saved to Obsidian、清空编辑区，且只生成一份正文匹配的 Markdown。该次点击重试至实际写入为 16 ms（本机单次文本发送）。
- **静音适配器回放。** 2 秒生成静音经 Qwen 北京、Qwen 新加坡、ElevenLabs Direct、Soniox 的生产 Swift 连接各回放一次。四路均无非空增量，定稿也为空，停录至空定稿分别为 62、348、250、403 ms。Qwen 北京另用 1.93 秒合成语音验证实时增量和非空定稿，停录至定稿 226 ms。回放未使用 App 麦克风，也未调用纠错模型。生产服务只在两份转录都非空时调用 E3。[回放实测](../../../eval/asr/runs/2026-12-13-e3-production-asr-silence-probe.json)
- **原生全链路 PCM 回放。** 隔离 Smoke 构建只替换麦克风 PCM 输入，保留真实的 Qwen 北京、ElevenLabs Direct、Sonnet Direct、E3 Guard、原生面板、草稿和 Obsidian 写入。停录至初稿 **328 ms**，至纠错定稿 **1,629 ms**，按发送至写入 **8 ms**，停录至写入 **5,609 ms**（含界面检查时间）。同一录音 ID 串联三段计时，只生成一份预期 Markdown。静音复验显示 No speech detected，编辑器为空、发送不可用、vault 无文件。[逐次记录](../../../eval/asr/runs/2026-12-13-e3-native-pcm-replay.json)
- **正式 Release 麦克风已实测。** 用户完成一次实录并看到可编辑文字。日志事件为 `single_model_final`，持久化方案为 Basic／Qwen 新加坡。停录至可编辑稿 **430 ms**，该次只验了实时识别路径。
- **正式 Release Full 实录通过。** 用户手动录音并确认看到可编辑定稿。保存的录音方案为 Qwen 北京、ElevenLabs Direct、Claude Sonnet 5.5 Direct。日志中同一会话在停录后 **152 ms** 显示初稿、**1,528 ms** 应用纠错定稿。该次实录未发送。
- **配置反馈已验证。** 在隔离原生构建选中 Claude Sonnet＋OpenRouter，设置页点名缺少 OpenRouter 密钥，保存后明确提示录音前要添加密钥。尝试录音时，面板同时显示模型、凭据以及设置入口；没有启动录音。相关配置与回退的定向测试 28/28 通过（`build/QA/focused.Ac5pj3/`）。
- **配置提示改动后全量 QA 通过。** `scripts/qa full` 托管 XCTest **137/137**、原生 smoke **3/3**，此前原生 Automation Mode 初始化超时本次未重现（`build/QA/full.et9Onp/`）。最终双架构 Release 构建、隔离检查和三语资源检查通过。
- **静音和主动跳过计时已核对。** 停录后分别记录 `no_speech`、`edit_original` 或 `send_original`。发送原稿与目标写入使用同一录音 ID，日志只包含事件及毫秒数。四项定向回归和日志关联检查通过（`build/QA/focused.iSJnK8/`）。
- **正式 Release 物理麦克风静音通过。** 经用户授权，以 Qwen 北京＋ElevenLabs Direct 的 Full 方案启动约 2 秒测试并停录。原生面板显示 No speech detected，录音停止，既有草稿原样保留。所运行的 Release 早于静音计时事件的改动，本次记录界面结果。
- **正式 Release 实录交付通过。** 经用户授权发送保留在 Quick Capture 的第二次实录定稿至隔离本地 Obsidian vault。界面显示 Saved to Obsidian、草稿清空，磁盘仅生成一份匹配测试稿的 Markdown。正式版日志的发送至写入为 **22 ms**。停录至写入 **864,196 ms** 包含约 14 分钟的等待确认，不能作为处理延迟。该条初稿及定稿事件未保留，初稿／定稿时延以同节另一条实录的 152／1,528 ms 单列。验收后核对原 Obsidian 文件夹与默认 Todoist 已还原。

### 输入法与全量回归复验

输入法候选尚未确认时，初稿会等待输入法结束再插入。若 E3 先返回，现在保留同一录音的定稿或回退结果，候选提交或取消后再应用。回归覆盖保留用户提交的候选文字、使用定稿，以及取消候选后保留初稿。修复前定稿被丢弃，面板留在 Refining（`build/QA/focused.8M9hGL/`）。

本轮全量托管 XCTest **135/135 通过**，包含前两轮失败的面板焦点、长行布局和预览布局用例。原生 runner 在启用 macOS Automation Mode 时超时，本轮未进入原生用例（`build/QA/full.e17HAj/`）。当前代码重新通过双架构 Release 构建、实验代码隔离和三语资源检查。 单独复跑 smoke 仍在 Automation Mode 初始化超时（`build/QA/smoke.BSSbb8/`）。用当前 Smoke 构建在独立临时目录手动核对了打开面板、输入文本、收起再打开并保留草稿、语音不可用提示和退出后草稿落盘。该手测不覆盖真实麦克风、纠错请求或目标写入。

### 技术决策简表

| 能力 | 当前方案 | 验证状态 |
| --- | --- | --- |
| 实时与替代 ASR | 首次按 Qwen（北京默认，可选新加坡）、ElevenLabs、Soniox 的顺序选取已配置服务。用户可分别指定主、次识别，主服务负责预览和初稿 | Qwen 北京及新加坡、ElevenLabs Direct 和 Soniox 均已用生产适配器回放；App 麦克风待测 |
| 融合 | Sonnet 5.5 默认；Gemini 3.8 Flash、GLM 5.3 FlashX、GPT-6.1 Terra 可选。四款复用冻结 E3 Prompt 与结构 Guard | 四款直连通过生产适配器真实请求，其中 GLM 已在 Release 设置页通过 Test |
| 前台状态与发送 | 初稿先经 DraftStore 保存并冻结；定稿后开放编辑。Refining 中原发送图标动态表示发送原稿，铅笔图标立即进入人工编辑；18 秒后回退 | 协调器注入测试通过；正式版实录、静音和 Obsidian 交付通过 |
| 用户编辑 | 主动进入 Editing 时取消 Correction；草稿修订号或插入段变化也阻止迟到结果回填 | 协调器注入测试通过 |
| 凭据与设置 | 在 General 的 Recording setup 选择 Basic 或 Full，在 API keys 保存直连或 OpenRouter 密钥。Basic 需要所选识别服务的密钥；Full 需要两个不同识别服务及所选定稿模型的密钥。各连接可独立测试。Qwen 两个地区的密钥分别存入 Keychain，选择保存在 App 数据目录 | 配置持久化／迁移及重复识别服务检查通过；真实连接见本节线路记录 |
| 旧 Provider | 不再向用户展示实验路径或 Volc 选择；旧配置读取后走当前默认识别路径，原 Keychain 项保留 | 迁移行为单测通过 |

`VoiceCaptureService` 分发同一 16 kHz PCM 给两路 WebSocket。主服务完成时发 provisional；第二家完成后调用 `E3CorrectionClient`。当主服务失败而第二家成功，直接交付第二家单模型稿；两家都失败则走原有失败反馈。不会把参考稿、词典或 destination 交给 Sonnet。用户显式文字替换规则仍在最终转录后应用。

`CaptureCoordinator` 把 provisional 插入可恢复草稿，记住插入范围及修订号，并将正文设为只读，进入 `Refining`。`CapturePanelView` 在原有反馈区域轮换 Processing 文案，每约 3 秒更新一次；仅增加铅笔图标，原有发送图标在 `Refining` 中改为「发送原稿」。默认路径是 Correction 成功时替换插入段、失败或 18 秒截止时保留 Qwen，随后恢复可编辑并进入 `Ready`。用户主动立即编辑或发送原稿时取消纠错任务和截止计时，恢复可编辑，晚到结果按会话 ID 拒绝；用户修改正文后进入 `Editing`，草稿修订号仍是第二道回填防线。发送继续执行既有 `flush → delivery`。收起气泡不取消请求；退出时只保存现有草稿，未完成请求及发送意图不跨重启恢复。目标发送失败沿用原有草稿和重试行为。

真实时延用 `CorrectionLatency` OSLog 记录停录到初稿、停录到定稿、按发送到目标成功及停录到目标成功；日志使用录音 UUID 串联初稿、定稿与交付，另记发送请求 UUID、结果和毫秒，不记音频或逐字稿。后两项包含用户检查草稿的停留时间，分析时与纯推理延迟分开。离线 Eval 的[同音频 100＋新录 50 对照](../../../eval/asr/eval-dashboard.md#correction-layer-10050-跨集总评--2026-12-12)是选型依据，不作为原生性能验收。

`scripts/qa focused CaptureCoordinatorTests CaptureDomainTests CaptureStorageTests` 最终 85 项通过（`build/QA/focused.5VdzQD/`），覆盖初稿先保存、等待发送、18 秒截止回退、晚到结果、用户编辑优先、关闭气泡仍继续 E3 定稿、重启恢复、Qwen 失败时 ElevenLabs 单模型回退及两家 ASR 事件解析。一次单独复跑时，已有窗口动画用例在固定等待 250 ms 后读到中间高度（`build/QA/focused.qSL525/`、`build/QA/focused.O65bPZ/`）；改为有界等待实际到达目标高度，保留原高度断言，单项及最终定向套件通过。Sonnet 最小真实调用成功，耗时 1.46 秒；App Prompt 与冻结 Eval Prompt 逐字相同。用[生产适配器探针](../../../scripts/e3-production-probe.swift)对两段已授权 PCM 原速回放，10.3 秒音频停录至初稿／定稿为 343／3346 ms，62.8 秒音频为 552／3137 ms；[逐次记录](../../../eval/asr/runs/2026-12-12-e3-production-adapter-probe.json)。这些是真实 API，但不含 App 麦克风、草稿 UI 或目标写入，不是全链路 P50/P95。

`scripts/qa full` 的 118 项托管 XCTest 全部通过；3 项原生 smoke 都在 Xcode 截屏创建阶段失败，报 `Failed to create screenshot`，单独重跑依旧相同，未形成可解释的产品行为结论（`build/QA/full.SFDCGu/`、`build/QA/smoke.Yberlf/`）。Release 双架构构建、实验代码隔离和三语资源检查通过。仍需在可截屏桌面复跑 smoke，并验证真实麦克风停录、收起、无语音、Keychain 设置和三种 destination 的端到端日志；在这些完成前不标记为生产验收。

### 2026-12-12 前台定稿交互验收记录

本次调整将初稿显示在正文但冻结编辑；Correction 完成或回退后开放编辑。铅笔图标立即交出编辑权，原发送图标在 Refining 中发送原稿，两者均取消本次 Correction；清单勾选控件也随正文冻结。定向 `CaptureCoordinatorTests`＋`CaptureEditorTests` 共 73 项通过（`build/QA/focused.yzimBw/`），新增的清单冻结用例另行通过（`build/QA/focused.G0EoA6/`）。先前 86 项协调器／领域／存储套件唯一失败为已有 40 轮焦点切换用例第 39 轮未拿到 key window（`build/QA/focused.rbdCx2/`）；单独与四项 E3 用例复跑 5/5 通过（`build/QA/focused.IpJNNw/`）。新增的“仅进入 Editing 即阻止晚到覆盖”断言再次单独复跑通过（`build/QA/focused.YimAnK/`）。

单独 `scripts/qa smoke` 首轮构建成功，但测试运行器在启用 macOS Automation Mode 时超时，未进入测试步骤（`build/QA/smoke.JIViHY/`）。随后 `scripts/qa full` 的 **122 项托管测试和 3 项原生 smoke 全部通过**（`build/QA/full.UNH53R/`），该环境阻塞未重现。仍需人工核对图标悬停说明、VoiceOver 标签、长文滚动、真实麦克风和 destination 发送时序；目前不视为生产验收。Gemini／GLM／Terra 的 App 适配器仍属于后续接口工作，不能由离线模型结果代替。

## 设计摘要与关键决策

F3 用一个参考 Provider 跑通「录音 → 增量预览 → 停录 → 编辑并发送」。Swift 端复用 Quick Capture 的录音状态与草稿交付，ASR harness 负责从词汇上下文到转录结果的整条路径。把 Provider 的事件和错误转换成 Pomelo 自己的协议，使同一个气泡以后能接不同 Provider、fallback 或 managed mode 混合路由。

### 技术决策简表

| 能力 | 当前方案 | 验证状态 |
| --- | --- | --- |
| Context Builder | 会话启动时读取个人词典和静态 hotwords，去重后形成词汇快照。Provider adapter 负责映射自身支持的格式和容量。 | 待实测词汇提示支持及限制 |
| ASR Router | 首轮接火山引擎豆包流式 ASR 2.0。通过统一会话协议处理音频输入、增量与最终结果、收尾、取消和错误。 | 合成录音已通过真实接口获得增量和最终文本 |
| Recognition | 麦克风和评测文件回放使用同一个音频输入边界。气泡通过会话事件接收预览和最终结果。 | 待验证分片、收尾时序与设备行为 |
| Correction & Validation | 保留原始转录，区分有效最终文本、无语音、未完成及失败。首版校验完整性，自动纠错留到后续迭代。 | 待验证空结果与部分结果，并确认编辑合并规则 |
| Feedback & Memory | 本地保存用户维护的个人词典和替换规则。录音结果进 Quick Capture 草稿并复用现有保存流程。 | 草稿可编辑，用户确认后才发送。词典和替换规则已实机验证。 |
| ASR eval | DeepEval 跑用例，JiWER 对齐和计分，Swift 回放记录流式事件。 | 合成样本已跑通词典 A/B。F6 完成后完善正式评测。 |

## 当前 ASR 接入决策

| 产品顺序 | 连接 | 语音提示 |
| --- | --- | --- |
| 默认 | 千问 Qwen3 ASR Flash Realtime · 北京 | `corpus.text` |
| 国际 | 千问 Qwen3 ASR Flash Realtime · 新加坡 | `corpus.text` |
| 推荐备选 | ElevenLabs Scribe v3 Live | 开启个人词典且有词条时传 `keyterms` |
| 推荐备选 | Soniox v6 | `context.terms` |

两个千问地区使用各自的 Keychain 项与 WebSocket 域名。App 在本地保存选中的服务 ID，缺省或保存了已下线的服务时用北京。设置页仅列出这四个入口，只有默认的北京千问标为「推荐」。录音启动时捕获当前服务及 Key。每次只连接所选服务，切换由用户发起。连接测试不读取麦克风，使用本地生成的静音完成选中模型的鉴权、会话建立与结束。

当前全量 v2 包含原 50 条真人、新增 20 条真人和新版公开 30 条。准确率、延迟及历史词典配对入口见 [评测看板](../../../eval/asr/eval-dashboard.md)。全量排名使用的是千问新加坡，北京完成过 20 条筛选回放，本次已验证四个推荐入口都能完成线上会话。下方保留 F3 初版的选择依据。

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
- **草稿保存。** 收尾得到的文字按设置完成替换后插入草稿，与手动输入一起走现有本地保存。用户继续编辑、补录或主动发送。评测使用专门授权的音频和原始回放结果。

## 异常处理与数据保护

- **取消与并发。** 录音或收尾时关闭气泡，先使当前会话失效，再停止采集和关闭 Provider 流。按会话 ID 忽略随后到达的结果，保留原草稿。
- **连续录音。** 新会话等被取消的旧会话完成清理。首个 PCM 帧到达后才打开 WebSocket，零帧停录按空结果处理。麦克风启动失败时，当前仍有效的会话间隔 150 ms 重试一次。诊断日志记录会话 ID、设备或服务错误码。
- **失败与恢复。** 无权限、缺配置、无设备、无语音和网络超时分别反馈。识别中断时，已有草稿走现有保存机制，有用的部分文字标为不完整并可继续编辑。只有音频可用于恢复的情况，与 F7 的本地恢复路径衔接，首版暂存和保留规则待定。
- **数据使用。** Provider 凭证通过安全配置读取，日志与评测报告过滤凭证。评测只使用明确授权的样本。应用数据目录保存个人词典、替换规则与 Quick Capture 草稿。

## 测试与验证

[ASR Eval 看板](../../../eval/asr/eval-dashboard.md)维护样本版本、Provider 结果和原始产物位置。

| 验收内容 | 验证方式 |
| --- | --- |
| 会话和草稿 | 扩展现有 [CaptureCoordinatorTests](../../../PomeloTests/QuickCapture/CaptureCoordinatorTests.swift)。用替身注入重复 final、迟到事件、无语音和中断，验证停录不误发、已有草稿可恢复、取消后无回填。 |
| 流式与交付 | 固定音频走实际 Provider 路径。macOS 实机检查两种录音手势、权限、输入法、VoiceOver 与最终编辑后发送到 Obsidian。 |
| 本地化与外观 | 核对录音状态播报、错误、悬停提示和无障碍名称的三种语言资源。实机验证录音指示、收尾进度、浅色与深色、提高对比度及 Reduce Motion，其他语言的实机验收随 F5。 |
| ASR eval | 固定录音回放，核对转录、词典 A/B 和 Provider 延迟。见下节。 |

### ASR eval

F3 先用火山验证原始转录质量、流式体验和个人词典的实际收益。线上 harness 产生转录，eval 固定输入和评分来比较结果。Swift 回放复用生产 Provider adapter。麦克风、界面和 Obsidian 实际写入按上表验收。误发送、静默丢稿或取消后回填仍阻断交付。

F3 保留单 Provider 的可复跑基线。下文的正式留出集、切片评分、质量门槛和 Final Output 验收在 F6 完成后完善。

语音设置默认打开个人词典。用户在输入框填词并添加，或从已保存列表移除。也可修正草稿、选中词条，从右键菜单加入个人词典。每次添加、移除或切换开关立即保存。关掉词典时保留词表。预设热词在两种模式都优先保留，个人词条占剩余额度。下一段录音读取新设置，已开始的会话继续用启动时的词表。旧版词表可直接读取。

「个人词典」页中展开「管理替换规则」后，可用两个输入框添加一对具体规则，例如把识别结果 `patch pilot` 替换成 `PatchPilot`。新会话在开始时一并读取规则，成功收到 final 后按顺序应用，再将结果送入编辑器。实时预览和失败保留的部分转录继续使用 Provider 原文。规则有独立的本地文件，个人词典开关控制的是 ASR 热词。Swift eval 回放直接记录 Provider 输出，后续可用同一批样本单独计替换结果。 [替换引擎](../../../Pomelo/Platform/ASR/VoiceTextReplacement.swift)

#### 测试集怎么建

以[四类产品用例](product-design.md#asr-使用场景)组织内容，覆盖普通话、英文、中英混说，另收静音与噪声。 [F3 录音稿](../../../eval/asr/datasets/recording-script.md#f3-录音稿) 有 42 条基础稿和 8 条补充稿。模型横评首批使用独立的 [20 条真人筛选稿](../../../eval/asr/datasets/recording-script.md#第二轮真人筛选集)，供首批六种实时配置排查明显坏例。完整评测另用未公开的提示和新录音。

**数据来源与规模。** 先收 30 条真实录音，再扩到 50 条。配合 30 条合成或音频增强样本和 20 条公开基准样本，先建立约 80 条的评测库，完整目标为 100 条。

| 数据来源 | 规划数量 | 主要用途 |
| --- | ---: | --- |
| Real speech data | 30–50 | 优先覆盖 Pomelo 的自然口述、中英切换和真实录音条件。包含照稿与自由说，使用获授权的录音及人工核对逐字稿。 |
| Synthetic speech data & audio augmentation | 30 | 用 TTS 补罕见词、难例和无语音，用加噪、变速等方式复测指定条件。增强变体与源录音留在同一集合，报告时分别统计原始录音与变体。 |
| Public benchmark data | 20 | 使用已有参考标注的公开语音，补语种、口音和录音条件覆盖。登记来源、版本和许可，单列成绩，核对与产品场景的差异及潜在训练重叠。 |

上表是整套评测库的规模。每条另外登记下面的集合用途。

| 集合 | 首轮材料 | 用途 |
| --- | --- | --- |
| 开发／校准 | `C` 系列 12 条真人语音和 2 条无语音。已有独立的 14 条 TTS 校准包。 | 核对音频、标注和评分，定位模型与词典问题。 |
| 固定横评 | `E` 系列 24 条语音和 4 条无语音。四类用例 × 三类语言，每格一条照稿、一条照场景提示自然说。 | 冻结原音、参考稿和词表，所有 Provider 用同一批样本。第二条自然口述只参考场景和必含信息，逐字稿按实际录音标。 |
| 回归 | 从确认过的错例收录，包括词典误触发、改错人名、长停顿后的漏字。 `X` 系列补测混说及边缘场景。 | 修复后反复跑。保留稳定的预期及原始失效结果。 |
| 私有留出 | 用未公开的新场景提示和独立录音，覆盖同样的核心用例与语言。 | 正式验收。原音、参考和逐条结果由验收方保管在调参工具无法访问的位置。验收只交回切片汇总。 |

样本登记使用稳定 ID、录音来源、匿名说话人、语种、用例、切片、设备及授权范围。近音切片至少配实际说到词条、说到近音词、两者都没说到三种。原音、加噪／变速衍生版本及同稿重录按组分配，整组只进一个集合。评估陌生说话人时，留出该说话人的整组数据。

#### 覆盖维度与切片

每条口述样本保留一个主要用例、一个主语种和多个标签。无语音单独计误出字。六个维度用于挑选有代表性的组合，不要求跑全排列。

| 维度 | F3 优先覆盖 | 后续扩展 |
| --- | --- | --- |
| 语言 | 纯中文、纯英文、句内插入英文词、切到完整英文句再回中文 | 更多语言组合 |
| 词汇 | 人名、公司名、技术术语、缩写、数字、小数、否定、URL；个人词条和近音对照 | 更广的行业术语和符号 |
| 声学 | 安静、风扇等轻噪声、键盘声；有语音与无语音均保留 | 背景音乐、远距麦克风 |
| 表达方式 | 自然口述、快语速、停顿、重复、口误和自我修正；口音按说话人记录 | 增加不同口音与设备的说话人 |
| 上下文 | 个人词典关／开；标记词条实际出现、未出现或出现近音词 | 接入 App Context 后，用同一音频比较无、正确和错误上下文 |
| 时序 | 极短输入、长段独白、句中长停顿、末字说完立刻停录 | 增加真实设备上的长会话和中断样本 |

例如一条中文句法嵌英文术语的噪声样本，标记 `code_switching`、`embedded_english`、`technical_terms`、`background_noise`。整句切到英文的样本另标 `sentence_switch`。词典开关是运行条件，同一音频及标签保留给两组；录音侧可用 `dictionary_target` 与 `dictionary_near_match` 选取相应样本。

真人筛选集的每条样本在 `reference-draft.json` 中登记六个 `tags` 数组，分别是 `linguistic`、`lexical`、`acoustic`、`speaking_style`、`contextual` 和 `temporal`。保持稳定的英文标签便于筛选和组合。未核实的现场条件放在 `plannedTags`，逐字稿审核时一起确认。时长由 WAV 计算并登记在 `durationSeconds`。词典开关按运行记录，词条正负例及对照按样本记录。[v3 样本标签](../../../eval/asr/history.md#v3-样本标签)

报告优先给出句内混说、整句切换、技术术语、近音词和时序边缘的样本数及错例。一条录音可出现在多个切片，总体只计一次。

#### Ground Truth 怎么标

同一条录音可保留两套 Ground Truth，分别对应两个质量目标。

| 质量目标 | 参考答案与验收依据 |
| --- | --- |
| **Raw ASR Quality** | 准确识别用户实际上说了什么。保存人工核对的逐字稿 `reference` 与关键片段。录音中的口头禅、重复、改口和语言切换照实保留，用于字词错误率与关键片段计分。 |
| **Final Output Quality** | 准确保留用户真正想表达的意思，按 V1 默认的轻度清理整理语音文字。保存最终意图、必须保留的事实和限制，以及默认清理的期望。进一步 Polish 或按目标格式化时，额外记录相应的要求。可附一版整理后的示例，允许多个合格写法。 |

每条录音一行。先独立听写，再标关键内容，最后冻结参考和可接受写法。中文参考统一用简体，英文及混说里的英文术语按实际口述记录。第二人复核姓名、数字、否定和听不清的片段。人名同音时向录音者确认拼写。仍有疑义的片段保留标注和原因，整条暂不进入首轮硬评分。无语音参考为空字符串。

| 标注项 | 中英混说待办示例 |
| --- | --- |
| 样本资料 | `cal-001`、行动项、中英混说、自然口述、安静、已授权。附音频文件名和 `self_correction` 标签。 |
| 逐字参考 `reference` | 「嗯，周三把 rollout notes 发给 Maya，哦不对，周四下午三点。别发 draft numbers。」保留停顿词、重复、改口和语言切换。 |
| 评分归一化 | 逐字稿保存原样。普通词可按冻结规则统一大小写、标点、简繁和等价数字。例如「三点」与「3 点」。有歧义的日期、否定以及品牌严格拼写另看关键片段。 |
| 关键片段 | 标 `Maya`、`rollout notes`、`周四下午三点`、`别发 draft numbers` 的位置及出现次数。标明对象、材料、确认时间和限制；「周三」仍计入逐字转录，但标为改口前的时间。 |
| 最终输出参考（默认轻度清理） | 最终意图是周四下午三点把 rollout notes 发给 Maya，排除 draft numbers。轻度清理可去掉「嗯」和已经更正的「周三」。示例「周四下午三点把 rollout notes 发给 Maya。别发 draft numbers。」 |
| 词典条件 | 个人词表里的 `Maya` 由独立词表提供。另录实际说 `Mia` 的负例，词表仍留 `Maya`。 |

首轮用人工参考和可复算指标。以后可用 G-Eval 辅助标记漏掉否定、改错日期或认错对象，先在人工校准样本上验证一致性，争议由人工裁决。

#### 计分口径

| 指标 | 正式评测口径 |
| --- | --- |
| 转录保真 | 音频对应人工逐字参考。中文 CER、英文 WER 和混说错误率均按「替换＋删除＋插入」除以参考单位数聚合。混说用中文字和英文词做一次对齐，再报告各自错误。归一化版本固定大小写、标点、简繁与数字等价规则。现有脚本仍需补齐混说分项和数字、简繁等价处理。 |
| 关键片段与词典 | 按实际说出的目标出现次数算召回。现有脚本只检查标注片段是否出现。单列姓名、数字、否定等严重错例。词条同时报告严格拼写与预先核准的等价形式；用近音负例计误触发，用不含目标词的样本看非词条退化。 |
| 无语音与可靠性 | 无语音误出字以成功返回的无语音片段为分母，报告分子和分母。超时、断连、未返回 final 另计为失败，以所有应完成的回放为分母。 |
| 时延与稳定性 | 当前回放测「回放开始 → 首次收到非空 partial」和「音频送入流结束 → 收到 final」。实机另测「触发录音 → 首字显示」和「停录 → 转录可编辑」，目标 App 交付延迟归入交付验收。增量稳定性待采集 partial 序列，报告已经显示的文字被改写的次数与幅度。 |

最终输出按 V1 默认轻度清理、进一步 Polish 和目标格式分别验收。记录语义及关键事实损失，检查清理和格式是否符合所选模式。用户修正成本由获同意的试用测量，目标 App 交付和端到端延迟归入交付验收。

#### 评测执行与回归

1. **冻结输入和配置。** 记下代码提交、数据及评分版本、Provider、模型设置、热词版本和运行环境。个人词典 A/B 固定音频、模型、预设热词和评分，只切换独立准备的个人词表。逐字稿和关键片段只供评分。
2. **原速回放并计分。** Swift 按录音节奏送 PCM，Python 组织回放，DeepEval 运行自定义指标，JiWER 对齐字词。现有 runner 已输出按语种的错误率、片段命中、失败、无语音误出字和 Provider 延迟；混说分项、切片汇总、词条逐次召回、近音误触发和 partial 稳定性待实现。DeepEval 当前阈值为 0，正式门槛等基线后确定。 [DeepEval 自定义指标](https://deepeval.com/docs/metrics-custom) · [JiWER 对齐与评分](https://github.com/jitsi/jiwer/blob/master/docs/usage.md)
3. **查逐条变化。** 词典同时报改善、持平和退化。命中升高时也检查非词条内容和近音负例。术语错了，先核对实际送出的热词；长停顿后漏字，核对 partial、final 与停录事件；回放正常但界面没字，再查麦克风和显示事件。这些线索用来验证假设。
4. **一次改一个变量，复跑再判断。** 调参用开发集，确认的错例进回归集。候选配置稳定后跑私有留出集。用于调参的错例进入回归时，更新下一版留出集。下一家先接 Soniox v6，用同版音频和评分横评；英文专用模型只在共有的英文子集比较，另记录 harness 适配和每千次成功捕捉成本（人民币／美元）。
5. **归档。** 在 [ASR Eval 看板](../../../eval/asr/eval-dashboard.md) 登记分组摘要、样本数、成本（已测时）及严重错例。原始报告和逐条转录保存在对应的 `eval/asr/local/runs/<run-id>/`。

#### 合成语音回归

[生成脚本](../../../scripts/asr-synthetic.py)使用 macOS 本地语音生成 12 条校准语音，另生成数字静音与风扇模拟声。它输出 16 kHz 单声道 PCM 和同一评测入口可用的 manifest。保留这批音频，之后可以复跑传输、延迟、词典与无语音检查。真人验收集继续独立收集，覆盖自然口述、不同说话人与设备。混说 TTS 当前用中文声音，一个系统声音可能把英文术语念错，异常先听原音。

下面是首次生成并运行的命令。复测直接使用已有的 manifest 和 PCM，给新报告另起文件名。

```sh
qa_dir=build/QA/F3-tts-calibration
python3 scripts/asr-synthetic.py eval/asr/datasets/recording-script.md "$qa_dir"
swiftc -parse-as-library -swift-version 6 Pomelo/Platform/ASR/VolcStreamingASR.swift Pomelo/Platform/ASR/DeepgramStreamingASR.swift Pomelo/Platform/ASR/JSONRealtimeASR.swift Pomelo/Platform/ASR/ASRProvider.swift scripts/asr-replay.swift -o "$qa_dir/asr-replay"
uv run --script scripts/asr-eval.py "$qa_dir/manifest.json" --replay "$qa_dir/asr-replay" --output "$qa_dir/report.json" --base-hotword Pomelo --base-hotword Obsidian --base-hotword Todoist
```

**适配测试。** Context Builder 测词表容量、截断和命中。Router 测鉴权、限流与错误映射，第二个 adapter 接入时验证会话契约可复用。Recognition 测增量回改、停录 final、断线和迟到事件。Correction & Validation 测空及部分结果、显式替换。Feedback & Memory 测词典与规则保存，以及停录后草稿可编辑、收起后可恢复。

## 实现顺序与风险

1. **验证火山参考 Provider。** 用短录音实测增量事件、停录到 final、hotwords 支持和实际计费。若关键能力未通过，先核对账号、地区和接口配置，再用 Soniox 做同条件对照。
2. **打通 Router 和 Recognition。** 接麦克风与流式 adapter，先验收正常录音和收尾。再接结果校验、草稿保护、超时和取消，用固定事件测试复现竞态。
3. **接入 Context Builder 和 Feedback & Memory。** 完成词典与替换规则保存，验证停录后的草稿编辑与主动发送，保留词典 A/B 回放基线。正式门槛和留出集随 F6 完成后的评测完善。

## 实现验收记录

### 2026-11-24 首轮实现验证

- **真实火山接口。** 合成回放跑通增量、最终响应和词典 A/B。评测快照及错例见 [ASR Eval 看板](../../../eval/asr/eval-dashboard.md#运行记录)。
- **自动化。** 火山响应解析、预览与草稿隔离、最终文本去重、断线保留部分文字、取消后的迟到事件和本地化通过定向测试。最终 `scripts/qa full` 通过 83 项托管测试和 3 项原生 smoke，证据在 `build/QA/full.kL2RiU/`。此前的窗口焦点失败／超时记录保留在 `build/QA/full.eqnGeh/` 和 `build/QA/full.gYzrwy/`，该用例单独及全量复跑均通过。
- **首轮剩余验收。** 真实麦克风、系统授权、VoiceOver、停录后编辑再送入 Obsidian 仍需实机验证。后续进展见 F3 验收对照。

### 2026-11-24 实机录音崩溃修复

两份 macOS 崩溃报告均显示系统音频线程执行输入回调时触发 Swift 主线程隔离断言。改为在非隔离方法中构建可跨线程调用的音频回调。后台队列 PCM 转换及两项转录与草稿回归通过（`build/QA/focused.bruaAo/`），三项原生 smoke 通过（`build/QA/smoke.UUKMw0/`）。已重启修复版，真实麦克风复验待完成。

### 2026-11-24 录音提示与光标插入

录音用波形和停止图标，停录后用原位进度指示。流式预览直接显示文字，正常完成时直接在当前光标处插入。VoiceOver 保留状态播报。31 项定向测试、6 项布局动效测试和 3 项原生 smoke 通过，产物分别在 `build/QA/focused.3gBVLA/`、`build/QA/animation.qnWmaa/` 和 `build/QA/smoke.a2FDxT/`。波形观感、VoiceOver 播报及真实补录待实机复核。

**草稿与预览同时显示。** 在 macOS 窗口注入增量事件，测得短草稿 56 pt、加预览 98 pt、两块文字过长时 280 pt，短最终文本插入后回到 56 pt。两块文字均可滚动，预览跟随最新文字，两个区域均在窗口内且无重叠。定向用例、7 项布局动效测试及 3 项原生 smoke 均通过，产物在 `build/QA/focused.YNUl8H/`、`build/QA/animation.wB5kak/` 和 `build/QA/smoke.FVrTft/`。

**长录音预览复验。** 更严格的末行断言复现了 SwiftUI 滚动在文字换行后偏离底部（`build/QA/animation.Mt1Zxg/`）。预览改用 AppKit 滚动视图，文字排版后再定位末行。草稿与预览同宽，间隔 10 pt，预览首现随 180 ms 窗口过渡淡入。复验验证首次溢出和后续增量均滚到底，气泡实测 56 → 116 → 280 → 56 pt。7 项布局动效测试及 3 项原生 smoke 通过（`build/QA/animation.DOOM8B/`、`build/QA/smoke.zCWNYV/`），真实录音的动效观感仍需复核。

**满高草稿与快速补录。** 回归复现了启动时重复聚焦及布局时重复设置尺寸引起的 AppKit 滚动（`build/QA/focused.IG9elQ/`、`build/QA/focused.KaVGsO/`）。8 项布局动效测试通过，覆盖末行完整可见、已有选区与阅读位置保留、后续预览独立滚动（`build/QA/animation.rv4TrO/`）。火山旧版零 PCM 会话 3 次均返回 `45000002`（`build/QA/F3-stress-before/zero.jsonl`）。修复后同进程连续 32 轮符合预期，语音、零 PCM、短静音及取消各 8 轮，取消后紧接着重录（`build/QA/F3-stress-after/results.txt`）。切换其他听写 App 后的真实麦克风接管仍需实机复核。

完整回归通过 88 项托管 XCTest 和 3 项原生 smoke（`build/QA/full.o2ORvb/`）。

### F3 验收对照

F3 MVP 已完成验收。停录后转录留在本地可编辑草稿里，用户确认后才发送。最新全量回归通过 94 项托管测试和 3 项原生 smoke（`build/QA/full.7pO6SR/`）。以下按[产品验收场景](product-design.md#验收场景)记录覆盖范围。

| 验收项 | 已验证 | 后续回归 |
| --- | --- | --- |
| 1–2. 录音、预览、补录与交付 | 用户实机通过 1–2，Obsidian 已收到内容。自动化覆盖满高滚动、光标插入、最终文本去重、停录不误发及编辑后 Markdown 写入。 | — |
| 3–4. 草稿保护、异常反馈、无障碍 | 用户实机确认麦克风授权、外观和 Reduce Motion 通过。AirPods 从 iPhone 切到 Mac，以及录音中在 MacBook 麦克风与 AirPods 之间双向切换均通过。自动化覆盖取消后迟到结果、失败保留部分文字、缺配置及空结果。注入权限拒绝与设备不可用两类错误，确认提示、保留原草稿及重录通过（`build/QA/focused.TmywJz/`）。VoiceOver 已实机验收，慢收尾与错误播报事件通过定向测试。 | 系统实际拒权、设备不可用的实机回归及完整音频恢复随 F7。 |
| 5. 个人词典、文字替换与 ASR eval | 个人词典和停录后替换已实机通过。用户确认加入 `Maya` 后可以识别，重复录制仍有漏认。合成录音已跑通词典关／开和评分基线。 | F6 完成后用固定音频批量验证词条命中、近音误触发及非词条退化，再定质量门槛和最终输出验收。 |

**VoiceOver 实机反馈。** 用户能听到麦克风按钮名称，未听到录音开始、正在收尾或转录完成，也发现有 VoiceOver 播报进入转录。原实现的反馈合并机制会在同一主队列周期内丢弃较早的语音状态。现将有序录音状态独立发到 Quick Capture 气泡，失败反馈仍保留去重。用不等待队列的开始、停录与 final 验证三条状态都发出，三项无障碍定向测试与三项原生 smoke 通过（`build/QA/focused.xzuzBa/`、`build/QA/smoke.imErP6/`）。修复版已重启，实际播报及耳机下的录音待复验。

复测听到 Recording 和 Transcript ready to edit，仍未听到 Finishing transcription。完成播报改用低优先级，让它排在收尾播报之后，最终文本按原时序插入。事件顺序和优先级定向测试通过（`build/QA/focused.UqirJE/`），收尾播报仍待听验。

实机确认收尾播报能出现，但通常紧贴完成播报。现只在停录一秒后仍等最终结果时播报收尾。视觉进度即时显示，最终文字就绪即插入。定向通过快收尾、慢收尾和停录不误发送（`build/QA/focused.FBoK6u/`）。

用户实机确认无声录音时也会听到 VoiceOver 提示。F3 的 VoiceOver 项验收通过。

**2026-11-26 个人词典 MVP。** 增加选中文字后加入词典和暂停个人词典的开关，读取旧词表并保留预设热词。固定语音 A/B 与近音负例复跑见 [Eval 看板](../../../eval/asr/history.md#本轮近音错例)。全量首次在第 40 轮窗口焦点交接失败（`build/QA/full.3LzACv/`），原样复跑通过 93 项托管测试和 3 项原生 smoke（`build/QA/full.qjTOb8/`）。

**停录后文字替换。** 复用 type4me 的 MIT Snippets 匹配逻辑，规则由用户明确填写。用留存的最终转录复验，`patch pilot → PatchPilot` 能修正词间空格和大小写。负例中原本被 ASR 误认成 `patchpilot` 的 `PatchPal` 仍无法恢复，需在 ASR 词典评估中单列。94 项托管测试和 3 项原生 smoke 通过（`build/QA/full.uCq1XR/`）。

**2026-11-25 自动验收。** 32 轮快速会话符合预期，静音和三种合成噪声均未出字（`build/QA/F3-acceptance/`）。词典回放结果和延迟见 [ASR Eval 看板](../../../eval/asr/eval-dashboard.md#运行记录)。编辑后写入真实 Markdown 文件和无障碍事件的定向结果在 `build/QA/focused.GYks7j/`。

全量回归复现了满高草稿末行偶发裁切（`build/QA/full.yQkd7A/`）。预览布局后的滚动定位和气泡内按钮的焦点处理修复后，满高用例连续通过 12 轮（`build/QA/F3-acceptance/layout-repeat.xcresult`）。最终全量回归通过 90 项托管测试与 3 项原生 smoke（`build/QA/full.PZyHW1/`）。

**音频设备切换。** 旧诊断日志未记录用户遇到的间歇失声，当时其他 App 能录音。录音引擎停止或连续 1.5 秒没有 PCM 帧时，尝试重开一次输入引擎并复用当前转录会话。恢复前再次失败时结束录音并提示检查麦克风，保留已取得的转录片段。收到静音 PCM 属于正常采集。定向测试通过 17 项（`build/QA/focused.09v59Z/`），全量通过 91 项托管测试和 3 项原生 smoke（`build/QA/full.KPqD0t/`）。新版日志在 15:25 记录两次录音引擎停止后尝试自动重开，未见对应的恢复失败日志。用户实机确认录音中从 AirPods 切到 MacBook 麦克风后仍可继续录音。

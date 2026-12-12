# ASR 历史评测与校准

当前 100 条 v2、运行记录和样本入口见 [ASR 评测看板](eval-dashboard.md)。本页保留第一轮公开矩阵、真人筛选、v1 全量、词典 A/B 及早期校准的原始口径。

[测试集设计](../../docs/features/streaming-asr/development-design.md#测试集怎么建) · [Ground Truth 标注](../../docs/features/streaming-asr/development-design.md#ground-truth-怎么标) · [计分口径](../../docs/features/streaming-asr/development-design.md#计分口径) · [评测与回归](../../docs/features/streaming-asr/development-design.md#评测执行与回归) · [真人录音稿](datasets/recording-script.md) · [评测脚本](../../scripts/asr-eval.py)

## 历史样本与结果入口

| 想看什么 | 位置 |
| --- | --- |
| 真人筛选、补录和全量的逐字稿 | [真人录音稿](datasets/recording-script.md) · [全量 50 条](datasets/recording-script.md#全量评测真人录音) · [真人补录 20 条](datasets/recording-script.md#真人补录-20-条) |
| 已跑的公开样本和新版候选 | [公开样本来源与候选记录](datasets/public-candidates-50.md) |
| 全量与词典对照结果 | [100 条全量评测](#100-条全量评测--词典关闭) · [词典开关配对](#词典开关配对--19-条真人) · [版本化汇总](runs/) |
| 原始音频、完整逐条输出与错例 | 对应版本的 `eval/asr/local/datasets/` 和 `eval/asr/local/runs/`。30 条公开复筛的逐字稿和六维标签在 `eval/asr/local/datasets/asr-full100-v1/public-shortlist-30.md`。本地目录由 Git 忽略。 |

## 早期校准运行记录

| 日期／评测结果 | Provider | 评测集 | 最终响应 | 无语音误出字 | 关键片段命中（词典关 → 开） |
| --- | --- | --- | ---: | ---: | ---: |
| [11-26 · 固定 TTS 词典复跑](runs/2026-11-26-volc-tts-dictionary-rerun.json) | 火山豆包流式 ASR 2.0 | TTS 校准 v1 · 14 条 | 28/28 | 0/4 | **0/5 → 2/5** |
| [11-26 · 近音误触发](runs/2026-11-26-volc-dictionary-negatives.json) | 火山豆包流式 ASR 2.0 | TTS 近音负例 v1 · 3 条 | 6/6 | — | 实际所说近音词 1/3 → 0/3 |
| [11-25 · TTS 校准](runs/2026-11-25-volc-tts-calibration.json) | 火山豆包流式 ASR 2.0 | TTS 校准 v1 · 14 条 | 28/28 | 0/4 | **0/5 → 2/5** |
| [11-25 · 合成冒烟复跑](runs/2026-11-25-volc-synthetic-smoke-rerun.json) | 火山豆包流式 ASR 2.0 | 合成冒烟 v1 · 5 条 | 10/10 | 0/2 | 5/8 → 6/8 |
| [11-24 · 首轮合成冒烟](runs/2026-11-24-volc-synthetic-smoke.json) | 火山豆包流式 ASR 2.0 | 合成冒烟 v1 · 5 条 | 10/10 | 0/2 | 5/8 → 6/8 |

TTS 校准只切换个人词条，两组预设热词相同。两轮旧冒烟切换样本中的全部热词，标注还包含时间、地点等片段。同一轮 Provider 横评使用相同数据集版本、评分版本和词典条件。F3 保留可复跑基线，正式留出集、质量门槛及 Final Output 评测在 F6 完成后完善。

### F5 接口回归（2026-11-27）

[本次记录](runs/2026-11-27-f5-volc-smoke.json)：统一工厂回放固定 `C-MIX-02`，文本与 11-26 同配置基线一致，首次 partial 1,068 ms，停录到 final 323 ms。Settings 连接检查所用 200 ms 生成静音正常返回空文本，停录到 final 176 ms。仅验证接口兼容与连通，不作为质量横评或时延分位数；Soniox 待配置凭证后用同集比较。

### F5 五家流式速度实测（2026-11-28）

同一条 8.2 秒中英混说合成样本 `C-MIX-02`，每家各跑三次。每次新建 WebSocket，以原速发送 100 ms PCM 分片，关闭词汇提示。火山用回放 CLI，其余四家用原生测试宿主并行回放，两边共用应用 Adapter。首段出字从开始回放计时，包含建立连接时间。五家每轮都在停录前收到非空增量，停录后收到非空最终文本。

| 服务 | 首段出字中位数（ms） | 停录到最终文本中位数（ms） |
| --- | ---: | ---: |
| 北京千问 | 743 | 207 |
| ElevenLabs | 906 | 318 |
| 火山豆包 | 1,112 | 190 |
| Deepgram | 1,373 | 310 |
| OpenAI | 2,143 | 752 |

本地记录位于 `build/QA/f5-asr-speed.OAFevd/summary.json`，同目录保留逐轮结果、测试日志和结果包。该结果描述当前网络、配置和单条样本的延迟。识别质量仍待完整数据集比较。Soniox 本轮跳过。

### F5 五家 ASR 校准横评（2026-11-28）

[计分记录](runs/2026-11-28-f5-provider-calibration.json)覆盖 12 条语音、2 条无语音（数字静音和风扇模拟声）和 3 条近音负例，共 153 次线上回放。五家都使用应用的正式流式 Adapter，原速发送 100 ms 音频帧。支持词汇提示的四家在两种条件下都保留应用预设词，只切换个人词典。北京千问当前接口未接词汇提示，单跑基线。Soniox 跳过。回放约 17.3 分钟，未读取各账号实际账单。

| 服务 | 中文 CER | 英文 WER | 混说错误率 | 首段 P50／P95（ms） | 收尾 P50／P95（ms） |
| --- | ---: | ---: | ---: | ---: | ---: |
| 火山豆包 | 2.34% | 6.02% | 5.26% | 737／1,148 | 214／264 |
| Deepgram | 6.25% | 4.82% | 4.39% | 1,257／3,154 | 251／360 |
| ElevenLabs | 0% | 1.20% | 0.88% | 1,066／1,318 | 314／437 |
| 北京千问 | 0% | 3.61% | 3.51% | 672／983 | 268／431 |
| OpenAI | 0.78% | 1.20% | 1.75% | 1,881／2,902 | 854／924 |

表中为个人词典关闭时的结果。语种错误率各基于 4 条，混说按中文字与英文词一次对齐。首字包含建连，收尾从音频流结束计时。时延统计基于 12 条语音，P95 对应该组最慢的样本。135 条语音评分已逐条与 F3 计分器核对。额外统一简繁后，各组错误率不变。混说词级错误主要落在英文词，例如火山错认 `latency`、Deepgram 漏掉 `reconnect`。大小写和标点已归一化，数字写法与复合词分写按现有计分规则处理。

| 服务 | 校准词条命中（关 → 开） | 近音误触发（关 → 开） | 校准语音的字词错误变化（改善／持平／退化） | 基线实时改写次数／更新次数 |
| --- | ---: | ---: | ---: | ---: |
| 火山豆包 | 0/5 → 2/5 | 0/3 → 2/3 | 2／9／1 | 73/194 |
| Deepgram | 3/5 → 4/5 | 0/3 → 1/3 | 0／11／1 | 17/80 |
| ElevenLabs | 4/5 → 4/5 | 0/3 → 1/3 | 0／11／1 | 128/232 |
| 北京千问 | 3/5 | 0/3 | — | 60/336 |
| OpenAI | 3/5 → 5/5 | 0/3 → 3/3 | 2／10／0 | 0/262 |

153 次均收到 final，135 条有语音结果均有文字，18 次无语音结果均为空。近音表计入错认成目标词典词的结果。基线最接近原词的是 ElevenLabs，3 条近音词都认对，Deepgram 认对两条，火山与千问各一条，OpenAI 无命中。OpenAI 开词典后将 `Mia`、`林月明`、`PatchPal` 分别改成 `Maya`、`林月宁`、`PatchPilot`。实时改写只数停录前更新动到已经显示的字符，增量频率和文本协议不同；OpenAI Adapter 在本轮收到的是追加型增量。

本轮 ElevenLabs 关闭个人词典时准确率最佳，北京千问首段最快，火山收尾最快。ElevenLabs 改写较频繁，OpenAI 开词典有过度提示风险。保留火山为对照，优先用真人语料复核 ElevenLabs 与北京千问，再确定发布范围。合成样本中，混说来自有限系统声音，真人自然口述、长段、背景人声及最终编辑耗时仍待验收。

**公开费率快照**（2026-11-28，单位为每音频小时）。火山 2.0 后付费 ¥1，30 小时包折算约 ¥0.93。北京千问 ¥1.188。ElevenLabs US$0.22，启用 Keyterm 加 US$0.05。Deepgram Nova-3 Multilingual 按量促销价约 US$0.348，Keyterm 加 US$0.078。OpenAI US$1.02。Deepgram 和 ElevenLabs 当前实现的预设词也通过 Keyterm 发送，因此关闭个人词典时仍可能产生该项费用。 [火山](https://docs.volcengine.com/docs/doubao-voice/billing-instructions?lang=zh) · [百炼](https://help.aliyun.com/zh/model-studio/model-pricing#千问asr-realtime) · [ElevenLabs](https://elevenlabs.io/pricing/api) · [Deepgram](https://deepgram.com/pricing) · [OpenAI](https://developers.openai.com/api/docs/models/gpt-live-transcribe)

原始转录、评分明细和 `.xcresult` 位于 `build/QA/f5-asr-eval.XS9VZR/`。首次构建因临时评测代码缺少 `try` 未启动，证据见 `build-failure.log`，修正后托管评测通过。固定评测计划仍以真人留出集为发布判断依据。

### 最新 TTS 校准结果

| 指标 | 词典关 | 词典开 |
| --- | ---: | ---: |
| 中文 CER（4 条） | 2.34% | 1.56% |
| 英文 WER（4 条） | 6.02% | 6.02% |
| 混说合并字词错误率（4 条） | 5.26% | 5.26% |
| 个人词条精确命中（5 处） | 0/5 | 2/5 |
| 首段出字 P50／P95（ms） | 747／1,206 | 775／1,225 |
| 停录到最终文本 P50／P95（ms） | 210／293 | 187／1,288 |

开启后认对「林月宁」「橘子巷」。`Maya` 仍未命中，关闭时为 `my ear`，开启时为 `my year`。建议正式评测并列记录**严格拼写**与**经人工批准的等价写法**，例如是否接受 `patch pilot` 作为 `PatchPilot`。当前的 2/5 保留为严格拼写基线。

按逐条字词编辑数对照 12 条语音，**2 条改善、9 条持平、1 条退化**。退化样本 `C-MIX-04` 从 `patch` 变成 `patch pilot`，与参考 `PatchPilot` 的编辑数由 1 升到 2。混说的另一条改善刚好抵消这次退化，汇总错误率持平。后续按[切片规则](../../docs/features/streaming-asr/development-design.md#覆盖维度与切片)同时列收益、退化和近音误触发。

延迟来自 Provider 原速回放，两组各 12 条语音。P95 在这个样本量下反映最慢的一条，留作排查线索。

### 本轮近音错例

词表里有 `Maya`、`林月宁` 和 `PatchPilot`。三段录音说的是近音词，开词典后误触发 **2/3**，关词典时 **0/3**。

| 实际说出 | 词典关 | 词典开 |
| --- | --- | --- |
| 林月明 | 林月明 | 林月宁 |
| PatchPal 的 issue | patch 的 issue | patchpilot，且漏掉 issue |
| Mia | me a | me a |

这三条适合做针对性回归。整体误触发率仍需真人样本和更广的上下文评估。

## 2026-12-05 · v3 真人筛选实测

火山豆包、ElevenLabs、Gemini 和充值后重跑的北京千问均尝试了同一组 20 条音频。北京千问的首次回放在会话准备阶段返回 `Arrearage`，保留在首轮结果。Soniox 和 AssemblyAI 于 12 月 6 日使用同一套录音与参考稿补跑。仅对获得最终转录的样本计准确率，失败单列。[首轮聚合结果](runs/2026-12-05-screening-v3-baseline.json) · [北京千问重跑结果](runs/2026-12-05-screening-v3-qwen-retry.json) · [新加坡千问补跑结果](runs/2026-12-06-screening-v3-qwen-singapore.json) · [AssemblyAI 和 Soniox 补跑](runs/2026-12-06-screening-v3-assemblyai-soniox.json)

| 实时模型 | 定稿 | 中文 CER | 英文 WER | 混说错误率 | 首段 P50／P95（ms） | 收尾 P50／P95（ms） | 20 条估算费用 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| ElevenLabs Scribe v3 Live | 20/20 | 4.85% | 8.96% | 9.68% | 2274／3456 | 330／386 | 约 US$0.0153 |
| 火山豆包流式 2.0 | 20/20 | 6.80% | 11.94% | 12.90% | 2349／3372 | 142／229 | 约 ¥0.0694 |
| Gemini 3.5 Transcribe Live | 19/20 | 5.58% | 2.24% | 10.97% | 2539／3543 | 379／808 | 约 US$0.0375 |
| 北京千问 Qwen3 ASR Flash | 20/20 | 2.67% | 7.46% | 5.81% | 1722／2476 | 249／348 | 约 ¥0.0824 |
| 新加坡千问 Qwen3 ASR Flash | 20/20 | 2.67% | 7.46% | 5.81% | 1709／2500 | 239／481 | 约 ¥0.1649 |
| Soniox v6 | 20/20 | 3.88% | 6.72% | 6.45% | 3698／4653 | 280／314 | 约 US$0.0083 |
| AssemblyAI STT 3.7 Realtime | 20/20 | 3.16% | 3.73% | 5.81% | 3972／41971 | 281／376 | 约 US$0.0223 |

固定同一版 16 kHz PCM，总长 249.78 秒。每条新建连接，原速回放，个人词典关闭且无预设热词。以录音者确认照念的固定稿为暂定参考，中文、英文和混说各 6 条，另有 2 条无目标语音。统一简体、大小写和标点，数字的文字与阿拉伯数字形式暂按字词差异计入。该分数表示逐字错误率，关键事实另做人工复核。六维切片的样本数和错误率见聚合 JSON。

首段从本地回放开始计时，包含建连、音频开头留白；只统计有语音的条目在停录前收到的非空增量。收尾从本地回放结束开始计时，到收到最终定稿信号结束。两列分别按有读数的语音样本计 P50 和最近秩 P95，未包含 App UI 渲染。费用按公开费率折算。AssemblyAI 按服务端返回的会话时长计估，Soniox 按每音频小时的参考价估计，Gemini 按官方混合 token 估算，金额仅覆盖表中同一批 20 条的估算，试跑及实际账单另计。[火山计费](https://docs.volcengine.com/docs/doubao-voice/billing-instructions?lang=zh) · [ElevenLabs 费率](https://elevenlabs.io/docs/changelog/2026/11/17) · [Gemini 费率](https://ai.google.dev/gemini-api/docs/pricing/) · [千问两区费率](https://help.aliyun.com/en/model-studio/qwen3-asr-flash-realtime) · [AssemblyAI 费率](https://www.assemblyai.com/blog/which-assemblyai-stt-3-7-model) · [Soniox 费率](https://soniox.com/pricing)

环境声 S-NS-01 在火山和 ElevenLabs 定稿为空，Gemini 未在回放期限内给出定稿。有背景人声的 S-NS-02 在 ElevenLabs 和 Gemini 返回文字，火山定稿为空。结果只描述这两条录音。Gemini 首次试跑已收到 `inputTranscription`，回放脚本等待了该调用未发出的 `turnComplete`。识别 `generationComplete` 后重新跑完整组。千问请求失败和 Gemini 初次试跑的逐条证据留在 `local/runs/2026-12-05-screening-v3-baseline/`，同目录保存原始回放、切片计分细节及回放参数。逐字参考的听音复核、完整留出集和真实 App 延迟仍待验证。

北京千问重跑的无目标语音有 2/2 条定稿，非空结果为 S-NS-02。千问为充值后的单独复跑，使用同样的输入和计分口径。逐条转录与切片得分留在 `local/runs/2026-12-05-screening-v3-qwen-retry/`。

Soniox 以收到 `finished` 作为收尾。AssemblyAI 以最后一个最终 `Turn` 作为收尾，并用 `Termination` 确认全量结果。若最后一个最终 `Turn` 在停录前已经到达，收尾记为 0 ms。Soniox v6 的无目标语音样本 2/2 条定稿，非空结果为 S-NS-02。AssemblyAI STT 3.7 Realtime 的无目标语音样本 2/2 条定稿，非空结果为 S-NS-02。AssemblyAI STT 3.7 Realtime 首次回放有 2 条失败，单条重试恢复 2 条。逐条回放与切片细节留在 `local/runs/2026-12-06-screening-v3-assemblyai-soniox/`。

在新加坡千问补跑前，北京千问的中文 CER 最低，混说错误率与 AssemblyAI 并列最低，首段中位数也最快。Gemini 的英文 WER 最低，豆包收尾中位数最快。AssemblyAI 有 3/18 条语音在停录前未出现非空预览，长录音 S-LONG-01 首段约 42 秒抬高了 P95。Soniox 的 18 条语音均有停录前预览，估算费用 US$0.0083。

### 千问北京与新加坡对照

新加坡于 12 月 6 日补跑，复用北京 12 月 5 日的 20 条 PCM、固定稿、100 ms 帧和 VAD 设置。两区均使用各自的共享域名，两轮分时执行。18 条两边均定稿的语音中，按计分规则归一化后有 18 条文本一致。新加坡无目标语音 2/2 条定稿，非空结果为 S-NS-02。这次结果可用于筛查明显差异。网络与服务负载随时段变化，仍需同一时段交错回放和目标网络验证。逐条输出留在 `local/runs/2026-12-06-screening-v3-qwen-singapore/`。

### 六模型加权排名与下一轮名单

**复跑后下一轮保留 Qwen、Soniox、ElevenLabs。** Qwen 是暂定 primary，Soniox 用于比较稳定性和成本。以下分数保留首轮横评的计算口径，第三席按预先约定的实时预览要求决定。千问按一个模型计，主表使用北京基线。换成新加坡成绩仍排名第一，为 83.4 分。

| 排名 | 模型 | 识别 / 50 | 实时体验 / 30 | 可靠性 / 15 | 费用 / 5 | 总分 / 100 | 下一轮 |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | Qwen3 ASR Flash Realtime（北京） | 40.8 | 28.6 | 12.5 | 4.4 | **86.3** | 保留 · 暂定 primary |
| 2 | Soniox v6 | 37.9 | 19.8 | 12.5 | 5.0 | **75.2** | 保留 |
| 3 | AssemblyAI STT 3.7 Realtime | 44.0 | 13.1 | 11.5 | 2.9 | **71.5** | 暂缓 · 预览问题复现 |
| 4 | ElevenLabs Scribe v3 Live | 27.4 | 25.1 | 12.5 | 4.0 | **69.0** | 保留 · 递补第三席 |
| 5 | Gemini 3.5 Transcribe Live | 31.2 | 20.9 | 9.5 | 0.6 | **62.2** | 英文专项 · 不进全量 |
| 6 | 火山豆包流式 2.0 | 13.9 | 26.2 | 15.0 | 4.7 | **59.8** | BYOK 免费试用 · 暂不扩量 |

- **英文优先场景 · Gemini。** 在本轮 6 条纯英文样本中，WER 为 2.24%，六家最低。作为英文为主用户的首选候选，留待独立英文集复核。当前下一轮全量名单仍为 Qwen、Soniox、ElevenLabs。
- **低成本试用 · 火山豆包 2.0。** 有火山账号并符合试用条件的 BYOK 用户，可以把它作为免费试用选项。开关二遍的补测已完成，当前无需扩量。若后续要正式推荐这个试用路径，再验证额度开通及同一批代表性样本上的听写体验。 [官方试用额度](https://docs.volcengine.com/docs/doubao-voice/billing-overview?lang=zh)

权重和阈值是本轮提出的 Pomelo 选型标准。低值更佳的指标按下表从满分线到零分线线性插值，超出区间截断。先按未四舍五入的分数求和，再保留一位小数。

| 分项 | 权重 | 满分 | 零分 |
| --- | ---: | ---: | ---: |
| 中文 CER | 15 | ≤2% | ≥9% |
| 英文 WER | 15 | ≤2% | ≥15% |
| 中英混说错误率 | 20 | ≤5% | ≥16% |
| 首段延迟 P50 | 8 | ≤1.5 秒 | ≥4.5 秒 |
| 首段延迟 P95 | 8 | ≤2.5 秒 | ≥7 秒 |
| 收尾延迟 P95 | 6 | ≤250 ms | ≥1,000 ms |
| 停录前预览覆盖 | 8 | 8 × 有预览的语音条数 / 18 | — |
| 首跑定稿率 | 10 | 10 × 首次定稿条数 / 20 | — |
| 无目标语音正确留空 | 5 | 5 × 成功定稿且为空的条数 / 2 | — |
| 估算费用 | 5 | ≤US$0.12／小时 | ≥US$0.60／小时 |

费用用整组估算费用除以音频总时长，人民币按 US$1 ≈ ¥6.67 换算。首跑定稿率计入 AssemblyAI 的两次会话未开始和 Gemini 的一次定稿超时。北京千问按账户充值后首轮完整回放计分，欠费保留在原始运行记录中。无目标语音只有两条，留空分数仅作初筛。若从识别挪 5 分到实时体验，ElevenLabs 会以 70.4 分超过 AssemblyAI 的 69.3 分。 [汇率参考](https://wise.com/us/currency-converter/usd-to-cny-rate/history/04-12-2026)

**AssemblyAI 的主要风险是停录前的预览，影响较高，发生率还不确定。** 只有 15/18 条语音在停录前出字，最近秩 P95 取第 15 条，等于最长的 41.97 秒。去掉这条，仍有一条混说到 10.41 秒才出字，另有 3 条停录前无字。按本轮 7 秒评分线，共 5/18 条在停录前未出字或首段超过 7 秒。同一条长录音，Qwen 约 1.69 秒、Soniox 约 3.25 秒出字。AssemblyAI 收尾 P95 为 376 ms，两次会话未开始也都重试恢复。现有结果无法定位是模型分段、会话行为还是其他原因。

本轮预先约定，若超过 7 秒或无预览在长口述、慢混说或三条无预览样本上复现，第三席换 ElevenLabs。两轮结果见下节。

### 火山二遍识别与 AssemblyAI 复跑

复用 v3 的 20 条录音、参考稿及计分方法。火山仅切换 `enable_nonstream`，其余配置保持首次回放设置。AssemblyAI 用同一标准版和回放参数重新执行，复跑结果保留首次尝试。 [聚合结果](runs/2026-12-06-screening-v3-volc-second-pass-assemblyai-retest.json)

| 配置 | 首次定稿 | 中文 CER | 英文 WER | 混说错误率 | 首段 P50／P95（ms） | 收尾 P50／P95（ms） | 预览覆盖 | 20 条估算费用 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 火山 2.0 · 二遍关闭 | 20/20 | 6.80% | 11.94% | 12.90% | 2349／3372 | 142／229 | 18/18 | ¥0.0694 |
| 火山 2.0 · 二遍开启 | 20/20 | 5.83% | 7.46% | 12.26% | 2659／4711 | 695／3694 | 18/18 | ¥0.0694 |
| AssemblyAI 3.7 标准版 · 首轮及重试 | 18/20 | 3.16% | 3.73% | 5.81% | 3972／41971 | 281／376 | 15/18 | US$0.0223 |
| AssemblyAI 3.7 标准版 · 复跑 | 20/20 | 3.16% | 3.73% | 5.81% | 4422／42298 | 346／476 | 15/18 | US$0.0225 |

AssemblyAI 首轮的准确率与延迟含两条重试结果。首轮 5/18 条停录前无预览或首段超过 7 秒，复跑为 5/18 条。两轮都出现该现象的样本有 5 条。逐条证据留在 `local/runs/2026-12-06-screening-v3-volc-second-pass-assemblyai-retest/`。

**复跑结论。** AssemblyAI 五条预览问题全部复现，且长录音两次约 42 秒才出字。首跑定稿由 18/20 提升到 20/20，支持将会话失败与预览长尾分开处理。火山开二遍后英文 WER 改善 4.48 个百分点，中文改善 0.97 个百分点，混说改善 0.64 个百分点。收尾 P50／P95 升到 695／3694 ms，背景人声样本也从空变为非空。按同一权重，火山开二遍为 56.5 分，关二遍为 59.8 分。

### 候选补证 · 六条实时小测

使用同一份 v3 PCM，中文、英文和混说各两条。三家既有配置从对应原始回放中抽取同条对照。首段和收尾沿用近似口径；服务接口的定稿事件各自不同，P95 在这组小样本约等于最慢值。样本合计 52.53 秒。 [聚合结果](runs/2026-12-06-screening-v3-challenger-six.json)

| 模型 | 定稿 | 中文 CER | 英文 WER | 混说错误率 | 首段 P50／P95（ms） | 收尾 P50／P95（ms） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 北京千问 | 6/6 | 0.00% | 6.67% | 16.22% | 1998／2476 | 254／323 |
| Soniox v6 | 6/6 | 16.67% | 3.33% | 18.92% | 4160／4653 | 288／306 |
| ElevenLabs Scribe v3 Live | 6/6 | 13.33% | 3.33% | 27.03% | 2708／3456 | 339／386 |
| Speechmatics Melia 1 | 6/6 | 3.33% | 0.00% | 37.84% | 5728／8870 | 500／757 |
| 腾讯混元 Hy-ASR 3.0 | 6/6 | 13.33% | 0.00% | 24.32% | 3563／4362 | 480／18130 |

腾讯 Hy-ASR 首次握手返回 4002；更新 AppID 后通过，完成 6/6 条定稿。普通话 S-ZH-03 停录到定稿用了 18.13 秒，其余五条为 197–664 ms。Mistral 实时握手返回 HTTP 402（2314，组织未配置 API 预算），未接收本组录音。Speechmatics 首次有 1 条被并发配额拦截，冷却后单条重试成功。逐条转录留在 `local/runs/2026-12-06-screening-v3-challenger-six/`。

**补测决定。** Mistral 本轮暂缓。Hy-ASR 已验证可接入，保留为中文方言或腾讯云场景的候选，本轮不扩到 20 条。在这组 6 条中，它的中文 CER 和混说错误率均高于北京千问。若后续要验证方言优势或考虑正式接入，先单独复测 S-ZH-03 的收尾，并用有目标方言的录音补证。下一轮全量名单保持 Qwen、Soniox、ElevenLabs。

## 数据集

| 版本 | 内容 | 样本清单 | 本地音频 |
| --- | --- | --- | --- |
| `f3-tts-calibration-v1` | 12 条合成语音，另有静音及模拟风扇声 | [Manifest](datasets/f3-tts-calibration-v1/manifest.json) · [PCM 校验](datasets/f3-tts-calibration-v1/pcm.sha256) | `local/datasets/f3-tts-calibration-v1/` |
| `f3-tts-dictionary-negatives-v1` | 3 条合成近音负例 | [Manifest](datasets/f3-tts-dictionary-negatives-v1/manifest.json) · [PCM 校验](datasets/f3-tts-dictionary-negatives-v1/pcm.sha256) | `local/datasets/f3-tts-dictionary-negatives-v1/` |
| `f3-synthetic-smoke-v1` | 4 条合成语音及 1 条静音 | [Manifest](datasets/f3-synthetic-smoke-v1/manifest.json) · [PCM 校验](datasets/f3-synthetic-smoke-v1/pcm.sha256) | `local/datasets/f3-synthetic-smoke-v1/` |
| 真人筛选 | 20 条，覆盖四类 Capture 场景、双向混说、长段、词典负例和无目标语音。v3 已录齐 20 条，逐字参考待核对 | [场景与逐条录音稿](datasets/recording-script.md#第二轮真人筛选集) | `local/datasets/asr-screening-v3/` |
| 时序配对补录 | 三条立即停录、一条长停顿。4 条 WAV 已收齐，配对结果单列比较 | [四条时序录音稿](datasets/recording-script.md#时序补录) | `local/datasets/asr-temporal-v1/` |
| 真人校准／验收 | 录音待收集，校准和验收用不同录音 | [F3 的 42 条录音稿](datasets/recording-script.md#f3-录音稿) | 收集后按版本放入 `local/datasets/` |
| 切片补充 | 8 条稿件，优先覆盖语码转换、近音词和时序边缘，待录音 | [切片补充稿](datasets/recording-script.md#切片补充稿) | 收集后单独登记版本 |

### v1 全量评测集 · 100 条

本轮全量跑 Qwen、Soniox、ElevenLabs。使用 **50 条新录单人音频与 50 条公开真人音频**，无需合成音频。原来的 20 条及 4 条时序配对保留作回归和诊断。单人录制优先覆盖实际 Capture 场景，公开集引入其他说话人及自然混说。两个来源的分数单独报告。

| 来源 | 中文 | 英文 | 混说 | 无目标语音 | 合计 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pomelo 真人稿，同一说话人 | 16 | 13 | 17 | 4 | 50 |
| FLEURS test | 17 | 16 | 0 | 0 | 33 |
| ASCEND test | 0 | 0 | 17 | 0 | 17 |
| **合计** | **33** | **29** | **34** | **4** | **100** |

50 条公开样本已收齐，合计约 396 秒，16 kHz 单声道 PCM 的校验值已生成。FLEURS 中文和英文来自公开 test，ASCEND 混说样本来自 test 的四个对话会话。公开来源、版本、原样本编号、参考稿及许可证随本地 manifest 保存。 [FLEURS](https://huggingface.co/datasets/google/fleurs) · [ASCEND](https://huggingface.co/datasets/CAiRE/ASCEND)

真人稿和录音器已就绪。录音器用 `scripts/asr-recorder full` 生成，自动续录并保存到 `local/datasets/asr-full100-v1/speaker-01/`。录制按[50 条逐字稿](datasets/recording-script.md#全量评测真人录音)执行。六维标签在录音计划内，含计划中的声学与时序条件，收齐后再据实际录法确认。参考稿默认使用录音稿，实际念法有偏差的条目单独写入 `reference-corrections.json`。完全同音的名字用于诊断词典偏置，避免把音频无法区分的拼写当作识别硬门槛。50 条已录齐，100 条 PCM 与参考稿已合并并校验。

专名加量后，人名标签覆盖 9 条、产品名标签覆盖 8 条。50 条真人评测用固定词典关闭基线。词典子集包含 8 条目标词、3 条近音负例、3 条无关词对照，对实际支持原生词汇提示的模型用同一音频做开关配对。记录专名严格命中、常见等价拼写、近音误触发及普通内容退化。

**词典与声学执行。** 这轮 100 条共同用关闭词典的基线，词典 A/B 留到选型后。人名和产品名记录在 Lexical，词表命中、近音和无关词对照记录在同条样本的 Contextual。三语声学母本 H-ZH-08、H-EN-08、H-MIX-03 可在安静环境录。原版进入 100 条，后续将同一录音和公开环境声做配对诊断，另报加噪前后退化。无目标环境声和有目标语音叠加背景分别记分。 已准备 DEMAND 办公室、厨房、餐厅三段公开现场录音和 3 条无目标语音诊断。真人录齐后，用办公室与餐厅背景分别叠加三个语种的安静母本，生成 6 条可配对诊断。使用真实录音，派生音频不计入主集 100 条。 [DEMAND 数据与许可](https://zenodo.org/records/1227121)

### 接入决定

千问 Qwen3 ASR Flash Realtime 为主模型，北京为 App 默认，新加坡为国际入口。ElevenLabs Scribe v3 Live 与 Soniox v6 放入推荐备选。100 条全量分数对应千问新加坡，北京的产品默认地位与单独的地区验证记录见 [开发设计](../../docs/features/streaming-asr/development-design.md#当前-asr-接入决策)。四个入口均通过 App adapter 的真实 WebSocket 静音探测。

### 100 条全量评测 · 词典关闭

这是 12 月 7 日的 v1 结果，公开语料为 FLEURS 和 ASCEND。当前 v2 使用另一批公开语料。 [当前结果](eval-dashboard.md#最新结果--100-条全量-v2)

三个主候选均按原速回放同一批 100 条。每家最多同时维护两条 WebSocket，每条新建连接，关闭词典及预设热词。用原录音及固定稿计分，英文按词、中文按字，混说合并汉字与英文词。迟迟无预览和无定稿均单列。参考稿使用你照念的固定稿与公开集原参考，真人本轮未逐条人工听核。加权分沿用筛选轮的权重和阈值，以新录的 50 条为主。公开集作为跨语料对照。 [聚合 JSON](runs/2026-12-07-asr-full100-dictionary-off.json)

| 排名 | 模型 | 真人加权总分 | 100 条估算费用 | 最慢收尾样本 |
| ---: | --- | ---: | ---: | --- |
| 1 | Qwen 新加坡 | 86.3 | ¥0.6636 | H-MIX-02，1467 ms |
| 2 | ElevenLabs Scribe v3 Live | 73.0 | US$0.0614 | H-ZH-02，1841 ms |
| 3 | Soniox v6 | 67.7 | US$0.0335 | P-ZH-05，1608 ms |

**新录真人 50 条**

| 模型 | 定稿 | 中文 CER | 英文 WER | 混说错误率 | 预览覆盖 | 首段 P50／P95（ms） | 收尾 P50／P95（ms） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Qwen 新加坡 | 50/50 | 1.61% | 2.83% | 7.86% | 46/46 | 1666／2570 | 138／817 |
| ElevenLabs Scribe v3 Live | 50/50 | 4.98% | 7.08% | 7.27% | 46/46 | 2564／3190 | 358／936 |
| Soniox v6 | 50/50 | 6.11% | 7.37% | 6.48% | 45/46 | 3909／5411 | 334／604 |

**公开真人 50 条**

| 模型 | 定稿 | 中文 CER | 英文 WER | 混说错误率 | 预览覆盖 | 首段 P50／P95（ms） | 收尾 P50／P95（ms） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Qwen 新加坡 | 50/50 | 4.49% | 7.88% | 15.86% | 50/50 | 1118／3863 | 205／1112 |
| ElevenLabs Scribe v3 Live | 50/50 | 5.66% | 6.51% | 19.38% | 50/50 | 1627／4234 | 346／477 |
| Soniox v6 | 50/50 | 5.27% | 4.45% | 18.50% | 50/50 | 3155／5490 | 333／609 |

**合并 100 条**

| 模型 | 定稿 | 中文 CER | 英文 WER | 混说错误率 | 预览覆盖 | 首段 P50／P95（ms） | 收尾 P50／P95（ms） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Qwen 新加坡 | 100/100 | 2.91% | 5.12% | 10.33% | 96/96 | 1407／3559 | 163／1112 |
| ElevenLabs Scribe v3 Live | 100/100 | 5.29% | 6.82% | 11.01% | 96/96 | 1899／3970 | 352／894 |
| Soniox v6 | 100/100 | 5.73% | 6.05% | 10.19% | 95/96 | 3638／5490 | 333／609 |

三条指定长停顿经波形估计约 5.5–6.4 秒。三家在三条样本中均保留了停顿后的语音，仍有个别词误识别。在八条计划立即停录样本中，七条的片尾静音估计不超过 250 ms。词典 A/B 见下方。加噪配对留待单独运行。

- **Qwen 新加坡**，首次无定稿 0 条，空语音转录 0 条，无目标语音误出字 0/4。
- **ElevenLabs Scribe v3 Live**，首次无定稿 0 条，空语音转录 0 条，无目标语音误出字 0/4。
- **Soniox v6**，首次无定稿 0 条，空语音转录 0 条，无目标语音误出字 0/4。

[v1 逐条结果（本地）](local/runs/2026-12-07-asr-full100-dictionary-off/private-summary.json)。

### v2 来源运行 · 新录 20 条与新版公开 30 条

2026-12-09，非商业评测。三家使用同一批 50 条录音，按原速流式回放，每家最多两路并行，每条新建连接。真人使用已审稿的逐字稿，公开集沿用源参考稿。CS-Dialogue 的 FIL／SPK 是语料标记，计分时移除。人工逐字听核尚未执行。使用简体中文、大小写和标点归一后计算字符／词错误率，数字写法差异计入错误。首屏统计停录前第一条非空预览，收尾统计停录到定稿。真人与公开结果各自计分。

**20 条新录真人**，简体中文与中英混说各 10 条。

| 模型 | 定稿 | 中文 CER | 混合错误率 | 首屏 P50／P95（ms） | 收尾 P50／P95（ms） |
| --- | --- | --- | --- | --- | --- |
| 千问新加坡 | 20/20 | 2.60% | 3.00% | 1194／1992 | 233／454 |
| Soniox v6 | 20/20 | 5.19% | 5.11% | 3506／4611 | 488／544 |
| ElevenLabs Scribe v3 Live | 20/20 | 5.19% | 4.94% | 1882／2877 | 327／374 |

**30 条公开候选**，中文 14 条、英文 10 条、混说 6 条。包含 AliMeeting 7 条、SpeechIO 8 条、Hey Lemon 3 条、VoiceArena 7 条和 CS-Dialogue 5 条。VoiceArena 使用 CC BY-NC 4.0，CS-Dialogue 使用 CC BY-NC-SA 4.0。 [AliMeeting](https://openslr.org/119/) · [SpeechIO](https://huggingface.co/datasets/yuekai/speechio_test) · [Hey Lemon](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr) · [VoiceArena](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset) · [CS-Dialogue](https://huggingface.co/datasets/BAAI/CS-Dialogue)

| 模型 | 定稿 | 中文 CER | 英文 WER | 混合错误率 | 首屏 P50／P95（ms） | 收尾 P50／P95（ms） |
| --- | --- | --- | --- | --- | --- | --- |
| 千问新加坡 | 30/30 | 2.27% | 2.72% | 13.13% | 670／1576 | 236／632 |
| Soniox v6 | 30/30 | 6.80% | 7.48% | 13.64% | 2983／4175 | 466／838 |
| ElevenLabs Scribe v3 Live | 30/30 | 4.96% | 6.80% | 9.60% | 948／2042 | 335／539 |

**3 条长语音**的逐条错误率与收尾时间。

| 样本 | 实录（秒） | 千问新加坡 | Soniox v6 | ElevenLabs Scribe v3 Live |
| --- | ---: | ---: | ---: | ---: |
| R-ZH-06 | 49.7 | 1.84%／179 ms | 0.92%／508 ms | 1.84%／310 ms |
| R-MIX-02 | 55.3 | 2.91%／112 ms | 2.33%／577 ms | 5.23%／352 ms |
| R-MIX-09 | 47.0 | 3.05%／126 ms | 6.11%／488 ms | 3.05%／301 ms |

每家回放音频共 679.9 秒，按公开费率估算为千问新加坡 CNY 0.4487、Soniox v6 USD 0.0227、ElevenLabs Scribe v3 Live USD 0.0416。 [千问新加坡费率](https://help.aliyun.com/en/model-studio/qwen3-asr-flash-realtime) · [Soniox 费率](https://soniox.com/pricing) · [ElevenLabs 费率](https://elevenlabs.io/docs/changelog/2026/11/17)

[六维切片汇总（本地）](local/runs/2026-12-09-asr-supplemental/summary.json) · [逐条转录（本地）](local/runs/2026-12-09-asr-supplemental/scored-transcripts.json)。

### 词典开关配对 · 19 条真人

取自同一套 100 条中的 8 条目标词正例、3 条近音负例、5 条未入词表专名及 3 条普通对照。三家都用相同的 8 个目标词，开启时每条都传完整词表。关与开都在本轮原速重新回放，按样本交替顺序，每条新建连接，每家最多两条并发。Qwen 用 `corpus.text`，ElevenLabs 用 `keyterms`，Soniox 用 `context.terms`。

**准确率**

| 模型 | 成功配对 | 目标词命中 / 8 | 近音原词命中 / 3 | 被词表近音词误带 / 3 | 未入表专名命中 / 5 | 普通对照编辑错误数 | 中文 CER | 英文 WER | 混说错误率 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Qwen 新加坡 | 19/19 | 1 → 5 | 1 → 1 | 1 → 1 | 2 → 1 | 1 → 1 | 3.90% → 3.90% | 4.85% → 6.80% | 7.10% → 5.92% |
| ElevenLabs Scribe v3 Live | 19/19 | 2 → 7 | 1 → 1 | 0 → 2 | 0 → 1 | 11 → 12 | 15.58% → 14.29% | 14.56% → 14.56% | 9.17% → 6.21% |
| Soniox v6 | 19/19 | 3 → 8 | 1 → 0 | 0 → 3 | 3 → 3 | 12 → 14 | 14.94% → 14.29% | 13.59% → 13.59% | 7.69% → 5.03% |

**延迟与费用**

| 模型 | 停录前预览 | 首段 P50／P95（ms） | 收尾 P50／P95（ms） | 250.09 秒估算（USD） |
| --- | ---: | ---: | ---: | ---: |
| Qwen 新加坡 | 19 → 19 | 1543／2495 → 1468／2279 | 76／378 → 113／272 | $0.02251 → $0.02251 |
| ElevenLabs Scribe v3 Live | 19 → 19 | 2301／3237 → 2215／3347 | 318／866 → 326／445 | $0.01528 → $0.01876 |
| Soniox v6 | 19 → 18 | 3817／5332 → 4106／5449 | 290／326 → 332／863 | $0.00834 → $0.00834 + 词表 token |

数字顺序为关闭 → 开启。专名命中要求简繁转换后连续匹配，英文忽略大小写。首段延迟采用两组都有停录前预览的同一批样本，收尾采用成功配对。P95 使用最近秩，19 条时等于样本最大值。费用为公开费率估算。Soniox 另按每百万输入文字 token US$4 计费，本次响应没有返回词表计费 token 数。参考稿沿用录音稿，仍为单说话人回放。

- **Qwen 新加坡** 多命中 4 个目标词，近音误写 1/3 在关和开都出现（H-ZH-06）。英文总错误增加 2 次编辑，涉及 H-EN-04、H-EN-05、H-EN-06。
- **ElevenLabs** 多命中 5 个目标词，新增两条近音误写（H-ZH-06、H-MIX-06）。
- **Soniox** 命中全部 8 个目标词，三个近音负例都被写成对应的词表词（H-ZH-06、H-EN-06、H-MIX-06）。开启时少一条停录前预览。

[聚合 JSON](runs/2026-12-07-asr-dictionary-paired.json) · [千问计费](https://www.alibabacloud.com/help/en/model-studio/qwen3-asr-flash-realtime) · [ElevenLabs 计费](https://elevenlabs.io/pricing/api) · [Soniox 计费](https://soniox.com/pricing)

逐条结果留在 `local/runs/2026-12-07-asr-dictionary-paired/`。

### v2 音频收集检查

2026-12-05 核对 `speaker-01`。20 条 WAV 均可完整读取，合计约 199 秒。两条原定长口述 `S-LONG-01` 与 `S-LONG-02` 的文件分别为 11.8 秒和 17.9 秒，可用作自由口述。v3 用一条约 60–90 秒的固定稿替换 S-LONG-01。S-LONG-02 已照念英文全文，计入短英语，20 条总数保持不变。

录音者确认已按屏幕文字照念。旧稿标为自由说的 4 条使用读出的全文作为转录底稿。v3 的新长稿包含预写的语气词与改口，逐字核对时也标注实际出现的遗漏、加词和停顿。原始转录按实录保留这些内容。评审时另记关键事实错误，如否定、数字或改口后的决定丢失。当前逐字稿底稿按样本 ID 与 WAV 一起留在本地 `reference-draft.json`。人工核对后再冻结参考。Polish 的清理效果另看最终成稿。

### 时序补录检查

四条 WAV 已收齐。波形检查用 20 ms RMS 窗口估计时序。立即停录看末尾低音量时长，长停顿看两段持续声音间隔。读数用来确认录法及定位待听核的位置。

| 样本 | WAV 时长 | 时序观察 |
| --- | ---: | --- |
| T-STOP-01 | 3.32 秒 | 片尾低音量约 0.00 秒，最后一个词待听核 |
| T-STOP-02 | 2.65 秒 | 片尾低音量约 0.03 秒，最后一个词待听核 |
| T-STOP-03 | 2.55 秒 | 片尾低音量约 0.11 秒，最后一个词待听核 |
| T-PAUSE-01 | 19.48 秒 | 两段持续声音之间约 7.16 秒，登记为长停顿压力样本 |

v3 主集 20 条和时序补录 4 条都已转换到固定 16 kHz 单声道 PCM，保留原始时长与留白。校验值存于各自本地目录的 `pcm.sha256`。逐字稿和立即停录样本的最后一个词仍待听音核对。

### v3 样本标签

20 个 WAV 均可完整读取。新版 S-LONG-01 实录 **62.81 秒**。Linguistic、Lexical 和稿内 Speaking style 标签来自固定稿与录音者说明，和逐字稿一起核对。Temporal 的录音时长直接读自 WAV，包含首尾静音。表里「待听核」是计划条件，确认后才纳入对应的实际切片。Acoustic 以录音者确认的实际条件为准，只有 S-NS-01 和 S-NS-02 带声学标签。S-EN-03 和 S-MIX-06 录音时没有添加计划中的键盘声和风扇声。「—」表示该栏暂无标签。

| 样本 | 时长 | Linguistic 语言 | Lexical 词汇 | Acoustic 声学 | Speaking style 说话方式 | Contextual 上下文 | Temporal 时序 |
| --- | ---: | --- | --- | --- | --- | --- | --- |
| S-ZH-01 | 4.81 s | `mandarin` | `technical_terms` | — | `read_aloud` | — | `short_clip`；待听核 `immediate_stop` |
| S-ZH-02 | 16.09 s | `mandarin` | `quantity`、`uncertainty` | — | `read_aloud` | `dictionary_control` | `standard_clip` |
| S-ZH-03 | 9.54 s | `mandarin` | `person_name`、`date_time`、`quantity`、`negation` | — | `read_aloud` | `dictionary_target` | `standard_clip` |
| S-ZH-04 | 12.61 s | `mandarin` | — | — | `read_aloud` | — | `standard_clip` |
| S-EN-01 | 3.10 s | `english` | `date_time` | — | `read_aloud` | — | `short_clip`；待听核 `immediate_stop` |
| S-EN-02 | 6.68 s | `english` | `person_name`、`date_time`、`negation` | — | `read_aloud` | `dictionary_target` | `standard_clip` |
| S-EN-03 | 14.36 s | `english` | `technical_terms`、`quantity` | — | `read_aloud` | `dictionary_control` | `standard_clip` |
| S-MIX-01 | 3.36 s | `code_switching`、`zh_dominant`、`embedded_english` | `technical_terms` | — | `read_aloud` | — | `short_clip`；待听核 `immediate_stop` |
| S-MIX-02 | 12.18 s | `code_switching`、`zh_dominant`、`embedded_english` | `product_name`、`technical_terms`、`quantity`、`unit`、`negation` | — | `read_aloud` | `dictionary_target` | `standard_clip` |
| S-MIX-03 | 8.54 s | `code_switching`、`en_dominant`、`embedded_chinese` | `person_name` | — | `read_aloud` | `dictionary_target` | `standard_clip` |
| S-MIX-04 | 13.97 s | `code_switching`、`zh_dominant`、`sentence_switch` | `date_time`、`uncertainty` | — | `read_aloud`、`quoted_speech` | — | `standard_clip` |
| S-MIX-05 | 12.92 s | `english` | `technical_terms`、`date_time` | — | `read_aloud` | — | `standard_clip` |
| S-MIX-06 | 9.06 s | `code_switching`、`zh_dominant`、`embedded_english` | `technical_terms`、`quantity`、`unit`、`uncertainty`、`negation` | — | `read_aloud` | — | `standard_clip` |
| S-MIX-07 | 11.96 s | `code_switching`、`zh_dominant`、`embedded_english` | `technical_terms`、`negation` | — | `read_aloud` | — | `standard_clip` |
| S-LONG-01 | 62.81 s | `mandarin` | `quantity`、`unit`、`uncertainty`、`negation` | — | `read_aloud`、`scripted_fillers`、`scripted_self_correction` | — | `long_clip` |
| S-LONG-02 | 17.90 s | `english` | — | — | `read_aloud` | — | `standard_clip` |
| S-NEG-01 | 9.54 s | `mandarin` | `person_name`、`date_time`、`quantity`、`negation`、`confusable_name` | — | `read_aloud` | `dictionary_near_match` | `standard_clip` |
| S-NEG-02 | 5.65 s | `english` | `person_name`、`date_time`、`negation`、`confusable_name` | — | `read_aloud` | `dictionary_near_match` | `standard_clip` |
| S-NS-01 | 4.82 s | `no_target_speech` | — | `room_tone`、`keyboard_noise` | — | — | `short_clip` |
| S-NS-02 | 9.88 s | `no_target_speech` | — | `background_speech` | — | — | `standard_clip` |

**优先看这些切片。** 句内混说与整句切换分别报混说字词错误率、两种语言漏词和术语命中。人名、时间数量、否定分别报关键片段命中。词典目标、近音负例和对照用同样本比较词典开关，分别报改善和误触。短句看句尾与 final；长段看漏段、重复、首字与收尾，用单条坏例定位。纯噪声造字和背景人声拾入分别报告。

报告每个切片的样本数、成功数和失败数。按参考字词数汇总 CER／WER／混说错误率，每条录音在总体中只计一次。当前只有一条长段和一条整句切换，结果按逐条案例解读。数据字段和待审核标签保存在本地 `reference-draft.json`。现有回放脚本的汇总仍按主语种，切片指标将在评分阶段按这些标签生成。

## 存放与复跑

| 路径（相对于本页） | 存放内容 |
| --- | --- |
| `datasets/<dataset-id>/` | 可分享的数据集版本、合成样本清单和固定 PCM 的 SHA-256。真人集只登记可分享的版本和覆盖信息。 |
| `runs/<run-id>.json` | 可分享的每轮摘要，记录 Provider、样本版本、评分版本、词典条件及分组指标。 |
| `local/datasets/<dataset-id>/` | 完整评测包，包括原音、固定 PCM 和回放 manifest。真人录音、授权与逐字稿留在本地。 |
| `local/runs/<run-id>/` | 每轮原始报告、逐条转录和日志。报告文件名为 `report.json`。 |

`local/` 已加入 Git 忽略规则。换机器时，通过获准的方式复制冻结的评测包，用 `pcm.sha256` 核对音频。样本、参考稿或归一化规则有实质变更时建立新版本。每次评测用新运行编号，例如 `2026-11-25-volc-tts-calibration`，保留原始报告，再填写一条摘要和看板记录。[生成及回放命令](../../docs/features/streaming-asr/development-design.md#合成语音回归)

## 2026-12-03 · Capture 层模型初筛

范围是从按下录音到可交给 Polish 的原始定稿。旧清单来自 `feat/voice-polish` 的 `eval/asr/eval-dashboard.md`（提交 `a766b61`），包含五家已测接口、Soniox、八项实时扩展及十余个文件转录配置。按模型版本、输入协议和执行位置去重，同一品牌可有不同结论。初筛矩阵采用公开资料。

### 第一轮筛选矩阵

本轮依据公开模型卡、接口、费率和榜单筛选。短／长口述列给出文档支持的使用方式、限制或厂商定位。macOS 列为根据公开接口推定的接入路径。破折号表示本轮来源没有同型号、同口径数字。点击型号可查看对应资料。

**门槛结果。** 初版有 39 个配置，补列 Zoom 多语实时版后共 **40** 个。实时主线剔除 **22** 个，普通话支持待确认 **1** 个。其余 **17** 个分为 **首批 6 个、替补 3 个、待小样本补证 1 个、暂缓 7 个**。替补在首批出现凭据、接入稳定性或覆盖缺口时补位。同一配置可命中多个原因。Oruk 同时命中普通话与流式门槛。

- **无普通话 · 4 个。** Zoom Scribe Live `en-pro`、Deepgram Flux、Cartesia Ink-2、Oruk Fourier 2B。Zoom 另有含中文的多语 Live ID，榜单 Pro 的成绩不能沿用到该配置。[Zoom 型号表](https://developers.zoom.us/docs/ai-services/scribe/speech-configuration/) · [Flux 语种表](https://developers.deepgram.com/docs/flux/language-prompting) · [Cartesia Ink-2](https://www.cartesia.ai/blog/ink-2) · [Oruk API](https://oruk.ai/docs)
- **无原生录音中增量 · 14 个。** 12 条停录提交配置、Oruk Fourier 2B，以及用滑窗重复解码提供预览的 Whisper large-v3-turbo。文件和本地配置仍可用于对照。[OpenRouter STT](https://openrouter.ai/collections/speech-to-text-models) · [whisper.cpp 流式示例](https://github.com/ggml-org/whisper.cpp/tree/master/examples/stream)
- **当前本地路径未覆盖 macOS 双架构 · 2 个。** Qwen3-ASR-0.6B、1.7B 的表内本地 Swift／MLX 路径可在 Apple Silicon 使用，未覆盖 Pomelo 发布要求中的 Intel。保留为 Apple Silicon 离线对照。[Pomelo 发布目标](../../README.md) · [Swift／MLX 运行时要求](https://github.com/ontypehq/mlx-swift-asr)
- **API 接入成本高 · 3 个。** Chirp 3 需要 gRPC 与独立云鉴权，MAI-Transcribe-2-Streaming 需要 Azure 区域资源和模型部署，腾讯混元需要额外服务开通和多字段签名。这三项按当前 BYOK 的接入工作量退出本轮。公开 WSS、普通 API Key 或尚未编写 Swift 适配器的候选仍可保留。[Chirp 3](https://docs.cloud.google.com/speech-to-text/docs/models/chirp-3) · [Google 鉴权](https://docs.cloud.google.com/speech-to-text/docs/v2/authentication) · [MAI 实时接入](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/mai-transcribe-2-streaming-realtime) · [腾讯接入](https://cloud.tencent.com/document/product/1093/135476)
- **暂挂 · 1 个。** Fish `transcribe-stream-1` 有公开实时接口，接口文档列出语种返回字段，未明确列出该实时型号是否支持普通话。[Fish 实时接口](https://docs.fish.audio/api-reference/endpoint/websocket/asr-realtime)

**双语识别质量门槛。** 普通话和英语都要达到产品可用水平，中文 CER、英文 WER 和中英混说各自判定。对产品后续承诺的其他语种也按语种单列结果。任一必需语种在可比样本中持续明显落后，或混说反复漏掉一侧的名称、数字及关键事实，就不能进入 Primary 候选。英文低 WER 无法抵消中文错误。第一轮按公开证据筛选，优先参考同型号、同配置数据。证据缺失留待核实，差异可能受数据集或配置影响的列为风险。首批优先选有中英证据的配置，并为现有火山接口留一个对照席位。公开基准暂缺的项用破折号表示。

**证据缺口复核。** 无普通话支持、无录音中增量，以及明确的接入限制分别按硬件或接口证据判断。已确认支持普通话和流式、但缺同版中文 CER 的配置可作为补测候选。Melia 1 的厂商混说评测支持把它列入小样本优先补证。Grok 2.0 需按流式接口单独评估，文件榜 WER 不用于推断实时表现。

**补测顺序。** 优先以原厂 WebSocket 补测 Deepgram Nova-3 Multilingual（`model=nova-3&language=multi`），再用同一批样本与 Speechmatics Melia 1 比较。Nova-3 的公开速度指标较强，Pomelo 已有 Swift 适配器。Speechmatics Enhanced `cmn_en` 的公开中文及英语对照仍纳入参考，Melia 1 的厂商混说结果对应另一型号。两条路径均缺同一批 Pomelo 样本的直接对照。 [Deepgram 多语官方说明](https://developers.deepgram.com/docs/nova-3-language-prompting)

**Zoom 多语实时配置。** `zoom-scribe-en-pro` 只支持英语，保留下表的配置级判断。另有 `zoom-scribe-multilingual`，实时模式支持简体中文、英语及同流持续语言检测。语种切换会开启新的转录项，开启 `interim_results` 可在录音中接收预览。待验证短句内嵌另一语言时能否保住词汇，以及换语种的延迟。该型号缺同口径混说成绩，本轮暂缓。 [Zoom 型号与语言](https://developers.zoom.us/docs/ai-services/scribe/speech-configuration/) · [Zoom Live API](https://developers.zoom.us/docs/ai-services/scribe/live-mode/)

**公开双语证据。** AAI 表示 AssemblyAI 发布的同批音频流式评测。中文列分别写出 FLEURS 和 Common Voice 的 CER，AAI 英文取三套短句 WER 均值。† 表示公开榜按厂商系列或常规配置列出，不能直接当作此行双语模式的成绩。英文和中文各与同语种、同数据集的候选比较；CER 与 WER 的绝对值不直接比较。该榜混说语种组合没有中英。[AssemblyAI 公开流式测试，表 7、10–14](https://www.assemblyai.com/benchmarks#methodology)

| 初筛结论 | 配置／型号资料 | 公开基准（文件 × 为吞吐倍数） | 语种数及中英覆盖 | 中文 CER | 英文 WER | 中英混说 | 专业术语 | 短口述适配 | 长口述适配／限制 | 录音中增量 | 公开收尾（ms） | 实时听写适配 | 隐私／留存 | API 形态与成熟度 | macOS 接入路径 | 每小时成本 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 首批 · 双语优先 | [ElevenLabs Scribe v3 Live](https://elevenlabs.io/docs/overview/models/#scribe-v3-live) | 2.86% | 90+，含中英 | AAI FLEURS 5.5%；Common Voice 8.3% | AAI 4.18% | multilang_mode 支持句内切换 | 每次 50 词；词库至 1 万 | 多语模式下极短句易错 | 会议、实时字幕 | 有 | 81 AA | 流式增量 | 零留存限企业 | 多语模式需直连 WSS | Swift 可接流式接口 | $0.22＋词条 $0.05 |
| 首批 · 听写与术语 | [AssemblyAI STT 3.7 Realtime](https://www.assemblyai.com/pricing) | — | 32，含普通话、英 | AAI FLEURS 7.3%；Common Voice 5.6% | AAI 3.23% | 同流检测；中英句内指标未列 | 内含最多 100 条 keyterms | 可增量显示 | 笔记、环境转录；跨段上下文 | 有 | — | 面向实时笔记 | 退出训练后流式可零留存 | 公开实时 API | Swift 可接流式接口 | $0.30 |
| 首批 · 混说与隐私 | [Soniox stt-rt-v6](https://docs.soniox.com/stt/models) | 4.57% | 60+，含中英 | AAI FLEURS 5.6%；Common Voice 12.1%；Speko 6.0% | AAI 6.52% | 官方支持句内切换 | 上下文、词条 | 可增量显示 | 会议转写 | 有 | 80 AA | 官方面向语音输入与会议 | 默认不留音频和转录，不训练 | 公开 API | Swift 可接流式接口 | 约 $0.12（token 折算） |
| 首批 · 多语对照 | [Gemini 3.5 Transcribe Live](https://docs.cloud.google.com/gemini-enterprise-agent-platform/models/gemini/3-5-transcribe) | 4.00% | 系列表列 86 个区域码（含实验）；普通话、英正式支持 | AAI FLEURS 5.7%；Common Voice 12.3% | AAI 5.04% | Live 支持语言切换 | Transcribe 支持自定义词汇；Live 参数范围见接口 | 可增量显示 | 双向会话、实时字幕 | 有 | 395 AA | 双向送音频、增量返回 | 免费层用于改进产品；付费层不用 | Gemini Live 双向 WSS | Swift 可接流式接口 | 约 $0.54，输入＋输出估算 |
| 首批 · 成本与区域对照 | [北京千问 Qwen3 ASR Flash Realtime](https://help.aliyun.com/en/model-studio/asr-model/) | 3.76% | 26 种（按官方列表合并中文变体），含中英 | Speko 6.0%（同 SKU；区域未列） | Speko 新加坡：朗读 4.0%；对话 12.2% | — | 该版本能力表列为不支持 | 可增量显示 | 官方时长栏为不限 | 有 | 403 AA | 新加坡英文复跑曾卡住；北京区单独看 | 百炼 ZDR 有适用范围；北京 ASR 纳入范围未确认 | 公开实时 API | Swift 可接流式接口 | ¥1.188 |
| 首批 · 现有基线 | [火山豆包流式 2.0](https://docs.volcengine.com/docs/doubao-voice/model-list?lang=zh) | — | 双向流式版 2 种：中、英 | — | — | — | 热词 | 可增量显示 | 连续字幕 | 有 | — | 流式增量 | 未找到该接口音频留存期限 | 公开实时 API | Swift 可接流式接口 | ¥1 后付费 |
| 替补 1 · 显式双语 | [Speechmatics Enhanced cmn_en](https://docs.speechmatics.com/speech-to-text/languages) | 8.05%¹ | 本配置 2 种：普通话、英 | AAI† FLEURS 7.3%；Common Voice 14.1% | AAI† 4.69% | cmn_en 显式双语 | 自定义词典 | 可增量显示 | 可持续送流 | 有 | 317 AA¹ | 显式双语，支持 partial/final | 官方实时部署说明：处理期间不存数据 | 公开实时 API | Swift 可接流式接口 | $0.40 |
| 替补 2 · 成熟多语接口 | [Deepgram Nova-3 Multilingual](https://developers.deepgram.com/docs/nova-3-language-prompting) | 6.59%¹ | 55，含普通话、英 | AAI† FLEURS 10.7%；Common Voice 13.2% | AAI† 7.46% | multi 同流切换 | keyterm | 可增量显示 | 连续流、录制文件 | 有 | 66 AA¹ | 流式增量 | 默认参与模型改进，可逐请求退出 | 公开实时 API | Swift 可接流式接口 | $0.348＋词条 $0.078 |
| 替补 3 · 英文有据、中文缺分 | [P99 Lab Audrey 1](https://www.p99lab.com/docs/audrey/languages) | HF 英语短句榜 v1.17.1 | 30，含普通话、粤语、英 | — | HF 5.37%（英语短句；流式配置未证实） | 自动检测；未承诺句内切换 | 上下文 500 字符 | 可增量显示 | 通话连续流；可手动 flush | 有 | — | 手动定稿；挑战席取决于混说证据 | 不存音频或转录、不训练；保留用量元数据 | 公开 REST / WSS | Swift 可接流式接口 | $0.25 起（流式） |
| 暂缓 · 价格高、缺同版中文分 | [OpenAI gpt-live-transcribe](https://developers.openai.com/api/docs/models/gpt-live-transcribe) | 3.92% | 支持多个语言提示；型号页未列总数 | — | Speko 对话 8.8% | — | 上下文、关键词 | 可增量显示 | 持续听写；可调延迟 | 有 | 812 AA | 流式增量 | API 默认不训练；Live 会话依端点政策 | 公开实时 API | Swift 可接流式接口 | $1.02 |
| 暂缓 · 公开中文结果偏弱 | [xAI Grok Voice Transcribe 2.0](https://docs.grok.com/developers/model-capabilities/audio/speech-to-text) | 2.73% | 38+，含普通话、英 | AAI FLEURS 9.7%；Common Voice 21.9% | AAI 6.45% | 录音中自动跟随切换 | keyterm | 可增量显示 | 连续音频；另有批量接口 | 有 | 490 AA | 可指定语言及 keyterm | 云端；该 STT 端点期限未确认 | 原厂 WSS、REST | Swift 可接流式接口 | $0.198 AA |
| 暂缓 · 缺同版中文分 | [Mistral Voxtral Mini Transcribe RT 3](https://docs.mistral.ai/resources/release-notes/2026-10-20-voxtral-3-audio-family-release) | 3.57%；官方另有 35 语均值 | 40+，含中英 | — | Speko 对话 9.6% | 多语；句内保证未列 | 实时版未列文件版 context bias | 面向短轮次 | 可配置延迟、轮次检测 | 有 | 755 AA | 480 ms 配置 | 文件转录可申请 ZDR；实时端点未列 | 公开预览；实时 WSS | Swift 可接流式接口 | $0.48 AA |
| 暂缓 · 与百炼候选重叠、缺分 | [阿里 fun-asr-realtime](https://help.aliyun.com/en/model-studio/fun-asr-realtime) | — | 中、英、日＋方言（当前别名） | — | — | 官方列中英切换；句内质量无公开分 | 热词表 | 可增量显示 | 官方时长栏为不限 | 有 | — | 与北京千问对照 | 百炼 ZDR 有适用范围；该接口未确认 | 百炼 WebSocket | Swift 可接流式接口 | ¥1.188（北京） |
| 待小样本补证 · 有同版混说信号 | [Speechmatics Melia 1](https://www.speechmatics.com/pricing) | — | 55+，含普通话、英 | — | — | [厂商普通话／英语 MER 14.1%](https://www.speechmatics.com/company/articles-and-news/melia-code-switching-arabic-mandarin-tamil)，流式口径未注明；自动句内切换 | 该版自定义词典范围未确认 | 可增量显示 | 多语连续口述 | 有 | — | 自动句内切换 | 实时部署说明：处理期间不存数据 | Realtime WebSocket | Swift 可接流式接口 | $0.20 |
| 暂缓 · 对话轮次定位 | [Speechmatics Linden 1](https://docs.speechmatics.com/speech-to-text/languages) | 4.42% | 同 Realtime 语言表，含 cmn_en | — | Speko 对话 9.5% | 显式中英双语模式 | Linden 词典参数未确认 | 面向短轮次 | Agent 轮次检测 | 有 | 157 AA | 对话轮次优化 | 实时部署说明：处理期间不存数据 | Agent STT WebSocket | Swift 可接流式接口 | $0.15 |
| 暂缓 · 首批选同厂听写版 | [AssemblyAI STT 3.7 Realtime Agent](https://www.assemblyai.com/pricing) | 3.22% | 32，含普通话、英 | AAI FLEURS 7.3%；Common Voice 5.9% | AAI 3.16% | 支持多语；中英句内指标未列 | 内含最多 100 条 keyterms | 面向短轮次 | 对话上下文、轮次检测 | 有 | 101 AA | 对话轮次优化 | 退出训练后 Streaming 零留存 | 公开实时 API | Swift 可接流式接口 | $0.45 |
| **剔除** · API 接入成本高 | [Google Cloud Chirp 3](https://docs.cloud.google.com/speech-to-text/docs/models/chirp-3) | 4.80% | 系列 24 GA、77+ 预览；流式分地区和语种 | — | — | 自动语种识别；句内保证未列 | 短语适配按语言、地区开放 | 可增量显示 | 流式按 API 时限续接 | 有 | 1276 AA | Cloud 独立鉴权 | 默认流式内存处理；可选加入数据日志 | 双向 gRPC＋Google Cloud 鉴权 | Swift gRPC＋云鉴权 | $0.96 AA |
| 暂缓 · 本轮不测 | [Zoom Scribe Live · multilingual](https://developers.zoom.us/docs/ai-services/scribe/live-mode/) | [Pipecat 流式英语短句](https://github.com/pipecat-ai/stt-benchmark/#results-summary) | 10，含简体中文、英语 | [AAI† FLEURS 5.2%；Common Voice 6.5%](https://www.assemblyai.com/benchmarks)，Zoom Live 配置未固定 | Pipecat 语义 WER 0.78%（均值） | 持续语言检测，换语种开启新转录项；句内短切换待测 | 内联词表或持久词表 | 支持预览；短片段语言判断待测 | 连续音频流 | 有，开启 interim_results | Pipecat TTFS 375／553（P50／P95，英语） | 官方 Live WSS，短句切换与 Pomelo 收尾待测 | 云端；该配置留存期限待核 | Zoom AI Services 凭据＋live-asr 子协议 | Swift 可接 WSS | [US$0.25（Scribe Live 列价）](https://www.zoom.com/en/products/ai-services/scribe-api/) |
| **剔除** · 无普通话 | [Zoom Scribe Live · en-pro](https://developers.zoom.us/docs/ai-services/scribe/speech-configuration/) | AA Pro 2.44%（榜单 ID 映射未证实） | 本 API ID 仅英语；另有含中文的 10 语型号 | — | — | en-pro 不适用；多语型号可连续检测 | 内联 vocabulary | 可增量显示 | 连续字幕、RTMS | 有 | 660 AA | 英语 Pro；多语型号可另核 | 云端；Live 留存期限未确认 | 官方 Live WSS、词表；榜单名与 API ID 对应未证实 | Swift 可接流式接口 | $0.402 AA（榜单 Pro） |
| **剔除** · API 接入成本高 | [Microsoft MAI-Transcribe-2-Streaming](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/mai-transcribe-2-streaming-realtime) | 2.51% | 60，含中英 | — | — | 系列支持切换；流式配置未单列 | 系列有 phrase list；流式参数未确认 | 可增量显示 | 连续实时字幕 | 有 | 128 AA | 直接返回 partial / final | Azure 托管；具体日志设置依资源 | 需在 Azure 支持区创建资源并部署指定模型 | Swift 可用 Realtime WSS；亦有 Azure Speech SDK | $0.54 AA |
| **暂挂** · 该实时型号未公布普通话支持 | [Fish transcribe-stream-1](https://docs.fish.audio/api-reference/endpoint/websocket/asr-realtime) | — | 接口逐轮返回语种；未列语种总数 | — | — | 能返回语言码；句内支持未列 | 接口未列词表 | 可增量显示 | 按 turn 定稿、可手动提交 | 有 | — | 可手动提交；按连接计费 | 云端；实时音频期限未确认 | Preview WSS，draft / commit | Swift 可接流式接口 | $0.36／连接小时 |
| **剔除** · API 接入成本高 | [腾讯云实时语音识别 · Hy-ASR-3.0-preview](https://cloud.tencent.com/document/product/1093/135476) | — | 混元 Hy-ASR-3.0-preview：中、英＋20 方言 | — | — | 官方中英及多方言混合引擎 | 上下文＋最多 100 热词 | 可增量显示 | 单次限 5 分钟，16 kHz 单声道 PCM | 有 | — | 短 capture 合适；超过 5 分钟需续接 | 云端；该引擎音频期限未确认 | 需开通服务并用 AppID／SecretID／SecretKey 签名 | Swift 可接流式接口 | ¥1（60 小时预付包用满） |
| **剔除** · 无普通话 | [Deepgram Flux](https://developers.deepgram.com/docs/models-languages-overview) | 5.91% | 多语版 10 种，含英，未列中文 | — | — | 无普通话组合 | 关键词能力依 Flux 配置 | 面向短轮次 | 对话轮次检测 | 有 | 42 AA | 英语对话专项 | 默认模型改进计划，可退出 | Flux STT 流式 API | Swift 可接流式接口 | $0.462 AA（榜单 Flux） |
| **剔除** · 无普通话 | [Cartesia Ink-2（外部断句）](https://www.cartesia.ai/blog/ink-2) | 3.17% | 5：英、法、印地、日、西 | — | — | 无普通话组合 | 该版词表未确认 | 面向短轮次 | 对话轮次检测 | 有 | 136 AA | 英语对话专项 | 云端；该 STT 端点期限未确认 | 原厂流式 API | Swift 可接流式接口 | $0.612 AA |
| **剔除** · 无普通话、仅文件 | [Oruk Fourier 2B](https://oruk.ai/docs) | 5.52% HF 英语 | 1：英语 | — | — | 不适用 | 未列热词接口 | 本地短文件 | 厂商有英语长音频评测 | 无；该 API 型号仅文件 | — | 英语对照 | 本地可离线；托管留存期限未确认 | 托管 API、开放权重 | Apple Silicon 有 MLX 权重 | 本地无 API 费 |
| **剔除** · 当前本地路径仅 Apple Silicon（保留本地对照） | [Qwen3-ASR-0.6B](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) | AISHELL-2 CER 3.15% | 30 种＋22 中文方言；含中英 | AISHELL-2 3.15% | — | 支持多语识别；句内指标未列 | 支持文本上下文 | 本地短文件 | 模型支持长录音 | 参考后端支持 | — | 本地候选；实时后端与 MLX 文件路径分别评估 | 本地可离线 | 开放权重；参考后端 vLLM | 社区 Swift／MLX 支持 Apple Silicon；该路径不覆盖 Intel | 无 API 费 |
| **剔除** · 当前本地路径仅 Apple Silicon（保留本地对照） | [Qwen3-ASR-1.7B](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) | AISHELL-2 CER 2.71% | 30 种＋22 中文方言；含中英 | AISHELL-2 2.71% | — | 支持多语识别；句内指标未列 | 支持文本上下文 | 本地短文件 | 模型支持长录音 | 参考后端支持 | — | 本地候选；实时后端与 MLX 文件路径分别评估 | 本地可离线 | 开放权重；参考后端 vLLM | 社区 Swift／MLX 支持 Apple Silicon；该路径不覆盖 Intel | 无 API 费 |
| **剔除** · 滑窗模拟（保留本地对照） | [Whisper large-v3-turbo](https://huggingface.co/openai/whisper-large-v3-turbo) | 4.62% AA（Groq 托管） | 99+，含中英 | — | — | 多语解码；句内保证未列 | 解码提示依运行时 | 本地短文件 | 30 秒窗口分段拼接 | 滑窗模拟 | — | 本地滑窗；有重复解码开销 | 本地可离线 | 开放权重 | whisper.cpp / Metal | 无 API 费 |
| **剔除** · 仅文件（保留文件对照） | [MAI-Transcribe 2（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | 2.04% / 353.8× | 60，含中英 | — | — | 支持 code switching | phraseList.phrases | 停录后提交 | 录音、通话、字幕 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | $0.10 |
| **剔除** · 仅文件（保留文件对照） | [Qwen3-ASR 0.6B（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | AISHELL-2 CER 3.15% | 30＋22 中文方言 | AISHELL-2 3.15%（权重） | — | 支持语种识别 | 模型支持上下文；路由未列参数 | 停录后提交 | 长录音 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | $0.0108 |
| **剔除** · 仅文件（保留文件对照） | [Qwen3-ASR 1.7B（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | AISHELL-2 CER 2.71% | 30＋22 中文方言 | AISHELL-2 2.71%（权重） | — | 支持语种识别 | 模型支持上下文；路由未列参数 | 停录后提交 | 长录音 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | $0.0288 |
| **剔除** · 仅文件（保留文件对照） | [ElevenLabs Scribe v2（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | 2.18% / 90.2× | 90+，含中英 | — | — | 自动检测；句内保证未列 | 原厂 keyterms | 停录后提交 | 含词级时间戳及说话人 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | ≥$0.2196 |
| **剔除** · 仅文件（保留文件对照） | [Deepgram Nova-3（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | 5.18% / 729.2× | 55，含中英 | — | — | multi 支持同流切换 | 原厂 keyterm | 停录后提交 | 通用文件转录 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | ≥$0.2592 |
| **剔除** · 仅文件（保留文件对照） | [AssemblyAI Universal-3.6 Pro（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | 厂商：短对话错误较 3.5 降 30% | 32，含普通话、英 | — | — | 多语；Sync 句内指标未列 | prompt、keyterms、上下文 | 停录后提交 | Sync 单次 ≤20 分钟 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | ≥$0.2988 |
| **剔除** · 仅文件（保留文件对照） | [Mistral Voxtral Mini Transcribe 3（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | 2.22% / 86.9× | 50+，含中英 | — | — | 多语；句内保证未列 | context bias | 停录后提交 | 会议、分人、时间戳 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | $0.2088 |
| **剔除** · 仅文件（保留文件对照） | [Mistral Voxtral Small Transcribe 3（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | 2.09% / 68.7× | 50+，含中英 | — | — | 多语；句内保证未列 | context bias | 停录后提交 | 会议、访谈、分人 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | $0.2412 |
| **剔除** · 仅文件（保留文件对照） | [NVIDIA Nemotron 3.5 Transcribe（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | 3.42% / 98.2×（DeepInfra） | 40 种 | — | — | 多语；句内保证未列 | prompt 引导词汇与风格 | 停录后提交 | 单次至 1 小时，可分人 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | $0.0612 |
| **剔除** · 仅文件（保留文件对照） | [Grok STT 2.0（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | 2.29% / 172.2× | 38+，含中英 | — | — | 支持录音中切换 | 原厂 keyterm | 停录后提交 | 支持多声道、分人 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | $0.1008 |
| **剔除** · 仅文件（保留文件对照） | [Fish Transcribe 1 Pro（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | — | 多语自动检测；未列总数 | — | — | 检测语言；未列句内保证 | 该路由未列词表 | 停录后提交 | 针对访谈、会议、播客 | 无 | 随文件时长变化 | 仅评最终文本 | OR 按实际路由；可限定 ZDR | OpenRouter 文件接口 | URLSession 文件上传 | $0.36 |
| **剔除** · 仅文件（保留文件对照） | [OpenAI gpt-transcribe（停录提交）](https://openrouter.ai/collections/speech-to-text-models) | 3.31% / 48.4× | 多语提示；未列总数 | — | — | 可给多个语言提示 | 自由上下文＋关键词 | 停录后提交 | 录音或提交后转录 | 无 | 随文件时长变化 | 仅评最终文本 | 原厂转录端点：不训练、无滥用日志及应用状态留存 | 原厂提交接口 | URLSession 文件上传 | $0.27 AA |

**读数口径。** 公开 WER 与标注 AA 的收尾延迟来自 2026-11-20 流式榜快照。AA 从检测到语音结束计时，部分超时样本允许用 partial 计分。¹ 为同系列实时型号成绩，榜单未确认 Pomelo 的双语配置。文件行的 WER / × 为同型号在 AA 非流式榜的错误率及处理速度倍数；部署路线可能不同。AISHELL-2 为中文 CER。

**本次补证。** Speko 普通话流式页的千问和 Soniox v6 都是 6.0% CER。千问英语值来自更早的新加坡测量，同一报告记录后续复跑卡住，不外推到北京区。Speko 对话 WER 与 AAI 短句 WER 的语料不同，分开阅读。Audrey 1 英语 5.37% 来自 HF v1.17.1；中文与实时质量仍缺可对照证据。Mistral 12 月 1 日新增 Realtime 3 的 FLEURS 35 语总体结果，当前公开表仍缺该实时版本中文单列。火山双向流式 2.0、阿里 Fun-ASR Realtime 的公开资料没有找到可核对的同版分语种 CER／WER。
[Speko 普通话榜](https://speko.com/benchmarks/stt-multilingual/zh) · [Speko 型号映射](https://speko.com/models) · [千问英语和复测记录](https://speko.com/benchmarks/stt/alibaba-qwen3-asr-realtime) · [Speko 英语实时对话榜](https://speko.com/benchmarks/stt) · [HF 英语榜](https://hf-audio-open-asr-leaderboard.hf.space/?__theme=system&_hsmi=385693468) · [Mistral 实时模型报告](https://mistral.ai/news/voxtral-transcribe-3-tech-deep-dive/)

**计费口径。** 费用按模型、地区和路由分别列出。AA 报价按美元／千分钟 × 0.06，OpenRouter 按目录展示的秒价 × 3600 近似换算；连接小时按会话存续计费。美元用 $、人民币用 ¥；本地推理仍占用设备资源。

**价格及接口证据。** [OpenRouter 型号、参数及单价](https://openrouter.ai/collections/speech-to-text-models) · [AA 文件基准与吞吐](https://artificialanalysis.ai/speech-to-text/non-streaming) · [Google Live 计费](https://ai.google.dev/gemini-api/docs/pricing/) · [Fish 连接时长计费](https://github.com/fishaudio/docs/blob/main/developer-guide/models-pricing/pricing-and-rate-limits.mdx) · [腾讯资源包](https://cloud.tencent.com/document/product/1093/35686) · [Qwen 社区 MLX 运行时](https://github.com/Neywa-Labs/mlx-audio/blob/main/mlx_audio/stt/models/qwen3_asr/README.md)

**数据处理证据。** OR 表示 OpenRouter。限定零留存路由会缩小可选上游；同一模型的原厂政策与聚合路径应分别审查。[OpenRouter DPA](https://openrouter.ai/assets/data-processing-agreement.pdf) · [Google Cloud 流式数据](https://docs.cloud.google.com/speech-to-text/docs/v1/data-usage-faq) · [P99 数据处理](https://www.p99lab.com/docs/audrey/data) · [百炼 ZDR 范围](https://www.alibabacloud.com/help/en/model-studio/data-retention-policy) · [OpenAI 端点留存表](https://developers.openai.com/api/docs/guides/your-data) · [Mistral ZDR 适用端点](https://help.mistral.ai/en/articles/347612-can-i-activate-zero-data-retention-zdr) · [Speechmatics 部署说明](https://assets.ctfassets.net/yze1aysi0225/1QV1MaRvsPtDUwsrS90p98/5619a31931bb1b6d2979c4234b26655b/The_Speechmatics_Cookbook.pdf)

**资料来源**　[AA 方法](https://artificialanalysis.ai/methodology/speech-to-text) · [流式榜](https://artificialanalysis.ai/speech-to-text/streaming/) · [快照表 16](https://www.assemblyai.com/benchmarks) · [多语参数](https://elevenlabs.io/docs/eleven-api/guides/how-to/speech-to-text/realtime/language-options) · [留存](https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime) · [费率](https://elevenlabs.io/pricing/api) · [费率](https://help.aliyun.com/zh/model-studio/model-pricing) · [计费](https://docs.volcengine.com/docs/doubao-voice/billing-instructions?lang=zh) · [文档](https://soniox.com/docs) · [数据处理](https://docs.soniox.com/security-and-privacy) · [费率](https://soniox.com/pricing) · [语言](https://developers.deepgram.com/docs/nova-3-language-prompting) · [数据使用](https://developers.deepgram.com/trust-security/your-data) · [语言](https://docs.speechmatics.com/speech-to-text/languages) · [模型与计费](https://www.speechmatics.com/pricing) · [型号与价格](https://www.assemblyai.com/pricing) · [留存](https://support.assemblyai.com/articles/2240096256-does-assemblyai-offer-zero-data-retention) · [官方文档](https://www.p99lab.com/docs/audrey) · [模型卡](https://huggingface.co/collections/oruk/oruk-fourier-2b-english-asr) · [模型卡](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) · [权重](https://huggingface.co/openai/whisper-large-v3-turbo) · [Mac 运行时](https://github.com/ggml-org/whisper.cpp) · [Fish](https://docs.fish.audio/api-reference/endpoint/websocket/asr-realtime) · [腾讯](https://staticintl.cloudcachetci.com/doc/pdf/product/pdf/1118_53935_en.pdf)

**聚合服务决策。** 先复用 F5 已有 Swift 适配器。新增 specialist 可以用 LiveKit Inference 做统一凭据的评测入口，但要固定模型 ID，并确认会透传语言、热词、partial、手动 flush 和取消。LiveKit Agents 的第三方插件与托管 Inference 在凭据、计费和数据路径上有区别。正式入围后用实际交付路径重测。OpenRouter 保留给文件转录；本轮无需引入 LiveKit 房间或购买套餐。[LiveKit 目录与数据策略](https://docs.livekit.io/agents/models/inference/) · [OpenRouter STT](https://openrouter.ai/docs/guides/overview/multimodal/stt)

### 后续两轮的判定方式

1. **20 条真人 screening。** 按[20 条录音稿](datasets/recording-script.md#20-条可录样本)收集。四类语音场景按用户想留下的结果划分，双向混说、极短、长段、背景声和词典为交叉条件。对同一份 PCM 原速回放，先关闭词条，再对专名及负例配对开启。分别记中文 CER、英文 WER、混说字词错误率及混说中中文和英文片段各自的错误、实体精确命中、误触、首个可见 partial、停录到 final、缺失 final、词尾丢失及费用。失败也进分母。可复现的无 final、足够长的录音仍无停录前增量、纯噪声造句或系统性吞掉另一种语言，先复跑定位，再决定淘汰。背景人声捕获单独报告。小样本报告逐条差异，不按小数点排位。
2. **3–4 款完整评测。** 用独立真人留出集，对短指令、长思考、噪声、口音、术语、停顿分别报告；固定地区、模型版本与配置，对冷／热连接、连续多次 capture、取消重开、断网恢复做重复测量。检查 P50/P95、每千次成功 capture 成本、坏例复现与人工编辑耗时。根据真人筛选错误与编辑负担，在完整留出集跑前分别锁定中文、英文、混说的验收门槛。三个切片都达标，才考虑设为默认。先看原始文本是否保住事实，再冻结转录交给同一 Polish 比较。最终保留 2–3 款，只指定 1 个默认；其他席位需在隐私、费用、稳定性或特定切片有实际收益。

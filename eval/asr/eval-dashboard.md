# ASR Eval 看板

[测试集设计](../../docs/features/streaming-asr/development-design.md#测试集怎么建) · [Ground Truth 标注](../../docs/features/streaming-asr/development-design.md#ground-truth-怎么标) · [计分口径](../../docs/features/streaming-asr/development-design.md#计分口径) · [评测与回归](../../docs/features/streaming-asr/development-design.md#评测执行与回归) · [真人录音稿](../../docs/features/streaming-asr/recording-script.md) · [评测脚本](../../scripts/asr-eval.py)

## 运行记录

| 日期／评测结果 | Provider | 评测集 | 最终响应 | 无语音误出字 | 关键片段命中（词典关 → 开） |
| --- | --- | --- | ---: | ---: | ---: |
| [11-26 · 固定 TTS 词典复跑](runs/2026-11-26-volc-tts-dictionary-rerun.json) | 火山豆包流式 ASR 2.0 | TTS 校准 v1 · 14 条 | 28/28 | 0/4 | **0/5 → 2/5** |
| [11-26 · 近音误触发](runs/2026-11-26-volc-dictionary-negatives.json) | 火山豆包流式 ASR 2.0 | TTS 近音负例 v1 · 3 条 | 6/6 | — | 实际所说近音词 1/3 → 0/3 |
| [11-25 · TTS 校准](runs/2026-11-25-volc-tts-calibration.json) | 火山豆包流式 ASR 2.0 | TTS 校准 v1 · 14 条 | 28/28 | 0/4 | **0/5 → 2/5** |
| [11-25 · 合成冒烟复跑](runs/2026-11-25-volc-synthetic-smoke-rerun.json) | 火山豆包流式 ASR 2.0 | 合成冒烟 v1 · 5 条 | 10/10 | 0/2 | 5/8 → 6/8 |
| [11-24 · 首轮合成冒烟](runs/2026-11-24-volc-synthetic-smoke.json) | 火山豆包流式 ASR 2.0 | 合成冒烟 v1 · 5 条 | 10/10 | 0/2 | 5/8 → 6/8 |

TTS 校准只切换个人词条，两组预设热词相同。两轮旧冒烟切换样本中的全部热词，标注还包含时间、地点等片段。Provider 横评使用相同数据集版本、评分版本和词典条件。F3 保留可复跑基线，正式留出集、质量门槛及 Final Output 评测在 F6 完成后完善。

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

## 数据集

| 版本 | 内容 | 样本清单 | 本地音频 |
| --- | --- | --- | --- |
| `f3-tts-calibration-v1` | 12 条合成语音，另有静音及模拟风扇声 | [Manifest](datasets/f3-tts-calibration-v1/manifest.json) · [PCM 校验](datasets/f3-tts-calibration-v1/pcm.sha256) | `local/datasets/f3-tts-calibration-v1/` |
| `f3-tts-dictionary-negatives-v1` | 3 条合成近音负例 | [Manifest](datasets/f3-tts-dictionary-negatives-v1/manifest.json) · [PCM 校验](datasets/f3-tts-dictionary-negatives-v1/pcm.sha256) | `local/datasets/f3-tts-dictionary-negatives-v1/` |
| `f3-synthetic-smoke-v1` | 4 条合成语音及 1 条静音 | [Manifest](datasets/f3-synthetic-smoke-v1/manifest.json) · [PCM 校验](datasets/f3-synthetic-smoke-v1/pcm.sha256) | `local/datasets/f3-synthetic-smoke-v1/` |
| 真人校准／验收 | 录音待收集，校准和验收用不同录音 | [42 条录音稿](../../docs/features/streaming-asr/recording-script.md) | 收集后按版本放入 `local/datasets/` |
| 切片补充 | 8 条稿件，优先覆盖语码转换、近音词和时序边缘，待录音 | [切片补充稿](../../docs/features/streaming-asr/recording-script.md#切片补充稿) | 收集后单独登记版本 |

## 存放与复跑

| 路径（相对于本页） | 存放内容 |
| --- | --- |
| `datasets/<dataset-id>/` | 可分享的数据集版本、合成样本清单和固定 PCM 的 SHA-256。真人集只登记可分享的版本和覆盖信息。 |
| `runs/<run-id>.json` | 可分享的每轮摘要，记录 Provider、样本版本、评分版本、词典条件及分组指标。 |
| `local/datasets/<dataset-id>/` | 完整评测包，包括原音、固定 PCM 和回放 manifest。真人录音、授权与逐字稿留在本地。 |
| `local/runs/<run-id>/` | 每轮原始报告、逐条转录和日志。报告文件名为 `report.json`。 |

`local/` 已加入 Git 忽略规则。换机器时，通过获准的方式复制冻结的评测包，用 `pcm.sha256` 核对音频。样本、参考稿或归一化规则有实质变更时建立新版本。每次评测用新运行编号，例如 `2026-11-25-volc-tts-calibration`，保留原始报告，再填写一条摘要和看板记录。[生成及回放命令](../../docs/features/streaming-asr/development-design.md#合成语音回归)

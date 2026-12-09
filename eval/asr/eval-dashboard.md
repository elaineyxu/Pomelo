# ASR 评测看板

## 最新结果 · 100 条全量 v2

**2026-12-09 · 词典关闭 · 每家定稿 100/100。** 本版合并原 50 条真人、新录 20 条真人和新版 30 条公开语料。原真人来自 12 月 7 日的运行，另两组来自 12 月 9 日。以下从两次运行的逐条结果统一重算，本次合并没有重新请求 API。

**全量 100 条**

| 模型 | 定稿 | 中文 CER | 英文 WER | 混说错误率 | 首屏 P50 / P95 | 收尾 P50 / P95 | 单轮估算 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 千问新加坡 | 100/100 | 2.15% | 2.78% | 6.51% | 1310 / 2371 | 210 / 712 | ¥0.8510 |
| ElevenLabs Scribe v3 Live | 100/100 | 5.04% | 6.96% | 6.59% | 1892 / 3123 | 346 / 744 | US$0.0788 |
| Soniox v6 | 100/100 | 6.09% | 7.42% | 6.99% | 3571 / 4924 | 447 / 747 | US$0.0430 |

首屏、收尾均为毫秒，收尾覆盖全部 96 条有目标语音。首屏覆盖千问与 ElevenLabs 各 96 条、Soniox 95 条。另有 4 条无目标语音对照，三家均无误出字。费用按 1,289.3 秒音频和原运行采用的公开费率估算，相当于各跑一遍的费用。 [千问费率](https://help.aliyun.com/en/model-studio/qwen3-asr-flash-realtime) · [Soniox 费率](https://soniox.com/pricing) · [ElevenLabs 费率](https://elevenlabs.io/docs/changelog/2026/11/17)

**当前判断。** 千问新加坡在全量三类语言上错误率最低，在真人 70 条上也领先，且首屏和收尾中位数最快。全量混说中，千问和 ElevenLabs 仅差 0.08 个百分点。新版公开混说 6 条，ElevenLabs 为 9.60%，低于千问的 13.13%。

[新版错例表](local/runs/2026-12-09-asr-full100-v2-dictionary-off/bad-cases-dictionary-off.md) · [运行记录](#运行记录) · [来源分组结果](#来源分组结果) · [样本与逐条结果](#样本与逐条结果) · [历史评测](history.md)

## 接入决定

App 默认使用 **千问北京**，千问新加坡用于国际入口。ElevenLabs Scribe v3 Live 和 Soniox v6 保留为备选。上面的成绩对应千问新加坡。北京的 20 条筛选回放和地区连接验证见 [千问地区对照](history.md#千问北京与新加坡对照) · [开发设计](../../docs/features/streaming-asr/development-design.md#当前-asr-接入决策)。

## 运行记录

| 日期 | 版本与用途 | 范围 | 结果 |
| --- | --- | --- | --- |
| 2026-12-09 | **全量 v2 · 当前基线** | 50 原真人 + 20 补录 + 30 新版公开 | [结果总览](#最新结果--100-条全量-v2) · [聚合 JSON](runs/2026-12-09-asr-full100-v2-dictionary-off.json) |
| 2026-12-09 | v2 来源回放 | 20 补录 + 30 新版公开，关闭词典 | [独立回放结果](history.md#v2-来源运行--新录-20-条与新版公开-30-条) · [本地 JSON](local/runs/2026-12-09-asr-supplemental/summary.json) |
| 2026-12-07 | 词典开关 A/B | 19 条真人，三家配对回放 | [配对结果](history.md#词典开关配对--19-条真人) · [聚合 JSON](runs/2026-12-07-asr-dictionary-paired.json) |
| 2026-12-07 | 全量 v1 | 原 50 条真人 + 50 条 FLEURS / ASCEND，关闭词典 | [v1 结果](history.md#100-条全量评测--词典关闭) · [聚合 JSON](runs/2026-12-07-asr-full100-dictionary-off.json) |
| 2026-12-05–06 | 真人筛选与地区对照 | 20 条录音，六家加权比较及复跑 | [筛选结论](history.md#六模型加权排名与下一轮名单) · [筛选运行 JSON](runs/) |
| 2026-12-03 | 候选初筛 | 公开资料与接入条件 | [筛选矩阵](history.md#第一轮筛选矩阵) |
| 2026-11-24–28 | F3 / F5 校准 | 合成冒烟、接口回归、流式速度及词典 | [早期运行记录](history.md#早期校准运行记录) |

## 来源分组结果

### 真人 70 条

| 模型 | 定稿 | 中文 CER | 英文 WER | 混说错误率 | 首屏 P50 / P95 | 收尾 P50 / P95 |
| --- | --- | --- | --- | --- | --- | --- |
| 千问新加坡 | 70/70 | 2.08% | 2.83% | 5.30% | 1491 / 2396 | 179 / 712 |
| ElevenLabs Scribe v3 Live | 70/70 | 5.08% | 7.08% | 6.04% | 2272 / 3145 | 351 / 894 |
| Soniox v6 | 70/70 | 5.67% | 7.37% | 5.76% | 3810 / 5051 | 388 / 592 |

### 新版公开 30 条

| 模型 | 定稿 | 中文 CER | 英文 WER | 混说错误率 | 首屏 P50 / P95 | 收尾 P50 / P95 |
| --- | --- | --- | --- | --- | --- | --- |
| 千问新加坡 | 30/30 | 2.27% | 2.72% | 13.13% | 670 / 1576 | 236 / 632 |
| ElevenLabs Scribe v3 Live | 30/30 | 4.96% | 6.80% | 9.60% | 948 / 2042 | 335 / 539 |
| Soniox v6 | 30/30 | 6.80% | 7.48% | 13.64% | 2983 / 4175 | 466 / 838 |

**原真人与补录对照**。原真人有 13 条英文，补录由 10 条中文和 10 条中英混说组成。新增混说与原混说的内容和时长分布不同，表中用于核对覆盖与表现。

| 模型 | 原真人中文 | 原真人混说 | 补录中文 | 补录混说 |
| --- | --- | --- | --- | --- |
| 千问新加坡 | 1.61% | 7.86% | 2.60% | 3.00% |
| ElevenLabs Scribe v3 Live | 4.98% | 7.27% | 5.19% | 4.94% |
| Soniox v6 | 6.11% | 6.48% | 5.19% | 5.11% |

## 样本与逐条结果

| 来源 | 中文 | 英文 | 中英混说 | 无目标语音 | 合计 |
| --- | --- | --- | --- | --- | --- |
| 原真人 50 条 | 16 | 13 | 17 | 4 | 50 |
| 新增真人 20 条 | 10 | 0 | 10 | 0 | 20 |
| 新版公开 30 条 | 14 | 10 | 6 | 0 | 30 |
| **合计** | 40 | 23 | 33 | 4 | 100 |

新版公开 30 条由 SpeechIO、AliMeeting、Hey Lemon、VoiceArena 和 CS-Dialogue 构成，用于非商业评测。真人和公开数据都保留语言、词汇、声学、说话方式、上下文及时序六维标签。原语料明细、参考稿和逐条输出可从以下入口核对。

| 内容 | 入口 |
| --- | --- |
| 真人稿 | [原 50 条](datasets/recording-script.md#全量评测真人录音) · [补录 20 条](datasets/recording-script.md#真人补录-20-条) |
| 新版公开样本 | [来源、分布与许可](datasets/public-candidates-50.md#当前公开集--30-条) · [本地逐字稿和标签](local/datasets/asr-full100-v1/public-shortlist-30.md) |
| 全量 v2 逐条数据 | [可浏览的 100 条结果](local/runs/2026-12-09-asr-full100-v2-dictionary-off/cases.md) · [逐条转录和计分](local/runs/2026-12-09-asr-full100-v2-dictionary-off/scored-transcripts.json) · [六维切片](local/runs/2026-12-09-asr-full100-v2-dictionary-off/six-dimension-slices.json) |
| 全量 v2 错例分析 | [逐条对照与错误标签](local/runs/2026-12-09-asr-full100-v2-dictionary-off/bad-cases-dictionary-off.md) · [标签频次与优先级](runs/2026-12-09-asr-full100-v2-dictionary-off-bad-cases.md) · [错误归因](local/runs/2026-12-09-asr-full100-v2-dictionary-off/bad-cases-dictionary-off.md#从标签归纳的原因) |
| 两批来源记录 | [原 50 条逐条产物](local/runs/2026-12-07-asr-full100-dictionary-off/private-summary.json) · [补录与新版公开的逐条产物](local/runs/2026-12-09-asr-supplemental/scored-transcripts.json) |
| 历史样本与错例 | [历史 v1 错例](local/runs/2026-12-07-asr-full100-dictionary-off/bad-cases-dictionary-off.md) · [历史数据集与复跑](history.md#数据集) |

## 计分口径

同一音频原速回放，三家均关闭个人词典和热词。中文按字、英文按词、混说合并汉字与英文词。每个语种按逐条编辑数和参考单位数重新汇总。延迟按两批逐条观测重算分位数，包含两天实际网络与服务状态。参考稿沿用已审真人稿及公开参考，尚未逐条人工听核。两批真人来自同一说话人。数字格式差异仍计入错误。

[样本设计、Ground Truth 与计分细节](../../docs/features/streaming-asr/development-design.md#测试集怎么建) · [存放与复跑](history.md#存放与复跑)

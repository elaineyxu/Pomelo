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

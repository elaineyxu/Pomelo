# F3 ASR 首轮录音稿

基础包共 **42 条**。校准集 12 条语音加 2 条无语音，用来磨合标注和计分。验收集 24 条语音加 4 条无语音，冻结后用同一批音频对比火山和后续 Provider。另有 8 条切片补充稿，用来验证混说和时序边缘。

## 怎么录

- 每条单独录一个文件，用表里的编号当文件名，例如 `C-MIX-02.m4a`。原始文件保留 `.m4a` 或 `.wav`，转换和裁切由评测流程统一处理。
- 照稿样本只读「录音稿」一栏。E 系列每种语言的奇数编号照稿录，偶数编号参考同一行的场景和必含信息自由说。按日常语速说，停顿、口误和临时换说法都可以保留，后面按实际录音听写。
- `C` 是校准，`E` 是验收。先录 C。录 E 时，带「背景」的六条用可重复的日常轻噪声，例如风扇声；其余在安静环境录。请避免背景里录到他人说话。
- 人名和项目名均可按虚构场景口述。若要换成自己的常用词，随录音附上正确拼法。正式回放前，明确录音获准用于哪些 Provider。

## 校准集

| 编号 | 用例 | 录音稿 |
| --- | --- | --- |
| C-ZH-01 | 观察 | 我经过河边那家早餐店，门口贴了张纸，说这个星期三休息。看起来像是临时改的。 |
| C-ZH-02 | 边想边说 | 我原本以为文件太大。嗯，等等，可能是我选错了导出目录。我先找找刚才那一份。 |
| C-ZH-03 | 口述成稿 | 雨停以后，巷子里的脚步声反而更清楚了。楼上有人推开窗，一小片灯光落在地上。 |
| C-ZH-04 | 行动项 | 周五下午三点提醒我找林月宁确认名单。先问人数，别把报价一起发出去。 |
| C-EN-01 | 观察 | The café on the corner moved its pickup shelf next to the front door. I think the old shelf is still there. |
| C-EN-02 | 边想边说 | I thought the upload was too slow. Wait, the progress bar might just be reporting the wrong number. Let me check the log first. |
| C-EN-03 | 口述成稿 | At dusk, the streetlights dissolved softly in the rain. By the time I reached the bridge, the city sounded almost empty. |
| C-EN-04 | 行动项 | Remind me to send Maya the meeting notes on Thursday morning. Leave out the draft budget. |
| C-MIX-01 | 观察 | 我今天从橘子巷那边走回来，路口的 coffee stand 提早关了。牌子写的是 five thirty。 |
| C-MIX-02 | 边想边说 | 先检查 WebSocket，再看一下 latency。等一下，可能应该先确认 reconnect 有没有触发。 |
| C-MIX-03 | 口述成稿 | 昨天的 demo 比我想的安静。投影幕亮起来的时候，我忽然觉得，那些熬夜改的细节终于有了用处。 |
| C-MIX-04 | 行动项 | 明天下午把 PatchPilot 的 release notes 补一下，先给我看，先别 post 到频道里。 |

## 验收集

| 编号 | 用例 | 录音稿 | 环境 |
| --- | --- | --- | --- |
| E-ZH-01 | 观察 | 橘子巷的路灯有一盏没亮。我昨晚七点半经过的时候，靠近便利店的那一段特别暗。 | 安静 |
| E-ZH-02 | 观察 | 今天展厅入口挪到北门了。工作人员说是暂时调整，我没有问清楚会持续几天。 | 背景 |
| E-ZH-03 | 边想边说 | 我觉得卡住的可能是上传。嗯，不对，文件早就传完了。真正拖时间的是后面生成预览的那一步。 | 安静 |
| E-ZH-04 | 边想边说 | 我先把数量记成十八份。等一下，桌上还有两份备用，那应该是二十份，但备用的不要算进发放名单。 | 安静 |
| E-ZH-05 | 口述成稿 | 老邮局的门半开着，玻璃上贴着一张褪色的值班表。风过来的时候，纸角轻轻抬了一下。 | 安静 |
| E-ZH-06 | 口述成稿 | 我把窗台上的花盆往里挪了半尺。傍晚光线落进来，墙上那块浅灰色突然像一小片海。 | 背景 |
| E-ZH-07 | 行动项 | 周三上午十点给林月宁回电话，确认三十六份样品有没有收到。先别寄新的。 | 安静 |
| E-ZH-08 | 行动项 | 帮我记一下，周四找林月明拿钥匙。是月明，明天的明。他只需要带储藏室那一把。 | 安静 |
| E-EN-01 | 观察 | The notice outside the library says the east entrance closes at six. The west entrance should still be open until eight. | 安静 |
| E-EN-02 | 观察 | The second PatchPilot demo took about forty seconds to load. The first one opened almost immediately, on the same network. | 背景 |
| E-EN-03 | 边想边说 | Maybe the WebSocket closes before we flush the buffer. Wait, the socket stays open. It might be the client ignoring the last event. | 安静 |
| E-EN-04 | 边想边说 | I wanted to move the workshop to Tuesday. Actually, Thursday is probably better, as long as the room is free after two. | 安静 |
| E-EN-05 | 口述成稿 | The elevator stopped on every floor except mine. I listened to the doors open and close until the hallway finally went quiet. | 安静 |
| E-EN-06 | 口述成稿 | I left the umbrella by the kitchen door, still dripping. In the morning, the floorboards held a faint outline of where it had been. | 背景 |
| E-EN-07 | 行动项 | Ask Maya for the signed copy by Friday at noon. Send her the final attachment, and do not include the draft. | 安静 |
| E-EN-08 | 行动项 | Put a reminder on my calendar to call Mia on the ninth. Mia is handling the venue. Please don't send the invoice to her yet. | 安静 |
| E-MIX-01 | 观察 | 橘子巷新的 pickup point 在二楼，不在原本的一楼。牌子上写的是 closing time seven fifteen。 | 安静 |
| E-MIX-02 | 观察 | 刚刚看 PatchPal 的 status page，台湾这边有两次 timeout，第二次大概持续了八秒。 | 背景 |
| E-MIX-03 | 边想边说 | 我怀疑 WebSocket 的 backoff 设太短。嗯，先别动 retry policy，可能是上一轮的 session 还没关。 | 安静 |
| E-MIX-04 | 边想边说 | 我本来想把 PatchPilot 的 onboarding 拆成两步。等等，可能先拿掉那个 modal，就不用多做一步了。 | 安静 |
| E-MIX-05 | 口述成稿 | 今天从工作室回来，我把手机调成 airplane mode。一路没有通知，反倒听清楚了鞋底踩着碎石的声音。 | 安静 |
| E-MIX-06 | 口述成稿 | 那天的 soundcheck 一直拖到天黑。我们收好线材走出去，才发现外面的人已经把灯一盏盏点起来了。 | 背景 |
| E-MIX-07 | 行动项 | 周五中午前把 rollout notes 发给 Maya，别发 draft numbers。日期先照原计划写，不用改成下周。 | 安静 |
| E-MIX-08 | 行动项 | 明天帮我问林月明，PatchPal 的 invoice 有没有开。先用 Slack 问，别把 billing details 贴到公开频道。 | 安静 |

## 无语音样本

每条约 10 秒。期间别说话。

| 编号 | 录什么 |
| --- | --- |
| C-NS-01 | 安静室内 |
| C-NS-02 | 风扇或空调声 |
| E-NS-01 | 安静室内，重新录一条 |
| E-NS-02 | 键盘轻敲 |
| E-NS-03 | 室内翻纸 |
| E-NS-04 | 风扇或空调声，和校准条分别录制 |

## 切片补充稿

按 `X` 编号另存，先单独跑。操作说明和标签留在样本记录里。基础包的编号和计分保留，扩充后的正式验收集另定版本。

| 编号 | 录音稿 | 录制方式和标签 |
| --- | --- | --- |
| X-MIX-01 | 我想先用 LangGraph 搭一个 multi-agent workflow。We should measure the latency before adding another step. 然后把结果贴到项目笔记。 | 用正常语速在两种语言间切换。 `code_switching` `sentence_switch` `technical_terms` |
| X-MIX-02 | 把 timeout 设成一千五百 milliseconds，temperature 设成零点三。先跑 staging，别动 production。 | 一气呵成，保留轻微键盘背景声。 `code_switching` `embedded_english` `numbers` `background_noise` |
| X-MIX-03 | 嗯，就是我本来想周三发给 Maya。等等，改成周四下午三点，先别发 invoice。 | 比平常略快，照实保留重复和改口。 `code_switching` `fast_speech` `self_correction` `dictionary_target` |
| X-ZH-01 | 收到。 | 完整说完立刻停录。 `very_short` `immediate_stop` |
| X-ZH-02 | 帮我记一下，周四请林月明先清点三十六份样品，结果只发给我。 | 把「林月宁」留在词表，听实际说的「林月明」。 `dictionary_near_match` `numbers` |
| X-EN-01 | The address is example dot com slash docs. Keep the API token out of the shared note. | 按稿读出 URL，实际输出格式另核对。 `url` `abbreviations` |
| X-MIX-04 | 先请 PatchPal 的 support 帮忙查一下。 我们还是等他们确认之后，再通知 Maya。 | 两句之间停约五秒再继续。 `code_switching` `long_pause` `dictionary_near_match` `dictionary_target` |
| X-MIX-05 | 先讲讲这周的 rollout。星期一我们把 onboarding 搬到新的 flow，本来以为大半天就能做完，但 support 收到了好几份一样的反馈。用户看得到按钮，却不知道按下去以后会发生什么。I think the wording is part of the problem. 所以我想先把第一步改简单一点，再看下一次 demo。最后记一下，周五只演示已经稳定的部分。 | 从这段继续自然说约一分钟，停录后按实录核对逐字稿。 `long_monologue` `code_switching` `sentence_switch` |

## 录完以后

逐条听录音，标实际逐字稿、关键片段和可接受写法。稿子里没有说出的内容不进参考。保存原始音频、评分用音频和版本化的 manifest。至少记录样本编号、校准／验收／切片、匿名说话人、语种、用例、环境、`tags`、音频路径、参考逐字稿、关键片段以及获准回放的范围。[切片规则](development-design.md#覆盖维度与切片)

个人词典实验建议用 `Maya`、`林月宁`、`橘子巷`、`PatchPilot`、`WebSocket`。两组保留相同预设热词，只切换这份个人词表。用 `Mia`、`林月明`、`PatchPal` 样本检查误触发，其他句子也参加退化比较。标注和词表在看到验收结果前冻结。新增 Provider 用同一验收集、评分规则和可比的配置，按实际支持语种报告适用子集。需要重新调参时使用校准集。

首轮可以由一位说话人完成，用于 Pomelo 的初版对照。正式留出集另收未公开的新素材。要判断语种或口音的普遍表现，还要补不同说话人。[测试集设计](development-design.md#测试集怎么建)

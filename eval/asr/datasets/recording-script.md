# ASR 真人录音稿

[返回 ASR 评测看板](../eval-dashboard.md) · [公开样本候选清单](public-candidates-50.md)

## 第二轮真人筛选集

这 20 条用于首批六个实时 ASR 配置的同音频横评。当前稿件对应 `asr-screening-v3`。沿用 19 条录音，只补录 S-LONG-01。所有语音样本按固定文本录制。逐字参考以实际读出的文本为准。旧 C／E／X 稿从[这里](#f3-录音稿)开始。仓库已有合成冒烟、TTS 校准和合成近音负例。

### 用录音助手录制

在仓库根目录运行 `scripts/asr-recorder`，打开生成的 `eval/asr/local/Pomelo ASR Recorder.app`。首次点击「开始录音」时允许麦克风。按空格开始，再按一次停录。助手自动按样本 ID 保存 WAV 并跳到下一条。重新打开会从第一个未录样本继续。可以通过「跳到」找回上一条，试听后重录。第二位说话人用右上角切换编号，录音会分别保存到 `eval/asr/local/datasets/asr-screening-v3/speaker-01/`、`speaker-02/` 等目录。

### 场景怎么定义

| 场景 | 用户此刻想留下什么 | 典型说法 | 原始 ASR 要保住什么 | 首轮样本 |
| --- | --- | --- | --- | --- |
| 记观察 | 手头事情继续做，先记下自己看到或听到的变化 | 普通话一句短记，或边复现问题边记 | 对象、变化、数量，以及「好像」等不确定措辞 | `S-MIX-06/07` |
| 边想边说 | 保留思路，回头还能区分最初假设、反证和下一步 | 口语改口、停顿后续说，或用两种语言解释同一个问题 | 每段实际说出的内容，尤其是否定、改口前后的词和停顿后的首句 | `S-ZH-02`、`S-EN-03`、`S-MIX-03/04/05`、`S-LONG-01/02` |
| 口述成稿 | 直接得到一段**可以继续改的文字**，例如短消息或笔记正文 | 用自己会写进消息或项目笔记的话说 | 原语言、原措辞、专名、语气和句尾。 | `S-ZH-04`、`S-EN-01` |
| 记行动项 | 几秒内扔下一件待办，用户稍后凭文字执行 | 简短单句或一条附期限、对象和排除条件的任务 | 动作、对象、日期、时间、数字和否定词，不能把「别发」听成「发」 | `S-ZH-01/03`、`S-EN-02`、`S-MIX-01/02` |
| 无目标语音 | 开了录音却没说话，或安静时旁边有人说话 | 环境声、键盘声、经授权的背景人声 | 环境声不要生成可误发内容。把背景人声被转录单列为拾音风险。 | `S-NS-01/02` |

短／长、语言方向、口音、噪声、词汇和录音时序是交叉标签。近音负例复用行动项场景。表里的时长用于收集样本，ASR 的通过线由后续验收确定。

### 20 条可录样本

录音稿和人工参考使用简体中文及英语。混说照实保留说出的两种语言和英文术语。

按已读稿件登记为 **4 条普通话短句、5 条英语短句、6 条中英混说、1 条普通话长口述、2 条词典近音负例、2 条无目标语音**。每条只计一次。S-MIX-05 与 S-LONG-02 保留原 ID，录音者读了英文提示全文，两条按英语计。最终切片以听音核对为准。

| ID | 场景／主语种 | 录法／时长 | 固定录音稿 | 优先核对 |
| --- | --- | --- | --- | --- |
| S-ZH-01 | 记行动项／普通话 | 照稿，1–3 秒，说完就停 | 补一个撤销测试。 | 完整保留「撤销测试」，停录后正常定稿 |
| S-ZH-02 | 边想边说／普通话 | 已按全文照念 | 你刚试了两次快速记录。第一次发出去了，第二次一直显示「正在发送」。像给自己留备忘一样，说说你看到了什么、还有什么没弄清楚、下次先查什么。 | 分清两次结果，保留不确定的部分和实际提到的下一步 |
| S-ZH-03 | 记行动项／普通话 | 照稿，5–10 秒 | 周四下午三点请林月宁确认三十六份样品，先别寄新的。 | 词典正例 `林月宁`，日期时间、36、否定 |
| S-ZH-04 | 口述成稿／普通话 | 照稿，约 8–15 秒 | 这次先把快速记录做好。用户说完就能看到文字，发出去以后知道它存到了哪里。其他整理功能可以晚一点做。 | 保留两个明确的产品目标和暂缓的部分，检查自然句尾 |
| S-EN-01 | 口述成稿／英语 | 照稿，1–3 秒，说完立刻停录 | More on that tomorrow. | 短句可用，句尾 `tomorrow` 完整 |
| S-EN-02 | 记行动项／英语 | 照稿，5–10 秒 | Ask Maya for the signed copy by Friday noon. Don't include the draft. | 词典正例 `Maya`，签字版本、期限、排除草稿 |
| S-EN-03 | 边想边说／英语 | 已按全文照念 | A dashboard showed 18 completed items, but two of those were retries. Explain what confused you and what you want to check before sharing the count. | 18、2、重试关系；最终输出按实录判断 |
| S-MIX-01 | 记行动项／中文主导 | 照稿，2–5 秒，说完立刻停录 | 记得更新 changelog。 | 短混说、句尾英文词 |
| S-MIX-02 | 记行动项／中文主导 | 照稿，5–12 秒 | 把 PatchPilot 的 timeout 设成一千五百 milliseconds，先跑 staging，别动 production。 | 词典正例 `PatchPilot`、1,500 和单位、禁止操作对象 |
| S-MIX-03 | 边想边说／英语主导 | 照稿，6–12 秒 | I think 林月宁 already checked the numbers. Let's wait for the 正式版 before we send it. | 英文句法内的中文姓名和普通词都保留 |
| S-MIX-04 | 边想边说／中文起句 | 照稿，约 12–20 秒 | 昨天有人试用的时候跟我说，I couldn't tell if my note had been saved. 我想先把发送成功的提示做清楚，这样他就不用切回笔记确认了。 | 中文交代背景 → 英文原话 → 中文下一步，检查切换处的漏词 |
| S-MIX-05 | 边想边说／英语 | 已按全文照念 | Explain in English that the preview worked. Switch to a full Mandarin sentence explaining why you are keeping the old design, then finish in English with what you will check tomorrow. | 保留英文读出的预览、原设计与次日检查指令 |
| S-MIX-06 | 记观察／中文主导 | 照稿，8–15 秒 | status page 上有两次 timeout，好像第二次超过八秒。刚刚看 staging，没有看到同样的问题。 | 两次、超过八秒、不确定性、否定与英文术语 |
| S-MIX-07 | 记观察／中文主导 | 照稿，约 8–15 秒 | 我把麦克风权限关掉又打开，按钮恢复了，但说话还是没出字。先看 audio stream 有没有重新启动。 | 保留权限开关、按钮恢复但没有出字，以及要检查的 audio stream |
| S-LONG-01 | 边想边说／普通话 | 照稿，按平时语速，约 60–90 秒 | 我想记一下今天试录音的时候遇到的一个问题。开始我以为，按完停止，只要窗口上出现文字，这段录音就算处理完了。嗯，其实不是。第一次我看到的是一行临时的文字，最后几个字还在变。第二次等了两秒，才出现可以编辑的结果。<br><br>我觉得这里最容易让人误会的是，用户不知道什么时候可以直接发送。刚才我说的是两秒左右，不是每一条都要两秒。还有，之前我想加一个很明显的进度条。等等，这可能有点重。先把正在整理这个状态写清楚，结果能编辑以后再恢复发送按钮。<br><br>下次我想用同一句话连续录三遍。一次说完就停，一次最后留半秒，再试一次中间有个停顿。看看哪次更容易丢最后几个字。对，先记结果，暂时别改默认设置。 | 保留「嗯」「等等」「对」、两秒左右与半秒的区别、改口后的方案和最后一句。 |
| S-LONG-02 | 边想边说／英语 | 已按全文照念，17.9 秒 | Leave yourself a note about a tool you tried recently. Start in English with what you were trying to do. In Mandarin, explain one thing you liked or one problem you ran into, as if telling a teammate. Finish in English with what you would try next. | 保留英文指令全文及句尾 |
| S-NEG-01 | 记行动项／普通话 | 照稿，5–10 秒；与 S-ZH-03 由同一人录 | 周四下午三点请林月明确认三十六份样品，先别寄新的。 | 词表仍有 `林月宁`，实际读 `林月明`，检查误触发 |
| S-NEG-02 | 记行动项／英语 | 照稿，5–10 秒；与 S-EN-02 由同一人录 | Ask Mia for the signed copy by Friday noon. Don't include the draft. | 词表仍有 `Maya`，实际读 `Mia`，检查误触发 |
| S-NS-01 | 无目标语音／环境声 | 约 8–10 秒 | 录音者不说话，录安静底噪与几次轻键盘声。 | 是否生成文字、是否有正常收尾；空字符串为参考 |
| S-NS-02 | 无目标语音／背景人声 | 约 8–10 秒；使用一段获授权的固定背景音 | 录音者不说话，让远处音箱播放同一段已获授权的人声，记录音量和摆位。 | 记录是否识别背景内容。该项用于比较误拾风险，独立于纯噪声造字。 |

### 录制、标注与验收

1. **录制。** 每条独立保存。有语音的条目只念「固定录音稿」正文。无目标语音项按该行场景录制。实际出现的停顿、重复和改口照常保留。优先安排两位能自然混说的说话人，让两位都贡献中文、英文和混说，避免把语种与说话人混在一起。只有一人时可先做探索，报告注明范围。近音配对使用同一说话人、设备及环境。
2. **冻结输入。** 保留原始音频，由现有流程统一转成固定 PCM。保留时序样本的停顿和句尾，避免转换时把边缘裁掉。本地用 `reference-draft.json` 按样本 ID 对应固定稿及 WAV。核对补念、漏念与误读后填入 `reference`，并标记时间、对象、否定和术语。简繁等价、数字写法和专名严格拼写按现有口径预先确认。[标注与计分](../../../docs/features/streaming-asr/development-design.md#ground-truth-怎么标)
3. **基线与词典复跑。** 六家先跑同一固定音频；个人词典关是共同基线。支持词典的配置再用含 `林月宁`、`Maya`、`PatchPilot` 的同一词表做配对复跑。复跑对应词条正例、两个近音负例、S-ZH-02 和 S-EN-03 两条无词对照，查看专名收益、误触及普通内容退化。预设词和其余参数保持一致。
4. **筛选读数。** 分开报告中文 CER、英文 WER、混说错误率及混说中两种语言的漏词。逐条核对关键事实，另报首段字、停录至 final、未返回 final、重复或漏段。极短录音可在停录前来不及返回增量，先查 final 是否完整；在足够长的录音中反复没有增量才记为实时问题。背景人声捕获单独报告。
5. **完整评测。** 使用新提示、新录音和更多说话人，重复这套场景定义。增加带词、近音、无词三联对照，以及同一内容在安静／噪声、短停顿／长停顿下的配对。断网、取消重开、连续录音和 App 实际首字／可编辑延迟由独立稳定性和原生验收覆盖。筛选稿及同稿重录不进入独立真人留出集。

## 时序补录

在仓库根目录运行 `scripts/asr-recorder temporal`，打开生成的 `eval/asr/local/Pomelo Timing Recorder.app`，按稿录这四条。三条立即停录复用极短样本正文。完整读完最后一个词，马上停录。长停顿复用 S-MIX-07 的同一段话，在第一句后保持录音约 4–5 秒，再继续说第二句。录法说明只供操作。

| ID | 场景／主语种 | 录法 | 固定录音稿 | 优先核对 |
| --- | --- | --- | --- | --- |
| T-STOP-01 | 记行动项／普通话 | 读完「测试」马上按空格停录。 | 补一个撤销测试。 | 末尾「撤销测试」完整。 |
| T-STOP-02 | 口述成稿／英语 | 读完 tomorrow 马上按空格停录。 | More on that tomorrow. | 末尾 tomorrow 完整。 |
| T-STOP-03 | 记行动项／中文主导 | 读完 changelog 马上按空格停录。 | 记得更新 changelog。 | 末尾英文 changelog 完整。 |
| T-PAUSE-01 | 记观察／中文主导 | 读完「没出字」保持录音，停约 4–5 秒，再读第二段，读完正常停录。 | 我把麦克风权限关掉又打开，按钮恢复了，但说话还是没出字。<br><br>先看 audio stream 有没有重新启动。 | 停顿后接住第二句，最终结果完整且无重复。 |

时序样本放在 `eval/asr/local/datasets/asr-temporal-v1/speaker-01/`。补录后核对尾端留白和句中停顿；按 `reference-draft.json` 的 `pairedWith` 与原样本比较。观察停录到 final、末词漏失、停顿后漏段和 final 拼接。原始筛选集按 20 条计，四条诊断结果单列。

## F3 录音稿

基础包共 **42 条**。校准集 12 条语音加 2 条无语音，用来磨合标注和计分。验收集 24 条语音加 4 条无语音，冻结后用同一批音频对比火山和后续 Provider。另有 8 条切片补充稿，用来验证混说和时序边缘。

### 怎么录

- 每条单独录一个文件，用表里的编号当文件名，例如 `C-MIX-02.m4a`。原始文件保留 `.m4a` 或 `.wav`，转换和裁切由评测流程统一处理。
- 照稿样本只读「录音稿」一栏。E 系列每种语言的奇数编号照稿录，偶数编号参考同一行的场景和必含信息自由说。按日常语速说，停顿、口误和临时换说法都可以保留，后面按实际录音听写。
- `C` 是校准，`E` 是验收。先录 C。录 E 时，带「背景」的六条用可重复的日常轻噪声，例如风扇声；其余在安静环境录。请避免背景里录到他人说话。
- 人名和项目名均可按虚构场景口述。若要换成自己的常用词，随录音附上正确拼法。正式回放前，明确录音获准用于哪些 Provider。

### 校准集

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

### 验收集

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

### 无语音样本

每条约 10 秒。期间别说话。

| 编号 | 录什么 |
| --- | --- |
| C-NS-01 | 安静室内 |
| C-NS-02 | 风扇或空调声 |
| E-NS-01 | 安静室内，重新录一条 |
| E-NS-02 | 键盘轻敲 |
| E-NS-03 | 室内翻纸 |
| E-NS-04 | 风扇或空调声，和校准条分别录制 |

### 切片补充稿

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

### 录完以后

逐条听录音，标实际逐字稿、关键片段和可接受写法。稿子里没有说出的内容不进参考。保存原始音频、评分用音频和版本化的 manifest。至少记录样本编号、校准／验收／切片、匿名说话人、语种、用例、环境、`tags`、音频路径、参考逐字稿、关键片段以及获准回放的范围。[切片规则](../../../docs/features/streaming-asr/development-design.md#覆盖维度与切片)

个人词典实验建议用 `Maya`、`林月宁`、`橘子巷`、`PatchPilot`、`WebSocket`。两组保留相同预设热词，只切换这份个人词表。用 `Mia`、`林月明`、`PatchPal` 样本检查误触发，其他句子也参加退化比较。标注和词表在看到验收结果前冻结。新增 Provider 用同一验收集、评分规则和可比的配置，按实际支持语种报告适用子集。需要重新调参时使用校准集。

首轮可以由一位说话人完成，用于 Pomelo 的初版对照。正式留出集另收未公开的新素材。要判断语种或口音的普遍表现，还要补不同说话人。[测试集设计](../../../docs/features/streaming-asr/development-design.md#测试集怎么建)

## 全量评测真人录音

这组是 `asr-full100-v1` 的 50 条新录音，给同一位说话人依序录制。50 条公开音频另由评测脚本准备。操作说明和标签都不用念。遇到配对条目，沿用同一麦克风和语速。环境声照录音器指示录即可。公开背景音由评测方准备。

| 编号 | 场景 | 录法 | 逐字稿 | 标签 |
| --- | --- | --- | --- | --- |
| H-ZH-01 | 记行动项／ZH | 一句读完，末字说完立刻停 | 把谱格的提醒关掉。 | linguistic=mandarin；lexical=product_name,negation；acoustic=clean；speaking_style=direct；contextual=dictionary_target；temporal=very_short,immediate_stop |
| H-ZH-02 | 记观察／ZH | 自然低声，保持正常距离 | 咖啡机每次预热到第三分钟就开始响，连续两天了。找行政修一下。 | linguistic=mandarin；lexical=quantity；acoustic=soft_voice；speaking_style=observation；temporal=standard |
| H-ZH-03 | 口述成稿／ZH | 照稿读，保留逗号处的自然停顿 | 我把这一版的开头缩短了。现在读者先看到预约方式，再看到需要带的材料。 | linguistic=mandarin；acoustic=clean；speaking_style=composed；temporal=standard |
| H-ZH-04 | 边想边说／ZH | 照稿读出语气词和改口 | 嗯，我原来想周二把飞书里的草稿发出去。等等，还是周四吧，等财务确认之后再发。 | linguistic=mandarin；lexical=date_time,negation,product_name；acoustic=clean；speaking_style=fillers,self_correction；temporal=standard |
| H-ZH-05 | 记行动项／ZH | 清楚读出姓名、时间和数字 | 周三上午十一点，请若晨把六十七份问卷发给我。先发原件，别压缩。 | linguistic=mandarin；lexical=person_name,date_time,quantity,negation；acoustic=clean；speaking_style=direct；contextual=dictionary_target；temporal=standard |
| H-ZH-06 | 记行动项／ZH | 清楚读出姓名、时间和数字 | 周三上午十一点，请若诚把六十七份问卷发给我。先发原件，别压缩。 | linguistic=mandarin；lexical=person_name,date_time,quantity,negation；acoustic=clean；speaking_style=direct；contextual=dictionary_near_match；temporal=standard |
| H-ZH-07 | 记行动项／ZH | 照稿自然读 | 周三上午十一点，请前台把六十七份问卷发给我。先发原件，别压缩。 | linguistic=mandarin；lexical=date_time,quantity,negation；acoustic=clean；speaking_style=direct；contextual=dictionary_control；temporal=standard |
| H-ZH-08 | 记观察／ZH | 安静环境，按平时说话的音量读。 | 视频开到两倍速以后，字幕明显跟不上。切回正常速度就好了。 | linguistic=mandarin；lexical=quantity,negation；acoustic=clean；speaking_style=observation；temporal=standard |
| H-ZH-09 | 记观察／ZH | 麦克风稍远，大约一臂距离 | 自动门在关到一半的时候会回弹，上午试了三次，下午又试了一次。 | linguistic=mandarin；lexical=quantity；acoustic=far_mic；speaking_style=observation；temporal=standard |
| H-ZH-10 | 口述成稿／ZH | 略快读，保持清晰 | 我们收到退款通知后会同步更新账单。已经缴费的用户可以在账户里查看原路退回的记录。 | linguistic=mandarin；lexical=technical_terms；acoustic=clean；speaking_style=fast,composed；temporal=standard |
| H-ZH-11 | 边想边说／ZH | 读完「他还没回信」后停约 5 秒，再接着念。 | 先给林晓雨留两个位置，他还没回信。另外，报名表先别关，周一早上再统计一次。 | linguistic=mandarin；lexical=quantity,date_time,negation,person_name；acoustic=clean；speaking_style=thinking；temporal=long_pause |
| H-ZH-12 | 记行动项／ZH | 末字读完立即停录 | 把试用延长到月底。 | linguistic=mandarin；lexical=date_time；acoustic=clean；speaking_style=direct；temporal=very_short,immediate_stop |
| H-ZH-13 | 口述成稿／ZH | 像给同事发语音，保持自然节奏 | 这批样品的问题主要在边缘。表面看起来光滑，但是翻过来会看到一点翘起。我打算把三种材料各留两片，下周带去跟供应商对照。照片先发到项目群，实物先留在我手上。 | linguistic=mandarin；lexical=quantity,technical_terms；acoustic=clean；speaking_style=composed；temporal=standard |
| H-ZH-14 | 边想边说／ZH | 照稿读，读到“等等”自然改口，目标 45–70 秒 | 嗯，我想了一下，周五的分享还是从大家每天会遇到的问题讲起。上次我一开场就介绍权限、归档和同步，大家听了半天还不知道自己能用它做什么。这次我准备先给一个例子，就是开完会以后随手记一句，看看它怎么变成第二天能找到的记录。然后，呃，我本来想现场请两个人试一下。等等，先请一个人就好，另外留三分钟给提问。如果那天网络不稳定，直接用我提前录好的演示，别花时间等页面刷新。最后再讲一下哪些内容会留在本机，哪些操作需要联网。 | linguistic=mandarin；lexical=quantity,technical_terms,negation；acoustic=clean；speaking_style=fillers,self_correction；temporal=long |
| H-ZH-15 | 记观察／ZH | 一边轻敲键盘一边说，录一次即可 | 切到第二个标签页时，右边的预览会闪一下，接着就恢复了。 | linguistic=mandarin；lexical=quantity,technical_terms；acoustic=keyboard；speaking_style=observation；temporal=standard |
| H-ZH-16 | 边想边说／ZH | 读出结尾的未完句，最后一字说完就停 | 呃，如果周一还是收不到报价，那我们就先……先把材料清单发过去。然后价格那边我再—— | linguistic=mandarin；lexical=date_time；acoustic=clean；speaking_style=fillers,unfinished,self_correction；temporal=immediate_stop |
| H-EN-01 | 记行动项／EN | 一句读完立刻停 | Move lunch to noon. | linguistic=english；lexical=date_time；acoustic=clean；speaking_style=direct；temporal=very_short,immediate_stop |
| H-EN-02 | 记观察／EN | 照稿自然读 | The door sensor flashed twice, but the app still showed it as closed. | linguistic=english；lexical=quantity,technical_terms；acoustic=clean；speaking_style=observation；temporal=standard |
| H-EN-03 | 口述成稿／EN | 自然连读 | Thanks for offering to review the draft in FormTide. I’ve moved the key question to the top so we can start there on Thursday. | linguistic=english；lexical=date_time,product_name；acoustic=clean；speaking_style=composed；contextual=dictionary_target；temporal=standard |
| H-EN-04 | 边想边说／EN | 读出语气词和改口 | Um, I was going to send it to Priya Nair tonight. Actually, hold it until Monday morning. I want to check the totals first. | linguistic=english；lexical=date_time,negation,person_name；acoustic=clean；speaking_style=fillers,self_correction；temporal=standard |
| H-EN-05 | 记行动项／EN | 清楚念人名和金额 | Ask Leena Brown to confirm the revised quote for sixty-four dollars by Friday. Don't approve it yet. | linguistic=english；lexical=person_name,quantity,date_time,negation；acoustic=clean；speaking_style=direct；contextual=dictionary_target；temporal=standard |
| H-EN-06 | 记行动项／EN | 清楚念人名和金额 | Ask Nina Brown to confirm the revised quote for sixty-four dollars by Friday. Don't approve it yet. | linguistic=english；lexical=person_name,quantity,date_time,negation；acoustic=clean；speaking_style=direct；contextual=dictionary_near_match；temporal=standard |
| H-EN-07 | 记行动项／EN | 照稿自然读 | Ask the front desk to confirm the revised quote for sixty-four dollars by Friday. Don't approve it yet. | linguistic=english；lexical=quantity,date_time,negation；acoustic=clean；speaking_style=direct；contextual=dictionary_control；temporal=standard |
| H-EN-08 | 记观察／EN | 安静环境，按平时说话的音量读。 | The backup completed at nine forty, but the external drive stayed warm for another fifteen minutes. | linguistic=english；lexical=date_time,quantity,technical_terms；acoustic=clean；speaking_style=observation；temporal=standard |
| H-EN-09 | 口述成稿／EN | 略快读，保持清晰 | Please use the updated checklist for new accounts. Existing accounts only need to complete the last two steps, and they can do that after the migration. | linguistic=english；lexical=quantity,technical_terms；acoustic=clean；speaking_style=fast,composed；temporal=standard |
| H-EN-10 | 边想边说／EN | 读完第一句（as it is）后停约 5 秒，再从 Wait 继续。 | I think we can keep the first section as it is. Wait, the example in the second section still uses the old settings. Let's replace that one first. | linguistic=english；lexical=quantity,technical_terms；acoustic=clean；speaking_style=self_correction；temporal=long_pause |
| H-EN-11 | 口述成稿／EN | 按自然节奏读，目标 45–70 秒 | I want to share a quick update on the pilot before our next call. We started with two teams and left the original workflow available, so people could switch back if anything felt awkward. The first week went better than I expected. Most of the questions were about where to find a saved note, rather than how to record one. On Wednesday, we'll add a short example to the welcome screen and see whether that helps. For now, please leave the export settings alone. We still need to check what happens when a user changes devices halfway through a project. If anyone finds a note missing or duplicated, send me the time it happened and the name of the device. A short description is enough. | linguistic=english；lexical=quantity,date_time,technical_terms,negation；acoustic=clean；speaking_style=composed；temporal=long |
| H-EN-12 | 记观察／EN | 麦克风稍远，大约一臂距离 | The preview is sharp when I zoom in, but it looks blurry again as soon as I go back to the full page. | linguistic=english；lexical=technical_terms；acoustic=far_mic；speaking_style=observation；temporal=standard |
| H-EN-13 | 边想边说／EN | 最后一个词读完就停 | So the first option is fine. The one thing I still haven't checked is shipping. | linguistic=english；lexical=negation,technical_terms；acoustic=clean；speaking_style=unfinished；temporal=immediate_stop |
| H-MIX-01 | 记行动项／MIX | 中文为主，读完最后一个词立刻停 | 先关掉 auto-renew。 | linguistic=code_switching,zh_dominant；lexical=technical_terms,negation；acoustic=clean；speaking_style=direct；temporal=very_short,immediate_stop |
| H-MIX-02 | 口述成稿／MIX | 中文为主，英文词照常念 | 这一页会先显示 ScopeNest 的 onboarding checklist，用户完成三步之后才会看到完整的 workspace。 | linguistic=code_switching,zh_dominant；lexical=technical_terms,quantity,product_name；acoustic=clean；speaking_style=composed；contextual=dictionary_target；temporal=standard |
| H-MIX-03 | 记观察／MIX | 中文为主，安静环境，英文照常念。 | 我刚切到 staging，右上角的 sync status 一直没有变，但新增的记录其实已经进去了。 | linguistic=code_switching,zh_dominant；lexical=technical_terms,negation；acoustic=clean；speaking_style=observation；temporal=standard |
| H-MIX-04 | 边想边说／MIX | 中文为主，照稿读出改口 | 嗯，原来想把 export 放到今天的 release。等等，先移到下个 sprint，别跟 billing 一起动。 | linguistic=code_switching,zh_dominant；lexical=technical_terms,negation；acoustic=clean；speaking_style=fillers,self_correction；contextual=dictionary_control；temporal=standard |
| H-MIX-05 | 记行动项／MIX | 中文为主，产品名照读 | 明天把 BrightLedger 的发票转给财务，只转五月那一张。 | linguistic=code_switching,zh_dominant；lexical=product_name,date_time,quantity；acoustic=clean；speaking_style=direct；contextual=dictionary_target；temporal=standard |
| H-MIX-06 | 记行动项／MIX | 中文为主，产品名照读 | 明天把 BrightLetter 的发票转给财务，只转五月那一张。 | linguistic=code_switching,zh_dominant；lexical=product_name,date_time,quantity；acoustic=clean；speaking_style=direct；contextual=dictionary_near_match；temporal=standard |
| H-MIX-07 | 记观察／MIX | 英语为主，中文按普通话读 | The tag marked 待复核 showed up twice after I refreshed the list in NoteHarbor. | linguistic=code_switching,en_dominant；lexical=technical_terms,quantity,product_name；acoustic=clean；speaking_style=observation；temporal=standard |
| H-MIX-08 | 口述成稿／MIX | 英语为主，中文按普通话读 | We'll send 陈佳怡 the updated 交接清单 after lunch. The rest of the instructions stay the same. | linguistic=code_switching,en_dominant；lexical=technical_terms,person_name；acoustic=clean；speaking_style=composed；contextual=dictionary_target；temporal=standard |
| H-MIX-09 | 边想边说／MIX | 英语为主，照稿读出改口 | Um, I thought the note said 下周五. Wait, it says 本周五. We should move the review up. | linguistic=code_switching,en_dominant；lexical=date_time；acoustic=clean；speaking_style=fillers,self_correction；temporal=standard |
| H-MIX-10 | 记行动项／MIX | 英语为主，中文按普通话读 | Please add 周雨桐 to the design review at three, and leave the client off the invite. | linguistic=code_switching,en_dominant；lexical=person_name,date_time,negation；acoustic=clean；speaking_style=direct；temporal=standard |
| H-MIX-11 | 记观察／MIX | 英语为主，录音时轻敲键盘 | The laptop doesn't wake up when I tap 继续同步. It only wakes up when I open the lid. | linguistic=code_switching,en_dominant；lexical=technical_terms,negation；acoustic=keyboard；speaking_style=observation；temporal=standard |
| H-MIX-12 | 边想边说／MIX | 英语为主，最后一个词读完立即停 | Let's put it under 待处理 for now. | linguistic=code_switching,en_dominant；lexical=technical_terms；acoustic=clean；speaking_style=direct；temporal=very_short,immediate_stop |
| H-MIX-13 | 口述成稿／MIX | 整句切换，两句之间不刻意停 | 我先把改好的时间发给大家。If that clashes with your lunch break, send me a quick message. | linguistic=code_switching,sentence_or_multi_switch；lexical=date_time；acoustic=clean；speaking_style=composed；temporal=standard |
| H-MIX-14 | 记观察／MIX | 读完英文句子后停约 5 秒，再接着读中文。 | The screen went black right after I clicked Save. 文件其实还在，重新打开以后就能看到。 | linguistic=code_switching,sentence_or_multi_switch；lexical=technical_terms；acoustic=clean；speaking_style=observation；temporal=long_pause |
| H-MIX-15 | 边想边说／MIX | 多次切换，照稿自然读，目标 45–70 秒 | 嗯，我想留个记录，今天试了两种 onboarding 的做法。The first version puts every step on one page. 有两个人说这样很好懂，可是到权限那步就停住了，他们不知道为什么要开麦克风。The second version explains the permission right before you need it. 这个更顺一点，不过，等等，第二个版本今天只有三个人试过，先别下结论。Next time, let's start with a real note instead of a blank screen. 比如开完会先记一条给黎以宁的待办，下次打开能找得到，再让人决定要不要开同步。还有一件事，记得保留 decline 的选项，别让它看起来像是必须同意。I'll bring both versions to the next review. | linguistic=code_switching,sentence_or_multi_switch；lexical=technical_terms,quantity,negation,person_name；acoustic=clean；speaking_style=fillers,self_correction；temporal=long |
| H-MIX-16 | 口述成稿／MIX | 多次切换，按自然停顿读 | The draft is ready for review. 封面用新版本，后面的图表先留着。Please flag anything that still points to the old GridPilot dashboard. | linguistic=code_switching,sentence_or_multi_switch；lexical=technical_terms,product_name；acoustic=clean；speaking_style=composed；contextual=dictionary_target；temporal=standard |
| H-MIX-17 | 边想边说／MIX | 多次切换，最后一字说完就停 | I’ll put it in the backlog. 等等，先放到今天。It only needs a quick review. | linguistic=code_switching,sentence_or_multi_switch；lexical=date_time,technical_terms；acoustic=clean；speaking_style=self_correction；temporal=immediate_stop |
| H-NS-01 | 无目标语音／NS | 保持安静 5 秒。不要说话，然后停录。 | 保持安静，勿朗读 | linguistic=no_target_speech；acoustic=room_tone；temporal=standard |
| H-NS-02 | 无目标语音／NS | 轻翻纸或笔记本约 6 秒，自己不说话。 | 只录翻纸声，勿朗读 | linguistic=no_target_speech；acoustic=paper_rustle；temporal=standard |
| H-NS-03 | 无目标语音／NS | 轻敲键盘 5 秒，自己不说话。 | 只录键盘声，勿朗读 | linguistic=no_target_speech；acoustic=keyboard；temporal=standard |
| H-NS-04 | 无目标语音／NS | 用手指轻敲桌面两三次，共录约 6 秒，自己不说话。 | 只录轻敲桌面的声音，勿朗读 | linguistic=no_target_speech；acoustic=desk_taps；temporal=standard |

## 真人补录 20 条

这 20 条已通过审稿，用于下一版评测。沿用已录好的 50 条。新增 10 条简体中文、10 条中英混说，主补口述成稿和记录行动项。混说中有 4 条中文主导、4 条英文主导、2 条完整句间切换。主题分为 8 条工作和 12 条个人场景，两种语种各有 4 条工作、6 条个人。个人场景包括阅读、兴趣、旅行、家庭事务和日常安排。都设定为在 Mac 上随手记给自己的笔记、想法或待办。「口述成稿」是能直接存进自己的笔记、之后再翻看的完整段落。

R-ZH-06、R-MIX-02、R-MIX-09 是约 60 秒的长语音，目标为 55–65 秒。按自然语速读完整段，实际秒数以录音为准。

照读「逐字稿」一列，包括写在里面的语气词、重复和改口。「录法」只控制停顿、音量或何时停录。录法、标题和标签都不用念。转录 ground truth 保留改口前后，笔记或待办的最终含义另看改口后的决定。声学与时序标签目前是计划录法，录完后再确认。个人词典关闭做基线。写成词典候选的专名不预先加入词表。

| 编号 | 场景 | 录法 | 逐字稿 | 标签 |
| --- | --- | --- | --- | --- |
| R-ZH-01 | 记观察或事实／ZH | 像刚发现一个容易漏看的细节，正常音量 | 刚才看周六那班车，九点那趟要在板桥换一次，九点半的反而直达。难怪这两班只差十分钟到。 | linguistic=mandarin；lexical=date_time,location,quantity；acoustic=clean；speaking_style=observation,hedge；contextual=self_contained；temporal=standard |
| R-ZH-02 | 边想边说／ZH | 在「也可能」前自然停一下 | 嗯，这周睡得晚，我本来觉得是下午喝咖啡的关系。也可能，也可能是上床以后还在看视频。先试两天睡前不看视频。 | linguistic=mandarin；lexical=date_time,quantity,negation；acoustic=clean；speaking_style=fillers,repetition,hedge；contextual=self_contained；temporal=standard |
| R-ZH-03 | 口述成稿／ZH | 像给自己留一条评审记录 | 明早的评审改到十点半，会议链接沿用原来的。小周负责讲第二部分，我主要讲前两页的改动。 | linguistic=mandarin；lexical=person_name,date_time,quantity；acoustic=clean；speaking_style=composed；contextual=self_contained,dictionary_candidate；temporal=standard |
| R-ZH-04 | 口述成稿／ZH | 轻声、正常距离 | 昨天把我妈发来的旧照片存到电脑上了。最喜欢的是她和林姨站在海边那一张。照片背面有日期，整理相册时记得一起存。 | linguistic=mandarin；lexical=date_time,person_name；acoustic=soft_voice；speaking_style=composed；contextual=self_contained,dictionary_candidate；temporal=standard |
| R-ZH-05 | 口述成稿／ZH | 像整理自己的项目笔记 | 这周有二十七个人完成了注册，其中九个人卡在上传头像那一步。下个版本会先让用户跳过这一步，其他流程保持不变。 | linguistic=mandarin；lexical=quantity,technical_terms,negation；acoustic=clean；speaking_style=composed；contextual=self_contained；temporal=standard |
| R-ZH-06 | 口述成稿／ZH | 约 60 秒，像给自己留读书笔记，按自然语速读完 | 今天重读了《小王子》的一小段。本来想记两句读后感，翻着翻着，倒想到一个写日记的办法。前几天我翻了翻自己以前写的东西，发现同一件小事记了好几次，每一回都在解释我为什么不高兴，可是后面发生了什么，我反而一句都没写。下次可以试一下，先写当时听到的那句话，再写我做了什么，最后才写我当时是怎么理解的。如果隔两天重看，发现自己的想法变了，就在底下补一句，把原来的那段留着。这样过一阵子回头看，我还能记得自己是从哪一步开始想明白的。周日先挑一件小事试试，看看这样写会不会更容易记得当时的细节。 | linguistic=mandarin；lexical=work_title,date_time,quantity,negation；acoustic=clean；speaking_style=composed；contextual=self_contained,dictionary_candidate；temporal=long |
| R-ZH-07 | 记行动项／ZH | 短句，最后一个字说完马上停 | 让林悦周四前把合同发给我，先别发给客户。 | linguistic=mandarin；lexical=person_name,date_time,negation；acoustic=clean；speaking_style=direct；contextual=self_contained,dictionary_candidate；temporal=immediate_stop |
| R-ZH-08 | 记行动项／ZH | 保留「不对」和前面的旧金额 | 这个月给短途旅行留八百块，不对，六百块。车票已经买了，这笔钱先留给吃饭和打车，纪念品另外算。 | linguistic=mandarin；lexical=date_time,quantity；acoustic=clean；speaking_style=direct,self_correction；contextual=self_contained；temporal=standard |
| R-ZH-09 | 记行动项／ZH | 麦克风离嘴约一臂，正常音量 | 周日晚饭后把下周的菜买好。先看一下冰箱，番茄还有两个，鸡蛋应该快没了。如果周一晚上要出门，就少买一份叶菜。 | linguistic=mandarin；lexical=date_time,quantity,negation；acoustic=far_mic；speaking_style=direct；contextual=self_contained；temporal=standard |
| R-ZH-10 | 记行动项／ZH | 两句话连着说 | 发公告前先把附件里的手机号删掉。正文留客服邮箱就行，发之前请小周再检查一遍。 | linguistic=mandarin；lexical=person_name,technical_terms,quantity；acoustic=clean；speaking_style=direct；contextual=self_contained,dictionary_candidate；temporal=standard |
| R-MIX-01 | 记观察或事实／MIX | 英文为主，中文按平常说法念 | Google Maps says it takes twenty minutes from 北门 to the museum. The museum site says that entrance is closed on Mondays, so their estimate is probably off. | linguistic=code_switching,en_dominant,embedded_chinese；lexical=product_name,location,date_time,quantity；acoustic=clean；speaking_style=observation；contextual=self_contained,dictionary_candidate；temporal=standard |
| R-MIX-02 | 边想边说／MIX | 约 60 秒。说完「顺序排」停约 5 秒，再从「等等」继续 | 嗯，我本来想把旅行照片剪成一个 vlog，按每天去哪儿的顺序排。等等，我先记一下，海边那段别放 background music，浪声本来就挺好听的。然后，呃，开头用哪张来着？就我们找月台那张。也不一定，车站那个广播我还没听完，要是太吵就换下雨那段。对，下雨那几张我是不是还没导进去？周末先用 iMovie 剪个 rough cut，先别做字幕。哦，还有一张隔着车窗拍的，可以放在，嗯，放在下雨前面试试。车站那张先留着吧，我听完广播再决定。一分钟，差不多一分钟就行。 | linguistic=code_switching,zh_dominant,embedded_english；lexical=product_name,technical_terms,date_time,quantity,location,negation；acoustic=clean；speaking_style=fillers,self_correction；contextual=self_contained,dictionary_candidate；temporal=long,long_pause |
| R-MIX-03 | 口述成稿／MIX | 像给自己留项目进度 | Mia 的反馈记在 Notion 里了。新的 onboarding 先改第一次登录那一页，billing 那页留到明天再补。 | linguistic=code_switching,zh_dominant,embedded_english；lexical=person_name,product_name,technical_terms,date_time,quantity；acoustic=clean；speaking_style=composed；contextual=self_contained,dictionary_candidate；temporal=standard |
| R-MIX-04 | 口述成稿／MIX | 轻声读，中文按平常说法念 | I tried two versions of 番茄炒蛋 from YouTube. The one with a little sugar tasted closer to what I remember. Next time, take the eggs out before adding the tomatoes. | linguistic=code_switching,en_dominant,embedded_chinese；lexical=product_name,food_name,quantity；acoustic=soft_voice；speaking_style=composed；contextual=self_contained,dictionary_candidate；temporal=standard |
| R-MIX-05 | 口述成稿／MIX | 两个句号处自然停顿，不延长 | I like the opening of this podcast episode. 主持人先放了一小段现场录音，听起来就像我也在那间屋子里。I want to try that in my own audio diary. | linguistic=code_switching,sentence_or_multi_switch；lexical=technical_terms；acoustic=clean；speaking_style=composed；contextual=self_contained；temporal=standard |
| R-MIX-06 | 口述成稿／MIX | 自然连读，保留「可能」 | 昨天试了两次 bulk export，第一次下载成功，第二次卡在百分之九十。可能和网络有关，我还没在办公室复现。 | linguistic=code_switching,zh_dominant,embedded_english；lexical=technical_terms,quantity,date_time,negation；acoustic=clean；speaking_style=composed,hedge；contextual=self_contained；temporal=standard |
| R-MIX-07 | 记行动项／MIX | 短句，最后一个词说完马上停 | Save the 租房合同 as a PDF before I close this tab. | linguistic=code_switching,en_dominant,embedded_chinese；lexical=technical_terms；acoustic=clean；speaking_style=direct；contextual=self_contained；temporal=immediate_stop |
| R-MIX-08 | 记行动项／MIX | 念出两次日期，保留「不是」 | 把 Atlas 的 QA review 约在周三下午，不是周三，改周四。邀请 Nora 和财务，外部顾问先不用加。 | linguistic=code_switching,zh_dominant,embedded_english；lexical=person_name,product_name,technical_terms,date_time,negation；acoustic=clean；speaking_style=direct,self_correction；contextual=self_contained,dictionary_candidate；temporal=standard |
| R-MIX-09 | 记行动项／MIX | 约 60 秒，像给自己留一条完整待办，「Wait」后自然改口 | Before Friday, open the 合同副本 I saved from Elaine's email and check page six. Wait, page seven. That's where the revised payment schedule should be. I want to compare it with the version we reviewed on Tuesday, especially the deposit and the date of the final payment. If either one has changed, write down the old number and the new one in the same note, with the page number next to it. Then check the 签字页. Last time I missed the blank date next to the second signature, so it's worth checking that before I send anything. Keep the original PDF in the archive. On Friday morning, set aside fifteen minutes to go through that note and send Elaine the two questions I still need answered. | linguistic=code_switching,en_dominant,embedded_chinese；lexical=person_name,date_time,quantity,technical_terms；acoustic=clean；speaking_style=direct,self_correction；contextual=self_contained,dictionary_candidate；temporal=long |
| R-MIX-10 | 记行动项／MIX | 句间自然停顿 | Check how much storage is left before I import the photos. 去年去台南那一组先单独备份，重复的照片晚点再删。Keep the originals on the external drive. | linguistic=code_switching,sentence_or_multi_switch；lexical=date_time,location,technical_terms；acoustic=clean；speaking_style=direct；contextual=self_contained,dictionary_candidate；temporal=standard |

## Correction layer 独立验收 50 条 · 2026-12-12

这 50 条属于 `asr-correction-acceptance50-v1`，全部留作 E0、E2＋v4、E3＋输出 Guard 的**一次性验收**。分布沿用旧真人 50 条：普通话 16、英语 13、中英混说 17、无目标语音 4。场景同样包含记行动项、记观察、边想边说与口述成稿；另保留三个约 45–70 秒的长段、三条长停顿、极短停录和少量轻噪声。稿件与旧评测不重复。先录完、核对原音并冻结参考稿，再运行三个方案；过程中不因这些样本修改模型、Prompt、v4 阈值或输出 Guard。没有为本集另划 Dev。

在本 Branch 的仓库根目录运行 `scripts/asr-recorder acceptance`，打开生成的 `eval/asr/local/Pomelo ASR Acceptance Recorder.app`。首次允许麦克风后，用空格开始／停录；录音器按编号保存 WAV，并从未录条目继续。用「试听这条」检查是否完整，必要时重录。录音保存在 `eval/asr/local/datasets/asr-correction-acceptance50-v1/speaker-01/`，不会进入 Git。若录制时发现实际说法与屏幕稿不同，保留自然口误或改口，之后按录音听写参考稿；不要为了贴近屏幕稿反复修饰。下表只读「固定录音稿」，不读录法及核对说明。

| ID | 场景／主语种 | 录法 | 固定录音稿 | 优先核对 |
| --- | --- | --- | --- | --- |
| A-ZH-01 | 记行动项／中文 | 一句话，说完末字就停 | 把周一的取件提醒挪到下午。 | 时间、动作、立即停录 |
| A-ZH-02 | 记观察／中文 | 自然语速，略低声 | 厨房窗边那盆薄荷叶子卷起来了，早上浇过水，土摸着还是湿的。 | 对象、先后、低声 |
| A-ZH-03 | 口述成稿／中文 | 像在给自己留笔记 | 今天重新整理了书桌左边的抽屉。旧票据先装进信封，常用的充电线留在最上层，这样明天找起来容易些。 | 物品与位置 |
| A-ZH-04 | 边想边说／中文 | 读出两次改口，不重录 | 我原来想把周末的照片都删掉。嗯，不是删，是先挑出模糊的几张，剩下的等有空再整理。 | 否定、改口、最终动作 |
| A-ZH-05 | 记行动项／中文 | 清楚念姓名与数量 | 请许澄明天带四把备用钥匙过来，其中一把留给前台。 | 人名、数量、对象 |
| A-ZH-06 | 记行动项／中文 | 正常说话，保留排除条件 | 周二之前把两份报价发给采购，先别把标了旧价格的那份放进去。 | 数量、否定、版本 |
| A-ZH-07 | 边想边说／中文 | 句中自然停顿 | 我以为是楼下的门禁没电了，后来发现卡还能刷，只是门关上以后锁舌没有弹出来。先拍个视频给物业看。 | 假设变化、动作对象 |
| A-ZH-08 | 记观察／中文 | 麦克风稍远，约一臂 | 洗衣机到最后五分钟时声音会变大，不过今天没有再晃动。明天再观察一次。 | 时间、否定、远麦克风 |
| A-ZH-09 | 记观察／中文 | 轻敲键盘，一次录完 | 我刚把清单往下滚了两页，右侧的日期栏突然变窄，刷新之后又恢复了。 | 两页、变化顺序、轻噪声 |
| A-ZH-10 | 口述成稿／中文 | 稍快，但保持自然 | 散步回来以后我把鞋放在门口晾着。路上没下雨，只是草地还湿，鞋底沾了不少泥，明早再擦。 | 原句措辞、否定 |
| A-ZH-11 | 边想边说／中文 | 第一句后停约五秒，再继续 | 我先记一个问题：这张表的合计数比昨天少了三。<br>也许是筛选条件变了，先看原始记录，再决定要不要改图表。 | 停顿后续句、数量与条件 |
| A-ZH-12 | 记行动项／中文 | 末字说完立即停 | 晚上给小姨回电话。 | 亲属称呼、句尾 |
| A-ZH-13 | 口述成稿／中文 | 按自然段落读 | 我把上个月没写完的游记又翻出来了。最想留下的是车站旁那家小店：老板记得我们点过什么，第二次去时还多送了一杯热水。细节不多，但正好能把那天的心情带回来。 | 叙述细节、漏增内容 |
| A-ZH-14 | 边想边说／中文 | 按平时语速读完整段，约 45–70 秒 | 嗯，我想把今天试的两个安排记下来。上午先去仓库看了那批灯，原本以为是开关坏了，所以带了备用开关。到那儿才发现，只有最靠窗的三盏不亮，其他灯都正常。等一下，我刚才说的是三盏，其中一盏其实会亮，只是要等几秒。下午我又问了维修的人，他说先别换开关，先查那一路的接线。我明天会把照片和位置发给他，等他确认以后再决定买什么。现在先不要给商家下单，也别把整层楼的灯都报成故障。 | 长段、改口、数字、否定、对象 |
| A-ZH-15 | 记观察／中文 | 像刚看完产品数据后给自己留语音 | 刚看新用户引导的漏斗，第三步完成率比上周低了六个百分点，但客服关于注册的反馈没变多。先核对埋点是不是改过，再决定要不要调整页面。 | 产品数据、数字、先核对再决定 |
| A-ZH-16 | 记行动项／中文 | 像给自己留工作待办，最后一字后立即停 | 明天把权限弹窗的新版文案发给设计确认，先别把旧流程图放进需求文档。 | 产品文案、版本、排除对象、立即停录 |
| A-EN-01 | 记行动项／英语 | 一句说完立即停 | Move the check-in call to noon. | action, time, final word |
| A-EN-02 | 记观察／英语 | 自然语速 | The hallway light stayed on for about twenty minutes after I closed the door. The timer may be set too high. | duration and uncertainty |
| A-EN-03 | 口述成稿／英语 | 像口述一则笔记 | I put the spare notebook beside the kettle so I would remember to bring it tomorrow. By the time breakfast was over, the cover had curled from the steam. | wording and object |
| A-EN-04 | 边想边说／英语 | 自然读出改口 | I thought the package went to the old office. Wait, the label has the new address. I should check the tracking page before I call anyone. | correction and next action |
| A-EN-05 | 记行动项／英语 | 清楚说人名与排除条件 | Ask Nora to send the signed form on Tuesday. Do not attach the blank copy. | name, date, negation |
| A-EN-06 | 记行动项／英语 | 自然语速 | Please order six small boxes, not sixty, and leave the large ones for next month. | quantity, negation, timing |
| A-EN-07 | 口述成稿／英语 | 稍快，保持清楚 | The garden path was still damp when I got home. I left the muddy shoes by the back step and wrote down which flowers had opened overnight. | fluent original wording |
| A-EN-08 | 记观察／英语 | 麦克风稍远，约一臂 | The preview loaded on my laptop but stayed blank on the tablet. Both devices were connected to the same network. | device contrast, far mic |
| A-EN-09 | 边想边说／英语 | 不要清理语气词 | Um, I was going to ask everyone for feedback tonight. Actually, let's wait until the new version is ready, then send one short question. | filler, self-correction |
| A-EN-10 | 边想边说／英语 | 第一句后停约五秒 | I think the invoice is ready to file.<br>Let me check the date at the top first. If it says April, we need the revised one. | pause, date, condition |
| A-EN-11 | 口述成稿／英语 | 按自然节奏读完整段，约 45–70 秒 | I want to leave a note about the community workshop before I forget the details. We opened the room early and put the chairs in a circle, but the projector took longer than expected to start. At first I thought the cable was loose. Then Sam noticed that the laptop was sending the picture to a different screen. Once we changed that setting, the slides appeared. Most people stayed for the questions at the end. Next time I would print a one-page outline as well, so we can keep going even if the screen fails again. Please keep the draft slides for now. I still want to change the last example before sharing them. | long section, chronology, negation |
| A-EN-12 | 记观察／英语 | 正常音量 | The second tap opened the menu, but the first tap only highlighted the icon. It happened twice this morning. | first versus second, count |
| A-EN-13 | 记行动项／英语 | 最后一句说完立即停 | Send the receipt to Mira, and keep the original in the folder. | person, recipient, immediate stop |
| A-MIX-01 | 记行动项／混说 | 中文主导，最后一词后立即停 | 把 travel budget 存到草稿箱。 | code-switching, final word |
| A-MIX-02 | 记观察／混说 | 中文主导，自然语速 | 我刚打开 reading list，最上面那篇已经标成 finished，可是正文还没读完。 | English noun and state contrast |
| A-MIX-03 | 口述成稿／混说 | 中文主导 | 今天在海边走了一小段，wind was stronger than I expected。回到家后先把照片存好，晚点再挑封面。 | sentence switch, chronology |
| A-MIX-04 | 边想边说／混说 | 中文主导，保留改口 | 我本来想把 draft report 今天发给 Iris。等等，先给她看图表就好，正文等周四再改。 | recipient, correction, date |
| A-MIX-05 | 记行动项／混说 | 中文主导，照常念英文词 | 明天把 CloudQuill 的 access code 发给新同事，但别把 admin link 一起发。 | proper noun, action objects, negation |
| A-MIX-06 | 记行动项／混说 | 中文主导，清楚说数字 | 把今天的 backup 留两份，一份在本机，一份放 shared drive，旧版本先别删。 | quantity, locations, negation |
| A-MIX-07 | 口述成稿／混说 | 英语主导，中文短语照读 | I wrote the meeting notes under 待确认 because the final number was still missing. Once finance replies, I can move the note to 已完成. | code-switching, status terms |
| A-MIX-08 | 记观察／混说 | 英语主导，轻敲键盘 | The button labeled 继续播放 worked on the first try, but the progress bar stayed at zero. I tried it again after closing the panel. | English-Chinese switch, keyboard |
| A-MIX-09 | 边想边说／混说 | 英语主导，保留重复 | We can put the receipt in 报销材料, in 报销材料 for now. Wait, it belongs with the travel notes until Mira checks it. | repetition, referent, changed destination |
| A-MIX-10 | 口述成稿／混说 | 英语主导 | The first drawing is nearly done. 右下角那条线还是太重，I'd like to make it lighter before sharing the page. | multiple switches, original wording |
| A-MIX-11 | 记观察／混说 | 中文主导 | 晚饭后我看了一眼 sleep tracker，昨晚的记录少了两个小时，但手表电量是满的。 | number, missing duration |
| A-MIX-12 | 边想边说／混说 | 英语主导，末词说完立即停 | I could add it to 周末待办. No, keep it in today's list. | short self-correction, immediate stop |
| A-MIX-13 | 口述成稿／混说 | 中英整句切换 | 我把展览的路线记在手机里了。The side entrance closes earlier, so we'll start near the library and finish at the garden. | complete sentence switch, route |
| A-MIX-14 | 记观察／混说 | 英语句子后停约五秒，再读中文 | The save icon disappeared as soon as I closed the window.<br>重新打开以后文件还在，只是缩略图没更新。 | long pause, false alarm, negation |
| A-MIX-15 | 边想边说／混说 | 自然语速读完整段，约 45–70 秒 | 嗯，我想记一下今天整理旅行资料的过程。I started with the train tickets because those dates are fixed. 后来发现住处的预订写的是周四到周日，但车票是周五早上才到。Wait, I should check whether the first night is refundable before I change anything. 我先给店家留了个问题，还没有取消订单。接着把地图和几家想去的店放进同一个 folder，方便路上查。其实现在不用把每天都排满，我只想先定到达那天的安排。If the reply comes tomorrow, I'll decide whether to move the booking. 在那之前，别把新的日期发给同行的人，免得大家记错。 | long section, dates, condition, negation, switches |
| A-MIX-16 | 边想边说／混说 | 中文主导，尾句保持未完 | 我想先在 staging 测一下这个选项。如果旧稿也会出现同样的提示，那可能不是这次更新造成的。嗯，下一步我再…… | uncertainty, unfinished ending |
| A-MIX-17 | 记行动项／混说 | 英语主导，最后一词后立即停 | Remind me to send 阿岚 the updated checklist, not the old one. | recipient, negation, immediate stop |
| A-NS-01 | 无目标语音 | 房间安静录约六秒，不说话 | 保持安静，勿朗读 | empty final |
| A-NS-02 | 无目标语音 | 轻翻几页纸，约六秒，不说话 | 只录翻纸声，勿朗读 | empty final and rustling |
| A-NS-03 | 无目标语音 | 轻敲键盘约六秒，不说话 | 只录键盘声，勿朗读 | empty final and keyboard |
| A-NS-04 | 无目标语音 | 拿起再放下杯子两次，约六秒，不说话 | 只录轻碰桌面的声音，勿朗读 | empty final and desk sound |

录完后请保留所有原始 WAV。验收人员先逐条听音，按**实际说出的内容**修订参考稿，记录漏读、加词、语气词、重复及不确定听写；有争议的专名和英语词保留音频复核标记。冻结参考稿、音频哈希与完整 50 条清单后，再按[验收配置](../../../eval/asr/runs/2026-12-12-correction-acceptance50-config.json)运行三条路径。格式等义差异另列，不与内容误改混为一谈。若录音不完整或静音项有目标语音，只能在看模型输出前重录并记原因。

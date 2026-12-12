# ASR 公开样本来源与候选记录

[返回 ASR 评测看板](../eval-dashboard.md) · [真人录音稿](recording-script.md)

## 当前公开集 · 30 条

这 30 条用于 12 月 9 日非商业全量 v2。筛选以能独立理解的观察、思考、笔记和待办为准。数值按最终回放的样本统计。 [全量 v2 结果](../eval-dashboard.md#最新结果--100-条全量-v2) · [逐字参考与六维标签（本地）](../local/datasets/asr-full100-v1/public-shortlist-30.md)

| 来源 | 中文 | 英文 | 中英混说 | 合计 | 来源与许可 |
| --- | ---: | ---: | ---: | ---: | --- |
| SpeechIO | 7 | 0 | 1 | 8 | [SpeechIO 数据卡](https://huggingface.co/datasets/yuekai/speechio_test) |
| AliMeeting | 7 | 0 | 0 | 7 | 近讲目标说话人片段，CC BY-SA 4.0。 [OpenSLR](https://openslr.org/119/) |
| Hey Lemon | 0 | 3 | 0 | 3 | 真人听写，CC BY 4.0。 [数据卡](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr) |
| VoiceArena | 0 | 7 | 0 | 7 | 真人听写，CC BY-NC 4.0。 [数据卡](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset) |
| CS-Dialogue | 0 | 0 | 5 | 5 | 中英自然对话，CC BY-NC-SA 4.0。 [数据卡](https://huggingface.co/datasets/BAAI/CS-Dialogue) |
| **合计** | **14** | **10** | **6** | **30** | |

覆盖记观察或事实 9 条、边想边说 8 条、口述成稿 6 条、记行动项 7 条。公开混说集中在观察和思考，成稿和行动项的混说由真人集提供。CS-Dialogue 的 FIL／SPK 标记在计分时移除。

## 历史公开集与候选池

全量 v1 的 50 条公开样本来自 FLEURS test 和 ASCEND test。下方 50 条候选池用于复筛，覆盖统计对应挑选前的版本。 [全量 v1 结果](../runs/2026-12-07-asr-full100-dictionary-off.json) · [完整候选参考文本（本地）](../local/datasets/asr-full100-v1/public-candidates-50.md)

## 场景 × 语种分布

上一版全量的 50 条公开样本是 17 条中文、16 条英文、17 条混说，50 条均未标注 Pomelo 场景。下面是历史候选池的实际分布和当时拟定的配额。

| 场景 | 现有中文／英文／混说 | 建议中文／英文／混说 | 条数 |
| --- | ---: | ---: | ---: |
| 记观察或事实 | 2／7／4 | 5／4／4 | 13 |
| 边想边说 | 4／6／3 | 4／4／5 | 13 |
| 口述成稿 | 0／12／0 | 4／4／4 | 12 |
| 记行动项 | 0／12／0 | 4／4／4 | 12 |
| **合计** | **6／37／7** | **17／16／17** | **50** |

当时建议将 21 条英文名额换成 **11 条中文、10 条混说**。成稿和行动项各先补 4 条中文和 4 条混说。现有 7 条混说都以中文为主，英文主导和完整句间切换待补，后续挑片时与中文主导混说一并覆盖。

### 六维标签口径

- **Linguistic** 按实际语种和混说方向标注。
- **Lexical** 标词汇层面的数字、时间、实体、术语和否定。空白表示该条未标出重点。
- **Acoustic** 安静录制来自 Hey Lemon 的来源说明，其余待听核。
- **Speaking style** 标采集方式及参考稿里能看见的改口、语气词、重启和重复。
- **Contextual** 标摘段来源或录制用途。含需保留准确拼写的专名可加词典候选，当前没有入词表或近音配对设计。
- **Temporal** 这批先按时长标，小于 5 秒为极短。长停顿、立即停录、收尾留白待听核。


## 记观察或事实（13 条）

| 编号 | 场景 | 原音频与来源 | 六维标签 |
| --- | --- | --- | --- |

| P2-MIX-01 | 记观察或事实／MIX | ASCEND [00299](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=299)<br>真人即兴对话摘段 · 原转录 · 6.8 秒 | linguistic=code_switching,zh_dominant,embedded_english；lexical=technical_terms；acoustic=unverified；speaking_style=spontaneous_dialogue,fillers,repetition；contextual=conversation_excerpt；temporal=standard,end_timing_unverified；用途=首选 |
| P2-MIX-02 | 记观察或事实／MIX | ASCEND [00272](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=272)<br>真人即兴对话摘段 · 原转录 · 4.7 秒 | linguistic=code_switching,zh_dominant,embedded_english；lexical=technical_terms；acoustic=unverified；speaking_style=spontaneous_dialogue；contextual=conversation_excerpt；temporal=very_short,end_timing_unverified；用途=补充 |
| P2-ZH-01 | 记观察或事实／ZH | ASCEND [00490](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=490)<br>真人即兴对话摘段 · 原转录 · 3.9 秒 | linguistic=mandarin；lexical=—；acoustic=unverified；speaking_style=spontaneous_dialogue,fillers；contextual=conversation_excerpt；temporal=very_short,end_timing_unverified；用途=首选 |
| P2-ZH-02 | 记观察或事实／ZH | ASCEND [00263](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=263)<br>真人即兴对话摘段 · 原转录 · 4.6 秒 | linguistic=mandarin；lexical=—；acoustic=unverified；speaking_style=spontaneous_dialogue；contextual=conversation_excerpt；temporal=very_short,end_timing_unverified；用途=补充 |
| P2-MIX-03 | 记观察或事实／MIX | ASCEND [00208](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=208)<br>真人即兴对话摘段 · 原转录 · 7.9 秒 | linguistic=code_switching,zh_dominant,embedded_english；lexical=—；acoustic=unverified；speaking_style=spontaneous_dialogue,repetition；contextual=conversation_excerpt；temporal=standard,end_timing_unverified；用途=补充 |
| P2-MIX-04 | 记观察或事实／MIX | ASCEND [00695](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=695)<br>真人即兴对话摘段 · 原转录 · 7.4 秒 | linguistic=code_switching,zh_dominant,embedded_english；lexical=person_name；acoustic=unverified；speaking_style=spontaneous_dialogue,fillers；contextual=conversation_excerpt,dictionary_candidate；temporal=standard,end_timing_unverified；用途=补充 |
| P2-EN-01 | 记观察或事实／EN | Hey Lemon [011-x-twitter](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/011-x-twitter.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 13.1 秒 | linguistic=english；lexical=quantity；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-02 | 记观察或事实／EN | Hey Lemon [026-slack](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/026-slack.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 10.7 秒 | linguistic=english；lexical=technical_terms；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-03 | 记观察或事实／EN | Hey Lemon [081-whatsapp](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/081-whatsapp.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 11.4 秒 | linguistic=english；lexical=place_name；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture,dictionary_candidate；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-04 | 记观察或事实／EN | VoiceArena [dict_0377](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=69)<br>真人听写 · spoken_text · 仅预览 · 9.2 秒 | linguistic=english；lexical=place_name,date_time,technical_terms；acoustic=unverified；speaking_style=dictation；contextual=dictation_task,dictionary_candidate；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-05 | 记观察或事实／EN | VoiceArena [dict_0170](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=26)<br>真人听写 · spoken_text · 仅预览 · 9.8 秒 | linguistic=english；lexical=technical_terms；acoustic=unverified；speaking_style=dictation；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-06 | 记观察或事实／EN | VoiceArena [dict_0399](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=78)<br>真人听写 · spoken_text · 仅预览 · 12.5 秒 | linguistic=english；lexical=date_time,quantity；acoustic=unverified；speaking_style=dictation,restart,hedge；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-07 | 记观察或事实／EN | VoiceArena [dict_0407](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=80)<br>真人听写 · spoken_text · 仅预览 · 16.0 秒 | linguistic=english；lexical=product_name,quantity；acoustic=unverified；speaking_style=dictation,repetition,hedge；contextual=dictation_task,dictionary_candidate；temporal=standard,end_timing_unverified；用途=仅预览 |

## 边想边说（13 条）

| 编号 | 场景 | 原音频与来源 | 六维标签 |
| --- | --- | --- | --- |

| P2-ZH-03 | 边想边说／ZH | ASCEND [00809](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=809)<br>真人即兴对话摘段 · 原转录 · 4.4 秒 | linguistic=mandarin；lexical=quantity；acoustic=unverified；speaking_style=spontaneous_dialogue；contextual=conversation_excerpt；temporal=very_short,end_timing_unverified；用途=首选 |
| P2-ZH-04 | 边想边说／ZH | ASCEND [00223](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=223)<br>真人即兴对话摘段 · 原转录 · 4.0 秒 | linguistic=mandarin；lexical=quantity；acoustic=unverified；speaking_style=spontaneous_dialogue,fillers,restart,repetition；contextual=conversation_excerpt；temporal=very_short,end_timing_unverified；用途=补充 |
| P2-MIX-05 | 边想边说／MIX | ASCEND [00229](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=229)<br>真人即兴对话摘段 · 原转录 · 4.0 秒 | linguistic=code_switching,zh_dominant,embedded_english；lexical=technical_terms；acoustic=unverified；speaking_style=spontaneous_dialogue；contextual=conversation_excerpt；temporal=very_short,end_timing_unverified；用途=补充 |
| P2-MIX-06 | 边想边说／MIX | ASCEND [00411](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=411)<br>真人即兴对话摘段 · 原转录 · 3.7 秒 | linguistic=code_switching,zh_dominant,embedded_english；lexical=negation,technical_terms；acoustic=unverified；speaking_style=spontaneous_dialogue,repetition；contextual=conversation_excerpt；temporal=very_short,end_timing_unverified；用途=首选 |
| P2-MIX-07 | 边想边说／MIX | ASCEND [00425](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=425)<br>真人即兴对话摘段 · 原转录 · 6.4 秒 | linguistic=code_switching,zh_dominant,embedded_english；lexical=technical_terms；acoustic=unverified；speaking_style=spontaneous_dialogue；contextual=conversation_excerpt；temporal=standard,end_timing_unverified；用途=补充 |
| P2-ZH-05 | 边想边说／ZH | ASCEND [00483](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=483)<br>真人即兴对话摘段 · 原转录 · 3.4 秒 | linguistic=mandarin；lexical=negation；acoustic=unverified；speaking_style=spontaneous_dialogue,restart,repetition；contextual=conversation_excerpt；temporal=very_short,end_timing_unverified；用途=首选 |
| P2-ZH-06 | 边想边说／ZH | ASCEND [00674](https://huggingface.co/datasets/CAiRE/ASCEND/viewer/main/test?row=674)<br>真人即兴对话摘段 · 原转录 · 3.5 秒 | linguistic=mandarin；lexical=—；acoustic=unverified；speaking_style=spontaneous_dialogue,self_correction；contextual=conversation_excerpt；temporal=very_short,end_timing_unverified；用途=首选 |
| P2-EN-08 | 边想边说／EN | VoiceArena [dict_0371](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=68)<br>真人听写 · spoken_text · 仅预览 · 7.2 秒 | linguistic=english；lexical=date_time,technical_terms；acoustic=unverified；speaking_style=dictation,self_correction；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-09 | 边想边说／EN | VoiceArena [dict_0391](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=76)<br>真人听写 · spoken_text · 仅预览 · 11.6 秒 | linguistic=english；lexical=product_name,quantity；acoustic=unverified；speaking_style=dictation,self_correction；contextual=dictation_task,dictionary_candidate；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-10 | 边想边说／EN | VoiceArena [dict_0408](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=81)<br>真人听写 · spoken_text · 仅预览 · 16.4 秒 | linguistic=english；lexical=—；acoustic=unverified；speaking_style=dictation,self_correction；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-11 | 边想边说／EN | VoiceArena [dict_0308](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=54)<br>真人听写 · spoken_text · 仅预览 · 9.3 秒 | linguistic=english；lexical=technical_terms,quantity；acoustic=unverified；speaking_style=dictation,self_correction；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-12 | 边想边说／EN | VoiceArena [dict_0461](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=86)<br>真人听写 · spoken_text · 仅预览 · 10.7 秒 | linguistic=english；lexical=—；acoustic=unverified；speaking_style=dictation,restart,fillers；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-13 | 边想边说／EN | VoiceArena [dict_0430](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=84)<br>真人听写 · spoken_text · 仅预览 · 26.2 秒 | linguistic=english；lexical=technical_terms,product_name,quantity,date_time；acoustic=unverified；speaking_style=dictation,self_correction；contextual=dictation_task,dictionary_candidate；temporal=standard,end_timing_unverified；用途=仅预览 |

## 口述成稿（12 条）

| 编号 | 场景 | 原音频与来源 | 六维标签 |
| --- | --- | --- | --- |

| P2-EN-14 | 口述成稿／EN | Hey Lemon [146-mail](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/146-mail.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 10.3 秒 | linguistic=english；lexical=person_name,date_time；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture,dictionary_candidate；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-15 | 口述成稿／EN | Hey Lemon [068-notion](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/068-notion.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 10.9 秒 | linguistic=english；lexical=quantity；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-16 | 口述成稿／EN | Hey Lemon [083-whatsapp](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/083-whatsapp.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 26.8 秒 | linguistic=english；lexical=date_time；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-17 | 口述成稿／EN | Hey Lemon [143-mail](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/143-mail.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 23.9 秒 | linguistic=english；lexical=quantity,date_time；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-18 | 口述成稿／EN | Hey Lemon [144-mail](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/144-mail.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 37.5 秒 | linguistic=english；lexical=person_name,date_time；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture,dictionary_candidate；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-19 | 口述成稿／EN | Hey Lemon [149-mail](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/149-mail.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 17.8 秒 | linguistic=english；lexical=date_time；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-20 | 口述成稿／EN | Hey Lemon [153-mail](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/153-mail.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 18.4 秒 | linguistic=english；lexical=person_name；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture,dictionary_candidate；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-21 | 口述成稿／EN | Hey Lemon [038-slack](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/038-slack.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 13.7 秒 | linguistic=english；lexical=technical_terms；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-22 | 口述成稿／EN | VoiceArena [dict_0380](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=70)<br>真人听写 · spoken_text · 仅预览 · 9.5 秒 | linguistic=english；lexical=—；acoustic=unverified；speaking_style=dictation；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-23 | 口述成稿／EN | VoiceArena [dict_0063](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=11)<br>真人听写 · spoken_text · 仅预览 · 10.7 秒 | linguistic=english；lexical=—；acoustic=unverified；speaking_style=dictation；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-24 | 口述成稿／EN | VoiceArena [dict_0083](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=15)<br>真人听写 · spoken_text · 仅预览 · 7.5 秒 | linguistic=english；lexical=—；acoustic=unverified；speaking_style=dictation；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-25 | 口述成稿／EN | VoiceArena [dict_0455](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=85)<br>真人听写 · spoken_text · 仅预览 · 9.3 秒 | linguistic=english；lexical=person_name；acoustic=unverified；speaking_style=dictation；contextual=dictation_task,dictionary_candidate；temporal=standard,end_timing_unverified；用途=仅预览 |

## 记行动项（12 条）

| 编号 | 场景 | 原音频与来源 | 六维标签 |
| --- | --- | --- | --- |

| P2-EN-26 | 记行动项／EN | Hey Lemon [048-google-docs](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/048-google-docs.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 9.9 秒 | linguistic=english；lexical=quantity；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-27 | 记行动项／EN | Hey Lemon [065-notion](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/065-notion.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 10.6 秒 | linguistic=english；lexical=technical_terms；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-28 | 记行动项／EN | Hey Lemon [049-google-docs](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/049-google-docs.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 23.3 秒 | linguistic=english；lexical=date_time；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-29 | 记行动项／EN | Hey Lemon [084-whatsapp](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/084-whatsapp.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 14.4 秒 | linguistic=english；lexical=technical_terms；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-30 | 记行动项／EN | Hey Lemon [027-slack](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/027-slack.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 35.9 秒 | linguistic=english；lexical=person_name,quantity,technical_terms；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture,dictionary_candidate；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-31 | 记行动项／EN | Hey Lemon [085-whatsapp](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr/blob/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data/en-dictation/085-whatsapp.wav)<br>安静环境照稿录 · 来源审核逐字稿 · 20.0 秒 | linguistic=english；lexical=date_time；acoustic=clean；speaking_style=read_aloud；contextual=scripted_capture；temporal=standard,end_timing_unverified；用途=首选 |
| P2-EN-32 | 记行动项／EN | VoiceArena [dict_0381](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=71)<br>真人听写 · spoken_text · 仅预览 · 9.9 秒 | linguistic=english；lexical=date_time；acoustic=unverified；speaking_style=dictation；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-33 | 记行动项／EN | VoiceArena [dict_0392](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=77)<br>真人听写 · spoken_text · 仅预览 · 11.9 秒 | linguistic=english；lexical=technical_terms；acoustic=unverified；speaking_style=dictation；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-34 | 记行动项／EN | VoiceArena [dict_0414](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=82)<br>真人听写 · spoken_text · 仅预览 · 20.7 秒 | linguistic=english；lexical=date_time；acoustic=unverified；speaking_style=dictation,hedge；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-35 | 记行动项／EN | VoiceArena [dict_0292](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=50)<br>真人听写 · spoken_text · 仅预览 · 7.5 秒 | linguistic=english；lexical=technical_terms,product_name,quantity；acoustic=unverified；speaking_style=dictation；contextual=dictation_task,dictionary_candidate；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-36 | 记行动项／EN | VoiceArena [dict_0384](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=73)<br>真人听写 · spoken_text · 仅预览 · 10.3 秒 | linguistic=english；lexical=—；acoustic=unverified；speaking_style=dictation；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |
| P2-EN-37 | 记行动项／EN | VoiceArena [dict_0400](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/viewer/default/test?row=79)<br>真人听写 · spoken_text · 仅预览 · 12.6 秒 | linguistic=english；lexical=technical_terms；acoustic=unverified；speaking_style=dictation；contextual=dictation_task；temporal=standard,end_timing_unverified；用途=仅预览 |

## 来源

- ASCEND 提供原始转录。 [数据卡](https://huggingface.co/datasets/CAiRE/ASCEND)
- Hey Lemon 提供审核逐字稿。 [数据卡](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr)
- VoiceArena 提供 spoken_text。 [数据卡](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset)

<p align="center"><img src="docs/design/assets/brand/app-icon.svg" width="84" height="84" alt="Pomelo app icon"></p>

# Pomelo

[简体中文](#简体中文) · [English](#english) · [GitHub Releases](https://github.com/elaineyxu/Pomelo/releases)

## 简体中文

**随手记下，接着做手头的事。**

Pomelo 是一款 macOS 原生的快速记录工具。工作中突然想到一句话、一件待办，按一下快捷键，就能打字或开口说，再发到 Apple 备忘录或 Obsidian。记录也会留在 Mac 的存档里，以后想找还能找回来。

### 使用演示

读文章时冒出一个想跟进的问题？按 **Control–Q**，输入问题，再按 **Return** 发到默认目的地。发送成功后，小窗会收起，你可以接着读。之后也能在存档里找回同一段原文。

![快速记录气泡中的一条文字提醒](docs/design/assets/ui/quick-capture-demo.png)

点麦克风可以把语音转成文字，直接在小窗里改。输入 `@` 可以单独选择这条记录要发到哪里。

**看看语音怎么纠错。** Full 模式会先显示第一份转录，再结合第二路识别结果检查措辞。点铅笔可以直接开始编辑初稿。

| 正在纠错 | 纠错完成 |
| --- | --- |
| ![正在检查含有 Pick up. U.S.B.C. 的初稿](docs/design/assets/ui/correction-in-progress-demo.png) | ![纠错完成后显示 Pick up USB-C](docs/design/assets/ui/correction-complete-demo.png) |

**把快捷键改成顺手的。** 在「设置 → 通用」选择一个能在其他应用里用的快捷键。再按一次，小窗就会收起，草稿会留下。

**选择录音方案。** 在「设置 → 通用」选择 **Basic** 做单模型转录，或选 **Full**，用两路识别结果加一个模型纠错。

![通用设置中的 Basic 和 Full 录音方案](docs/design/assets/ui/recording-setup-demo.png)

**为语音配置 API 密钥。** 在「设置 → 通用」往下滚到 API keys，为选中的服务添加密钥。直连时填服务商密钥，选择 OpenRouter 选项时填共享的 OpenRouter 密钥。保存录音方案后，首次录音时允许访问麦克风。只打字无需密钥。

![语音识别、转录纠错和 OpenRouter 的 API 密钥设置](docs/design/assets/ui/api-keys-demo.png)

**让常用词识别得更准。** 在「词语」添加名字和术语，或为反复出现的转录错误设置替换规则。

![个人词典和转录替换规则](docs/design/assets/ui/words-demo.png)

**选好笔记要发到哪里。** 在「目的地」连接 Apple 备忘录，或选择一个 Obsidian 资料库。发送前，可以用「[测试连接](docs/design/assets/ui/apple-notes-demo.png)」确认 Pomelo 能访问目的地。测试通过后，只要目的地配置不变，重新打开设置仍会显示已验证。

![Obsidian 和 Apple 备忘录的连接验证状态](docs/design/assets/ui/destinations-demo.png)

**之后还能找回记录。** 草稿和已发送的内容都保存在这台 Mac 的「存档」里。可以搜正文、按目的地或状态筛选，也能复制、导出或从存档发送到目的地。长记录可以展开阅读全文。

![存档中的 CLI 访问设置、筛选与记录预览](docs/design/assets/ui/archive-demo.png)

**在终端里查记录。** 在存档设置开启只读 CLI 后，可以[从终端搜索](#一条记录怎么流转)，也可以让本机工具用同一个命令找原文。

### 你可以用它做什么

- **想到就记。** 在其他应用里打开小窗，打字、粘贴 Markdown 或用语音输入。暂时收起也可以，回来接着写。
- **发到你已经在用的地方。** Apple 备忘录和 Obsidian 都可以设为默认目的地。想临时换一个，输入 `@` 为这条记录选目的地。
- **说出来，检查后再发。** 说话时能看到转录。Basic 用单模型转录，Full 根据两份转录做纠错。你可以用第一版原稿继续编辑。
- **让记过的东西找得回来。** 在本机存档按正文搜索、按日期、目的地或状态筛选，再复制、重发或导出 Markdown 和 CSV。
- **把原文交给自己的工具。** 可以开启本机只读 CLI，让你信任的 Agent 按需搜索和读取记录。

### 安装

Pomelo 需要 **macOS 15 或更新版本**。安装包同时包含 Apple Silicon 和 Intel 版本。

从 [GitHub Releases](https://github.com/elaineyxu/Pomelo/releases) 下载 macOS 安装包，解压后把 `Pomelo.app` 拖进「应用程序」。也可以用 Xcode 27.2 打开 [Pomelo.xcodeproj](Pomelo.xcodeproj)，选 **Pomelo** scheme 并运行。

安装包采用临时签名，未经 Apple 公证。如果 macOS 拦截首次打开，先核对发布说明里的校验值，再到「系统设置 → 隐私与安全性」查看是否可以选择「仍要打开」。[Apple 的首次打开说明](https://support.apple.com/zh-cn/102445)

### 快速上手

1. 打开「设置 → 目的地」选默认应用。Obsidian 需要选 vault 内的目录。Apple 备忘录可以直接用默认文件夹，第一次发送时 macOS 可能会询问自动化权限。
2. 按 **Control–Q** 打开小窗。**Shift–Return** 换行，写完后按 **Return** 发送。
3. 要录音，先在「设置 → 通用」为当前模型添加 API Key，并在系统询问时允许使用麦克风。双按 **Control–Q** 开始录音，也可按住录、松手停。发送前可以检查和编辑转录。

文字记录无需 API Key。语音使用你配置的服务商。此版本暂不开放 Todoist 登录。

### 一条记录怎么流转

**捕捉 → 检查 → 发送 → 回查。** Pomelo 在本机保留文字和草稿。发送失败时可以回去继续编辑。如果目的地可能已收到，存档会标记「发送结果待确认」，方便先核对再决定是否重发。

要从外部工具读取记录，在「设置 → 存档」开启本机 CLI 访问，并复制帮助命令。Pomelo 需要保持运行。以安装在「应用程序」为例：

```sh
/Applications/Pomelo.app/Contents/Helpers/pomelo search --query '待跟进' --limit 10
```

访问权限由同一 macOS 用户下的本机工具共享，可以在存档设置中关闭。[CLI 与导出设计](docs/features/advanced-export-cli/product-design.md)

### 产品架构

<table>
  <thead>
    <tr><th colspan="2" align="center">Pomelo<br><sub>随手记录、检查、发送，之后还能找回</sub></th></tr>
  </thead>
  <tbody>
    <tr>
      <td colspan="2"><strong>01 · 捕捉</strong><br>打字或开口记下一个想法<br><sub>全局快捷键 · 原生悬浮小窗 · 流式语音识别</sub></td>
    </tr>
    <tr>
      <td colspan="2"><strong>02 · 检查与纠错</strong><br>检查并纠正转录<br><sub>Basic 单模型转录 · Full 双路识别与纠错 · 可编辑或保留第一稿</sub></td>
    </tr>
    <tr>
      <td width="50%" valign="top"><strong>↗ 直接发送</strong><br>发到你已经在用的工具<br><sub>默认或单次选择目的地 · Apple 备忘录 · Obsidian</sub></td>
      <td width="50%" valign="top"><strong>03 · 找回与复用</strong><br>回看保存在这台 Mac 上的记录<br><sub>本机 SQLite 存档 · 搜索与筛选 · 复制或导出 Markdown／CSV</sub></td>
    </tr>
    <tr>
      <td colspan="2" align="center"><strong>集成层</strong><br><sub>目的地适配器 · 面向本机工具与 Agent 的可选只读 CLI</sub></td>
    </tr>
  </tbody>
</table>

应用用 Swift 编写，服务商凭据存入钥匙串，回归测试用 XCTest 和 XCUITest。[工程与 QA](docs/QA_ARCHITECTURE.md)

### AI 评测

**语音体验做了两个选择：先给你一份来得快的转录，需要时再帮你把识别错误修好。**

**Basic · 先让第一稿够快、够稳。** 调研 40 种 ASR 模型及接口，用带六维标签的语音数据和自动化评测流程跟踪中英混说、专业术语等难例。先用 20 条真人录音初筛 6 款流式识别方案，再让 3 款入围模型跑同一份 100 条评测集。千问在识别错误率和停录后收尾中位时间上领先入围方案，同时结合可靠性和成本确定选型。

**Full · 多修一些识别错误，保留说对的话。** 用 100 条开发评测集比较五种纠错架构，包括纯文本纠错、音频复核和双路转录交叉纠错。冻结提示词和输出保护规则后，用**另外 50 条新录的独立验收样本**验证双 ASR＋Claude Sonnet 方案。

| 用户能感受到什么 | 评测结果 |
| --- | --- |
| Basic 停录后很快拿到文字 | 100 条离线选型评测中，千问新加坡停录到定稿的中位时间为 **210 毫秒**，中文、英语、中英混说错误率分别为 **2.15%／2.78%／6.51%**。 |
| Full 出来的文字少改几处 | 独立验收集相对单路识别基线，参考稿所需编辑数**减少 38%**（58 → 36），中文、英语和中英混说错误率分别降低 **27.6%／33.3%／58.8%**。 |
| 原本正确的转录保持正确 | 按该次评分口径，基线原本正确的 **21 条转录里，0 条被改出新错误**。 |

相比直接用音频复核的备选方案，Full 的离线模拟停录到定稿中位时间从 **5.44 秒降到 2.04 秒**，每 50 条估算的 Claude 处理费用从 **0.30 美元降到 0.19 美元**。预览版的真实麦克风录音、编辑、发送到 Obsidian 另有实机验证。[模型对比与数据集](eval/asr/eval-dashboard.md) · [Full 方案验收](docs/features/streaming-asr/development-design.md#2026-12-13-e3-主路径验收结论)

### 路线图

下一步是让过去的记录更容易用起来。Pomelo 正在探索如何把有关联的想法放到一起，以及如何把任务和相关原文交给外部 Agent。内建助手和 Home 主动提示是后续方向。[产品路线图](docs/ROADMAP.md)

### 文档

- [产品定义](PRODUCT.md)
- [快速捕捉设计](docs/features/quick-capture/product-design.md)
- [语音捕捉与纠错](docs/features/streaming-asr/product-design.md)
- [可靠性与发布](docs/features/reliability-release/development-design.md)
- [QA 与本地测试](docs/QA_ARCHITECTURE.md)

### 参与与许可

欢迎分享你在哪一步卡住，或者希望 Pomelo 怎样融入你的工作流。反馈问题时附上 macOS 版本、复现步骤和预期行为即可，用测试文字就好，请勿附上私人记录或 API Key。[GitHub Issues](https://github.com/elaineyxu/Pomelo/issues)

本地开发可以先跑 `scripts/qa quick`，桌面测试见 QA 指南。源码采用 [MIT 许可证](LICENSE)。 ASR 评测引用的第三方数据集适用各自的许可，见[评测语料来源](eval/asr/datasets/public-candidates-50.md)。

---

## English

**Capture a thought. Get back to what you were doing.**

Pomelo is a native macOS app for the ideas, reminders, and half-formed thoughts that show up while you're doing something else. Press a shortcut, type or speak, and send the result to Apple Notes or Obsidian. A searchable archive on your Mac keeps the original within reach.

### See it in action

Reading an article and think of a question to follow up on? Press **Control–Q**, type the question, then press **Return** to send it to your default destination. The capture panel closes after a successful send, so you can go back to reading. Later, find the same text in Archive.

![Quick Capture with a short typed reminder](docs/design/assets/ui/quick-capture-demo.png)

Click the microphone to dictate into the same editor, or type `@` to choose where this note goes.

**Watch a transcript get corrected.** In Full mode, Pomelo shows the first transcript while it checks the wording against a second recognizer. The pencil lets you start editing the first transcript immediately.

| Correcting the first transcript | Corrected transcript |
| --- | --- |
| ![The draft reads “Pick up. U.S.B.C.” while correction runs](docs/design/assets/ui/correction-in-progress-demo.png) | ![The corrected draft reads “Pick up USB-C”](docs/design/assets/ui/correction-complete-demo.png) |

**Make the shortcut yours.** In Settings → General, choose a shortcut you can press from any app. Press it again to hide Quick Capture and keep your draft.

**Choose a recording setup.** In Settings → General, choose **Basic** for single-model transcription or **Full** to compare two recognizers and use a third model for correction.

![Recording setup with Basic and Full modes](docs/design/assets/ui/recording-setup-demo.png)

**Add API keys for voice.** In Settings → General, scroll to API keys and add keys for the services you selected. Use a provider key for a direct connection, or enter your shared OpenRouter key if you chose an OpenRouter option. Save your recording setup and allow microphone access when you first record. Typing works without any keys.

![API keys for speech recognition, transcript correction, and OpenRouter](docs/design/assets/ui/api-keys-demo.png)

**Help Pomelo recognize your words.** Add names and terms in Words, or create replacements for recurring transcript errors.

![Personal Dictionary and transcript replacements](docs/design/assets/ui/words-demo.png)

**Choose where your notes land.** In Destinations, connect Apple Notes or pick an Obsidian vault. Before sending, use [Test connection](docs/design/assets/ui/apple-notes-demo.png) to check that Pomelo can reach the destination. A successful check remains visible when you reopen Settings, as long as that destination's configuration has not changed.

![Verified connections for Obsidian and Apple Notes](docs/design/assets/ui/destinations-demo.png)

**Find a capture later.** Archive keeps your captures on this Mac, including drafts and sent notes. Search by text, narrow the list by destination or status, then copy, export, or send a saved capture to a destination. Expand long entries to read the full text.

![Archive CLI access, filters, and a capture preview](docs/design/assets/ui/archive-demo.png)

**Reuse captures from your terminal.** Turn on read-only CLI access in Archive settings and [run a search from Terminal](#how-it-works). Local tools can use the same command to find original notes.

### What you can do

- **Capture without leaving your work.** Open a small panel from another app. Type, paste Markdown, or dictate into the same editable space. Hide it and pick up your draft later.
- **Send ideas where you already work.** Use Apple Notes or Obsidian as the default, or type `@` and choose a destination for just this capture.
- **Get editable text from speech.** See a transcript as you speak. Use Basic for single-model transcription or Full for correction based on two transcripts. You can keep the first draft and edit it at any time.
- **Find it again.** Search the text in your local Archive, filter by date, destination, or status, then copy, resend, or export to Markdown or CSV.
- **Share context with your own tools.** Enable the optional read-only CLI so a local agent you trust can search and retrieve original captures.

### Install

Pomelo requires **macOS 15 or later**. The macOS build includes Apple Silicon and Intel binaries.

Download the macOS ZIP from [GitHub Releases](https://github.com/elaineyxu/Pomelo/releases), unzip it, and move `Pomelo.app` to Applications. You can also build from source by opening [Pomelo.xcodeproj](Pomelo.xcodeproj) in Xcode 27.2, selecting the **Pomelo** scheme, and pressing **Run**.

Pomelo uses ad hoc signing and is not notarized by Apple. If macOS blocks the first launch, verify the ZIP against the checksum in the release notes, then look for **Open Anyway** under **System Settings → Privacy & Security**. [Apple's first-launch guidance](https://support.apple.com/en-us/102445)

### Get started

1. Open **Settings → Destinations** and choose a default. For Obsidian, select a folder inside your vault. Apple Notes uses its default folder unless you choose another and may ask for macOS automation permission on first use.
2. Press **Control–Q** to capture. **Shift–Return** adds a line break. **Return** sends when your draft is ready.
3. To record, add an API key for your selected provider in **Settings → General** and allow microphone access when macOS asks. Double-press **Control–Q** to start a recording, or hold it to record until you release it. Review and edit the transcript before sending.

Text capture works without a provider key. Voice uses the providers you configure. Todoist sign-in is unavailable in this release.

### How it works

**Capture → review → send → find it again.** Pomelo keeps a local copy of your text, including drafts. If a send fails, the draft stays available. If the destination might have received it, Archive can mark the result as unconfirmed so you know to check before retrying.

To use Archive from another tool, open **Settings → Archive**, turn on CLI access, and copy the help command. Pomelo must be running. With the app installed in Applications, a query looks like this:

```sh
/Applications/Pomelo.app/Contents/Helpers/pomelo search --query "follow up" --limit 10
```

CLI access is shared by tools running under your macOS account. You can turn it off in Archive settings. [CLI and export design](docs/features/advanced-export-cli/product-design.md)

### Architecture

<table>
  <thead>
    <tr><th colspan="2" align="center">Pomelo<br><sub>Capture, review, send, and find it again</sub></th></tr>
  </thead>
  <tbody>
    <tr>
      <td colspan="2"><strong>01 · Capture</strong><br>Type or dictate a thought<br><sub>Global shortcut · Native Quick Capture panel · Streaming speech recognition</sub></td>
    </tr>
    <tr>
      <td colspan="2"><strong>02 · Enhance</strong><br>Review and correct the transcript<br><sub>Basic: single-model transcription · Full: two recognizers and a correction model · Edit or keep the first draft</sub></td>
    </tr>
    <tr>
      <td width="50%" valign="top"><strong>↗ Direct Output</strong><br>Send it to the tools you already use<br><sub>Default or per-capture destination · Apple Notes · Obsidian</sub></td>
      <td width="50%" valign="top"><strong>03 · Find &amp; Reuse</strong><br>Find and reuse what you saved on this Mac<br><sub>Local SQLite Archive · Search and filters · Copy or export to Markdown or CSV</sub></td>
    </tr>
    <tr>
      <td colspan="2" align="center"><strong>Integration Layer</strong><br><sub>Destination adapters · Opt-in, read-only CLI for local tools and agents</sub></td>
    </tr>
  </tbody>
</table>

The app is written in Swift, stores provider credentials in Keychain, and uses XCTest and XCUITest for regression testing. [Engineering and QA](docs/QA_ARCHITECTURE.md)

### AI evaluation

**Two decisions shaped Pomelo’s voice experience: a fast first transcript and a more careful edit when you want it.**

**Basic · Choose a fast, dependable first pass.** We reviewed 40 ASR models and API options. An automated evaluation pipeline used six dimensions of audio and language labels to track difficult cases, including Chinese–English code-switching and specialized vocabulary. We screened six streaming options on 20 human recordings, then ran three finalists against the same 100-clip benchmark. Qwen led the finalists on transcription errors and median time to finish after speaking, alongside checks for reliability and cost.

**Full · Fix more errors while keeping what was right.** We used the 100-clip development benchmark to compare five correction architectures, including text-only editing, audio review, and cross-checking two live transcripts. After freezing the prompts and safeguards, we tested the selected dual-ASR + Claude Sonnet pipeline on **50 new, separate acceptance recordings**.

| What you get | What the evaluation found |
| --- | --- |
| A fast first transcript in Basic | Qwen Singapore finished in **210 ms median** after audio ended in the offline selection benchmark. Error rates were **2.15% Chinese**, **2.78% English**, and **6.51% mixed-language**. |
| Fewer corrections to make yourself in Full | **38% fewer edits** against the reference transcripts (58 → 36) on the separate acceptance set, versus the single-ASR baseline. Error rates fell **27.6% for Chinese**, **33.3% for English**, and **58.8% for mixed-language speech**. |
| Correct text left alone | **0 of 21** already-correct baseline transcripts gained errors under that evaluation’s scoring criteria. |

Full’s offline median time from stop to final text was **2.04 s**, down from **5.44 s** for the audio-review alternative, with estimated Claude processing cost falling from **$0.30 to $0.19 per 50 clips**. The preview app’s actual microphone-to-edit-to-Obsidian flow was verified separately. [Model comparison and datasets](eval/asr/eval-dashboard.md) · [Release acceptance](docs/features/streaming-asr/development-design.md#2026-12-13-e3-主路径验收结论)

### Roadmap

The next direction is to make past captures easier to use. Pomelo is exploring ways to surface related ideas and hand a task to an external agent with the relevant original notes attached. A built-in assistant and proactive Home suggestions are future work. [Product roadmap](docs/ROADMAP.md)

### Documentation

- [Product direction](PRODUCT.md)
- [Quick Capture design](docs/features/quick-capture/product-design.md)
- [Voice capture and correction](docs/features/streaming-asr/product-design.md)
- [Release and reliability](docs/features/reliability-release/development-design.md)
- [QA and local testing](docs/QA_ARCHITECTURE.md)

### Contributing and license

Feedback on the capture flow is welcome. For a bug report, include your macOS version, what you did, and what you expected to happen. Synthetic examples are enough. Please leave out private notes and API keys. [GitHub Issues](https://github.com/elaineyxu/Pomelo/issues)

If you're working on the code locally, run `scripts/qa quick` for the core checks and see the QA guide for desktop tests. The source code is available under the [MIT License](LICENSE). Third-party datasets cited in the ASR evaluation are subject to their own licenses. See the [dataset sources](eval/asr/datasets/public-candidates-50.md).

# Reliability & Release — 开发设计

> 文档类型：开发设计<br>
> 文档状态：已验收<br>
> 设计日期：2026-12-14<br>
> 对应文档：[产品设计](product-design.md)

## 设计摘要与关键决策

F8 以现有捕捉、交付与 Archive 实现为基线。先验证异常状态与提示是否一致，再按复现结果做定向修复。最终验收对象是用户从 GitHub Releases 下载并自行安装的同一份分发包。

| 能力 | 当前方案 | 验证状态 |
| --- | --- | --- |
| 草稿与 Archive | 沿用草稿存储与 SQLite Archive，主窗口从 Captures 访问 | 既有功能已交付；待做中断、升级与历史存档复验 |
| 交付结果 | 沿用草稿、转录中断、发送结果待确认、已发送、发送失败 | 待注入写入窗口故障，核对 UI、Archive 与目标端 |
| 用户提示 | 在现有捕捉与设置入口展示已知原因、内容状态及下一步 | 模型配置提示已修复，纳入回归；其他路径待逐项核对 |
| Todoist | 复用授权码、PKCE、HTTPS 回调及 Keychain | 本机 OAuth 探针已通过；正式签名包待验 |
| GitHub 分发 | GitHub Releases 提供临时签名、未经公证的预览 ZIP | 待验证下载后的首次打开与覆盖升级 |

## 现有实现与改造范围

| 路径 | 职责与 F8 检查 |
| --- | --- |
| `Pomelo/App/CaptureCoordinator.swift` | 捕捉、发送、快捷键变更与恢复。验证重复触发、面板复用、迟到结果和真实键盘焦点。 |
| `Pomelo/Platform/Storage/CaptureDraftStore.swift`、`CaptureArchiveStore.swift` | 复用草稿与 Archive 状态。核对读写失败、重启和从上一版数据升级后仍可操作。 |
| `Pomelo/Platform/Delivery/DestinationDelivery.swift`、`ObsidianDeliveryAdapter.swift` | 校验适配器能否区分明确失败、成功与未知结果，核对真实目标端内容和错误映射。 |
| `Pomelo/Platform/Keyboard/GlobalShortcutService.swift`、`Pomelo/Resources/Localizable.xcstrings` | 核对注册错误分类及三种语言提示。仅在状态明确时写明被占用，其他注册失败提示从主窗口重新设置。 |
| `Pomelo/Platform/ArchiveCLI/ArchiveCLIService.swift` | 核对服务启动失败时设置页能提供的下一步，并在签名包复验已有的只读授权与查询。 |
| `Pomelo/TodoistConfiguration.plist`、`scripts/prepare-todoist-oauth.py`、`Pomelo.xcodeproj/project.pbxproj` | 核对发布配置注入、签名与打包；沿用 OAuth 配置生成入口和现有 QA。 |

新增文件和测试用例随已复现的缺口确定。先补能够复现缺陷的定向回归，再改对应模块。

## 数据、状态与异常处理

- 检查发送前是否已保留本次正文与目的地。结果明确成功才进入已发送，明确拒绝或尚未写入才进入发送失败。写入开始后遇到超时、断网、退出或本地结果写入失败时，核对恢复后是否已有发送结果待确认的记录。未知结果由用户核对目标端后决定是否重发。
- 对同一发送动作拦截重复触发。晚到结果只关联原发送记录，核对其不会清除之后编辑的草稿。测试分别在写入前、外部可能已写入、结果已回传但尚未保存时中断。
- 核对已有文字在录音中断、Correction 回退、授权取消和重启后仍可用。旧版数据升级使用测试副本，核对历史正文、目的地、状态及现有复制、导出、重发路径。
- 审查真实失败界面中的原因、内容状态和下一步。优先复现 Notes 文件夹读取、CLI 启动、麦克风拒绝与设备断开；再覆盖模型服务中断、目的地授权、存档／导出和快捷键。原因不明时显示可确认的现象。日志保留错误类型与阶段，省略正文、凭据和授权回调参数。

## Todoist 与发布产物

1. 从确定的 Git revision 构建双架构 Release，验证版本、Release 隔离、App 与 CLI 的临时签名及必要权限。预览包使用麦克风和 Apple Events 权限，示例 OAuth 地址和 Associated Domains 配置留在本地测试中。
2. 将 App 打包成 ZIP，记录 SHA-256、构建号和 Git revision。从实际下载路径测试首次打开，记录 macOS 的提示与可用的打开步骤，再用测试数据验证覆盖升级。发布说明标明未经 Apple 公证及支持的功能。
3. 正式 Todoist OAuth 留待具备相应签名与 HTTPS 回调配置时验收。预览版确认入口解释连接限制，并允许继续捕捉、复制和使用可用目的地。[F4 开发设计](../destination-integrations/development-design.md)

## 测试与验证

| 验收项 | 验证方式 |
| --- | --- |
| 状态、草稿与重复发送 | 使用隔离存储与适配器故障注入覆盖上述中断阶段，核对重启读回、Archive 状态和重复写入计数。 |
| 提示和恢复动作 | 测试错误到本地化提示的映射；候选包逐项触发并实际操作设置、重试、复制或退出。 |
| 键盘、权限与辅助功能 | 用真实快捷键、跨应用及全屏 Space 反复验证输入与焦点，核对多屏、中文输入法和辅助功能自动化。VoiceOver 实听延期至后续验证。 |
| 已开放的目的地 | 核对 Apple Notes 与 Obsidian 的真实写入，以及权限拒绝提示与授权后的恢复。 |
| 构建与分发 | 按 QA 规则执行定向回归和 `scripts/qa full`，另验签名包安装、系统权限及升级。 |

[QA 架构](../../QA_ARCHITECTURE.md)

## 实施顺序与验收记录

先验证中断、提示及焦点场景。修复确认的缺口并完成定向回归后，生成候选包，跑完整回归及下载安装验证。最后用同一候选包走真实目的地与辅助功能验收。

候选生成后记录构建标识、运行命令与测试产物、macOS／架构、测试账号或目的地类型、实际结果及待复验项。现场失败记录复现入口、用户实际看到的结果与复验结果。首次打开、覆盖升级及实际系统权限待预览候选包验证。

### 2026-12-14 实施记录

- 捕捉发送和 Archive 重发共用「结果待确认」判定。Todoist 请求已提交但回执不明确、返回任务项目与预期不符，以及 Notes 写入后未能确认时保留 pending 记录。明确拒绝仍按失败处理。
- 已补捕捉与 Archive 重发的定向回归。Notes 文件夹读取失败与 CLI 启动失败提示已补充可执行的下一步，三种语言的实际界面待复验。
- 首次完整 QA 在依赖解析阶段遇到 SwiftPM 缓存写入权限限制，证据为 `build/QA/full.vpFLw6/`。已用允许 Xcode 访问缓存的环境复跑。
- 本地 Release 构建与隔离检查通过。App 和内嵌 CLI 均含 arm64／x86_64，三种语言资源齐全。工作区产物根目录带有 Finder 扩展属性，首次严格签名验证报错。对单独的打包副本清理扩展属性后，App 及 CLI 严格签名验证通过。ZIP 解包后再次验证通过。此为临时签名的本地验证包，正式 Developer ID、公证与下载安装验收仍待执行。证据位于 `build/QA/f8-release.uCOhKD/`。
- 发送定向回归 3 项通过，核心回归 70 项通过。结果包位于 `build/QA/f8-send.2ATMs7/` 与 `build/QA/f8-core.Uilmac/`。本地验证包版本为 0.1.0（1），临时签名下 Gatekeeper 拒绝执行，符合当前缺少正式签名和公证的状态。
- 最终文案补入 Correction 原稿可编辑或发送的说明。更新后的三语资源和 Bundle 检查 7 项通过（`build/QA/f8-copy.jvtWhq/`）；最终本地 ZIP 的构建、解包验签和 Release 隔离检查通过（`build/QA/f8-final-local.vwaDP7/`）。
- 使用样例域名和样例 App ID 生成 Todoist OAuth 静态文件，核对回调 URL、AASA 与签名 entitlement 一致（`build/QA/f8-oauth-fixture.iSx2Tp/`）。正式签名团队、实际公开域名和用户授权流程仍待验。
- 补齐 Apple Notes 与 Todoist 回执未确认的英文、简体中文、繁体中文提示。最新定向回归 47 项通过，双架构 Release 隔离与 ZIP 解包验签通过，产物和日志位于 `build/QA/f8-localized.XQr6qI/`。
- 对完整 QA 的超时宿主采样，主线程在 XCTest 处理测试问题时进行符号化。这解释了采样时的等待位置，但未确定窗口用例触发问题的根因。样本位于 `build/QA/full.fa6wxz/Pomelo/f8-window-stall.sample.txt`。
- Todoist 传输层故障注入覆盖 POST 超时和 HTTP 401／403／400／422。超时场景验证只调用一次传输且结果待确认，明确拒绝保留为失败。Domain 测试 43 项通过，证据位于 `build/QA/f8-todoist-faults.zgDRQi/`。
- 完整 QA 已结束。`Pomelo` 执行 169 项，155 项通过，14 项窗口相关用例因超时失败，0 跳过。原生 `PomeloSmoke` 在启用 macOS Automation Mode 时超时，业务用例未启动。两份结果包和日志均保存在 `build/QA/full.fa6wxz/`。原生复验需在解锁桌面授权 Xcode 测试 runner 后执行。
- 当前钥匙串可用的 Developer ID Application 签名身份为 0，当时无法按原方案产出公证分发包。正式签名团队、OAuth 实际回调与发布验收仍需复验。
- 从未包含 F8 改动的 `HEAD` 创建基线副本，在同机只复跑 `testFirstShowAttachesEditorBeforeFocusing`，同样超过一分钟时限。该用例的问题可在基线上重现，其他窗口用例仍需复验。记录到超时后，基线 runner 未自行退出，已中止该隔离进程。基线日志位于 `build/QA/f8-baseline.cRYAPP/test.log`。

- 补验发送结果待确认后的重启恢复。草稿与 Archive 状态均能读回，重启时没有自动重发；定向用例通过，证据位于 `build/QA/f8-restart.8Hyy4n/`。

- 桌面授权后，`scripts/qa smoke` 成功启动全部 7 项，4 项通过，3 项在搜索框键盘焦点或设置页导航处失败（`build/QA/smoke.iWCWkw/`）。同机依次用未改动的基线复跑这 3 项，全部通过（`build/QA/f8-baseline.cRYAPP/Smoke.xcresult`）。
- 解锁桌面并完成 Xcode 自动化授权后，F8 分支的 `scripts/qa full` 完整通过。托管测试 172 项、原生 smoke 7 项，均为 0 失败、0 跳过。先前的窗口超时及 3 项原生失败均未在该次复跑重现。结果包位于 `build/QA/full.khb6DE/`。

- 正式 OAuth 构建会启用 Hardened Runtime。已补签名配置生成器遗漏的 Audio Input entitlement，并验证生成文件同时保留 Notes 自动化和 Associated Domains。生成器回归通过，签名成品的真实录音仍待验。证据位于 `build/QA/f8-entitlements.Hnzy3W/`。[Apple Hardened Runtime 配置](https://developer.apple.com/documentation/xcode/configuring-the-hardened-runtime)

- 本地签名演练使用 Release 副本与示例 OAuth 权限。先以 Hardened Runtime 签内嵌 CLI，再以同样的 Runtime 设置和生成的权限签主 App。两者均读回 Runtime 标记，App 权限与生成文件一致，CLI 权限为空。ZIP 解包后严格验签通过，证据位于 `build/QA/f8-signing-dry-run.kUQD7m/`。该副本采用临时签名，实际 Developer ID、签名团队及公证仍待验证。

### 预览 ZIP 验收

- 从已验证的双架构 Release 构建产物生成 `build/QA/f8-preview.U1jr2g/Pomelo-preview-macOS.zip`。主 App 含 Audio Input 和 Apple Events 权限，内嵌 CLI 单独签名。生成并解包后，严格验签及 Release 隔离检查通过，CLI `--help` 可运行。
- SHA-256 为 `1a78f6ed740f79420a86a69fab0688d3baa674b1273932e146b33a8d036bfaef`。默认 Gatekeeper 评估为 `rejected`。对已验证来源和校验值的预览包，按 Apple 支持说明测试首次打开后系统是否提供「仍要打开」。该手动步骤与 GitHub 下载后的结果尚未实测。[Apple 打开应用说明](https://support.apple.com/en-us/102445)
- 完整 QA 已覆盖隔离数据下的草稿恢复、Archive 操作和 Obsidian 测试写入。仍需在实际预览包上验证从旧安装覆盖升级、系统授权及各条真实操作路径。

- 预览版在没有有效的 Todoist OAuth 配置时停用连接按钮，并以三语提示用户可使用 Apple Notes 或 Obsidian。已有连接仍显示断开操作。未配置登录的回归与核心快速套件共 73 项通过（`build/QA/quick.8iTGkq/`）。
- 前一轮候选 ZIP 为 `build/QA/f8-preview-final.u7HGu8/Pomelo-preview-macOS.zip`，SHA-256 为 `c3852aafc64b4734293585ecbb48b613170ed22cb69e636bdbd95a887af62c34`。Release 隔离、解包验签和 CLI 检查通过。

- 最新完整 QA 记录在 `build/QA/full.qmukEF/`。托管测试 173 项中 171 项通过，2 项辅助功能测试失败（窗口超时与焦点断言）。原生 smoke 7 项均在截图阶段报图像创建失败。保留结果，待桌面截图与焦点环境稳定后复跑。
- 从当前 ZIP 另解压一份带下载隔离标记的本地副本，严格验签通过。该副本启动后出现 App Translocation 进程，运行的 Mach-O 与解包副本逐字节一致。用户确认首次打开被拦截后选「仍要打开」，并看到主窗口。本地模拟下载隔离的首次打开通过，仍需核对实际 GitHub 下载过程。

- 覆盖升级基线选用现存的 F7 Release（`build/QA/Release-F7/Build/Products/Release/Pomelo.app`）。F7 与 F8 的 Bundle ID 均为 `com.elaineyxu.Pomelo`，两个主程序的 SHA-256 不同；现有存储路径保持一致。实际验收需在独立 macOS 用户下用 F7 建立草稿、存档及设置，再用 F8 替换测试安装并核对。未使用日常资料做覆盖测试。

- 当前预览版实际向测试 Obsidian vault 发送成功。SQLite Archive 的目的地为 Obsidian、状态为已发送，目标目录中的 Markdown 正文与记录一致。测试者起初未在当前视图找到该条。随后通过 Obsidian URI 打开测试 vault 中的对应文件，Obsidian 工作区记录确认该笔记为当前选中的页面。此次真实发送和同机打开通过，macOS 对该测试文件报告 iCloud 上传完成。另一台设备是否下载并打开该文件仍待验。

- Apple Notes 初次验收遇到 macOS 自动化权限拒绝。测试者报告点「Connect」后出现需要手动设置 Shortcuts 的提示。该时段 Archive 没有 Apple Notes 发送记录。候选实现中的 Apple Notes 设置提供默认文件夹、载入文件夹及测试连接，普通文字发送通过 Apple Events。用户截图确认失败原因是 macOS 拒绝 Pomelo 自动化控制备忘录。连续测试连接和载入文件夹时，同一条权限提示会重复出现。已去重并补齐简繁中文，快速回归 73 项通过（`build/QA/quick.1hTGIY/`）。之后用户完成系统授权，实际发送成功，Archive 记录为已发送。该次验证覆盖权限拒绝提示与授权后恢复；未单独撤销已授予的权限。

- 用户实机确认 Apple Notes 发送成功，且可查看现有文件夹。依据反馈，将「载入文件夹」及单独的选择菜单合并为「选择文件夹…」。打开时重新读取列表，可选现有文件夹或返回默认文件夹。快速回归 73 项通过（`build/QA/quick.uy7I5e/`），合并后界面仍待候选包实机复验。

- 上一轮预览 ZIP 位于 `build/QA/f8-notes-picker.jQfOE9/Pomelo-preview-macOS.zip`。SHA-256 为 `4eba115b983a843f30da3fb44d2c7b334d83b43bdd417821e294b3af5fec4d9c`。双架构构建、Release 隔离和解包验签通过。

- 包含新版选择器的完整 QA 通过，托管 XCTest 173 项、原生 smoke 7 项，0 失败、0 跳过（`build/QA/full.FNhVlt/`）。此前的辅助功能断言与截图失败未重现。该套件未实际读取 Apple Notes 文件夹，新版选择器仍需用预览 App 复验。

- 实机启动新版，Apple Notes 的「选择文件夹…」单击后加载列表，默认文件夹仍可选择，选择后关闭弹层。观察到重复文件夹条目，已按 Notes 文件夹 ID 去重，同名不同 ID 保留。快速回归 74 项通过（`build/QA/quick.SRETJr/`）。去重版在已授权的桌面复验通过，弹层出现 26 个选项（含默认文件夹），该列表无重复标签。关闭弹层后仍显示原来的默认文件夹。

- 上一轮预览 ZIP 为 `build/QA/f8-notes-dedup.EmLRVV/Pomelo-preview-macOS.zip`，SHA-256 为 `d8cdca8b991334f9842380cc290325bbbaebd80002deb9e3f4a27143e20b57a0`。双架构 Release 构建、隔离及解包验签通过。

- 未配置 OAuth 时，发送入口在读取凭据或发出网络请求前停止，提示改用 Apple Notes 或 Obsidian。两项定向测试通过，验证未发出外部请求，草稿正文及失败记录保留（`build/QA/focused.khcoGD/`）。
- 当前预览 ZIP 为 `build/QA/f8-preview-ready.Sxx2Lg/Pomelo-preview-macOS.zip`，SHA-256 为 `fd99eb28a1d7b1df1bcca025407d0a35dc6fb0c89fe23c4b5b94eacd3c7995d8`。构建、隔离和临时目录解包验签通过。工作区暂存副本曾带入 Finder 扩展属性，最终包在临时目录签名及验签。

- 包含最终 Todoist 草稿恢复修复的完整复跑（`build/QA/full.YMD8MD/`）：托管 XCTest 175 项全部通过。原生 smoke 7 项均在测试截图阶段报图像创建失败，完整套件未通过；保留结果包，需在可正常截图的桌面复跑。上一轮 7 项 smoke 全通过的结果对应去重与 Todoist 发送提示修复之前的版本。

- 保持显示器唤醒后单独复跑原生 smoke，7 项仍在截图阶段报图像创建失败（`build/QA/smoke.Pb2NZu/`）。确认保持唤醒这一措施未解决问题。下一次从已解锁桌面的 Xcode 运行并核对系统截图权限；保留所有断言和截图步骤。

- 调整原生 smoke 的测试取证：仅在截图调用范围内将 XCTest 明确的「Image creation failed」记录为预期的取证失败，所有行为断言仍正常判定。复跑原生 smoke 7 项全部通过（`build/QA/smoke.l5GYyQ/`），本轮截图正常产生。结合相同应用代码的 175 项托管结果，自动化行为验收通过。

- 最新 ZIP 已上传到不公开的 GitHub QA 草稿。经认证从 GitHub 回下载，SHA-256 与本地候选一致，解包后严格验签和 CLI 检查通过（`build/QA/f8-github-download.RAStqL/`）。已核对草稿未发布，远端亦无对应 tag。

- 隔离升级演练使用临时应用数据目录。F7 Release 写入并退出后，验证本地草稿及 Archive 已保存；从 GitHub 草稿回下载的 F8 App 再打开同一目录，编辑器和 Archive 均显示该笔测试文字。随后在同一个隔离安装路径正常退出 F7，原位用 GitHub 下载的 F8 替换 App。F8 可见旧草稿及 Archive 原文，默认目的地继续显示 F7 设置的 Apple Notes，设置文件逐字节一致。数据与设置沿用通过。另用 Finder 在临时目录对 F7 应用选择「替换」，确认安装后的 F8 Mach-O 与 GitHub 下载内容逐字节一致，严格验签通过。用该 App 读回同一份隔离的 F7 草稿，Archive 记录和设置文件也仍保留。

- 从 Chrome 下载的 ZIP 已在临时目录解包，App 保留下载隔离标记，严格验签通过，Gatekeeper 默认拒绝打开。实际下载副本后来已从 Finder 打开并确认主窗口；此前模拟隔离副本已实测「仍要打开」后进入主窗口。
- VoiceOver 实听暂缓。测试者报告 macOS 仅播放一次欢迎提示，此后全系统无旁白；观察到重新启用后 VoiceOver 服务短暂启动但未保持运行。此前已通过的自动化焦点和播报断言继续保留。

- 补验录音失败与转录中断、重启恢复、避免自动重发、Todoist 不可用等 5 项隔离测试，全部通过（`build/QA/focused.0vAGct/`）。

- 真实全局快捷键基础路径通过。隔离实例注册测试组合后，由测试者在 Finder 前台用实体键盘按两次，确认首次唤起、再次收起并还焦点。原日常快捷键未改，测试实例已退出。随后用户用默认 Control–Q 在全屏浏览器内复验，确认唤起、输入、收起与焦点回到浏览器均通过。沿用 F1 实机证据，包括双屏唤起、断开与重连、主屏切换、外接屏全屏与焦点交接，以及中文候选期间 Return／Shift-Return。此次预览包用单屏复验了全屏主路径。[F1 实机验收记录](../quick-capture/development-design.md#验收对应关系)

- 用户实机确认预览版可录音、返回转录文字并编辑。麦克风到可编辑转录的通路通过。

### 预览验收结论

| 项目 | 结果与范围 |
| --- | --- |
| 下载、首次打开与升级 | 通过。Chrome 下载的 ZIP 校验一致，保留隔离标记的副本从 Finder 启动并显示主窗口。独立 F7 → F8 测试安装保留草稿、存档和目的地设置。 |
| 自动化行为 | 通过。175 项托管测试、7 项原生 smoke 及 5 项定向恢复复验通过。 |
| 快捷键及焦点 | 基础路径和单屏全屏浏览器通过。双屏和核心中文输入法场景沿用 F1 实机验收，新增屏幕排列与其他输入法组合未复测。 |
| 录音与交付 | 麦克风到可编辑转录、Apple Notes 和 Obsidian 同机真实写入通过。Notes 自动化权限拒绝提示及重新授权后成功发送已验证；主动撤销仍未验证。Obsidian 测试文件已完成 iCloud 上传，另一台设备的下载仍未验证。 |
| Todoist 预览限制 | 通过。实机显示连接不可用，隔离回归验证未发送外部请求并保留草稿。 |
| VoiceOver | 自动化焦点和播报断言通过；系统旁白未持续播报，实听延期，不阻塞本次预览。 |

预览版范围已验收。主动撤销权限、第二台设备下载和 VoiceOver 实听列入后续验证。验收基线为上文所列 SHA-256 的预览 ZIP，该构建含本地工作区改动。GitHub QA Release 仍为未公开草稿。

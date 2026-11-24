# Pomelo

Pomelo 是一个 macOS 原生应用。最低运行版本为 macOS 15，Release 构建支持 Apple Silicon 和 Intel。

## 开发

安装 Xcode 27.2（27B52）及其命令行工具。若安装了多个 Xcode，通过 `DEVELOPER_DIR` 选用该版本，并用 `xcodebuild -version` 核对。打开 `Pomelo.xcodeproj`，选择共享的 `Pomelo` scheme。

在仓库根目录执行：

```sh
xcodebuild -project Pomelo.xcodeproj -scheme Pomelo -configuration Debug -destination 'platform=macOS' -derivedDataPath build/DerivedData build
xcodebuild -project Pomelo.xcodeproj -scheme Pomelo -configuration Debug -destination 'platform=macOS' -derivedDataPath build/DerivedData test
```

Debug 构建使用本地 ad hoc 签名，无需 Apple Developer Team。构建后用 `open build/DerivedData/Build/Products/Debug/Pomelo.app` 启动应用。

## QA

从仓库根目录执行 `scripts/qa`。Smoke 与窗口测试需要已登录、未锁屏的 macOS 图形会话。若首次运行需要开启 Automation Mode，在 Xcode 选择 `PomeloSmoke`，执行 Product → Test，并完成 macOS 的认证提示。运行期间请勿同时执行其他会操作桌面的测试。Smoke 使用独立的 `com.elaineyxu.Pomelo.QA` App、临时数据目录和可控的快捷键服务，适合在开发过程中反复运行。

| 改动范围 | 必跑检查 |
| --- | --- |
| 仅文档 | 检查 diff 与链接。涉及命令变更时验证该命令。 |
| Domain、存储、发送适配器或语言资源 | `scripts/qa quick`。涉及草稿恢复或 UI 入口时加跑 `smoke`。 |
| App 启动、快捷键设置、捕捉入口、收起与重启 | `scripts/qa smoke`，加跑相关协调器或存储测试。 |
| 编辑、输入路由、焦点、窗口或格式工具 | `scripts/qa focused CaptureEditorTests CaptureCoordinatorTests`，加跑 `smoke`。协调器套件包含已有的 40 轮焦点测试。 |
| 布局、滚动、文本测量、动效或 Reduce Motion | `scripts/qa animation`，加跑受影响的原生 smoke。检查生成的截图，确认已知的设计细节仍一致。 |
| 工程配置、QA 基础设施、多个子系统联动或发布候选 | `scripts/qa full`，包含全部托管 XCTest 和原生 smoke。发布候选另做下方 Release 检查及功能验收文档要求的实机检查。 |

多条规则同时适用时取并集。如果 `full` 已包含所需的托管与 smoke 场景，就可用它完成最终回归。
Codex 根据根目录 `AGENTS.md` 和上表选择命令。脚本执行被选中的模式并用退出状态报告结果。PR CI 自动运行现有托管套件和 Release 检查，原生 smoke 需要在可用的桌面会话中选择执行。

用例可单独重跑。例如：

```sh
scripts/qa focused CaptureCoordinatorTests/testFirstShowAttachesEditorBeforeFocusing
scripts/qa focused PomeloUITests/CaptureSmokeTests/testCaptureCanTypeHideReopenAndRecoverAfterQuit
```

每次运行在 `build/QA/` 创建独立结果目录，保存重跑命令、环境、`.xcresult`、完整日志、测试摘要和可导出的附件。动效用例在 AppKit 窗口展开中检查行可见性，并附视口与窗口尺寸时间序列及截图。截图将窗口内容合成到系统背景色，以便检查文字裁切。桌面合成后的 Liquid Glass 材质仍需原生截图或实机复核。自动断言分别覆盖正常动效与 Reduce Motion 的直接调整分支。测试通过注入偏好运行两种行为，无需修改本机设置。

先保留首次失败的结果，再用日志中的用例和 `replay.sh` 复现。修复后重跑原场景与相邻回归。若单跑通过、完整套件失败，保留两份报告并按完整套件复验。已批准的设计参照只随批准的设计变动更新。

40 轮焦点测试在同一进程内切换气泡和另一原生面板。每次请求后核对 AppKit 的 key-window 交接，并在后续检查点断言窗口仍拥有焦点。结果包中的 `window-focus-event-trace` 记录每一轮的 key/resign 事件、前台应用是否改变及编辑器 responder 状态。

### 已知限制

- **跨 App 焦点。** 偶发出现气泡可见、编辑器已有光标但未收到真实键盘输入。原始失焦原因未确认。40 轮回归验证同进程内的焦点交接，跨 App 和全屏 Space 的真实路由仍需实机验收。
- **Automation Mode。** 原生 smoke 可能在任何用例启动前因 macOS 自动化认证超时。保留失败结果并报告为环境阻塞。在已登录、未锁屏并完成 Xcode 认证的会话中复跑 `scripts/qa smoke`。
- **实机专项。** 真实全局快捷键注册与注销、跨 App 和全屏 Space 输入、输入法候选、VoiceOver 实际播报与连续导航、多屏切换，以及 Liquid Glass 和动效观感，按改动范围或发布要求进行 [Quick Capture 实机验收](docs/features/quick-capture/development-design.md#验收对应关系)。Smoke 使用拉丁键盘输入和快捷键替身来验证编辑、冲突提示、回退与偏好持久化。

## 检查通用构建

```sh
xcodebuild -project Pomelo.xcodeproj -scheme Pomelo -configuration Release -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData build
xcrun lipo -archs build/DerivedData/Build/Products/Release/Pomelo.app/Contents/MacOS/Pomelo
```

Release 命令生成供本地验证的构建。官网分发所需的签名与公证由发布流程处理。

`lipo -archs` 的结果应同时包含 `arm64` 和 `x86_64`。CI 通过 `scripts/verify-release-isolation.py` 对架构及实验入口隔离作实际断言。

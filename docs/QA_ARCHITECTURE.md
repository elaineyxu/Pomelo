# Pomelo — QA 架构

## 设计摘要与关键决策

优先验证用户行为、草稿安全和设计一致性。开发时先跑改动相关的检查，跨子系统改动和发布候选再跑完整回归。失败证据应足以让开发者或 Codex 复现、定位、修复和复验。行覆盖率可辅助定位缺口，不作为通过门槛。

复用 XCTest 和 Xcode 的构建与结果格式。托管测试负责可控的状态和故障，独立 smoke 构建负责真实启动及 UI 入口，同时隔离日常草稿和系统快捷键。动效以几何断言决定通过与否，截图用于定位和设计复核，目前没有像素对比门槛。 原生 smoke 的手动截图仍尽量留存。若 XCTest 报已知的图像创建失败，该截图记为缺失证据，行为断言继续执行并照常决定测试结果。视觉复核仍需取得截图或实机确认。

## 测试分层与职责

| 层 | 自动化程度 | 职责与边界 |
| --- | --- | --- |
| [托管 XCTest](../PomeloTests) · `Pomelo` scheme | 自动 | 验证手势状态、Markdown、存储、交付、本地化，以及同进程内的 AppKit 编辑、窗口和焦点。普通测试宿主通过 `POMELO_TESTING` 跳过生产服务，涉及存储的场景使用临时数据。 |
| [原生 XCUITest smoke](../PomeloUITests/CaptureSmokeTests.swift) · `PomeloSmoke` scheme | 自动，需要可用的桌面会话 | 从主窗口打开气泡，验证直接输入、收起后继续编辑、退出后恢复草稿。另查无效数据目录拒绝启动，以及快捷键修改、取消和冲突回退。使用独立 App 标识、临时数据目录、拉丁键盘输入和快捷键替身。 |
| [布局与动效回归](../PomeloTests/QuickCapture/CaptureCoordinatorTests.swift) · 托管 XCTest | 部分自动 | AppKit 窗口展开时自动断言文字可见、中间高度、滚动和收缩。注入 Reduce Motion 偏好以验证直接调整，无需切换本机设置。截图和几何轨迹自动留存，材质与动效观感由实机复核。 |
| 系统级验收 | 手动 | 按改动范围或发布要求验证真实全局快捷键、跨 App 和全屏 Space 输入、输入法候选、多屏切换，以及 Liquid Glass 和动效观感。VoiceOver 实听与导航集中在发布候选验收。见 [Quick Capture 验收矩阵](features/quick-capture/development-design.md#验收对应关系)。 |

## 测试与验证

### QA 入口与选测规则

在仓库根目录运行 [`scripts/qa`](../scripts/qa)。使用 Xcode 27.2（27B52）。窗口测试和原生 smoke 需要已登录、未锁屏的 macOS 图形会话，避免与其他桌面自动化同时运行。

| 改动范围 | 执行方式 |
| --- | --- |
| 仅文档 | 检查 diff 和链接。命令有变动时验证该命令。 |
| Domain、存储、发送适配器、语言资源 | `scripts/qa quick`，包含对应的快速行为和 Bundle 检查。涉及草稿恢复或 UI 入口时加跑 `smoke`。 |
| 启动、快捷键设置、捕捉入口、收起与重启 | `scripts/qa smoke`，加跑相关协调器或存储测试。 |
| 编辑、输入路由、焦点、窗口、格式工具 | `scripts/qa focused CaptureEditorTests CaptureCoordinatorTests`，加跑 `smoke`。 |
| 布局、滚动、测量、动效、Reduce Motion | `scripts/qa animation`，加跑受影响的 smoke，查看对应截图。 |
| 工程配置、QA 基础设施、多个子系统联动、发布候选 | `scripts/qa full`，依次运行全部托管 XCTest 和原生 smoke。发布候选另做 Release 与所需实机验证。 |

多条规则同时适用时取并集，先跑最窄的检查。`focused` 接受测试类或 `类名/用例名`。用 `PomeloUITests/` 前缀可选择原生用例。Codex 根据 [AGENTS.md](../AGENTS.md) 和上表选择模式，脚本接受显式命令，当前没有基于 Git diff 的自动调度。

开发阶段用自动回归核对可访问名称、状态、焦点和播报逻辑。实际启用 VoiceOver 的朗读和导航随发布候选集中验收一次，功能开发与日常回归沿用自动检查结果。

### CI 与 Release 检查

[macOS PR CI](../.github/workflows/macos.yml) 固定 Xcode 与锁定的依赖版本，执行 Debug 构建、托管 XCTest、双架构 Release 构建及 [Release 隔离检查](../scripts/verify-release-isolation.py)。CI 保留测试结果和构建日志，原生 smoke 由本机 QA 入口执行。`full` 是测试回归入口，Release 产物检查由 CI 或发布验证单独执行。需要本地核对通用构建时可运行：

```sh
xcodebuild -project Pomelo.xcodeproj -scheme Pomelo -configuration Release -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData build
xcrun lipo -archs build/DerivedData/Build/Products/Release/Pomelo.app/Contents/MacOS/Pomelo
```

预期架构为 `arm64` 和 `x86_64`。分发签名与公证由发布流程处理。

## 失败处理与证据

每次运行在 `build/QA/<run>/` 留下环境信息和 `replay.sh`。各 scheme 目录保存完整命令、`xcodebuild.log`、可用的 `.xcresult`、`summary.json` 和导出的附件。无用例运行、全部跳过或执行失败时，脚本返回非零。附件导出失败时从结果包查看。原始产物保存在本机或 CI，不加入 Git。

1. **复现。** 保留首次失败的结果，用 `replay.sh` 或 `focused` 重跑。单独通过、全套失败时保留两份报告，并以原套件为复验场景。
2. **定位。** 从失败断言和相关附件核对操作、预期和实际结果。焦点轨迹记录每轮 AppKit key/resign、前台变化和编辑器 responder 状态。动效轨迹记录窗口高度、视口和文字行位置。
3. **修复与复验。** 修复产品问题或已证实的测试夹具问题，重跑原场景及相邻检查，再按改动范围执行完整回归。保留首次失败并记录仍未验证的检查。

## 实现验收记录

### 2026-11-24 QA 工作流与焦点回归

- **动效故障注入。** 在隔离源码副本中分别使窗口瞬间跳到目标高度、使文字在展开中裁切，两次都触发了对应断言。这是一次性对照验证，常规回归执行正常产品路径。
- **40 轮焦点调查。** 原始失败时，编辑器仍是 first responder，但气泡和测试窗口都未持有 key window。给相同的原生交接引入延后后，旧检查点提前失败，改用 AppKit key-window 通知后通过全部 40 轮。后续仍断言焦点没有丢失。该对照验证了测试同步缺陷，原始失焦的具体触发原因仍未确认。
- **交付验证。** 焦点修复通过单项复跑及 80 项托管 XCTest；原生 smoke 初次因 Automation Mode 超时未启动，单独复跑 3 项通过。[QA 合并 CI](https://github.com/elaineyxu/Pomelo/actions/runs/45373032334) 通过 XCTest、双架构 Release 和隔离检查。

## 已知限制与实机验收

- **跨 App 焦点。** 气泡偶发有光标但收不到真实键盘输入。跨 App 和全屏 Space 路由仍需实机验证。
- **Automation Mode。** 认证可能在用例启动前超时。保留结果并标为环境阻塞，在已解锁桌面用 Xcode 的 `PomeloSmoke` → Product → Test 完成系统认证，再跑 `scripts/qa smoke`。
- **手动检查。** 按改动范围和发布要求执行 [Quick Capture 验收矩阵](features/quick-capture/development-design.md#验收对应关系)，记录已验证的设备、场景与结果。

## 后续开发与维护

沿用 [开发规则](../AGENTS.md#qa)。优先复用捕捉、编辑、草稿和交付等共享场景。领域行为放在现有托管套件，原生入口或重启行为放进 smoke，布局和动效用几何断言搭配可审查的截图。对真实系统能力记录实机范围和结果。验证标准来自功能验收或已确认的设计，变更获批后才更新设计参照。

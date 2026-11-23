# Project Foundation — 开发设计

> 文档类型：开发设计<br>
> 文档状态：已验收<br>
> 设计日期：2026-11-19<br>
> 实现基线：`d5cd547`（PR #1 合并提交）

## 设计摘要与关键决策

F0 建立可重复构建、启动和测试的 macOS 原生应用工程，为后续 Quick Capture、Direct Send 和语音输入提供基础。F0 的交付物是工程与测试入口，不包含 F1–F7 的功能实现。

| 事项 | 技术决策 | 依据及取舍 |
| --- | --- | --- |
| 最低系统版本 | macOS 15 | 覆盖仍运行较旧系统的设备；macOS 26 的 Liquid Glass 需要可用性判断和较旧系统上的视觉方案。 |
| 处理器 | Apple Silicon 与 Intel | 发布产物需包含 `arm64` 和 `x86_64`；增加构建及至少一台 Intel 设备的兼容验证成本。 |
| 发布渠道 | 官网直发优先 | 后续按 Developer ID 签名、公证和分发设计；这不等于已决定关闭 App Sandbox 或取得任何系统权限。 |
| 工程形式 | 原生 Xcode 项目 | 直接维护 `.xcodeproj`，减少 F0 的生成工具依赖；配置变更需在项目文件中审查。 |
| 界面技术 | SwiftUI + 必要的 AppKit；窗口控制边界待验证 | SwiftUI 适合常规界面与状态驱动的视图；悬浮窗口、焦点与应用激活需要在 F1 评估 AppKit 控制。F0 不预定具体窗口类或快捷键库。 |
| 语言与依赖 | Swift；F0 不引入第三方运行时依赖 | Apple 平台能力足以建立工程骨架；后续 Feature 在有具体接口和验证结果时再选依赖。 |

## 模块职责与接口边界

工程包含一个 macOS App target 和一个托管在 App 内运行的 XCTest target，使用同一共享 Xcode scheme 供本地与 CI 执行：

```text
Pomelo.xcodeproj/                 # 原生 Xcode 工程与共享 scheme
Pomelo/                           # App target
  App/                            # 应用入口、生命周期与依赖装配
  UI/                             # SwiftUI 视图；F0 只放启动所需的最小界面
PomeloTests/                      # 测试 target
```

Domain、Platform 和 Resources 目录在需要对应业务规则、系统适配或资源时创建。

依赖方向为 UI 调用 Domain 的业务接口，Platform 实现系统能力并由 App 入口装配；Domain 不依赖 SwiftUI 或 AppKit。跨边界接口应以业务输入、结果和错误表达能力，而不暴露窗口、文件句柄或服务商 SDK 类型。具体协议、数据类型和状态转换由使用它们的 Feature 定义，F0 不创建空抽象。F0 只需最小可启动界面及一项有实际断言的测试，避免空测试成为虚假的测试入口。

## 工程初始化、构建与开发环境

使用 Xcode 的 macOS App 模板建立 Swift 工程，部署目标设为 macOS 15，创建共享 `Pomelo` scheme 和测试 target。Debug 构建使用本机开发签名；Release 分发签名、公证及 entitlements 在 F7 决定并验证。项目配置应可在干净检出后打开、构建和测试，不依赖开发者个人路径或提交的凭据。

本地与 CI 使用 Xcode 27.2（27B52）。工程采用 Swift 6 语言模式及其并发检查。应用 Bundle ID 为 `com.elaineyxu.Pomelo`，使用仓库所有者命名空间。本地构建使用 ad hoc 签名，无需 Team ID。分发 Team ID 由 F7 确定。

以下为共享 scheme 的构建与测试接口；工程中的实际名称须与命令一致，并在 README 记录：

```sh
xcodebuild -project Pomelo.xcodeproj -scheme Pomelo -configuration Debug -destination 'platform=macOS' -derivedDataPath build/DerivedData build
xcodebuild -project Pomelo.xcodeproj -scheme Pomelo -configuration Debug -destination 'platform=macOS' -derivedDataPath build/DerivedData test
```

构建产物放在被版本控制排除的 `build/`。通用二进制的 Release 构建应检查产物同时包含 `arm64` 与 `x86_64`；Apple Silicon 上的测试不能替代 Intel 实机验证。CI 推荐 GitHub Actions 的 macOS runner，在 PR 上运行无分发凭据的构建与测试；runner 镜像和 Xcode 版本应固定。签名、公证与发布不放入普通 PR 检查。

## 测试与验收

| 验收项 | 验证方式 | F0 通过条件 |
| --- | --- | --- |
| 工程可复现 | 干净检出后用记录的 Xcode 版本执行本地构建命令，CI 重复执行 | 无个人配置或密钥即可完成 Debug 构建。 |
| 应用可启动 | 在 macOS 15 与 macOS 26 实机环境中打开 Debug 应用 | 应用启动并显示最小界面，无启动崩溃。 |
| 测试入口有效 | 运行测试命令，测试 target 含有实际行为断言 | 命令成功，测试被发现并执行；失败会导致非零退出。 |
| 架构覆盖 | 检查 Release 产物架构；在 Intel Mac 上进行启动检查 | 产物含两种架构，Intel 启动检查通过。 |
| CI 可复现 | 对 PR 运行 macOS CI | 构建与测试结果可见；若仓库启用分支保护，将其设为必需检查。 |

F1 的全局快捷键、输入焦点和悬浮窗口，F2/F4 的真实目标应用交付，F3 的 ASR 质量与延迟，以及 F7 的发布包和异常恢复均由各自 Feature 定义测试；F0 不以空壳工程声称这些体验已通过。

## 待验证假设、实现顺序与风险

| 假设或未决事项 | 验证方法 | 对设计的影响 |
| --- | --- | --- |
| macOS 15–25 可用系统原生材质提供可接受的 Quick Capture 视觉 | F1 在 macOS 15 与 26 上制作同一输入界面的原型并实机比较可读性、尺寸和交互 | 若差异影响使用，F1 明确分版本视图或调整最低系统版本；不能把 Liquid Glass 当作全版本能力。 |
| SwiftUI 与 AppKit 组合可满足快捷键唤起后的窗口层级、焦点和返回原应用要求 | F1 以真实多应用场景做最小窗口原型，验证激活、输入法、取消和重复唤起 | 结果决定窗口控制方式、生命周期及 UI 边界。 |
| 官网直发路径能满足 Obsidian 文件访问及 Apple Notes 等集成需要 | F2/F4 分别验证目标应用的实际接入路径、授权和系统限制；F7 验证 entitlements、签名及公证 | 决定是否启用 App Sandbox、访问授权持久化方式与最终发布配置；F0 不预设权限已取得。 |
| CI 能稳定完成 macOS 构建与测试 | 在固定 Xcode runner 上执行 PR 检查 | 若 runner 与本地工具链不一致，先固定版本或调整构建矩阵。 |

实现顺序为：创建最小工程与共享 scheme → 设置部署目标和构建配置 → 加入测试 target 与实际断言 → 建立 CI → 在目标系统与处理器环境中验证。各阶段保持工程可构建。

ASR Provider、流式接口与 BYOK 细节由 F3/F5 决定；Obsidian、Apple Notes、Todoist 的接入机制由 F2/F4 决定；Backup Inbox 的存储与恢复策略由 F2/F7 决定。上述事项尚未确定，F0 仅保留工程扩展空间。

## 实现验收记录

### 2026-11-19 工程构建、启动与测试入口

- **本地构建与启动。** 使用共享 `Pomelo` scheme 完成 Debug 和 Release 构建，Debug 应用可启动并显示最小界面。通过 `lipo -archs` 确认 Release 包含 `arm64` 与 `x86_64`。
- **测试入口。** 托管 XCTest 执行 **1 项通过、0 失败**，核对宿主 App 的 Bundle ID 和 macOS 15.0 部署目标。首次执行受命令沙盒限制，无法连接 `testmanagerd`；解除命令沙盒限制后复跑通过（`Test-Pomelo-2026.11.19_15-59-01-+0800.xcresult`）。
- **CI 与集成。** [macOS CI](https://github.com/elaineyxu/Pomelo/actions/runs/44484756794) 通过，[PR #1](https://github.com/elaineyxu/Pomelo/pull/1) 于当天合入 `main`。

F0 按初版工程基础范围收为 Done。macOS 15 与 Intel 设备的实际启动兼容性尚未完成，随 F7 的系统兼容性回归验证；部署目标及双架构构建不替代实机结果。官网签名、公证和发布配置仍由 F7 落地。

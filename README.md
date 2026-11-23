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

## 检查通用构建

```sh
xcodebuild -project Pomelo.xcodeproj -scheme Pomelo -configuration Release -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData build
xcrun lipo -archs build/DerivedData/Build/Products/Release/Pomelo.app/Contents/MacOS/Pomelo
```

Release 命令生成供本地验证的构建。官网分发所需的签名与公证由发布流程处理。

`lipo -archs` 的结果应同时包含 `arm64` 和 `x86_64`。CI 通过 `scripts/verify-release-isolation.py` 对架构及实验入口隔离作实际断言。

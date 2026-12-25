# 从源代码构建声屿

[返回项目首页](README.md)

以下命令均从仓库根目录开始执行。首次构建需要联网下载依赖。

## 项目结构

| 目录 | 内容 |
| --- | --- |
| [macos](macos/) | SwiftUI、AppKit 界面和 AVFoundation 播放逻辑 |
| [android](android/) | Kotlin、Jetpack Compose 界面和 Media3 播放逻辑 |
| [scripts](scripts/) | Mac 应用构建、音频解码及更新签名脚本 |
| [tests](tests/) | Mac 歌词、CUE、播放队列和封面流测试 |
| [.github/workflows](.github/workflows/) | 自动构建、测试与发布流程 |

## Mac

使用搭载 Apple 芯片的 Mac，安装 Xcode 26 及命令行工具。以下命令读取项目版本号并构建应用。

```bash
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' macos/Info.plist)
scripts/build-mac.sh "$version"
```

构建产物位于 `dist/`，包括应用、DMG 安装包和 ZIP 更新包。运行以下命令检查播放队列和封面流逻辑。

```bash
xcrun swiftc -swift-version 5 -parse-as-library macos/PlaybackPlan.swift tests/PlaybackPlanSmoke.swift -o dist/playback-plan-tests
dist/playback-plan-tests
```

完整的歌词、CUE、应用结构和签名检查见 [Mac 构建流程](.github/workflows/release.yml)。

## Android

建议使用 Linux 构建环境，安装 JDK 17、Android SDK Platform 35、NDK r27 或更高版本及 Gradle 8.14.3。将 `ANDROID_NDK_HOME` 指向 NDK 安装目录。

```bash
bash android/native/build.sh
cd android
gradle testDebugUnitTest assembleRelease
```

首次构建或原生解码组件变更后，需要重新运行解码组件构建脚本。APK 位于 `android/app/build/outputs/apk/release/`。未配置发布密钥时，本地构建使用调试密钥签名，无法覆盖安装正式版。

详见 [Android 构建流程](.github/workflows/android.yml)和[模拟器检查流程](.github/workflows/android-check.yml)。

## 版本发布

推送到 `main` 时，若触发对应平台的构建流程且该版本尚未发布，工作流会在通过相关检查并完成签名后创建 GitHub Release。两个平台独立维护版本号。

| 平台 | 版本字段 | 发布标签 | GitHub Actions 密钥 |
| --- | --- | --- | --- |
| Mac | [Info.plist](macos/Info.plist) 中的 `CFBundleShortVersionString` | `v<版本号>` | `SPARKLE_PRIVATE_KEY` |
| Android | [build.gradle.kts](android/app/build.gradle.kts) 中的 `appVersion` | `android-v<版本号>` | `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD` |

Mac 正式版包含 DMG、签名更新包和 `appcast.xml`。Android 正式版提供签名 APK，发布时不标记为 GitHub 的 Latest，以保留 Mac 自动更新入口。两个平台均随版本提供对应的 FFmpeg 源代码。

Android 签名别名默认为 `soundisle`，可通过 `ANDROID_KEY_ALIAS` 指定。请勿将私钥、密钥库或签名密码提交到仓库。

<p align="center"><img src="macos/AppIcon.png" width="100" alt=""></p>

<h1 align="center">声屿 Sound Isle</h1>

<p align="center">原生 macOS 本地音乐播放器</p>

## 安装

从 [GitHub Releases](../../releases/latest) 下载 DMG，把「声屿」拖入「应用程序」。需要 Apple 芯片和 macOS 12 或更新版本。

音乐文件留在原来的位置，声屿只记住它们在哪里。新版本会自动提示更新，也可以在「声屿 → 检查更新…」手动检查。

## 功能

- 从访达拖入音乐，或用文件、文件夹选择器导入；也可以把歌曲拖到别的软件里。
- 按歌曲、歌手、专辑、收藏浏览；专辑可用网格、3D 封面流或年代时间线查看，双 CD 专辑分开显示。
- 封面流里可以把专辑翻到背面看曲目表，也可以「抽一张唱片」随机播放。
- 同步滚动的歌词和全屏沉浸歌词，左边可显示封面或唱机；背景取自封面颜色并缓慢流动。
- 支持本地 LRC、LRCLIB 搜索和单曲歌词时间微调。
- 播放队列、插播、随机和循环；菜单栏迷你播放器；AirPlay 输出选择。
- 外接硬盘和 U 盘上的歌曲：断开时自动跳过，接回后恢复。
- 关掉窗口后继续播放，点击 Dock 图标回到播放器。

播放由 AVFoundation 处理。随应用分发的 LGPL FFmpeg 辅助程序为 WMA、APE、Ogg/Opus 等提供本地解码，并读取音频标签。歌词或百科请求只发送搜索词。

## 构建和发布

`macos/` 包含 SwiftUI、AppKit 界面和本地播放逻辑。GitHub Actions 在 Mac 构建机上编译并验证 DMG。Apple 芯片 Mac 上也可运行 `scripts/build-mac.sh`。

每次推送都会在 GitHub 的 Mac 构建机上编译并检查应用，DMG 在对应构建的 artifacts 里。

发布新版本：修改 `macos/Info.plist` 里的 `CFBundleShortVersionString`，推送到 `main`。如果这个版本还没有发布，构建会用仓库 Secret `SPARKLE_PRIVATE_KEY` 给更新包签名，并在 Release 里放上 DMG、更新 ZIP、`appcast.xml` 和 FFmpeg 对应源码。已安装的声屿会通过 `appcast.xml` 发现新版本并自动更新。更新公钥写在 `macos/Info.plist`（`SUPublicEDKey`），私钥只存在仓库 Secret 里。

<p align="center">
  <img src="macos/AppIcon.png" width="128" alt="声屿图标">
</p>

<h1 align="center">声屿 Sound Isle</h1>

<p align="center">
  为 Mac 和安卓手机打造的本地音乐播放器。<br>
  安静、克制，专注于你自己收藏的音乐。
</p>

<p align="center">
  <a href="../../releases/latest"><img alt="Mac 版" src="https://img.shields.io/github/v/release/Guotaohu/sound-isle?label=Mac%20%E7%89%88&color=444"></a>
  <a href="../../releases?q=android&expanded=true"><img alt="安卓版" src="https://img.shields.io/github/v/release/Guotaohu/sound-isle?filter=android-v*&label=%E5%AE%89%E5%8D%93%E7%89%88&color=444"></a>
  <img alt="macOS" src="https://img.shields.io/badge/macOS-12%2B-444">
  <img alt="Android" src="https://img.shields.io/badge/Android-10%2B-444">
</p>

<p align="center">
  <a href="../../releases/latest"><b>下载 Mac 版</b></a>
  &nbsp;·&nbsp;
  <a href="../../releases?q=android&expanded=true"><b>下载安卓版</b></a>
</p>

---

## 简介

声屿是一款专为本地音乐收藏设计的播放器，有 Mac 和安卓两个版本，都是完全原生的应用：Mac 版用 Swift、SwiftUI 和 AppKit 编写，安卓版用 Kotlin 和 Jetpack Compose 编写。

声屿不依赖任何流媒体服务，不需要账号，也不会上传你的音乐。我们相信，听自己收藏的音乐应该是一件从容的事：界面安静，动画顺滑，细节有质感，其余的都让位给音乐。

两个版本采用同一套设计：只有深色模式，配色克制，强调色是柔和的白色，背景的颜色取自正在播放的专辑封面。

## 特色

### 歌词
- 逐行同步滚动的歌词，换行时平稳滑动，没有跳动和停顿。点按任意一行即可跳到那里播放。
- 全屏沉浸歌词：背景取自专辑封面的颜色，并缓慢流动；暂停时画面会随之沉下来，光线变暗，颜色变淡。
- 读取本地 LRC 歌词文件和音乐文件内嵌的歌词。
- 自动配歌词：没有歌词的歌曲，播放时会依次在 LRCLIB 和网易云音乐查找，只采用歌名和时长都对得上的结果。配错了可以手动搜索其他歌词。

### 专辑
- 三种浏览方式：网格、3D 封面流、年代时间线。
- 在封面流中可以把专辑翻到背面查看曲目；「抽一张」会随机抽出一张唱片。
- 双 CD 等多碟专辑按碟分组显示。
- 自动补全专辑年份：音乐文件里没有写年份的专辑，从 iTunes 和 MusicBrainz 查找。查到的年份只记在声屿里，不改动音乐文件。
- 安卓版还会为没有封面的专辑联网查找封面（iTunes、网易云音乐、MusicBrainz），并为歌手配上照片（维基百科、网易云音乐）。

### 本地音乐
- **整轨专辑（CUE）**：一个大音频文件配一个 .cue 曲目表的专辑，会自动拆成独立的歌曲，可以单独播放、收藏和加入队列。CUE 文件支持 UTF-8、GBK、Big5 等常见编码。
- **繁简合并**：繁体和简体写法的歌手与专辑视为同一个，例如「孫燕姿」和「孙燕姿」。
- **拼音搜索**：搜索支持中文、拼音全拼和拼音首字母，例如输入 `syz` 就能找到孙燕姿。
- **封面**：读取内嵌封面，或者自动从专辑文件夹中找到封面图。
- 音乐文件始终留在原来的位置，声屿只记住它们在哪里，不会移动或修改。

### 两个版本的区别

| 功能 | Mac 版 | 安卓版 |
|---|:---:|:---:|
| 同步歌词与沉浸歌词 | ✓ | ✓ |
| 自动配歌词、补全专辑年份 | ✓ | ✓ |
| 网格、封面流、年代时间线 | ✓ | ✓ |
| 整轨 CUE 拆分 | ✓ | ✓ |
| 繁简合并、拼音搜索 | ✓ | ✓ |
| 播放队列、随机与循环播放 | ✓ | ✓ |
| 后台播放与系统播放控制 | ✓ | ✓（通知栏、锁屏、耳机线控） |
| 封面流中转动的唱片 | ✓ | ✓ |
| 单曲歌词时间微调、手动导入歌词 | ✓ | ✓ |
| 不打开窗口也能控制播放 | ✓（菜单栏迷你播放器） | ✓（桌面小组件） |
| 选择播放设备 | ✓（AirPlay） | ✓ |
| 键盘快捷键与媒体键 | ✓ | — |
| 把整轨中的单曲取出为独立 FLAC | ✓（拖出） | ✓（分享） |
| 外接硬盘歌曲的处理 | ✓ | — |
| 歌手照片 | ✓ | ✓ |
| 维基百科简介 | ✓ | ✓ |
| 联网补全专辑封面 | — | ✓ |
| APE、WMA、WavPack 等格式 | ✓ | ✓ |
| 自动更新 | ✓ | ✓（应用内下载安装） |

## 系统要求

| 项目 | Mac 版 | 安卓版 |
|---|---|---|
| 系统 | macOS 12 Monterey 或更新版本 | Android 10 或更新版本 |
| 处理器 | Apple 芯片（M1 及后续机型） | 不限 |
| 安装包大小 | 约 7 MB | 约 12 MB |

## 支持的格式

- **Mac 版**：MP3、AAC、ALAC、FLAC、WAV、AIFF，以及 APE、WMA、Ogg Vorbis、Opus、WavPack 等。能自动识别并修复 GBK、Big5 编码造成的标签乱码，也支持写在 FLAC 文件内部的曲目表。
- **安卓版**：MP3、AAC（M4A）、ALAC、FLAC、WAV、AIFF、Ogg Vorbis、Opus，以及 APE、WMA、WavPack 等。同样能修复 GBK 编码造成的标签乱码，支持写在音频文件内部的曲目表。手机系统不能直接播放的格式会先解码再播放。

## 安装

### Mac 版
1. 从 [Releases 页面](../../releases/latest) 下载 `.dmg` 文件。
2. 打开 DMG，把「声屿」拖进「应用程序」文件夹。
3. 第一次打开时，如果 macOS 提示无法验证开发者，请前往「系统设置 → 隐私与安全性」，点击「仍要打开」。这一步只需要做一次。

> 声屿目前没有经过 Apple 公证，所以第一次打开需要手动确认。每次更新都会经过签名校验，详见下文「更新」。

### 安卓版
1. 在手机浏览器中打开 [Releases 页面](../../releases?q=android&expanded=true)，下载最新的 `SoundIsle-<版本号>-android.apk`。安卓版的版本标签以 `android-v` 开头。
2. 打开下载好的 APK。如果系统提示禁止安装未知来源的应用，按提示允许浏览器或文件管理器安装应用。
3. 第一次打开时，点「添加音乐文件夹」，选择手机里存放音乐的文件夹。

## 快速上手

### Mac 版
- **导入音乐**：把音乐文件或文件夹拖进窗口，或使用「文件 → 导入音乐…」（⌘O）。
- **沉浸歌词**：点击左下角的封面，或按 ⌘L。
- **设置**：「声屿 → 设置…」（⌘,）。

| 操作 | 快捷键 |
|---|---|
| 播放 / 暂停 | 空格 |
| 上一首 / 下一首 | ⌘← / ⌘→ |
| 快退 / 快进 5 秒 | ← / → |
| 调节音量 | ⌘↑ / ⌘↓ |
| 沉浸歌词 | ⌘L |
| 全屏 | ⌃⌘F |
| 退出全屏视图或搜索框 | Esc |

### 安卓版
- **添加或移除音乐文件夹**：「设置 → 音乐文件夹」。新增歌曲后，可以点「重新读取音乐文件夹」。
- **正在播放**：点按屏幕底部的迷你播放条，或向上轻扫；向下轻扫收起。
- **歌词与队列**：在正在播放页面底部点歌词按钮或队列按钮；点全屏按钮进入沉浸歌词。
- **歌曲菜单**：长按任意一首歌，可以下一首播放、加入队列、收藏、分享、查看歌曲信息，或前往专辑和歌手。
- **封面流**：点按中间的专辑开始播放，唱片会从封面后面滑出来转动；下方的按钮可以翻面和抽一张。
- **歌词快了或慢了**：在歌词页右上角的菜单里选「调整歌词时间」。
- **桌面小组件**：长按桌面空白处，在小组件里找到声屿。
- **切换专辑视图**：在「专辑」页右上角，在网格、封面流和时间线之间切换。

两个版本新加入的视觉效果都可以在「设置」中关闭，例如背景随封面变色、背景流动和暂停时画面变暗。

## 更新

### Mac 版
声屿内置自动更新（[Sparkle](https://sparkle-project.org)），默认每天检查一次，也可以在「声屿 → 检查更新…」手动检查。

每个更新包都用 EdDSA 私钥签名。应用在安装前会用内置的公钥校验签名，校验不通过的更新包不会被安装。

### 安卓版
安卓版每天检查一次新版本，有新版本时会提示你，可以在应用里直接下载并安装，也可以在「设置 → 更新」中立即检查。第一次更新时，安卓会请你允许声屿安装应用。

每个安卓版本都使用同一个发布密钥签名。安卓会拒绝签名不一致的安装包覆盖已有的声屿，因此只有正式发布的版本才能更新它。

## 隐私

- 声屿没有账号系统，不收集统计数据，也不上传你的音乐或音乐库。
- 只有以下几种情况会联网，发送的内容只有歌名、歌手和专辑名等搜索词：
  - 查找歌词（LRCLIB、网易云音乐），可以在设置中关闭自动查找
  - 补全专辑年份（iTunes、MusicBrainz），可以在设置中关闭
  - 获取歌手照片（维基百科；安卓版还会查网易云音乐），可以在设置中关闭；在专辑或歌手页面手动查找简介（维基百科）
  - 安卓版为没有封面的专辑查找封面（iTunes、网易云音乐、MusicBrainz、Cover Art Archive），可以在设置中关闭
  - 检查更新（GitHub），安卓版可以在设置中关闭
- 音乐库资料保存在本机：Mac 版在 `~/Library/Application Support/Sound Isle/`，安卓版在应用自己的私有存储中，卸载应用时一并删除。

## 常见问题

**导入后歌曲名显示为问号或乱码？**
Mac 版会自动尝试修复常见的编码问题。如果仍然显示不正确，说明文件里的标签本身已经损坏，可以用标签编辑工具修正后重新导入。

**整轨专辑没有被拆分？**
请确认 `.cue` 文件和音频文件放在同一个文件夹里。Mac 版需要导入整个文件夹，以前当成一首长歌导入的整轨文件，重新导入一次就会被拆分；安卓版在「设置」中点「重新读取音乐文件夹」即可。

**安卓版为什么要我选择文件夹，而不是直接扫描整个手机？**
从 Android 10 开始，应用只能读取用户明确授权的文件夹中的 LRC 歌词和 CUE 曲目表。选择文件夹后，声屿只读取这些文件夹，不会接触手机里的其他文件。

**能不能在 Intel 芯片的 Mac 上使用？**
目前只提供 Apple 芯片版本。

## 从源代码构建

### 项目结构

```
macos/      Mac 版源代码（SwiftUI / AppKit，播放基于 AVFoundation）
android/    安卓版源代码（Kotlin / Jetpack Compose，播放基于 Media3）
scripts/    Mac 版的构建、音频解码组件和更新签名脚本
tests/      Mac 版歌词解析与 CUE 解析的测试
.github/    自动构建与发布流程、发布说明模板
```

### Mac 版

```bash
# 需要装有 Xcode 的 Apple 芯片 Mac
scripts/build-mac.sh <版本号>
```

每次推送都会在 GitHub Actions 的 Mac 构建机上编译、测试并打包。修改 `macos/Info.plist` 中的 `CFBundleShortVersionString` 并推送到 `main`，就会自动发布新版本：构建流程用仓库密钥 `SPARKLE_PRIVATE_KEY` 签名更新包，并发布 DMG、更新包、`appcast.xml` 和 FFmpeg 源代码。

### 安卓版

```bash
# 需要 JDK 17、Android SDK、Android NDK 和 Gradle 8.14
android/native/build.sh     # 编译音频解码组件，只需要做一次
cd android
gradle assembleRelease
```

没有发布密钥时，本地构建使用调试密钥签名。只修改 `android/` 目录时，不会触发 Mac 版的构建。

推送安卓代码时，GitHub Actions 会编译并运行单元测试，并在安卓模拟器中自动操作一遍主要页面，检查应用是否崩溃。修改 `android/app/build.gradle.kts` 中的 `appVersion` 并推送到 `main`，就会自动发布新版本：构建流程用仓库密钥 `ANDROID_KEYSTORE_BASE64` 和 `ANDROID_KEYSTORE_PASSWORD` 签名 APK，并以 `android-v<版本号>` 为标签发布。安卓版的发布不会被标记为「最新版本」，因此不影响 Mac 版的自动更新。

## 第三方组件

| 组件 | 用途 | 许可 |
|---|---|---|
| [FFmpeg](https://ffmpeg.org) 8.1.3 | 解码 APE、WMA 等格式，读取音频标签 | LGPL 2.1+，对应源代码随每个版本一同发布 |
| [Sparkle](https://sparkle-project.org) | Mac 版：自动更新 | MIT |
| [AndroidX Media3](https://developer.android.com/media/media3) | 安卓版：音频播放、通知栏与锁屏控制 | Apache 2.0 |
| [Jetpack Compose](https://developer.android.com/compose) | 安卓版：界面 | Apache 2.0 |
| [Coil](https://coil-kt.github.io/coil/) | 安卓版：加载封面图片 | Apache 2.0 |

歌词来自 [LRCLIB](https://lrclib.net) 和网易云音乐，专辑年份和封面来自 iTunes、网易云音乐、[MusicBrainz](https://musicbrainz.org) 和 [Cover Art Archive](https://coverartarchive.org)，百科资料来自[维基百科](https://www.wikipedia.org)（CC BY-SA 4.0）。

---

<p align="center"><sub>声屿 Sound Isle · 为 Mac 和安卓而做</sub></p>

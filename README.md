<p align="center">
  <img src="macos/AppIcon.png" width="128" alt="声屿图标">
</p>

<h1 align="center">声屿 Sound Isle</h1>

<p align="center"><strong>简体中文</strong> · <a href="README.en.md">English</a></p>

<p align="center">
  适用于 macOS 和 Android 的本地音乐播放器<br>
  按专辑整理音乐，播放整轨唱片，查看同步歌词。无需注册，支持离线播放。
</p>

## 下载安装

| 平台 | 系统要求 | 安装包 |
| --- | --- | --- |
| Mac | 搭载 Apple 芯片的 Mac，macOS 12 或更高版本 | [Mac 版发布页（DMG）](https://github.com/Guotaohu/sound-isle/releases/latest) |
| Android | Android 10 或更高版本 | [Android 版发布页（APK）](https://github.com/Guotaohu/sound-isle/releases?q=android-v&expanded=true) |

**Mac**　打开发布页，下载 `.dmg` 文件。打开磁盘映像，将「声屿」拖入「应用程序」文件夹。

> Mac 版尚未通过 Apple 公证。如果首次启动时系统提示无法验证开发者，请先确认安装包来自本仓库。确认后，可在「系统设置 → 隐私与安全性」中选择「仍要打开」。macOS 12 的对应选项位于「系统偏好设置 → 安全性与隐私 → 通用」。

**Android**　在以 `android-v` 开头的最新版本中下载 `.apk` 文件，打开后按系统提示安装。如需授权，请仅允许用于打开安装包的浏览器或文件管理器安装应用。

## 主要功能

- **专辑浏览**　可在网格、封面流和年代时间线之间切换。翻转封面即可查看曲目，选择「抽一张」可随机播放一张专辑。
- **同步歌词**　读取本地 LRC 文件和内嵌歌词，支持在线查找、手动导入和逐曲调整时间。点选歌词可跳转至对应位置。
- **整轨与多碟专辑**　根据 CUE 曲目表分轨显示，支持单曲播放、收藏和加入队列。多碟专辑按碟分组，原始音频文件保持不变。
- **中文搜索**　支持简繁体匹配、拼音全拼和首字母搜索。例如，输入 `syz` 即可查找「孙燕姿」。
- **音乐资料**　读取内嵌封面和专辑文件夹中的图片，可联网补全专辑年份、歌手照片及简介。Android 版还支持在线查找缺失的专辑封面。
- **播放控制**　支持随机播放、循环播放和队列管理。Mac 版提供菜单栏播放器和 AirPlay，Android 版支持桌面小组件、通知栏及锁屏控制。

### 音频格式

两个平台均支持 MP3、AAC、ALAC、FLAC、WAV、AIFF、Ogg Vorbis、Opus、APE、WMA 和 WavPack 等格式。部分格式需要先在本机解码，首次播放时可能需要等待。

## 快速上手

### Mac

将音乐文件或文件夹拖入声屿窗口，或选择「文件 → 导入音乐…」。导入整轨专辑时，请选择包含音频文件和 `.cue` 文件的整个文件夹。

| 操作 | 快捷键 |
| --- | --- |
| 导入音乐 | ⌘O |
| 播放或暂停 | 空格键 |
| 上一首 / 下一首 | ⌘← / ⌘→ |
| 快退 / 快进 5 秒 | ← / →（封面流以外） |
| 浏览上一张 / 下一张专辑 | ← / →（封面流中） |
| 播放选中的专辑 | Return（封面流中） |
| 调节音量 | ⌘↑ / ⌘↓ |
| 打开沉浸歌词 | ⌘L |
| 退出沉浸歌词或全屏封面流 | Esc |

### Android

1. 首次打开时，选择「添加音乐文件夹」，授权声屿读取存放音乐的目录。新增歌曲后，可在「设置 → 音乐文件夹」中选择「重新读取音乐文件夹」。
2. 点按歌曲开始播放。长按歌曲可选择下一首播放、加入队列、收藏、分享或查看歌曲信息。
3. 点按底部播放条或向上轻扫，打开播放页。在这里可以查看歌词与队列，向下轻扫即可收起播放页。

## 版本更新

- **Mac**　默认每天通过 Sparkle 检查更新，也可选择「声屿 → 检查更新…」。安装前会验证更新包的数字签名。
- **Android**　在「设置 → 更新」中检查并下载安装。首次更新时，系统可能要求允许声屿安装应用。使用 1.0.0 的用户请从发布页下载新版 APK 覆盖安装。

[查看全部版本与更新记录](https://github.com/Guotaohu/sound-isle/releases)

## 隐私与数据存储

声屿无需账号，不收集使用统计，也不会上传音乐文件或完整音乐库。导入音乐时，原始文件保留在原位置。Mac 版将音乐库资料保存在 `~/Library/Application Support/Sound Isle/`，Android 版保存在应用私有存储中，卸载应用会移除这些资料。

本地播放无需联网。在线查找歌词、封面和其他音乐资料时，声屿会向相应服务发送歌名、歌手、专辑名或曲目时长等查询信息。可在设置中关闭自动查找。检查更新时，声屿会连接 GitHub。

## 常见问题

**整轨专辑为什么只显示为一首歌？**

请确认 `.cue` 文件与音频文件位于同一文件夹，并检查曲目表中的文件名是否与实际文件名一致。Mac 用户可重新导入该文件夹，Android 用户可重新读取音乐文件夹。

**歌词与播放进度不同步怎么办？**

如果整首歌的歌词都提前或延后，可使用「调整歌词时间」校正偏移。如果歌词内容与录音版本不一致，可重新搜索或导入匹配的 LRC 文件。

**为什么 Android 版需要文件夹访问权限？**

文件夹授权让声屿能够同时读取音频文件、封面、LRC 歌词和 CUE 曲目表。可以在「设置 → 音乐文件夹」中管理已添加的目录。

## 项目与支持

- [反馈问题](https://github.com/Guotaohu/sound-isle/issues)时，请注明设备型号、系统版本、声屿版本和复现步骤。
- [从源代码构建](BUILDING.md)提供开发环境、测试和发布说明。

## 第三方组件

| 组件 | 用途 | 许可 |
|---|---|---|
| [FFmpeg](https://ffmpeg.org) 8.1.3 | 解码 APE、WMA 等格式，读取音频标签 | LGPL 2.1+，对应源代码随每个版本一同发布 |
| [Sparkle](https://sparkle-project.org) | Mac 版：自动更新 | MIT |
| [AndroidX Media3](https://developer.android.com/media/media3) | 安卓版：音频播放、通知栏与锁屏控制 | Apache 2.0 |
| [Jetpack Compose](https://developer.android.com/compose) | 安卓版：界面 | Apache 2.0 |
| [Coil](https://coil-kt.github.io/coil/) | 安卓版：加载封面图片 | Apache 2.0 |

歌词来自 [LRCLIB](https://lrclib.net) 和网易云音乐，专辑年份和封面来自 iTunes、网易云音乐、[MusicBrainz](https://musicbrainz.org) 和 [Cover Art Archive](https://coverartarchive.org)，百科资料来自[维基百科](https://www.wikipedia.org)（CC BY-SA 4.0）。

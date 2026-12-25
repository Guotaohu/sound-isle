# 声屿鸿蒙版

用 ArkTS 和 ArkUI 编写的鸿蒙原生应用，支持 HarmonyOS 5.0（API 12）或更新版本的手机。功能以 Mac 版为准，还没有发布。

作者：Guotaohu

## 音乐放在哪里

鸿蒙手机不允许应用读取任意文件夹，所以声屿会在「下载」里建一个自己的文件夹 `com.guotaohu.soundisle`。

- 用「文件管理」或电脑把音乐放进去，可以带子文件夹；歌词（.lrc）、曲目表（.cue）和封面图片放在歌曲旁边。然后在设置里点「重新读取音乐文件夹」。
- 也可以在应用里选择音乐导入。导入会复制一份，占用双倍空间，原来的文件不动。

## 编译和安装

1. 安装 DevEco Studio，用「Open」打开这个 `harmony` 文件夹，等它同步完成。
2. 手机打开开发者模式和 USB 调试，用数据线连上电脑。
3. 打开 File → Project Structure → Signing Configs，登录华为账号，勾选「Automatically generate signature」。
4. 点运行按钮，应用会装到手机上。

自动签名会把证书路径和加密后的密码写进 `build-profile.json5`，提交代码前把 `signingConfigs` 改回空的 `[]`。

## 和 Mac 版的对照

| Mac 版 | 鸿蒙版 |
|---|---|
| APE、WMA、WavPack、AIFF 等格式 | 同样支持，用同一版本的 FFmpeg 解码。这些歌开始播放前要先解码，整轨专辑逐首解码，曲间会有停顿 |
| 封面流里转动的唱片、翻面、抽一张 | 有 |
| 歌词时间微调、手动导入歌词、回到当前歌词 | 有 |
| 专辑和歌手的维基百科简介 | 有 |
| 歌曲信息、移出音乐库 | 有 |
| 写在音频文件内部的曲目表、修复乱码标签 | 有 |
| 播放队列拖动排序、清空 | 有 |
| 把整轨中的单曲拖出为 FLAC | 换成「分享」，发出去的是带标签和封面的无损 FLAC |
| 菜单栏迷你播放器 | 换成桌面卡片（2×2、2×4），能看歌词、切歌、收藏 |
| AirPlay | 换成系统的播放设备选择 |
| 自动更新、外接硬盘、键盘快捷键 | 没有 |

## 用到的鸿蒙能力

- 桌面卡片：不打开应用就能控制播放，显示正在唱的那句歌词。
- 播控中心和锁屏：封面、进度、收藏，以及整首同步歌词。
- 长按应用图标：随机播放全部、播放收藏、搜索。
- 在「文件管理」里用声屿打开音乐文件。
- 华为分享和系统分享面板。
- 系统模糊材质的迷你播放条，翻动封面流时的轻微振动。
- 折叠屏展开后，沉浸歌词左边是封面，右边是歌词。

## 音频解码组件

`entry/libs` 里的 `libisle_codecs.so` 由 `native/build.sh` 编译，已经放好，不需要自己编译。它使用 [FFmpeg](https://ffmpeg.org) 8.1.3（LGPL 2.1+，未启用 GPL 和非自由部分），源代码见 FFmpeg 官网，编译选项见该脚本。

## 测试

```bash
node tests/run.mjs <typescript 包的路径>                  # 歌词、CUE、拼音搜索、标签、播放顺序
node tests/player.mjs <typescript 包的路径> <codecs-test>  # 用模拟的手机跑扫描和播放
node tests/codecs.mjs <codecs-test> [某个 .ape 文件]       # 解码和单曲导出
```

`codecs-test` 由 `native/build.sh` 生成在 `native/build` 里。

需要 ffmpeg 和 iconv。`typescript` 包可以用 DevEco Studio 的 SDK 里 `ets-loader/node_modules/typescript`。

# 声屿鸿蒙版

用 ArkTS 和 ArkUI 编写的鸿蒙原生应用，支持 HarmonyOS 5.0（API 12）或更新版本的手机。功能和界面与安卓版一致，还没有发布。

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

## 和安卓版不同的地方

- 没有应用内更新。
- 音乐文件夹固定在「下载」里，见上文。

## 测试

```bash
node tests/run.mjs <typescript 包的路径>      # 歌词、CUE、拼音搜索、标签、播放顺序
node tests/player.mjs <typescript 包的路径>   # 用模拟的手机跑扫描和播放
```

需要 ffmpeg 和 iconv。`typescript` 包可以用 DevEco Studio 的 SDK 里 `ets-loader/node_modules/typescript`。

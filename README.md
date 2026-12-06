<p align="center"><img src="macos/AppIcon.png" width="128" alt=""></p>

<h1 align="center">声屿 Sound Isle</h1>

<p align="center">一个安静、好看的本地音乐播放器 · 原生 Mac 应用</p>

<p align="center"><a href="../../releases/latest"><b>⬇︎ 下载最新版（DMG）</b></a></p>

---

## 功能

- 导入本地歌曲或整个文件夹，按歌曲、专辑、歌手浏览
- 逐行同步歌词，支持本地 LRC 和联网搜索歌词
- 沉浸歌词：流动的封面背景，点左下角封面即可打开 / 收起
- 歌词时间微调：每首歌可以单独提前或延后
- 歌手照片和百科简介自动联网获取
- 关掉窗口音乐继续播放，点 Dock 图标回来

## 安装

1. 打开 [Releases](../../releases/latest)，下载 `SoundIsle-…-apple-silicon.dmg`。
2. 双击 DMG，把「声屿」拖进「应用程序」。
3. 第一次打开如果被拦住：**系统设置 → 隐私与安全性 → 仍要打开**。

> 只支持 Apple 芯片（M1 及以后）的 Mac，需要 macOS 12 或更新版本。

## 文件说明

| 位置 | 是什么 |
| --- | --- |
| `web/index.html` | 播放器的界面（整个应用的内容） |
| `macos/main.swift` | 原生 Mac 外壳（Swift + WebKit） |
| `macos/Info.plist` | 应用名称、图标、版本等信息 |
| `scripts/build-mac.sh` | 打包成 `.app` 和 `.dmg` |
| `.github/workflows/release.yml` | GitHub 自动打包、自动发布 |

## 发布新版本

每次把改动上传到 `main`，GitHub 都会自动在苹果电脑上打包，并在 Releases 里生成新的 DMG 下载。

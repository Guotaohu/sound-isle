<p align="center">
  <img src="macos/AppIcon.png" width="128" alt="Sound Isle app icon">
</p>

<h1 align="center">Sound Isle 声屿</h1>

<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong></p>

<p align="center">
  A local music player for macOS and Android<br>
  Browse your albums, play individual tracks from full-disc recordings, and follow synced lyrics.<br>
  Listen offline without an account.
</p>

## Download and install

| Platform | Requirements | Download |
| --- | --- | --- |
| Mac | Apple silicon, macOS 12 or later | [Latest Mac release (DMG)](https://github.com/Guotaohu/sound-isle/releases/latest) |
| Android | Android 10 or later | [Android releases (APK)](https://github.com/Guotaohu/sound-isle/releases?q=android-v&expanded=true) |

**Mac** — Download the `.dmg` file, open the disk image, and drag **声屿** to your Applications folder.

> Apple has not notarized Sound Isle. If macOS cannot verify the developer, first confirm that you downloaded the app from this repository. Then go to **System Settings → Privacy & Security** and select **Open Anyway**. On macOS 12, use **System Preferences → Security & Privacy → General**.

**Android** — Download the `.apk` file from the newest release tagged `android-v`. Open the file and follow the installation prompts. If Android asks for permission to install unknown apps, grant it only to the browser or file manager you used to open the APK.

## Features

- **Album browsing** — Switch between a grid, Cover Flow, and a timeline by release year. Flip a cover to see the track list or select **抽一张** to play a random album.
- **Synced lyrics** — Read local LRC files and embedded lyrics, search online, import lyrics manually, or adjust the timing for individual songs. Select a line to jump to that point in the song.
- **Full-disc recordings and multi-disc albums** — CUE sheets let you play, favorite, and queue individual tracks without changing the original recording. Sound Isle groups tracks by disc on multi-disc albums.
- **Chinese search** — Search with simplified or traditional characters, full pinyin, or initials. For example, enter `syz` to find 孙燕姿 (Stefanie Sun).
- **Artwork and artist information** — Sound Isle reads embedded artwork and images in album folders. Online lookups can fill in release years, artist photos, and biographies. Android can also find missing album covers.
- **Playback controls** — Manage the queue, shuffle songs, and set repeat modes. The Mac app includes a menu bar player and supports AirPlay. Android offers a home screen widget, notification controls, and lock screen controls.

### Audio formats

Both platforms support MP3, AAC, ALAC, FLAC, WAV, AIFF, Ogg Vorbis, Opus, APE, WMA, and WavPack, among other formats. Some files need to be decoded locally before playback, so they may take a little longer to start the first time.

## Getting started

### Mac

Drag files or folders into the app window, or choose **文件 → 导入音乐…** (File → Import Music). For a full-disc recording, import the entire folder containing the audio and `.cue` files.

| Action | Shortcut |
| --- | --- |
| Import music | ⌘O |
| Play or pause | Space |
| Previous or next track | ⌘← / ⌘→ |
| Skip backward or forward 5 seconds | ← / → outside Cover Flow |
| Browse albums | ← / → in Cover Flow |
| Play the selected album | Return in Cover Flow |
| Open immersive lyrics | ⌘L |
| Exit immersive lyrics or full-screen Cover Flow | Esc |

### Android

1. On first launch, tap **添加音乐文件夹** (Add Music Folder) and grant access to your music folder. After adding songs, go to **设置 → 音乐文件夹** (Settings → Music Folders) and tap **重新读取音乐文件夹** to rescan.
2. Tap a song to play it. Touch and hold a song to play it next, add it to the queue or favorites, share it, or view its details.
3. Tap the player bar at the bottom or swipe up to open Now Playing. You can view lyrics and the queue here. Swipe down to close the player.

## Updates

- **Mac** — Sound Isle uses Sparkle to check for updates daily by default. Choose **声屿 → 检查更新…** to check manually. Sparkle verifies the update’s digital signature before installation.
- **Android** — Go to **设置 → 更新** (Settings → Updates) to check for and install updates. Android may ask you to allow Sound Isle to install apps. If you use version 1.0.0, download the latest APK and install it over your existing version.

[View all releases and release notes](https://github.com/Guotaohu/sound-isle/releases)

## Privacy and storage

Sound Isle requires no account, collects no usage analytics, and does not upload your audio files or your entire library. Importing music leaves the original files in place. On Mac, Sound Isle stores library data in `~/Library/Application Support/Sound Isle/`. On Android, uninstalling the app removes library data from its private storage.

Local playback works offline. Online searches for lyrics, artwork, and other music information send relevant details such as song titles, artist names, album titles, or track durations to the corresponding services. You can disable automatic lookups in settings. Update checks connect to GitHub.

Under **设置 → 联网** (Settings → Network), enable **优先使用国内音乐源** to try NetEase Cloud Music first for automatic lyrics, release years, artist photos, and Android album covers. Other providers are used if no match is found. Manual lyrics searches query both services. Wikipedia remains the source for biographies. The default depends on your device’s time zone, without a location or IP lookup.

## Frequently asked questions

**Why does a full-disc album appear as a single track?**

Check that the `.cue` file and the recording are in the same folder and that the filename in the CUE sheet matches the audio file. Reimport the folder on Mac or rescan your music folders on Android.

**How do I fix out-of-sync lyrics?**

If every line appears early or late by the same amount, use **调整歌词时间** (Adjust Lyrics Timing). If the lyrics belong to a different recording, search again or import the matching LRC file.

**Why does Android ask for folder access?**

Folder access lets Sound Isle read audio files alongside artwork, LRC lyrics, and CUE sheets. Manage the folders under **设置 → 音乐文件夹** (Settings → Music Folders).

## Project and support

- When [reporting an issue](https://github.com/Guotaohu/sound-isle/issues), include your device model, operating system version, Sound Isle version, and steps to reproduce the problem.
- The [build guide](BUILDING.md) (in Chinese) covers development tools, testing, and releases.

## Third-party components

| Component | Purpose | License |
| --- | --- | --- |
| [FFmpeg](https://ffmpeg.org) 8.1.3 | Audio decoding and metadata extraction | LGPL 2.1 or later. Each release includes the corresponding source code. |
| [Sparkle](https://sparkle-project.org) | Mac updates | MIT |
| [AndroidX Media3](https://developer.android.com/media/media3) | Android playback, notification controls, and lock screen controls | Apache 2.0 |
| [Jetpack Compose](https://developer.android.com/compose) | Android interface | Apache 2.0 |
| [Coil](https://coil-kt.github.io/coil/) | Artwork loading on Android | Apache 2.0 |

Lyrics come from [LRCLIB](https://lrclib.net) and NetEase Cloud Music. Sources for album years and artwork include iTunes, NetEase Cloud Music, [MusicBrainz](https://musicbrainz.org), and the [Cover Art Archive](https://coverartarchive.org). Artist and album descriptions come from [Wikipedia](https://www.wikipedia.org) (CC BY-SA 4.0).

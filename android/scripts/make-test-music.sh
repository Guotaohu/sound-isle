#!/usr/bin/env bash
# Builds a small music folder for the emulator check: tags in both Chinese scripts,
# covers, an .lrc file, a GBK-encoded CUE album and an untagged MP3.
set -euo pipefail
out="$1"
rm -rf "$out"; mkdir -p "$out/孙燕姿 - 逆光" "$out/陈奕迅 - 准备中" "$out/散曲"
tmp="$(mktemp -d)"

ffmpeg -loglevel error -f lavfi -i "color=c=0x2f6f8f:s=600x600" -frames:v 1 "$tmp/blue.png"
ffmpeg -loglevel error -f lavfi -i "color=c=0x9a3d4f:s=600x600" -frames:v 1 "$tmp/red.png"

# No cover in these files: the app has to find the album cover and the singer's photo online.
song() { # file title artist album track date seconds freq
  ffmpeg -loglevel error -f lavfi -i "sine=frequency=$8:duration=$7" -c:a flac \
    -metadata title="$2" -metadata artist="$3" -metadata album="$4" \
    -metadata album_artist="孙燕姿" -metadata track="$5" -metadata date="$6" "$1"
}
song "$out/孙燕姿 - 逆光/01 逆光.flac" "逆光" "孙燕姿" "逆光" 1 2004 40 330
song "$out/孙燕姿 - 逆光/02 遇见.flac" "遇见" "孫燕姿" "逆光" 2 2004 40 440
song "$out/孙燕姿 - 逆光/03 我怀念的.flac" "我怀念的" "孙燕姿" "逆光" 3 2004 40 520
cat > "$out/孙燕姿 - 逆光/02 遇见.lrc" <<'LRC'
[ti:遇见]
[ar:孫燕姿]
[00:00.50]听见冬天的离开
[00:04.00]我在某年某月 醒过来
[00:08.00]我想 我等 我期待
[00:12.00]未来却不能因此安排
[00:16.00]阴天 傍晚 车窗外
[00:20.00]未来有一个人在等待
[00:24.00]向左 向右 向前看
[00:28.00]爱要拐几个弯才来
LRC

# A whole album in one file with a GBK CUE sheet.
ffmpeg -loglevel error -f lavfi -i "sine=frequency=262:duration=150" -i "$tmp/red.png" -map 0 -map 1 -c:a flac -c:v png \
  -disposition:v attached_pic "$out/陈奕迅 - 准备中/陈奕迅 - 准备中.flac"
cat > "$tmp/album.cue" <<'CUE'
REM GENRE Pop
REM DATE 2015
PERFORMER "陈奕迅"
TITLE "准备中"
FILE "陈奕迅 - 准备中.wav" WAVE
  TRACK 01 AUDIO
    TITLE "第一首"
    INDEX 01 00:00:00
  TRACK 02 AUDIO
    TITLE "第二首"
    INDEX 01 00:50:00
  TRACK 03 AUDIO
    TITLE "第三首"
    INDEX 01 01:40:00
CUE
iconv -f UTF-8 -t GB18030 "$tmp/album.cue" > "$out/陈奕迅 - 准备中/陈奕迅 - 准备中.cue"

# Two sheets for the same recording must produce just one set of queue entries.
cp "$tmp/album.cue" "$out/陈奕迅 - 准备中/backup.cue"

# Formats Android can't play by itself: a CUE album in one WavPack file, and a WMA named "singer - title".
mkdir -p "$out/解码测试"
ffmpeg -loglevel error -f lavfi -i "sine=frequency=350:duration=60" -c:a wavpack "$out/解码测试/album.wv"
cat > "$out/解码测试/album.cue" <<'CUE'
PERFORMER "测试歌手"
TITLE "解码专辑"
FILE "album.wv" WAVE
  TRACK 01 AUDIO
    TITLE "解码一"
    INDEX 01 00:00:00
  TRACK 02 AUDIO
    TITLE "解码二"
    INDEX 01 00:30:00
CUE
ffmpeg -loglevel error -f lavfi -i "sine=frequency=500:duration=20" -c:a wmav2 "$out/散曲/林俊杰 - 江南.wma"

# No tags at all: the file name becomes the title.
ffmpeg -loglevel error -f lavfi -i "sine=frequency=600:duration=20" -c:a libmp3lame -b:a 96k "$out/散曲/无名小调.mp3"
rm -rf "$tmp"
find "$out" -type f | sort

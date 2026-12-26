#!/usr/bin/env bash
# Runs inside the Android emulator job: installs the app, adds the test folder through the
# system folder picker, walks through the main screens and saves a screenshot of each.
set -uo pipefail
apk="$1"; music="$2"; shots="$3"
mkdir -p "$shots"
problems=0

shot() { sleep "${2:-1.5}"; adb exec-out screencap -p > "$shots/$1.png"; echo "screenshot $1"; }

# A slow emulator sometimes shows "… isn't responding" for the launcher: close it and carry on.
dismiss_anr() {
  if grep -q "isn't responding\|没有响应" /tmp/ui.xml 2>/dev/null; then
    local xy
    xy="$(python3 - <<'PY'
import re, xml.etree.ElementTree as ET
root = ET.parse('/tmp/ui.xml').getroot()
for node in root.iter('node'):
    if re.fullmatch(r'(?i)close app|关闭应用', node.get('text') or ''):
        x1, y1, x2, y2 = map(int, re.findall(r'\d+', node.get('bounds')))
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PY
)"
    [[ -n "$xy" ]] && { adb shell input tap $xy; echo "dismissed a not-responding dialog"; sleep 2; }
  fi
}

# Taps the first on-screen element whose text or description matches a regular expression.
tap() {
  local pattern="$1" tries="${2:-10}"
  for _ in $(seq "$tries"); do
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
    adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1
    dismiss_anr
    local xy
    xy="$(python3 - "$pattern" <<'PY'
import re, sys, xml.etree.ElementTree as ET
pattern = re.compile(sys.argv[1], re.I)
try:
    root = ET.parse('/tmp/ui.xml').getroot()
except Exception:
    sys.exit(0)
for node in root.iter('node'):
    label = (node.get('text') or '') + '|' + (node.get('content-desc') or '')
    if pattern.search(label):
        x1, y1, x2, y2 = map(int, re.findall(r'\d+', node.get('bounds')))
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PY
)"
    if [[ -n "$xy" ]]; then adb shell input tap $xy; echo "tapped /$pattern/ at $xy"; return 0; fi
    sleep 1.5
  done
  echo "::warning::could not find /$pattern/ on screen"; problems=$((problems + 1)); return 1
}

# Let the freshly booted emulator settle first.
until [[ "$(adb shell getprop sys.boot_completed | tr -d '\r')" == "1" ]]; do sleep 2; done
sleep 25
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1; dismiss_anr

adb shell mkdir -p /sdcard/Music
adb push "$music" /sdcard/Music/ >/dev/null
adb shell settings put system screen_off_timeout 1800000
adb install -r -g "$apk"
adb logcat -c
adb shell am start -W -n com.guotaohu.soundisle/.ui.MainActivity
sleep 6
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1; dismiss_anr
shot 01-welcome 3

tap "添加音乐文件夹"
sleep 3
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1
grep -o 'text="[^"]*"' /tmp/ui.xml | grep -v 'text=""' | head -40
tap "^SoundIsleTest\|" 6 || true
sleep 2
tap "use this folder|使用此文件夹" 6
sleep 2
tap "^allow\||^允许" 6
shot 02-albums 10

tap "封面流"
shot 03-coverflow 3
tap "抽一张"
shot 04-coverflow-pick 6
tap "翻到背面"
shot 04b-coverflow-back 2
tap "翻回正面"
tap "时间线"
shot 05-timeline 3
tap "网格"
sleep 1
tap "^逆光\|" 6
shot 06-album 3
tap "专辑资料"
shot 06b-profile 2
tap "专辑资料"
tap "^播放\|"
shot 07-playing 4
tap "^遇见\|"
sleep 2
tap "^\|迷你播放器$"
shot 08-now-playing 3
# A short pull springs back, a full pull closes the cover.
adb shell input swipe 540 800 540 935 450
sleep 1
adb shell input swipe 540 800 540 1700 500
sleep 1
tap "^\|迷你播放器$" || failed=1
sleep 1
tap "^\|歌词$"
shot 09-lyrics 5
# The top handle remains draggable with lyrics open.
adb shell input swipe 540 188 540 1350 500
shot 09a-lyrics-collapsed 1
sleep 1
tap "^\|迷你播放器$" || failed=1
sleep 1
tap "^\|歌词$"
sleep 1
tap "^\|歌词选项$"
tap "调整歌词时间"
sleep 1
tap "^晚 0.5\|"
shot 09b-lyric-timing 2
adb shell input keyevent KEYCODE_BACK
sleep 1
tap "^\|播放队列$"
shot 09c-queue 2
tap "^\|歌词$"
tap "^\|沉浸歌词$"
shot 10-immersive 5
shot 10b-immersive-later 8
shot 10c-immersive-later 8
adb shell input keyevent KEYCODE_BACK
adb shell input keyevent KEYCODE_BACK
sleep 1
adb shell input keyevent KEYCODE_BACK
tap "^歌手\|"
shot 11-artists 2
tap "^\|搜索$"
sleep 1
adb shell input text "syz"
shot 12-search-initials 3
adb shell input keyevent KEYCODE_BACK
adb shell input keyevent KEYCODE_BACK
sleep 1
tap "^\|设置$"
shot 13-settings 2
adb shell input swipe 540 1750 540 400 500
shot 13b-settings-network 2
adb shell input swipe 540 1750 540 500 450
sleep 1
tap "^关于声屿\|" || failed=1
shot 13c-about 1
adb shell input keyevent KEYCODE_BACK
sleep 1
adb shell input keyevent KEYCODE_BACK
sleep 1
tap "^专辑\|"
shot 16-albums-later 3
tap "^歌手\|"
sleep 1
tap "^孙燕姿\|"
shot 17-artist 3
adb shell input keyevent KEYCODE_BACK
adb shell input keyevent KEYCODE_HOME
shot 14-home-screen-notification 2
adb shell dumpsys media_session | grep -E "description=|state=PlaybackState" | head -4
adb shell cmd statusbar expand-notifications
shot 15-notification 3


# Decoded formats: the second song of the WavPack album must really play.
adb shell cmd statusbar collapse
adb shell am start -W -n com.guotaohu.soundisle/.ui.MainActivity --es open search >/dev/null
sleep 3
adb shell input text "wv"
sleep 2
adb shell input keyevent KEYCODE_BACK
tap "^解码二\|"
sleep 6
adb shell dumpsys media_session | grep -E "description=|state=PlaybackState" | head -4 | tee /tmp/session.txt
if ! grep -q "解码二" /tmp/session.txt || ! grep -qE "PLAYING|state=3" /tmp/session.txt; then
  echo "::error::The decoded song does not play"; adb logcat -d | grep -iE "isle|ExoPlayer|UnsatisfiedLink" | tail -40; failed=1
fi
tap "^\|迷你播放器$"
shot 18-decoded 2
tap "^\|更多$"
shot 18b-menu 1
tap "^歌曲信息\|"
shot 19-song-info 2

adb shell input keyevent KEYCODE_BACK
sleep 1

# Drag the last song of the queue to the front.
adb shell input keyevent KEYCODE_BACK
sleep 1
adb shell input keyevent KEYCODE_BACK
sleep 1
tap "^专辑\|"
tap "^准备中\|"
sleep 1
tap "^第一首\|"
sleep 2
tap "^\|迷你播放器$"
sleep 1
tap "^\|播放队列$"
shot 20-queue 2
handle="$(python3 - <<'PY'
import re, xml.etree.ElementTree as ET, subprocess
subprocess.run('adb shell uiautomator dump /sdcard/ui.xml; adb pull /sdcard/ui.xml /tmp/ui.xml', shell=True, capture_output=True)
found = [list(map(int, re.findall(r'\d+', n.get('bounds')))) for n in ET.parse('/tmp/ui.xml').getroot().iter('node') if n.get('content-desc') == '拖动排序']
if len(found) == 2:
    a, b = found[-1], found[0]
    print((a[0] + a[2]) // 2, (a[1] + a[3]) // 2, (b[0] + b[2]) // 2, (b[1] + b[3]) // 2 - 20)
PY
)"
echo "drag handle: $handle"
if [[ -n "$handle" ]]; then
  adb shell input swipe $handle 1200
else
  echo "::error::Expected exactly two upcoming tracks from duplicate CUE sheets"
  failed=1
fi
shot 21-queue-dragged 2
order="$(python3 - <<'PY'
import re, subprocess
subprocess.run('adb shell uiautomator dump /sdcard/ui.xml; adb pull /sdcard/ui.xml /tmp/ui.xml', shell=True, capture_output=True)
print(' '.join(re.findall(r'text="(第.首)"', open('/tmp/ui.xml').read())))
PY
)"
echo "queue after dragging: $order"
[[ "$order" == *"第三首 第二首"* ]] || { echo "::error::Dragging did not change the queue"; failed=1; }

# The home screen widget: placed by hand if this launcher lets us, then its button with the app gone.
adb shell input keyevent KEYCODE_HOME
sleep 2
adb shell input swipe 540 1100 540 1100 1500
sleep 2
if tap "^Widgets\|" 3; then
  sleep 3
  for _ in 1 2 3 4 5; do adb shell input swipe 540 1900 540 400 250; sleep 1; done
  tap "声屿" 4 && sleep 3
  adb shell input swipe 540 1900 540 900 400; sleep 2
  shot 22-widget-list 1
  xy="$(python3 - <<'PY'
import re, xml.etree.ElementTree as ET, subprocess
subprocess.run('adb shell uiautomator dump /sdcard/ui.xml; adb pull /sdcard/ui.xml /tmp/ui.xml', shell=True, capture_output=True)
for n in ET.parse('/tmp/ui.xml').getroot().iter('node'):
    if '看歌词' in (n.get('text') or '') + (n.get('content-desc') or ''):
        x1, y1, x2, y2 = map(int, re.findall(r'\d+', n.get('bounds'))); print((x1 + x2) // 2, max(300, y1 - 160)); break
PY
)"
  [[ -n "$xy" ]] && adb shell input draganddrop $xy 540 1000 2500
  sleep 3
  adb shell input keyevent KEYCODE_HOME
fi
problems=0
shot 23-widget 3
# Close the app from the system's side, then start the music with a tap on the widget.
tap "^\|暂停$" 2 || true
sleep 3
adb shell am kill com.guotaohu.soundisle; sleep 1
echo "app process before the tap: $(adb shell pidof com.guotaohu.soundisle || echo none)"
if ! tap "^\|播放$" 3; then
  # No widget on this launcher: its button's message, with the permission a tap would bring.
  adb root >/dev/null 2>&1; sleep 4; adb wait-for-device
  adb shell cmd deviceidle tempwhitelist -d 20000 com.guotaohu.soundisle
  adb shell am broadcast -n com.guotaohu.soundisle/.playback.MusicWidget -a com.guotaohu.soundisle.widget.toggle
fi
sleep 7
adb shell dumpsys media_session | grep -E "description=|state=PlaybackState" | grep -vi bluetooth | head -2 | sed 's/^/after the widget started the app: /'
shot 24-widget-playing 1

adb logcat -d > "$shots/logcat.txt"
if grep -E "FATAL EXCEPTION|AndroidRuntime: " "$shots/logcat.txt" | grep -q .; then
  echo "::error::The app crashed"; grep -A25 "FATAL EXCEPTION" "$shots/logcat.txt" | head -60; exit 1
fi
grep -E "soundisle|ExoPlayer|MediaSession" "$shots/logcat.txt" | grep -E " E | W " | head -40 || true
[[ -z "${failed:-}" ]] || exit 1
echo "UI check finished with $problems missing element(s)."

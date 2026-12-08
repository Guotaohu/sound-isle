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
shot 04-coverflow-pick 4
tap "时间线"
shot 05-timeline 3
tap "网格"
sleep 1
tap "^逆光\|" 6
shot 06-album 3
tap "^播放\|"
shot 07-playing 4
tap "^遇见\|"
sleep 2
tap "^\|迷你播放器$"
shot 08-now-playing 3
tap "^\|歌词$"
shot 09-lyrics 5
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
adb shell cmd statusbar expand-notifications
shot 15-notification 3

adb logcat -d > "$shots/logcat.txt"
if grep -E "FATAL EXCEPTION|AndroidRuntime: " "$shots/logcat.txt" | grep -q .; then
  echo "::error::The app crashed"; grep -A25 "FATAL EXCEPTION" "$shots/logcat.txt" | head -60; exit 1
fi
grep -E "soundisle|ExoPlayer|MediaSession" "$shots/logcat.txt" | grep -E " E | W " | head -40 || true
echo "UI check finished with $problems missing element(s)."

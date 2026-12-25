#!/usr/bin/env bash
# Builds libisle_codecs.so (FFmpeg, audio only) into app/src/main/jniLibs, before Gradle packs the app.
#   android/native/build.sh          for Android; needs the NDK (ANDROID_NDK_HOME)
#   android/native/build.sh host     codecs-test for this computer, used by test.mjs
# Same FFmpeg version and options as the Mac app (scripts/build-codecs.sh). No GPL or nonfree parts.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
version=8.1.3
sha=7138d28c96d9d3e3af4ee3d8cad72741f8ffb40da90c1112235dea3ecd3178a3
work="${WORK:-$here/build}"
jobs="$(getconf _NPROCESSORS_ONLN)"
mkdir -p "$work"

source="${FFMPEG_SOURCE:-$work/ffmpeg-$version}"
if [[ ! -d "$source" ]]; then
  archive="$work/ffmpeg-$version.tar.xz"
  [[ -f "$archive" ]] || curl --fail --silent --show-error --location --retry 3 "https://ffmpeg.org/releases/ffmpeg-$version.tar.xz" -o "$archive"
  printf '%s  %s\n' "$sha" "$archive" | sha256sum -c -
  tar -xJf "$archive" -C "$work"
fi

options=(--disable-everything --disable-autodetect --disable-network --disable-doc --disable-debug --disable-programs
  --disable-shared --enable-static --enable-pic --disable-x86asm --disable-avdevice --disable-avfilter --disable-swscale
  --enable-protocol=file
  --enable-demuxer=aac,aiff,ape,asf,caf,flac,matroska,mov,mp3,ogg,wav,wv
  --enable-decoder=aac,aac_latm,alac,ape,flac,mp3,mp3float,opus,vorbis,wavpack,wmav1,wmav2,wmapro,wmalossless,wmavoice,pcm_alaw,pcm_mulaw,pcm_f32le,pcm_f32be,pcm_f64le,pcm_f64be,pcm_s8,pcm_u8,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s24be,pcm_s32le,pcm_s32be
  --enable-parser=aac,aac_latm,flac,mpegaudio,opus,vorbis
  --enable-muxer=wav,flac --enable-encoder=pcm_s16le,pcm_s24le,flac)

ffmpeg() { # name, then extra options
  mkdir -p "$work/$1"
  (cd "$work/$1" && shift && { [[ -f config.h ]] || "$source/configure" "${options[@]}" "$@" >configure.log 2>&1 || { tail -30 configure.log ffbuild/config.log; exit 1; }; } &&
    make -s -j "$jobs" >make.log 2>&1 || { tail -40 make.log; exit 1; })
}
archives() { echo "$work/$1/libavformat/libavformat.a $work/$1/libavcodec/libavcodec.a $work/$1/libswresample/libswresample.a $work/$1/libavutil/libavutil.a"; }

if [[ "${1:-}" == host ]]; then
  ffmpeg host
  c++ -std=c++17 -O2 -Wall -I"$source" -I"$work/host" "$here/codecs.cpp" "$here/test.cpp" -o "$work/codecs-test" $(archives host) -lz -lm -lpthread
  echo "$work/codecs-test"
  exit 0
fi

ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_LATEST_HOME:-${ANDROID_NDK_ROOT:-}}}"
[[ -d "$ndk" ]] || { echo "Set ANDROID_NDK_HOME to an Android NDK (r27 or newer)."; exit 1; }
bin="$(ls -d "$ndk"/toolchains/llvm/prebuilt/*/bin | head -n 1)"
for item in arm64-v8a:aarch64:aarch64-linux-android armeabi-v7a:arm:armv7a-linux-androideabi x86_64:x86_64:x86_64-linux-android; do
  IFS=: read -r abi arch target <<<"$item"
  extra=()
  [[ "$arch" == arm ]] && extra+=(--cpu=armv7-a)
  ffmpeg "$abi" --enable-cross-compile --target-os=android --arch="$arch" "${extra[@]}" \
    --cc="$bin/${target}29-clang" --cxx="$bin/${target}29-clang++" --ar="$bin/llvm-ar" --ranlib="$bin/llvm-ranlib" \
    --nm="$bin/llvm-nm" --strip="$bin/llvm-strip"
  out="$here/../app/src/main/jniLibs/$abi"
  mkdir -p "$out"
  "$bin/${target}29-clang++" -std=c++17 -O2 -fPIC -fvisibility=hidden -shared -static-libstdc++ -I"$source" -I"$work/$abi" \
    "$here/codecs.cpp" "$here/jni.cpp" -o "$out/libisle_codecs.so" $(archives "$abi") \
    -Wl,-soname,libisle_codecs.so -Wl,--exclude-libs,ALL -Wl,--no-undefined -Wl,-Bsymbolic -Wl,-z,max-page-size=16384 -Wl,--gc-sections -s -lz -lm
done
ls -l "$here"/../app/src/main/jniLibs/*/libisle_codecs.so

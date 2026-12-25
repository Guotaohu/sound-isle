#!/bin/bash
# Builds libisle_codecs.so for phones (arm64) and the PC emulator (x86_64), and codecs-test for this computer.
# The results are kept in entry/libs, so DevEco Studio does not need to build any of this.
#   native/build.sh <FFmpeg 8.1.3 source> <OpenHarmony SDK "native" folder>
# FFmpeg options as in scripts/build-codecs.sh of the Mac app: audio only, no GPL or nonfree parts.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
source="$(cd "$1" && pwd)"
sdk="$(cd "$2" && pwd)"
work="${WORK:-$here/build}"
jobs="$(getconf _NPROCESSORS_ONLN)"

options=(--disable-everything --disable-autodetect --disable-network --disable-doc --disable-debug --disable-programs
  --disable-shared --enable-static --enable-pic --disable-x86asm --disable-avdevice --disable-avfilter --disable-swscale
  --enable-protocol=file
  --enable-demuxer=aac,aiff,ape,asf,caf,flac,matroska,mov,mp3,ogg,wav,wv
  --enable-decoder=aac,aac_latm,alac,ape,flac,mp3,mp3float,opus,vorbis,wavpack,wmav1,wmav2,wmapro,wmalossless,wmavoice,pcm_alaw,pcm_mulaw,pcm_f32le,pcm_f32be,pcm_f64le,pcm_f64be,pcm_s8,pcm_u8,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s24be,pcm_s32le,pcm_s32be
  --enable-parser=aac,aac_latm,flac,mpegaudio,opus,vorbis
  --enable-muxer=wav,flac --enable-encoder=pcm_s16le,pcm_s24le,flac)

ffmpeg() { # name, then extra options
  mkdir -p "$work/$1"
  (cd "$work/$1" && shift && { [[ -f config.h ]] || "$source/configure" "${options[@]}" "$@" >configure.log; } && make -s -j "$jobs")
}
archives() { echo "$work/$1/libavformat/libavformat.a $work/$1/libavcodec/libavcodec.a $work/$1/libswresample/libswresample.a $work/$1/libavutil/libavutil.a"; }

ffmpeg host
c++ -std=c++17 -O2 -Wall -I"$source" -I"$work/host" "$here/codecs.cpp" "$here/test.cpp" -o "$work/codecs-test" $(archives host) -lz -lm -lpthread

for pair in arm64-v8a:aarch64 x86_64:x86_64; do
  abi="${pair%%:*}" arch="${pair##*:}"
  target="$arch-linux-ohos"
  flags="--target=$target --sysroot=$sdk/sysroot"
  ffmpeg "$abi" --enable-cross-compile --target-os=linux --arch="$arch" --cc="$sdk/llvm/bin/clang" --cxx="$sdk/llvm/bin/clang++" \
    --ar="$sdk/llvm/bin/llvm-ar" --ranlib="$sdk/llvm/bin/llvm-ranlib" --nm="$sdk/llvm/bin/llvm-nm" --strip="$sdk/llvm/bin/llvm-strip" \
    --extra-cflags="$flags" --extra-ldflags="$flags"
  mkdir -p "$here/../entry/libs/$abi"
  "$sdk/llvm/bin/clang++" $flags -std=c++17 -O2 -fPIC -fvisibility=hidden -shared -static-libstdc++ -I"$source" -I"$work/$abi" \
    "$here/codecs.cpp" "$here/napi.cpp" -o "$here/../entry/libs/$abi/libisle_codecs.so" $(archives "$abi") \
    -Wl,-soname,libisle_codecs.so -Wl,--exclude-libs,ALL -Wl,--no-undefined -Wl,-Bsymbolic -Wl,-z,max-page-size=16384 -s -lace_napi.z -lz -lm
done
ls -l "$here"/../entry/libs/*/libisle_codecs.so

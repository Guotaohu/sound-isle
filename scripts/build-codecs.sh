#!/bin/bash
# Builds only the offline audio helpers needed by the app. No GPL/nonfree libraries.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version=8.1.3
archive="$root/.deps/ffmpeg-$version.tar.xz"
source="$root/.deps/ffmpeg-$version"
out="$root/.deps/codecs-$(uname -s)-$(uname -m)"
sha=7138d28c96d9d3e3af4ee3d8cad72741f8ffb40da90c1112235dea3ecd3178a3
mkdir -p "$root/.deps"

if [[ ! -f "$archive" ]]; then
  curl --fail --silent --show-error --location --retry 3 "https://ffmpeg.org/releases/ffmpeg-$version.tar.xz" -o "$archive.pending"
  mv "$archive.pending" "$archive"
fi
printf '%s  %s\n' "$sha" "$archive" | shasum -a 256 -c -
if [[ ! -d "$source" ]]; then tar -xJf "$archive" -C "$root/.deps"; fi

if [[ ! -x "$out/ffmpeg" || ! -x "$out/ffprobe" || "$root/scripts/build-codecs.sh" -nt "$out/ffmpeg" ]]; then
  mkdir -p "$out"
  cd "$out"
  arch_options=()
  if [[ "$(uname -s)" == Darwin ]]; then
    arch_options+=(--extra-cflags=-mmacosx-version-min=12.0 --extra-ldflags=-mmacosx-version-min=12.0)
  fi
  "$source/configure" \
    --disable-everything --disable-autodetect --disable-network --disable-doc --disable-debug \
    --disable-shared --enable-static --disable-x86asm --disable-avdevice --disable-ffplay \
    --enable-ffmpeg --enable-ffprobe --enable-zlib \
    --enable-protocol=file,pipe \
    --enable-demuxer=aac,aiff,ape,asf,caf,flac,image2,matroska,mov,mp3,ogg,wav,wv \
    --enable-decoder=aac,aac_latm,alac,ape,flac,mp3,mp3float,opus,vorbis,wavpack,wmav1,wmav2,wmapro,wmalossless,wmavoice,pcm_alaw,pcm_mulaw,pcm_f32le,pcm_f32be,pcm_f64le,pcm_f64be,pcm_s8,pcm_u8,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s24be,pcm_s32le,pcm_s32be,mjpeg,png,webp \
    --enable-parser=aac,aac_latm,flac,mpegaudio,opus,vorbis,mjpeg,png,webp \
    --enable-muxer=wav,flac,image2pipe --enable-encoder=pcm_s24le,flac,mjpeg \
    --enable-filter=abuffer,abuffersink,anull,aformat,aresample,atrim,buffer,buffersink,format,null,scale,trim \
    "${arch_options[@]}"
  jobs="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"
  if (( jobs > 6 )); then jobs=6; fi
  make -j "$jobs" ffmpeg ffprobe
fi
printf '%s\n' "$out"

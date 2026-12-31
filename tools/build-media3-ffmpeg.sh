#!/usr/bin/env bash
# Builds the FFmpeg audio decoder for ExoPlayer as an LGPL library, for apps that are not GPL.
#
# Source: Google's own decoder_ffmpeg module (androidx/media, Apache 2.0) and FFmpeg 6.0.1 configured without
# --enable-gpl and --enable-nonfree (LGPL 2.1 or later). Nothing is changed in either; only the x86 builds are
# left out. Takes the place of org.jellyfin.media3:media3-ffmpeg-decoder, which is published under GPL 3.
#
# Needs Linux x86_64, a JDK 17+, the Android SDK (ANDROID_HOME, with CMake) and an NDK r28 or newer (NDK_HOME).
# Usage: NDK_HOME=/path/to/ndk tools/build-media3-ffmpeg.sh <output folder>
set -euo pipefail
out=$(mkdir -p "$1" && cd "$1" && pwd)
: "${NDK_HOME:?Set NDK_HOME}" "${ANDROID_HOME:?Set ANDROID_HOME}"
MEDIA3_TAG=1.11.1
FFMPEG_TAG=n6.0.1
DECODERS=(flac alac pcm_mulaw pcm_alaw mp3 aac ac3 eac3 dca mlp truehd)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
git clone -q --depth 1 -b "$MEDIA3_TAG" https://github.com/androidx/media media
module="$work/media/libraries/decoder_ffmpeg/src/main"
git clone -q --depth 1 -b "$FFMPEG_TAG" https://github.com/FFmpeg/FFmpeg "$module/jni/ffmpeg"

# ARM only: stop the module's own build script before its x86 part.
awk '/--libdir=android-libs\/x86 /{exit} {print}' "$module/jni/build_ffmpeg.sh" | sed '$d' > "$module/jni/build_arm.sh"
bash -n "$module/jni/build_arm.sh"
(cd "$module/jni" && bash build_arm.sh "$module" "$NDK_HOME" linux-x86_64 26 "${DECODERS[@]}")
grep -E '^#define (FFMPEG_CONFIGURATION|FFMPEG_LICENSE)' "$module/jni/ffmpeg/config.h" | tee "$out/ffmpeg-config.txt"
grep -q 'FFMPEG_LICENSE "LGPL version 2.1 or later"' "$module/jni/ffmpeg/config.h"
if grep -qE -- '--enable-(gpl|nonfree)' "$module/jni/ffmpeg/config.h"; then echo "Not an LGPL build"; exit 1; fi

ndk_version=$(sed -n 's/^Pkg.Revision *= *//p' "$NDK_HOME/source.properties")
cat >> "$work/media/libraries/decoder_ffmpeg/build.gradle.kts" <<K
android {
  ndkVersion = "$ndk_version"
  ndkPath = "$NDK_HOME"
  defaultConfig { ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") } }
}
K
cd "$work/media"
./gradlew -q :lib-decoder-ffmpeg:assembleRelease
aar=$(find libraries/decoder_ffmpeg -name '*release*.aar' | head -1)
cp "$aar" "$out/media3-ffmpeg-lgpl-$MEDIA3_TAG.aar"
{ echo "androidx/media $MEDIA3_TAG $(git rev-parse HEAD)"; echo "FFmpeg $FFMPEG_TAG $(git -C "$module/jni/ffmpeg" rev-parse HEAD)"; sha256sum "$out"/*.aar | sed 's#  .*/#  #'; } | tee "$out/build-info.txt"

#!/bin/bash
# Official shared C API for arm64, without TTS. No model or audio files.
set -euo pipefail
dir=out/sherpa
archive=$dir/source.tar.bz2
version=2.0.3
name="sherpa-onnx-v$version-osx-arm64-shared-no-tts-lib"
mkdir -p "$dir"
if [[ ! -f $archive ]]; then
    curl -fsSL --retry 2 "https://github.com/k2-fsa/sherpa-onnx/releases/download/v$version/$name.tar.bz2" -o "$archive.part"
    mv "$archive.part" "$archive"
fi
echo "fb8854a17d2abd0704217da577a555a6b4b949f509f54f6e5386ded7c74b8818  $archive" | shasum -a 256 -c -
tar -xjf "$archive" -C "$dir" --strip-components=1 "$name/lib/libsherpa-onnx-c-api.dylib" "$name/lib/libonnxruntime.dylib"
mkdir -p "$dir/licenses"
cp Packaging/Speech/LICENSE "$dir/licenses/sherpa-onnx-LICENSE"
cp Packaging/Speech/Notices/onnxruntime-LICENSE "$dir/licenses/"

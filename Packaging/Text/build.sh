#!/bin/bash
set -euo pipefail
# No model weights are fetched here. Only the pinned inference runtime.
revision=1579b02545274244eb159d204218d8dfab37baf0
sha=4dbb399c78926173db017bf6305c2293193d6701def327ecb886790ec8016862
cd -P .
# Keep compiler source paths out of the shipped inference helper.
for key in CFLAGS CXXFLAGS OBJCFLAGS OBJCXXFLAGS; do
    export "$key=${!key:-} -ffile-prefix-map=\"$PWD\"=."
done
dir="$PWD/out/text"
mkdir -p "$dir/llama"
if [[ ! -f "$dir/llama.tar.gz" ]]; then
    curl -fsSL "https://codeload.github.com/ggml-org/llama.cpp/tar.gz/$revision" -o "$dir/llama.part"
    mv "$dir/llama.part" "$dir/llama.tar.gz"
fi
echo "$sha  $dir/llama.tar.gz" | shasum -a 256 -c -
tar -xzf "$dir/llama.tar.gz" -C "$dir/llama" --strip-components=1
"${CMAKE:-cmake}" -S Packaging/Text -B "$dir/build" -DLLAMA_DIR="$dir/llama" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DCMAKE_OSX_ARCHITECTURES=arm64
"${CMAKE:-cmake}" --build "$dir/build" --target ShiniText -j4

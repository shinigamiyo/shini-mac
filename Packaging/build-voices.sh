#!/bin/bash
set -euo pipefail
dir=out/voices
mkdir -p "$dir"
archive=$dir/source.tar.gz
if [[ ! -f $archive ]]; then
    curl -fsSL https://codeload.github.com/argmaxinc/argmax-oss-swift/tar.gz/refs/tags/v1.1.1 -o "$archive.part"
    mv "$archive.part" "$archive"
fi
echo "65a0dc984802026d03382a32af234ba0cdde3b49de5a19f4df711bc9fee9f0fe  $archive" | shasum -a 256 -c -
tar -xzf "$archive" -C "$dir"
src=$dir/argmax-oss-swift-1.1.1
for mod in ArgmaxCore WhisperKit SpeakerKit; do
    swiftc "$@" -O -whole-module-optimization -parse-as-library -target arm64-apple-macosx15.0 -swift-version 5 -package-name argmax_oss_swift -I "$dir" -module-name "$mod" -emit-module -emit-module-path "$dir/$mod.swiftmodule" -emit-library -static -o "$dir/lib$mod.a" $(find "$src/Sources/$mod" -name '*.swift' | sort)
done

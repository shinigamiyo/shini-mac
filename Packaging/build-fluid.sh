#!/bin/bash
# FluidAudio v0.18.7. Build its offline diarizer without bundling ASR or TTS runtimes.
set -euo pipefail
revision=a4a2679591e9c9c2fa73c417f60c5cdc1930bdfb
dir=$PWD/out/fluid
mkdir -p "$dir"
archive=$dir/source.tar.gz
if [[ ! -f $archive ]]; then
    curl -fsSL "https://codeload.github.com/FluidInference/FluidAudio/tar.gz/$revision" -o "$archive.part"
    mv "$archive.part" "$archive"
fi
echo "aa407c11fb69188e1a83cb5e1f8c85cb57123829195af6354f9c0f83ec1a5ed1  $archive" | shasum -a 256 -c -
work=$(mktemp -d "$dir/src.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
tar -xzf "$archive" -C "$work" --strip-components=1
cp "$work/LICENSE" "$dir/FluidAudio-LICENSE"
cp "$work/ThirdPartyLicenses/"{fastcluster,vbx}-LICENSE.md "$dir/"
cd "$work/Sources"
target=arm64-apple-macosx15.0
for mod in FastClusterWrapper MachTaskSelfWrapper; do
    mkdir -p "$dir/$mod"
    cp "$mod/include/"{*.h,module.modulemap} "$dir/$mod/"
done
clang++ -O3 -std=c++17 -target "$target" -I FastClusterWrapper/include -c FastClusterWrapper/FastClusterWrapper.cpp -o "$dir/fast.o"
clang -O2 -target "$target" -I MachTaskSelfWrapper/include -c MachTaskSelfWrapper/MachTaskSelf.c -o "$dir/mach.o"

# BlasIndex and CanaryConfig reference the ASR error type in a file that
# otherwise depends on the complete Parakeet stack. Keep that declaration verbatim.
( echo 'import Foundation'; sed -n '/^public enum ASRError/,/^}/p' FluidAudio/ASR/Parakeet/AsrTypes.swift ) > "$dir/AsrError.swift"
# The upstream shared name registry references configuration types conditionally
# declared under TTS. Only compile their constants, no synthesis implementation.
sources=(
    FluidAudio/{ModelNames,ModelRegistry}.swift
    FluidAudio/ASR/Parakeet/Unified/UnifiedConfig.swift
    FluidAudio/ASR/Canary/{CanaryConfig,CanaryLanguage}.swift
    FluidAudio/Enhancement/LocalVQE/*.swift
    FluidAudio/VAD/VadTypes.swift
    FluidAudio/ASR/Parakeet/SlidingWindow/TDT/Decoder/BlasIndex.swift
    FluidAudio/TTS/Chatterbox/Nano/ChatterboxNanoConstants.swift
    FluidAudio/TTS/PocketTTS/PocketTtsConstants.swift
    FluidAudio/Diarizer/Sortformer/SortformerTypes.swift
    "$dir/AsrError.swift"
)
find FluidAudio/{Shared,Diarizer} -name '*.swift' | grep -vE '/(Sortformer|LS-EEND|Nemotron3)/' | sort > "$work/files"
while IFS= read -r file; do sources+=("$file"); done < "$work/files"
swiftc "$@" -parse-as-library -swift-version 6 -package-name FluidAudio -D Diarizer -D TTS \
    -module-name FluidAudio -I "$dir/FastClusterWrapper" -I "$dir/MachTaskSelfWrapper" \
    -target "$target" -O -whole-module-optimization -emit-module -emit-module-path "$dir/FluidAudio.swiftmodule" \
    -emit-library -static -o "$dir/libFluidAudio.a" "${sources[@]}"

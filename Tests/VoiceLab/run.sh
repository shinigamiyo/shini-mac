#!/bin/bash
# Developer comparison on generated speech only, from the repository root.
set -euo pipefail
export PYANNOTE_METRICS_ENABLED=0 HF_HUB_OFFLINE=1 HF_HUB_DISABLE_TELEMETRY=1
dir=out/voicelab
python="${PYTHON:-$dir/py/bin/python}"
"$python" Tests/VoiceLab/fixture.py
flags=()
if [[ "$(xcode-select -p)" == /Library/Developer/CommandLineTools && -f /Library/Developer/CommandLineTools/usr/include/swift/bridging.modulemap ]]; then
    flags=(-vfsoverlay "$PWD/Packaging/Lite/overlay.yaml")
fi
swiftc "${flags[@]}" -Onone -target arm64-apple-macosx15.0 -swift-version 5 -package-name Shini \
    -D SHINI_LITE -D SHINI_VOICES -D SHINI_FLUID -I out/voices -I out/fluid \
    -I out/fluid/FastClusterWrapper -I out/fluid/MachTaskSelfWrapper -parse-as-library \
    -whole-module-optimization -L out/voices -lSpeakerKit -lWhisperKit -lArgmaxCore \
    -L out/fluid -lFluidAudio out/fluid/fast.o out/fluid/mach.o -lc++ -module-name Compare \
    Sources/ShiniCore/*/*.swift Tests/VoiceLab/Compare.swift -o "$dir/compare"
"$dir/compare" "${1:-$HOME/Library/Application Support/Shini/Models/fluid}"
"$python" Tests/VoiceLab/score.py

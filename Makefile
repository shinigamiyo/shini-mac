SHELL := /bin/bash
SIGN_IDENTITY ?= -
APP := out/build.noindex/Shini.app
PRODUCTS := out/DerivedData/Build/Products/Release
.PHONY: app
app:
	xcodebuild -scheme Shini -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath out/DerivedData build
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp Packaging/Info.plist "$(APP)/Contents/Info.plist"
	cp Packaging/Shini.icns "$(APP)/Contents/Resources/"
	cp "$(PRODUCTS)/Shini" "$(APP)/Contents/MacOS/"
	ditto Sources/Shini/Web "$(APP)/Contents/Resources/Web"
	ditto Sources/Shini/Lucide "$(APP)/Contents/Resources/Lucide"
	for asset in "$(PRODUCTS)"/*.bundle "$(PRODUCTS)"/*.metallib; do if [[ -e "$$asset" ]]; then ditto "$$asset" "$(APP)/Contents/Resources/$$(basename "$$asset")"; fi; done
	codesign --force --sign "$(SIGN_IDENTITY)" "$(APP)"

LITE := out/lite
LITE_APP := out/build.noindex/lite/Shini.app
LITE_INFO := Packaging/Info.plist
LITE_ICON := Packaging/Shini.icns
LITE_EXEC := Shini
# Some upgraded CLT installations retain the old module map. Mask only
# an identical duplicate for this compiler invocation, leaving CLT unchanged.
CLT_MAPS := /Library/Developer/CommandLineTools/usr/include/swift
ifeq ($(shell xcode-select -p),/Library/Developer/CommandLineTools)
ifneq ($(wildcard $(CLT_MAPS)/bridging.modulemap),)
ifneq ($(wildcard $(CLT_MAPS)/module.modulemap),)
ifeq ($(shell diff -q <(sed '/^\/\//d' $(CLT_MAPS)/bridging.modulemap) <(sed '/^\/\//d' $(CLT_MAPS)/module.modulemap) >/dev/null && echo same),same)
LITE_EXTRA_FLAGS := -vfsoverlay "$(CURDIR)/Packaging/Lite/overlay.yaml"
endif
endif
endif
endif
LITE_FLAGS := -O -target arm64-apple-macosx15.0 -swift-version 5 -package-name Shini -D SHINI_LITE -parse-as-library -whole-module-optimization $(LITE_EXTRA_FLAGS) $(PROFILE_FLAGS)
.PHONY: lite
lite:
	mkdir -p "$(LITE)"
	swiftc $(LITE_FLAGS) -module-name ShiniCore -emit-module -emit-module-path "$(LITE)/ShiniCore.swiftmodule" -emit-library -static -o "$(LITE)/libShiniCore.a" Sources/ShiniCore/*/*.swift
	swiftc $(LITE_FLAGS) -module-name Shini -I "$(LITE)" -L "$(LITE)" -lShiniCore $(VOICE_LIBS) Sources/Shini/*.swift Sources/Shini/*/*.swift -o "$(LITE)/Shini"
	mkdir -p "$(LITE_APP)/Contents/MacOS" "$(LITE_APP)/Contents/Resources"
	cp "$(LITE_INFO)" "$(LITE_APP)/Contents/Info.plist"
	cp "$(LITE_ICON)" "$(LITE_APP)/Contents/Resources/Shini.icns"
	cp "$(LITE)/Shini" "$(LITE_APP)/Contents/MacOS/$(LITE_EXEC)"
	ditto Sources/Shini/Web "$(LITE_APP)/Contents/Resources/Web"
	ditto Sources/Shini/Lucide "$(LITE_APP)/Contents/Resources/Lucide"
	codesign --force --sign "$(SIGN_IDENTITY)" "$(LITE_APP)"

# Personal, offline build from an existing sherpa-onnx 2.0.3 distribution.
# Only the two third-party libraries are embedded. Model files stay outside Shini.
SPEECH_APP := out/build.noindex/speech/Shini.app
.PHONY: speech
speech: lite
	test -f "$(SHERPA_DIR)/libsherpa-onnx-c-api.dylib" && test -f "$(SHERPA_LICENSES)/onnxruntime-LICENSE"
	ditto "$(LITE_APP)" "$(SPEECH_APP)"
	mkdir -p "$(SPEECH_APP)/Contents/Frameworks" "$(SPEECH_APP)/Contents/Helpers"
	cp "$(SHERPA_DIR)"/{libsherpa-onnx-c-api,libonnxruntime}.dylib "$(SPEECH_APP)/Contents/Frameworks/"
	cp "$(SHERPA_LICENSES)"/{onnxruntime,sherpa-onnx}-LICENSE "$(SPEECH_APP)/Contents/Resources/"
	clang -O2 -Wall -Wextra -fobjc-arc -target arm64-apple-macosx15.0 -framework Foundation -framework AudioToolbox -L"$(SPEECH_APP)/Contents/Frameworks" -lsherpa-onnx-c-api -Wl,-rpath,@executable_path/../Frameworks Packaging/Speech/main.m -o "$(SPEECH_APP)/Contents/Helpers/ShiniSpeech"
	for file in "$(SPEECH_APP)"/Contents/Frameworks/*.dylib "$(SPEECH_APP)/Contents/Helpers/ShiniSpeech" "$(SPEECH_APP)"; do codesign --force --sign "$(SIGN_IDENTITY)" "$$file" || exit 1; done
	codesign --verify --deep --strict "$(SPEECH_APP)"

# No app entry point, capture, browser queries or credentials in this check.
.PHONY: check-controls
check-controls: lite
	swiftc $(LITE_FLAGS) -module-name ControlChecks -I "$(LITE)" -L "$(LITE)" -lShiniCore $(VOICE_LIBS) Sources/Shini/*/*.swift Tests/Native/MeetingControlsCheck.swift -o "$(LITE)/check-controls"
	@set -e; temp=$$(mktemp -d "$$PWD/out/check-home.XXXXXXXX"); \
		trap 'rm -rf "$$temp"' EXIT; \
		CFFIXED_USER_HOME="$$temp" HOME="$$temp" "$(LITE)/check-controls"

# Personal speech build with embedded offline GGUF inference.
.PHONY: notebook
# Use the Mac owner's local certificate for every component of a personal release.
# Missing identity is an error. Debug/test targets remain independent.
notebook: SIGN_IDENTITY = Shini Local Signing
FLUID_FLAGS := -D SHINI_FLUID -I out/fluid -I out/fluid/FastClusterWrapper -I out/fluid/MachTaskSelfWrapper
FLUID_LIBS := -L out/fluid -lFluidAudio out/fluid/fast.o out/fluid/mach.o -lc++
notebook public-notebook: LITE_FLAGS += -D SHINI_VOICES -I out/voices $(FLUID_FLAGS)
notebook public-notebook: VOICE_LIBS = -L out/voices -lSpeakerKit -lWhisperKit -lArgmaxCore $(FLUID_LIBS)
.PHONY: voice-runtime
voice-runtime:
	bash Packaging/build-fluid.sh $(LITE_EXTRA_FLAGS)
	bash Packaging/build-voices.sh $(LITE_EXTRA_FLAGS)
ifneq ($(filter notebook public-notebook,$(MAKECMDGOALS)),)
lite: voice-runtime
endif
# Distribution is built independently and never installed over an existing app.
.PHONY: light
light:
	bash Packaging/light.sh

# No application entry point, Keychain access, actual models or media required.
.PHONY: check-profile
check-profile:
	mkdir -p out/checks
	swiftc $(filter-out -O,$(LITE_FLAGS)) -D SHINI_LIGHT -module-name LightCheck Sources/ShiniCore/*/*.swift Tests/Native/LightProfileCheck.swift -o out/checks/light-profile
	@set -e; temp=$$(mktemp -d "$$PWD/out/check-home.XXXXXXXX"); \
		trap 'rm -rf "$$temp"' EXIT; \
		CFFIXED_USER_HOME="$$temp" HOME="$$temp" out/checks/light-profile

.PHONY: public-notebook release
release:
	bash Packaging/Speech/fetch.sh
	$(MAKE) public-notebook SIGN_IDENTITY=- SHERPA_DIR=out/sherpa/lib SHERPA_LICENSES=out/sherpa/licenses
	bash Packaging/image.sh "$(SPEECH_APP)"

notebook public-notebook: speech
	mkdir -p "$(SPEECH_APP)/Contents/Resources/Voices"
	cp Packaging/Alignment/align.py Packaging/Voices/Attribution.md out/fluid/{FluidAudio-LICENSE,fastcluster-LICENSE.md,vbx-LICENSE.md} "$(SPEECH_APP)/Contents/Resources/Voices/"
	cp out/voices/argmax-oss-swift-1.1.1/{LICENSE,NOTICES} "$(SPEECH_APP)/Contents/Resources/"
	bash Packaging/Text/build.sh
	cp out/text/build/ShiniText "$(SPEECH_APP)/Contents/Helpers/ShiniText"
	cp LICENSE "$(SPEECH_APP)/Contents/Resources/Shini-LICENSE"
ifneq ($(strip $(INTER_LICENSE)),)
	cp "$(INTER_LICENSE)" "$(SPEECH_APP)/Contents/Resources/Inter-LICENSE"
endif
	cp NOTICE THIRD_PARTY.md "$(SPEECH_APP)/Contents/Resources/"
	ditto Packaging/Speech/Notices "$(SPEECH_APP)/Contents/Resources/SpeechNotices"
	ditto out/text/llama/licenses "$(SPEECH_APP)/Contents/Resources/llama-notices"
	cp out/text/llama/LICENSE "$(SPEECH_APP)/Contents/Resources/llama.cpp-LICENSE"
	codesign --force --sign "$(SIGN_IDENTITY)" "$(SPEECH_APP)/Contents/Helpers/ShiniText"
	codesign --force --sign "$(SIGN_IDENTITY)" "$(SPEECH_APP)"
	codesign --verify --deep --strict "$(SPEECH_APP)"
	if [[ "$@" == notebook ]]; then bash Packaging/check-update.sh "$(SPEECH_APP)"; fi

# Offline checks use synthetic words only. Reuse the pinned SpeakerKit build.
.PHONY: check-speakers
check-speakers: voice-runtime
	@set -e; for suite in WordTimingCheck VoiceAlignmentCheck VoiceProfileCheck WhisperTimingCheck ParticipantsCheck; do \
		swiftc $(filter-out -O,$(LITE_FLAGS)) -D SHINI_VOICES $(FLUID_FLAGS) -I out/voices -L out/voices \
			-lSpeakerKit -lWhisperKit -lArgmaxCore $(FLUID_LIBS) Sources/ShiniCore/*/*.swift \
			Tests/Native/$$suite.swift -o out/voices/$$suite; \
		out/voices/$$suite; \
	done

.PHONY: check-chat
check-chat:
	mkdir -p out/checks
	swiftc $(filter-out -O,$(LITE_FLAGS)) -module-name ChatChecks Sources/ShiniCore/*/*.swift Tests/Native/ChatStreamCheck.swift -o out/checks/chat
	python3 Tests/Native/ChatStreamServer.py out/checks/chat

# Isolated synthetic meeting. Never use the system clipboard or start the GUI.
.PHONY: check-team
check-team: TEAM_FLAGS := $(filter-out -O,$(LITE_FLAGS)) -D SHINI_LIGHT
check-team:
	mkdir -p out/team-checks
	swiftc $(TEAM_FLAGS) -module-name ShiniCore -emit-module -emit-module-path out/team-checks/ShiniCore.swiftmodule -emit-library -static -o out/team-checks/libShiniCore.a Sources/ShiniCore/*/*.swift
	swiftc $(TEAM_FLAGS) -module-name TeamReviewCheck -I out/team-checks -L out/team-checks -lShiniCore Sources/Shini/*/*.swift Tests/Native/TeamReviewCheck.swift -o out/team-checks/review
	@set -e; temp=$$(mktemp -d "$$PWD/out/team-checks/check-home.XXXXXXXX"); \
		trap 'rm -rf "$$temp"' EXIT; \
		CFFIXED_USER_HOME="$$temp" HOME="$$temp" out/team-checks/review

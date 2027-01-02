export PATH := $(HOME)/.blood/bin:$(HOME)/.cargo/bin:$(PATH)
export MACOSX_DEPLOYMENT_TARGET := 15.0
export RUSTUP_TOOLCHAIN ?= stable
APP := build/Glance.app
ARCHIVE := $(dir $(APP))Glance.zip
BIN := $(APP)/Contents/MacOS/Glance
RES := $(APP)/Contents/Resources

.PHONY: all check test test-audio test-saving test-overlay test-site clean zip run
all: $(APP)/Contents/_CodeSignature/CodeResources

.deps/ready: scripts/deps.sh scripts/native.sh scripts/models.py scripts/models.sha256
	bash scripts/deps.sh
	touch $@

build/libglancemt.a: .deps/ready scripts/archive.sh mac/Translate.cc
	bash scripts/archive.sh

.deps/sparkle/ready: scripts/sparkle.sh
	bash scripts/sparkle.sh
	touch $@

$(BIN): .deps/sparkle/ready build/libglancemt.a package.blood $(wildcard src/*.blood mac/*.h mac/*.m)
	@mkdir -p $(@D)
	blood build --release -o $@

build/Glance.icns: site/glance.svg scripts/icon.swift
	mkdir -p build
	swift scripts/icon.swift
	iconutil -c icns build/Glance.iconset

$(APP)/Contents/_CodeSignature/CodeResources: $(BIN) mac/Info.plist build/Glance.icns scripts/licenses.sh THIRD_PARTY.md assets/Silero-LICENSE.txt assets/languages.json $(wildcard assets/Providers/*) LICENSE Makefile
	mkdir -p $(RES)
	rm -f $(RES)/*.tzf
	rm -rf $(RES)/opus
	cp mac/Info.plist $(APP)/Contents/
	cp build/Glance.icns assets/languages.json .deps/models/silero_vad.onnx .deps/models/tinylid.bin $(RES)/
	cp -R assets/Providers $(RES)/
	bash scripts/licenses.sh "$(RES)/Licenses"
	codesign --force --sign - --timestamp=none $(APP)
	codesign --verify --deep --strict $(APP)

check: .deps/sparkle/ready build/libglancemt.a
	blood check
	blood lint
	plutil -lint mac/Info.plist
	clang -Wall -Werror -fobjc-arc -F.deps/sparkle -I.deps/tinyasr/include -fsyntax-only mac/*.m

test: check all test-audio test-saving
	blood test
	bash tests/smoke.sh "$(BIN)"

test-audio:
	mkdir -p build
	clang -Wall -Werror -fobjc-arc -Imac tests/audio-input.m -framework Accelerate -framework AppKit -framework AVFoundation -framework CoreAudio -framework AudioToolbox -o build/audio-test
	build/audio-test

test-saving:
	mkdir -p build
	clang -Wall -Werror -fobjc-arc -DGLANCE_TEST -Imac tests/transcript-files.m mac/Languages.m -lz -framework AppKit -framework AVFoundation -o build/saving-test
	build/saving-test

test-overlay: all
	clang -Wall -Werror -fobjc-arc -DGLANCE_TEST -Imac -F.deps/sparkle tests/overlay.m mac/Saving.m mac/Languages.m mac/Updates.m -lz -framework AppKit -framework AVFoundation -framework ApplicationServices -framework NaturalLanguage -framework Carbon -framework QuartzCore -framework CoreGraphics -o build/overlay-test
	build/overlay-test

test-site:
	uv run --no-project --with playwright python tests/site.py

run: all
	open $(APP)

zip: test
	ditto -c -k --keepParent --noextattr --noqtn $(APP) $(ARCHIVE)
	cd $(dir $(APP)) && shasum -a 256 Glance.zip > Glance.zip.sha256

clean:
	rm -rf build

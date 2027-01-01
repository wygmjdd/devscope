APP = .build/DevScope.app
CORE = Sources/Command.swift Sources/Ports.swift Sources/Stop.swift Sources/Skills.swift Sources/Views.swift Sources/WiFiPanel.swift Sources/WiFiOverview.swift
SWIFT = swiftc -swift-version 6 -target arm64-apple-macos14.0
BINARY = $(APP)/Contents/MacOS/DevScope

.PHONY: all run install test test-wifi
all: $(BINARY)

$(BINARY): Sources/*.swift Resources/Info.plist Resources/WiFiReadings.js .build/DevScope.icns Makefile
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp Resources/Info.plist $(APP)/Contents/
	cp .build/DevScope.icns Resources/WiFiReadings.js $(APP)/Contents/Resources/
	$(SWIFT) -Osize -whole-module-optimization Sources/*.swift -o $@
	codesign --force --sign - $(APP)

.build/DevScope.icns: Resources/Icon.swift
	mkdir -p .build/DevScope.iconset
	swift Resources/Icon.swift
	iconutil -c icns .build/DevScope.iconset

run: all
	open $(APP)

install: all
	mkdir -p "$(HOME)/Applications"
	ditto $(APP) "$(HOME)/Applications/DevScope.app"
	codesign --verify --strict "$(HOME)/Applications/DevScope.app"

test:
	mkdir -p .build
	cp Resources/WiFiReadings.js .build/
	$(SWIFT) $(CORE) Tests/*.swift -o .build/tests
	.build/tests

test-wifi: test
	/usr/bin/python3 Tests/wifi_fixture.py

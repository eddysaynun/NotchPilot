.PHONY: build install test dmg release-dmg release update test-updates

build:
	./scripts/build.sh

install: test
	./scripts/build.sh --install

test:
	swift build -c release --product PilotChecks
	codesign --force --sign - .build/release/PilotChecks
	.build/release/PilotChecks

dmg: test
	./scripts/build-dmg.sh

release-dmg: test
	./scripts/build-dmg.sh --notarize
	python3 -B scripts/sign_update.py "docs/releases/$$(plutil -extract CFBundleShortVersionString raw Info.plist).md"

test-updates: dmg
	python3 -B scripts/test-updates.py

release:
	./scripts/release.sh

update:
	./scripts/update.sh

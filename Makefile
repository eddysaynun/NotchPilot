.PHONY: build install test test-interface previews dmg release-check release update test-updates publish

build:
	./scripts/build.sh

install: test
	./scripts/build.sh --install

test-interface:
	./scripts/test-interface.sh

previews:
	./scripts/test-interface.sh --render .build/previews

test: test-interface
	python3 -B -m unittest discover -s Tests/Release
	swift build -c release --product PilotChecks
	codesign --force --sign - .build/release/PilotChecks
	.build/release/PilotChecks

dmg: test
	./scripts/build-dmg.sh

test-updates: dmg
	python3 -B scripts/test-updates.py

release-check:
	./scripts/release.sh verify

release:
	./scripts/release.sh draft

publish:
	./scripts/release.sh publish

update:
	./scripts/update.sh

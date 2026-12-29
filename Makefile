.PHONY: build install test dmg release-dmg release update test-updates github-dmg publish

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

github-dmg: test
	./scripts/build-dmg.sh --sparkle
	python3 -B scripts/test-updates.py --release
	python3 -B scripts/github_release.py

release-dmg: test
	./scripts/build-dmg.sh --notarize
	python3 -B scripts/test-updates.py --release
	python3 -B scripts/github_release.py --notarized --sign

test-updates: dmg
	python3 -B scripts/test-updates.py

release:
	./scripts/release.sh

publish: github-dmg
	python3 -B scripts/github_release.py --publish

update:
	./scripts/update.sh

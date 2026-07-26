.DEFAULT_GOAL := help

APP_NAME := Tapirs
INSTALL_DIR ?= /Applications
APP_PATH := $(INSTALL_DIR)/$(APP_NAME).app

.PHONY: help test run build dmg install reinstall release

help:
	@printf '%s\n' \
		'make test       Run the test suite' \
		'make run        Run Tapirs from source' \
		'make build      Build the signed app bundle' \
		'make dmg        Build a distributable DMG' \
		'make install    Build and install Tapirs' \
		'make reinstall  Install, stop the old app, and launch the new app' \
		'make release    Select a version bump and publish a release tag'

test:
	swift test

run:
	swift run $(APP_NAME)

build:
	./scripts/build-app.sh

dmg:
	./scripts/create-dmg.sh

install:
	./scripts/install-app.sh "$(INSTALL_DIR)"

reinstall: install
	@/usr/bin/pkill -x "$(APP_NAME)" 2>/dev/null || true
	@/bin/sleep 0.5
	@/usr/bin/open -n "$(APP_PATH)"

release:
	./scripts/release.sh

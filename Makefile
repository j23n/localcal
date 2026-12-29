# Localcal: every command a contributor and an agent run (j23n/apple-ci, README.md).

SHELL := /bin/bash

PROJECT_SPEC := project.yml
XCODEPROJ := Localcal.xcodeproj
SCHEME := Localcal
PLATFORMS := ios mac
SWIFT_PACKAGES := .
# The project holds a copy of Package.resolved and lists every file, so it's
# written again when a folder gains or loses one.
PROJECT_INPUTS := Package.resolved $(shell find App -type d)
# The app itself has no tests. Its code is in the package.
TEST_APP_PLATFORMS := none

include .apple-ci/apple.mk

.PHONY: help bootstrap test ci-linux ci-macos pictures clean

help:
	@echo "make bootstrap   what a Mac needs, and the Xcode project"
	@echo "make test        the package's tests (Mac and Linux)"
	@echo "make build       the app for iPhone, iPad and Mac, unsigned"
	@echo "make pictures    a picture of every screen, with made-up people"

bootstrap: tools project

ifeq ($(shell uname),Linux)
# Automerge's core, which has no prebuilt version for Linux.
test: linux-core
.PHONY: linux-core
linux-core:
	Scripts/setup-linux.sh
endif
test: swift-test

ci-linux: test

ci-macos: test build

# Into pictures/, from a simulator of its own.
pictures: build-ios
	Scripts/pictures.sh '$(DERIVED_DATA)/Build/Products/$(CONFIG)-iphonesimulator/Localcal.app' pictures

clean:
	rm -rf $(XCODEPROJ) .build/DerivedData pictures

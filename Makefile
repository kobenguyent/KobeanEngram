.PHONY: build test run package install cert release release-dry clean

APP_NAME := KobeanEngram
XCODE_DEV_DIR := $(shell [ -d /Applications/Xcode.app/Contents/Developer ] && echo /Applications/Xcode.app/Contents/Developer)

build:
	swift build

test:
	$(if $(XCODE_DEV_DIR),DEVELOPER_DIR=$(XCODE_DEV_DIR)) swift test --parallel

run:
	swift run $(APP_NAME)

package:
	chmod +x scripts/package-app.sh
	./scripts/package-app.sh --arch native

package-universal:
	chmod +x scripts/package-app.sh
	./scripts/package-app.sh --arch universal

install:
	chmod +x scripts/install-local.sh
	./scripts/install-local.sh

cert:
	chmod +x scripts/create-local-cert.sh
	./scripts/create-local-cert.sh

release-dry:
	chmod +x scripts/release.sh scripts/next-version.sh
	./scripts/release.sh --dry-run

release:
	chmod +x scripts/release.sh scripts/next-version.sh
	./scripts/release.sh

clean:
	rm -rf .build build

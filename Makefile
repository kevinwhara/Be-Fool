.PHONY: all setup build release test package run clean help

all: build

setup:
	@./scripts/setup.sh

build:
	@./scripts/build.sh debug

release:
	@./scripts/build.sh release

test:
	@./scripts/test.sh

package:
	@./scripts/package.sh

run: build
	@swift run CBTAssistant

clean:
	@echo "==> Cleaning build artifacts..."
	@rm -rf .build build
	@echo "==> Clean complete."

help:
	@echo "Be Fool Build Targets:"
	@echo "  make setup    - Inspect environment and resolve package dependencies"
	@echo "  make build    - Build debug binary"
	@echo "  make release  - Build release binary"
	@echo "  make test     - Run Swift test suite"
	@echo "  make package  - Build release binary and assemble macOS .app bundle"
	@echo "  make run      - Build and run debug executable"
	@echo "  make clean    - Remove build outputs"

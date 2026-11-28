# Be Fool (CBT Assistant) — Windows Native C# / WPF Makefile

.PHONY: all setup build test package run clean

all: build

setup:
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup.ps1

build:
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build.ps1

test:
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test.ps1

package:
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/package.ps1

run: package
	start "" "build\Be Fool\BeFool.exe"

clean:
	if exist build rmdir /s /q build
	if exist bin rmdir /s /q bin
	if exist obj rmdir /s /q obj

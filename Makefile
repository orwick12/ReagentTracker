.DEFAULT_GOAL := help

# Windows: the recipes are POSIX shell. Without this, make run from PowerShell or cmd
# falls back to cmd.exe. Use Git for Windows' sh and Unix tools (override GIT_USR_BIN
# if Git lives elsewhere). Mac and Linux skip this block.
ifeq ($(OS),Windows_NT)
  empty :=
  space := $(empty) $(empty)
  GIT_USR_BIN ?= C:/Program Files/Git/usr/bin
  ifeq ($(wildcard $(subst $(space),\$(space),$(GIT_USR_BIN))/sh.exe),)
    $(error No sh.exe in "$(GIT_USR_BIN)". Install Git for Windows, set GIT_USR_BIN, or run make from Git Bash)
  endif
  export PATH := $(GIT_USR_BIN);$(PATH)
  SHELL := sh.exe
endif

WOW_ADDONS ?= /Applications/World of Warcraft/_forever_/Interface/AddOns
ADDON      := ReagentTracker
VERSION    := $(shell sed -n 's/^\#\# Version: *//p' $(ADDON)/$(ADDON).toc)

.PHONY: help test lint check verify install uninstall package release

help: ## List available targets
	@grep -E '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "%-10s %s\n", $$1, $$2}'

test: ## Run the test suite (LuaJIT)
	luajit tests/run.lua

lint: ## Syntax-check every addon file as Lua 5.1
	@bad=0; for f in $(ADDON)/*.lua; do luajit -bl "$$f" > /dev/null || bad=1; done; [ $$bad = 0 ] || exit 1; echo "lint: ok"

check: lint test ## The gate — lint + tests

verify: check ## Alias for check

install: ## Link the addon into the local WoW Forever AddOns folder
	ln -sfn "$(CURDIR)/$(ADDON)" "$(WOW_ADDONS)/$(ADDON)"

uninstall: ## Remove that link (only if it is a symlink)
	@if [ -L "$(WOW_ADDONS)/$(ADDON)" ]; then rm "$(WOW_ADDONS)/$(ADDON)" && echo removed; else echo "not a symlink, left alone"; fi

package: check ## Build release/ReagentTracker-<version>.zip (the installable addon)
	@rm -rf build && mkdir -p "build/$(ADDON)" release
	cp $(ADDON)/*.toc $(ADDON)/*.lua LICENSE "build/$(ADDON)/"
	@rm -f "release/$(ADDON)-$(VERSION).zip"
	@# Git Bash on Windows has no zip; fall back to Python's zipfile there. Not python3:
	@# on Windows that is the Store stub, which prints "not found" and exits 0.
	if command -v zip >/dev/null 2>&1; then \
	  cd build && zip -qrX "../release/$(ADDON)-$(VERSION).zip" $(ADDON); \
	else \
	  cd build && python -m zipfile -c "../release/$(ADDON)-$(VERSION).zip" $(ADDON); \
	fi
	@test -s "release/$(ADDON)-$(VERSION).zip" || { echo "package: no zip was written" >&2; exit 1; }
	@rm -rf build
	@unzip -l "release/$(ADDON)-$(VERSION).zip"

release: ## HUMAN ONLY: package, commit, tag v<version>, push, publish GitHub release
	scripts/release.sh

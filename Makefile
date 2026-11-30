# NotchDeck developer commands. Run `make help` for the list.

.DEFAULT_GOAL := help
.PHONY: help build run install test lint format snapshots site check release clean

help: ## Show available commands
	@grep -E '^[a-z-]+:.*## ' Makefile | sed -E 's/:.*## /\t/' | expand -t 14

build: ## Build build/NotchDeck.app (local signing)
	./build.sh

run: ## Build and launch the app
	./build.sh --run

install: ## Build, copy to /Applications and launch
	./build.sh --install --run

test: ## Run the unit tests
	swift test

lint: ## Check formatting (fails on any difference)
	swift format lint --strict --recursive Sources Tests Package.swift

format: ## Format all Swift sources in place
	swift format --in-place --recursive Sources Tests Package.swift

snapshots: ## Render every notch state to build/snapshots (debug build)
	swift build
	.build/debug/NotchDeck --snapshot build/snapshots
	@echo "Snapshots written to build/snapshots"

site: ## Build the launch page into build/site
	Scripts/build-site.sh

check: ## Lint, test and build: what CI runs
	$(MAKE) lint
	$(MAKE) test
	$(MAKE) build

release: ## Developer ID signed, notarized .dmg (needs DEVELOPER_ID / NOTARY_PROFILE)
	./build.sh --release

clean: ## Remove build products
	rm -rf .build build

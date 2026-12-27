# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : Makefile
# Purpose : Engineering pre-flight quality gates and local automation interface
# ==============================================================================

SHELL := /usr/bin/env bash
.SHELLFLAGS := -euo pipefail -c

.PHONY: all check check-shell check-docs check-isolation check-profile check-rust wiki wiki-serve clean help

# Default target executed when running 'make'
all: check

## help: Display available targets and descriptions
help:
	@echo "IPLS Development Automation Interface"
	@echo ""
	@echo "Usage: make [target]"
	@echo ""
	@echo "Targets:"
	@sed -n 's/^## //p' $(MAKEFILE_LIST) | column -t -s ':'

## check: Run all pre-flight quality gates (Shell + Docs + Isolation + Profile + Rust)
check: check-shell check-docs check-isolation check-profile check-rust
	@echo "==> [PASS] All pre-flight checks completed with zero warnings."

## check-shell: Static analysis of shell scripts, PKGBUILDs, and hooks via shellcheck
check-shell:
	@echo "==> [SHELL] Checking scripts, PKGBUILDs, and Archiso hooks with shellcheck..."
	@if ! command -v shellcheck >/dev/null 2>&1; then \
		echo "    [ERROR] shellcheck is not installed. Run 'sudo pacman -S shellcheck'."; \
		exit 1; \
	fi
	@FILES=$$(find . -type f \( -name "*.sh" -o -name "PKGBUILD" -o -name "*.hook" \) \
		-not -path "./.git/*" \
		-not -path "./work/*" \
		-not -path "./out/*" \
		-not -path "./build/*" \
		-not -path "./dist/*" \
		-not -path "./target/*" \
		-not -path "./kernel/src/*" \
		-not -path "./kernel/pkg/*" \
		-not -path "./kernel/out/*"); \
	if [ -n "$$FILES" ]; then \
		echo "$$FILES" | xargs shellcheck --severity=style || exit 1; \
		echo "    [OK] Shell verification passed without warnings."; \
	else \
		echo "    [SKIP] No shell scripts or PKGBUILD recipes found."; \
	fi

## check-docs: Validate Markdown documentation formatting via markdownlint
check-docs:
	@echo "==> [DOCS] Validating documentation files with markdownlint..."
	@if ! command -v markdownlint >/dev/null 2>&1; then \
		echo "    [ERROR] markdownlint is not installed."; \
		echo "            Install via: 'sudo pacman -S npm && sudo npm install -g markdownlint-cli'"; \
		exit 1; \
	fi
	@FILES=$$(find . -type f -name "*.md" \
		-not -path "./.git/*" \
		-not -path "./node_modules/*" \
		-not -path "./work/*" \
		-not -path "./out/*" \
		-not -path "./build/*" \
		-not -path "./dist/*" \
		-not -path "./target/*" \
		-not -path "./kernel/src/*" \
		-not -path "./kernel/pkg/*" \
		-not -path "./kernel/out/*"); \
	if [ -n "$$FILES" ]; then \
		echo "$$FILES" | xargs markdownlint --config .markdownlint.json || exit 1; \
		echo "    [OK] Markdown documentation compliant."; \
	else \
		echo "    [SKIP] No Markdown documentation files found."; \
	fi

## check-isolation: Verify that audit internals never leak outside audit/
check-isolation:
	@echo "==> [ISOLATION] Verifying audit module isolation..."
	@bash tools/check-audit-isolation.sh
	@echo "    [OK] Audit isolation verified."

## check-profile: Dry-run Archiso profile assembly (release and audit) without mkarchiso
check-profile:
	@echo "==> [PROFILE] Dry-running Archiso profile assembly (release + audit)..."
	@TMPDIR=$$(mktemp -d); \
	trap 'rm -rf -- "$$TMPDIR"' EXIT; \
	bash tools/assemble-profile.sh --variant release --out "$$TMPDIR/release" --allow-no-kernel; \
	bash tools/assemble-profile.sh --variant audit --out "$$TMPDIR/audit" --allow-no-kernel; \
	echo "    [OK] Profile assembly verified for release and audit variants."

## check-rust: Enforce formatting, strict clippy lints, and test suites
check-rust:
	@echo "==> [RUST] Inspecting Rust modules..."
	@if [ -f "Cargo.toml" ] || find . -maxdepth 2 -name "Cargo.toml" | grep -q .; then \
		if ! command -v cargo >/dev/null 2>&1; then \
			echo "    [ERROR] cargo is not installed. Run 'sudo pacman -S rust'."; \
			exit 1; \
		fi; \
		echo "    -> Running cargo fmt check..."; \
		cargo fmt --check || exit 1; \
		echo "    -> Running cargo clippy (-D warnings)..."; \
		cargo clippy -- -D warnings || exit 1; \
		echo "    -> Running unit tests..."; \
		cargo test || exit 1; \
		echo "    [OK] Rust workspace compliant."; \
	else \
		echo "    [SKIP] No Cargo workspace detected yet. Skipping Rust verification."; \
	fi

# Dynamic rule to tag and push a version directly (e.g., make v1.0.0)
v%:
	@echo "[+] Checking Git repository status..."
	@git diff --quiet && git diff --cached --quiet || (echo "[-] Error: You have uncommitted or staged changes." && exit 1)
	@echo "[+] Creating annotated tag $*..."
	git tag -a $@ -m "IPLS Release $*"
	@echo "[+] Pushing tag $* to remote repository..."
	git push origin $@
	@echo "[+] Success: Tag $@ pushed. GitHub Actions CI/CD will generate the release!"

## wiki: Build the tool wiki into build/site with mdBook
wiki:
	@echo "==> [WIKI] Building the tool wiki..."
	@if ! command -v mdbook >/dev/null 2>&1; then \
		echo "    [ERROR] mdbook is not installed. Run 'sudo pacman -S mdbook'."; \
		exit 1; \
	fi
	@mdbook build

## wiki-serve: Preview the tool wiki on http://localhost:3000
wiki-serve:
	@mdbook serve

## clean: Purge temporary build artifacts and scratchpads
clean:
	@echo "==> [CLEAN] Purging temporary build artifacts..."
	@rm -rf out/ work/ build/ dist/ kernel/out/ kernel/src/ kernel/pkg/ target/
	@echo "    [OK] Scratchpads removed."

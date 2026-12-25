.PHONY: generate check format check-format check-scripts check-web check-config check-syntax check-assets check-whitespace check-architecture check-quality build-package test lint-docs verify-source verify-package verify-native benchmark

NATIVE_DERIVED_DATA ?= $(CURDIR)/DerivedData

generate:
	@command -v xcodegen >/dev/null || { \
		echo "xcodegen is required: brew install xcodegen"; \
		exit 1; \
	}
	xcodegen generate

check: verify-source verify-package verify-native

format:
	xcrun swift format format --configuration .swift-format --in-place --recursive \
		NettworkApp Packages/NettworkCore/Sources Packages/NettworkCore/Benchmarks
	npm run format
	@find scripts -type f -name '*.sh' -print0 | xargs -0 shfmt -w -i 4 -ci

check-format:
	xcrun swift format lint --strict --configuration .swift-format --recursive \
		NettworkApp Packages/NettworkCore/Sources Packages/NettworkCore/Benchmarks
	xcrun swift format lint --strict --configuration .swift-format-production --recursive \
		NettworkApp Packages/NettworkCore/Sources Packages/NettworkCore/Benchmarks

check-scripts:
	@find scripts -type f -name '*.rb' -print0 | xargs -0 -n1 ruby -cw
	@find scripts -type f -name '*.sh' -print0 | xargs -0 shellcheck
	@find scripts -type f -name '*.sh' -print0 | xargs -0 shfmt -d -i 4 -ci
	@find scripts -type f -name '*.sh' -print0 | xargs -0 -n1 bash -n
	npm run check:clones:scripts

check-web:
	npm run lint:js
	npm run check:format
	npm run check:clones:web
	bash scripts/validate-demo.sh

check-config:
	ruby -e 'require "yaml"; spec = YAML.load_file("project.yml"); abort "missing Nettwork targets" unless spec.dig("targets", "Nettwork") && spec.dig("targets", "NettworkMac")'
	plutil -lint NettworkApp/Resources/Info.plist Config/Nettwork-iOS.entitlements \
		Config/Nettwork-macOS.entitlements
	test "$$(plutil -extract 'com\.apple\.security\.files\.user-selected\.read-write' raw Config/Nettwork-macOS.entitlements)" = true
	test "$$(plutil -extract 'com\.apple\.security\.print' raw Config/Nettwork-macOS.entitlements)" = true
	plutil -lint NettworkApp/Resources/PrivacyInfo.xcprivacy
	@for file in Config/Nettwork-iOS-Alpha.entitlements Config/Nettwork-macOS-Alpha.entitlements; do \
		plutil -lint "$$file" || exit 1; \
		if grep -qE 'icloud|aps-environment|com\.apple\.security\.network\.client' "$$file"; then \
			echo "$$file claims iCloud, push or network rights"; \
			exit 1; \
		fi; \
	done

check-syntax:
	@command -v rg >/dev/null || { \
		echo "check-syntax: required tool 'rg' is not installed or not on PATH"; \
		exit 1; \
	}
	@files=$$(rg --files NettworkApp \
		Packages/NettworkCore/Sources Packages/NettworkCore/Benchmarks \
		-g '*.swift') || { echo "check-syntax: rg failed"; exit 1; }; \
	printf '%s\n' "$$files" | tr '\n' '\0' | xargs -0 swiftc -parse

check-assets:
	bash scripts/validate-assets.sh

check-whitespace:
	@files=$$(git ls-files --cached --others --exclude-standard) || exit 1; \
	printf '%s\n' "$$files" | while IFS= read -r file; do \
		test -e "$$file" || continue; \
		case "$$file" in *.md) continue ;; esac; \
		output=$$(git diff --no-index --check /dev/null "$$file" 2>&1); \
		result_code=$$?; \
		if test "$$result_code" -gt 1 || test -n "$$output"; then \
			echo "$$file"; \
			echo "$$output"; \
			exit 1; \
		fi; \
	done

check-architecture:
	bash scripts/check-architecture.sh

check-quality:
	ruby scripts/swift_quality_check.rb

build-package:
	swift build --package-path Packages/NettworkCore -Xswiftc -warnings-as-errors

# The tests are kept outside the public repository. The manifest declares them only when they are present.
test:
	@test -d Packages/NettworkCore/Tests || { echo "test: this checkout contains no tests"; exit 1; }
	swift test --package-path Packages/NettworkCore -Xswiftc -warnings-as-errors

lint-docs:
	npm run lint:markdown

verify-source: check-format check-scripts check-web check-config check-syntax check-assets check-whitespace check-architecture check-quality lint-docs

verify-package: build-package

verify-native: generate
	xcodebuild -quiet -project Nettwork.xcodeproj -scheme 'Nettwork macOS' \
		-destination 'platform=macOS' -derivedDataPath '$(NATIVE_DERIVED_DATA)/macOS' \
		CODE_SIGNING_ALLOWED=NO build
	xcodebuild -quiet -project Nettwork.xcodeproj -scheme Nettwork \
		-destination 'generic/platform=iOS Simulator' -derivedDataPath '$(NATIVE_DERIVED_DATA)/iOS' \
		CODE_SIGNING_ALLOWED=NO build

benchmark:
	bash scripts/benchmark.sh

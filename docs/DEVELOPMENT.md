# Development

<!-- markdownlint-disable MD013 -->

## Supported toolchain

Development and CI run on macOS. The project declares Swift 6, iOS 18, macOS
15, Xcode 16 project format, and XcodeGen 2.46 as minimums.

| Tool | Used by |
| --- | --- |
| Full Xcode, `swift`, and `swiftc` | App generation/builds, package builds, syntax parsing, `plutil`, and `sips` |
| XcodeGen 2.46+ | Generation of `Nettwork.xcodeproj` from `project.yml` |
| Ruby with YAML and JSON | Project, architecture, and source-quality checks |
| Git, Bash, `rg`, and `jq` | Repository, script, architecture, and asset checks |
| Node.js 22.13+ and npm | Locked ESLint, Prettier, jscpd, and Markdown tooling |
| ShellCheck and shfmt | Shell correctness and four-space formatting |
| Xcode-provided `swift format` | Deterministic four-space Swift formatting, import ordering, and production force-operation safety linting |

One Homebrew/npm setup that provides the non-Xcode tools is:

```sh
brew install xcodegen jq ripgrep shellcheck shfmt
npm ci --ignore-scripts --no-audit --no-fund
```

Verify that the active developer directory points to full Xcode, not only the
Command Line Tools:

```sh
xcode-select --print-path
xcodebuild -version
xcodegen --version
swift --version
```

Use a command-local `DEVELOPER_DIR` to select an installed full Xcode without
changing the machine-wide developer directory. The repository does not pin a particular
Xcode application bundle beyond the declared minimum project format and SDKs.

## Generate the Xcode project

`project.yml` is authoritative. From the repository root, run:

```sh
make generate
```

This creates the ignored `Nettwork.xcodeproj`. Regenerate after changing
targets, schemes, settings, package products, source roots, resources, or
bundles. Do not manually maintain the generated project.

The generated schemes are:

- `Nettwork`: iOS application
- `Nettwork macOS`: macOS application
- `Nettwork Alpha Local`: iOS application with the local alpha workspace
- `Nettwork macOS Alpha Local`: macOS application with the local alpha workspace

## Validation commands

Run commands from the repository root unless stated otherwise.

| Command | Scope |
| --- | --- |
| `make check` | Everything CI runs: `verify-source`, `verify-package`, and `verify-native` |
| `make format` | Formats maintained Swift, shell, and demo sources |
| `make check-format` | Checks Swift formatting (general and production configurations) without modifying files; shell and web formatting are checked by `check-scripts` and `check-web` |
| `make check-scripts` | Runs Ruby syntax, ShellCheck, shfmt, Bash parsing, and script clone detection |
| `make check-web` | Checks `site/` with ESLint, Prettier, clone detection, and a check of referenced files, secrets, and paths |
| `make verify-source` | CI source gate; does not build package or app targets |
| `make verify-package` | `NettworkCore` Swift package build with compiler warnings treated as errors |
| `make test` | Package tests with warnings treated as errors. The tests are not part of the public repository; without them the target stops with a message |
| `make verify-native` | Generates the Xcode project, builds the macOS and iOS Simulator apps without signing |
| `make benchmark` | Release measurements with fixed fixtures; no wall-clock pass/fail thresholds |
| `make check-architecture` | Exact package dependencies, forbidden imports per target and layer (including attributed and scoped imports), and type-name boundaries between the app layers; requires `rg`, `swift`, and `ruby` |
| `make check-quality` | Authored-source physical limits plus Swift callable length, complexity, and exact-clone checks |
| `make check-assets` | Asset JSON, references, dimensions, opacity, required colors, and target settings |
| `make lint-docs` | Locked Markdown linting for root and package documentation |

For a documentation-only change, run:

```sh
make lint-docs
git diff --check
```

For package-only work, either run the root target or work inside the package:

```sh
make verify-package
cd Packages/NettworkCore
swift build -Xswiftc -warnings-as-errors
```

The authored-source checks limit production Swift files to 380 physical lines,
Swift test files and HTML/CSS files to 500, JavaScript to 400, Ruby and MJS to
300, and shell files to 200. Production Swift additionally rejects force
unwraps, force tries, implicitly unwrapped optionals, and assignment
expressions.

## Native app builds

Run the complete native gate with `make verify-native`. It generates the
project and puts macOS and iOS build products in separate ignored DerivedData
directories. Override `NATIVE_DERIVED_DATA` to isolate concurrent runs.
Individual `xcodebuild` commands also require project generation.

To use a particular installed Xcode without changing the global developer
directory, set `DEVELOPER_DIR` in your shell. Adjust this path to your installed Xcode:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
make generate
```

The macOS scheme has a stable destination:

```sh
xcodebuild -project Nettwork.xcodeproj -scheme 'Nettwork macOS' -destination 'platform=macOS' build
```

An iOS simulator build does not require a named device:

```sh
xcodebuild -project Nettwork.xcodeproj -scheme Nettwork -destination 'generic/platform=iOS Simulator' build
```

Application build success does not establish production signing,
CloudKit schema/account behavior, camera capture, document workflows, PDF
printing, or other device integration. Those require the organization setup
described in [CONFIGURATION.md](CONFIGURATION.md) and proportional device
testing.

## Reproducible performance measurements

`make benchmark`
builds `NettworkBenchmarks` in Release mode and writes JSON timing samples,
process peak-memory reports, a descriptive `summary.json`, and toolchain details
in a fresh run directory under ignored `artifacts/benchmarks/`. It uses fixed identifiers and these default fixtures:

- 2,048 IPv4 /24 prefixes and 2,048 contained addresses in one VRF.
- One 512-segment physical chain, summarized once per sample.
- Four CSV tables with 30,000 rows each and a 512-character name payload.
- Four 16 MiB archive assets with empty record and audit entries.

Domain workloads have one warmup and five timed repetitions. File workloads
run in five fresh processes after a separate fixture-generation process;
`/usr/bin/time -l` records maximum resident set size in bytes on macOS.
`NETTWORK_BENCHMARK_REPETITIONS` and `NETTWORK_BENCHMARK_OUTPUT` override the
sample count and output directory. Compare medians and the full range on the
same machine with other build work stopped. Filesystem cache state is not
reset, so these are warm-cache local measurements.

For a preserved baseline checkout, copy only the benchmark source directory
and its additive executable manifest entry into that checkout, then set
`NETTWORK_BENCHMARK_ROOT` to its root and `NETTWORK_BENCHMARK_BASELINE=1`.
This compilation flag selects the original physical trace and in-memory file
APIs. Keep input sizes and repetitions identical. The collecting compatibility
APIs remain measurable separately from file-backed paths.

The import benchmark ends at bounded record decoding or archive verification;
it does not measure CloudKit uploads, full domain planning, or activation.
CSV domain-record arrays remain allocated by design. Archive restore may still
materialize one entry up to 64 MiB. Deterministic tests enforce output and
operation-count contracts; wall-clock measurements are not CI thresholds.

See [PERFORMANCE.md](PERFORMANCE.md) for measured baseline comparisons,
variability, memory limits, and the corresponding local verification results.

## Static demo

The demo is maintained directly in `site/`; it is not generated from SwiftUI.
The public demo is at <https://sebastianspicker.github.io/nettwork-infrastructure/>.
Validate and preview it locally with:

```sh
make check-web
python3 -m http.server 4173 --bind 127.0.0.1 --directory site
```

The Pages artifact keeps its own files under `site/`. Its validator checks that
every file named in the page or its styles exists, and rejects common secret
material, credential/configuration file types, root-absolute assets, and runtime
dependencies on screenshots.

README screenshots live in `docs/screenshots/`, outside the Pages artifact.
Capture them from the local demo using only its bundled sample data. Keep the
README captions explicit about which application is pictured; the browser demo
is not a native app capture.

## Editing boundaries

- Add reusable model and service behavior to the narrowest `NettworkCore`
  product. Preserve the dependency graph in [ARCHITECTURE.md](ARCHITECTURE.md).
- Put a protocol or value type that Presentation consumes and a service
  implements in `FeatureContracts`; keep view models, views, and view state in
  `NettworkApp/Presentation`.
- Put production service behavior (authorization derivation, SwiftData reads,
  work-order mutation, transfer, evidence binding) in `WorkspaceServices`.
- Put adapters that need UIKit, AppKit, VisionKit, printing, the pasteboard, or
  user-selected files in `NettworkApp/Platform`, behind a `FeatureContracts`
  port.
- Put production assembly, organization input, and CloudKit wiring in
  `NettworkApp/Composition/Runtime`; it is the only place that sees every layer.
- Update `project.yml`, not the generated Xcode project, for target changes.
- Replace `Design/Brand/NettworkIconMaster.png` only through the process in the
  [brand guide](../Design/Brand/README.md), then regenerate and validate icons.
- Treat `.build/`, `.swiftpm/`, `Nettwork.xcodeproj`, DerivedData, build output,
  test results, coverage, and `.serena/` as generated or local
  state rather than maintained source.

## CI coverage

Which workflow runs which checks, and what it produces:

```mermaid
flowchart LR
    pr["Dependabot PR or manual run"] --> ci[ci.yml on macOS]
    ci -->|make verify-source| src[Format, lint, architecture]
    ci -->|make verify-package| pkg[NettworkCore build]
    ci -->|make verify-native| native[Unsigned macOS and iOS apps]
    dispatch[Manual dispatch on main] --> pages[pages.yml on Ubuntu]
    pages -->|make check-web| site[site/ artifact]
    site -->|deploy-pages| gh[(GitHub Pages demo)]
    push[Push, PR, weekly] --> deps[dependency-security.yml]
```

Nothing builds or ships a signed native app; that stays with the organization.
Workflows live in [.github/workflows](../.github/workflows), and every `make`
target is defined in the [Makefile](../Makefile).

The macOS CI workflow selects a full installed Xcode, installs the locked Node
toolchain with Node 22, installs ShellCheck, shfmt, and XcodeGen, then runs
`make verify-source`, `make verify-package`, and `make verify-native`. Native
coverage includes macOS and iOS Simulator application builds. Signing, live CloudKit, and device-only integrations remain
separate verification requirements.

The separate Pages workflow installs the same locked Node toolchain on Ubuntu,
runs `make check-web` and uploads `site/`. Repository
Pages enablement, the deployed URL, and production availability are external
state and are not verified by these workflows.

## CI and demo publication

General source, package and native-build checks run automatically for
Dependabot-authored pull requests. Use manual dispatch for other changes.
The dependency security audit remains automatic on pushes, all pull requests,
a weekly schedule and manual runs. The existing weekly Dependabot configuration
covers npm tooling and GitHub Actions.

The Pages workflow validates and publishes the sample-data demo only after a
manual dispatch on `main`. It does not deploy a native workspace or configure
CloudKit access. Private audit and task records stay ignored; live workspace
and physical-device verification remain separate from these build checks.

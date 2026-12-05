# Contributing to UsageAI

Thank you for your interest in contributing to **UsageAI**!

## Prerequisites

- macOS 14.0+ (Apple Silicon or Intel)
- Xcode / Swift 6.0+ toolchain
- Any of the supported local AI CLIs (`agy`, `claude`, `grok`) for live integration probing

## Local Development Workflow

```bash
# Run the full unit test suite (Swift Testing)
swift test

# Build and sign the release app bundle (./build/UsageAI.app)
./scripts/build-app.sh

# Run a redacted live probe across installed CLIs
./build/UsageAI.app/Contents/MacOS/UsageAI --probe --redact
```

## Architecture

- `Sources/UsageAICore`: Cross-cutting library containing models, CLI/PTY/hook infrastructure, usage parsers, provider implementations, and the `@MainActor @Observable` `UsageStore`.
- `Sources/UsageAI`: Native macOS AppKit + SwiftUI menu bar app (`NSStatusItem` + `NSPopover`, custom vector logos, Accounts & Preferences window).
- `Tests/UsageAICoreTests`: Swift Testing unit tests covering terminal screen parsing, provider parsers, store summaries, and security hardening.

## Guidelines

1. **Privacy & Security First**: Never add telemetry, analytics, external network calls, or code that reads user passwords, browser cookies, Keychain items, or `~/.grok/auth.json` contents.
2. **Swift 6 Concurrency & SwiftUI Best Practices**: Keep models `Equatable` and `Sendable`, isolate `@Observable` stores to `@MainActor`, keep view inputs narrow, and avoid single-child `Group` or conditional `.if` view modifiers.
3. **Tests Required**: Add or update unit tests in `Tests/UsageAICoreTests` for any parser, infrastructure, or store changes.
4. **Security Vulnerabilities**: Do not open public issues for security bugs. Follow [SECURITY.md](SECURITY.md) instead.

## Pull Requests

Please ensure `swift test` and `./scripts/build-app.sh` pass locally before opening a pull request, and complete the checklist in the pull request template.

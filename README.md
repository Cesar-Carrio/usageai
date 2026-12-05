# UsageAI

[![CI](https://github.com/Cesar-Carrio/usageai/actions/workflows/ci.yml/badge.svg)](https://github.com/Cesar-Carrio/usageai/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![Platform: macOS 14+](https://img.shields.io/badge/macOS-14%2B-black.svg)
![Swift 6](https://img.shields.io/badge/Swift-6-orange.svg)

A native macOS menu bar utility built in Swift and SwiftUI that tracks subscription quotas, reset timers, and account connection status for **Antigravity (Google)**, **Claude (Anthropic)**, and **Grok Build (xAI)**.

## Features

- **Native macOS Status Bar & Anchored Popover**: Displays custom vector logos and compact percentages in your top menu bar (`Icon + Lowest %`, `Icon + All Services`, or `Icon Only`). Clicking opens a native anchored popover showing every enabled service.
- **Per-Service Detail Tooltips**: Hover over the menu bar item for a quick summary, or click the info button on any service card to view `% left` and `% used`, exact reset timestamps + countdowns, and recent local session counts.
- **Accounts & Preferences Window**: Sign in or reconnect each AI service (`agy`, `claude auth login --claudeai`, `grok login --oauth`), override CLI binary paths, configure auto-refresh intervals, toggle Remaining vs. Used display, set low-quota macOS notifications, and enable Launch at Login (`SMAppService`).
- **Optional Claude Live Status Hook**: Captures 5-hour and 7-day rate limits directly from active Claude Code sessions via `~/.claude/settings.json` while preserving any pre-existing `statusLine` command.

## Prerequisites

- macOS 14.0+ (Apple Silicon or Intel)
- Xcode / Swift 6.0+ toolchain
- Official local CLIs installed for the services you want to monitor:
  - **Antigravity**: `agy` (`agy usage --json`)
  - **Claude Code**: `claude` (`claude auth status` + `/usage` or `statusLine` hook)
  - **Grok Build**: `grok` (`grok usage --json` or `/usage`)

## Build & Install

```bash
# Run unit tests
swift test

# Build signed UsageAI.app in ./build/UsageAI.app
./scripts/build-app.sh

# Optional: sign with a Developer ID certificate
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-app.sh

# Build and install to /Applications/UsageAI.app
./scripts/build-app.sh --install
```

You can also run a headless diagnostic probe from the terminal (use `--redact` before sharing output in issues):

```bash
./build/UsageAI.app/Contents/MacOS/UsageAI --probe --redact
```

## Security & Privacy

UsageAI runs **100% locally** on your Mac with **zero telemetry** and **no external servers**.

- **No Credential Storage or Extraction**: UsageAI never prompts for passwords, never reads browser cookies, and never reads secret tokens from `~/.grok/auth.json` or macOS Keychain. Authentication is delegated directly to each provider's official CLI.
- **Local Files Accessed**:
  - `~/.claude.json` — read-only lookup of existing trusted project directories so `claude --safe-mode` probes never run inside untrusted folders.
  - `~/.claude/settings.json` — only modified if you explicitly opt in to the Claude Code Live Status Hook (restores any prior `statusLine` command when disabled).
  - `~/.claude/projects/` — read-only count of recent session `.jsonl` files.
  - `~/.grok/auth.json` — existence check only (contents are never read).
  - `~/.grok/sessions/**/signals.json` — read-only 7-day local turn/token summary.
  - `~/Library/Application Support/UsageAI/` — created with owner-only `0700` permissions for probe scratch directories, optional hook cache (`0600`), and self-cleaning login launchers (`0700`).
- **Sandboxed Execution Safety**: Subprocess and PTY output is bounded in memory, CLI paths are validated against regular non-directory executables without control characters, and symlinks are rejected before writing hook scripts or caches.

See [SECURITY.md](SECURITY.md) for vulnerability reporting and threat model details.

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md), follow the [Code of Conduct](CODE_OF_CONDUCT.md), and see [CHANGELOG.md](CHANGELOG.md) for release history.

## License

MIT — see [LICENSE](LICENSE).

---

*Antigravity is a product of Google, Claude is a product of Anthropic, and Grok is a product of xAI. UsageAI is an independent community utility and is not affiliated with or endorsed by Google, Anthropic, or xAI.*

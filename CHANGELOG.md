# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-05

### Added
- Native macOS menu bar application (`UsageAI.app`) supporting **Antigravity (Google)**, **Claude (Anthropic)**, and **Grok Build (xAI)**.
- Native anchored `NSPopover` tooltip window showing all enabled providers, quota progress bars, and reset countdowns.
- Interactive per-service detail tooltips and hover summary in the status bar.
- Custom vector logos for Antigravity, Claude, and Grok across the menu bar, popover cards, tooltips, and Accounts window.
- **AI Accounts & Preferences** window for per-service sign-in, CLI path overrides, refresh cadence, display mode (`Remaining %` / `Used %`), menu bar style, low-quota macOS notifications, and Launch at Login.
- Optional Claude Code live `statusLine` hook with `0700`/`0600` permissions, file descriptor 3 input passing, symlink checks, and preservation of existing user `statusLine` commands.
- `--probe` and `--probe --redact` CLI flags for safe diagnostics.

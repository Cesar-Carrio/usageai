# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in **UsageAI**, please report it privately rather than opening a public issue:

- Report privately via [GitHub Security Advisories](https://github.com/Cesar-Carrio/usageai/security/advisories/new).
- Include reproduction steps, affected macOS / Swift / CLI versions, and redacted diagnostic output (`UsageAI --probe --redact`) if applicable.

## Security Model & Guarantees

1. **Local-Only Architecture**: UsageAI makes no network requests of its own and collects no analytics or telemetry. All provider communication happens exclusively through the user's installed official CLIs (`agy`, `claude`, `grok`).
2. **No Secret Handling**: UsageAI never reads, stores, logs, or transmits API keys, session cookies, OAuth tokens, or Keychain items.
3. **Restrictive File Permissions**:
   - Application Support directory (`~/Library/Application Support/UsageAI`) and helper subdirectories are created with `0700` permissions.
   - Optional Claude `statusLine` hook script is installed with `0700` permissions, passes stdin via file descriptor 3 (never exported into environment variables), and writes its cache atomically with `0600` permissions after checking against symlinks.
4. **Input & Process Hardening**:
   - Custom CLI paths are verified to be regular executable files (not directories) containing no control characters.
   - Terminal launch commands pass executables and fixed arguments separately, escape AppleScript strings, and avoid shared `/tmp` scripts.
   - Subprocess and PTY output capture is memory-bounded and timeouts enforce process termination (`SIGTERM` -> `SIGKILL`).

## Scope Notes

UsageAI executes local CLI binaries configured by the user (defaulting to standard system/user bin directories or user-specified paths in Preferences). It assumes the local user account and official CLI binaries are trusted.

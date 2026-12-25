# Security

The app holds an OpenAI API key, listens to the keyboard and can type into other apps, so security reports are welcome.

Please report a vulnerability privately through [GitHub Security Advisories](https://github.com/rustam-mamedov/alpha-voice-input/security/advisories/new), not in a public issue. Include the version, the macOS version and the steps to reproduce. Leave out API keys, recordings and dictated text.

Only the latest release gets fixes. This is a personal project without a guaranteed response time.

## What to expect from the app

- **Keyboard.** The event tap sees key presses system-wide, which any global shortcut needs. It compares them with the shortcuts and keeps nothing. See [`HotkeyManager`](Sources/Hotkey/HotkeyManager.swift).
- **Network.** Requests go only to `api.openai.com`. See [`Sources/OpenAI`](Sources/OpenAI).
- **API key.** Kept in the macOS Keychain and never logged.
- **Recordings.** Written to the temporary folder and deleted after use. Leftovers from a crash are deleted at the next launch.
- **Logs.** Unified logging gets durations, app identifiers and error descriptions, never dictated text.

## Known weaknesses

- Releases are signed ad hoc and not notarised, and another program on the same Mac could claim the app's identity. [Details](docs/distribution.md)
- History is a plain JSON file that other programs running under your account can read.

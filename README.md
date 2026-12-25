# Alpha Voice Input

[![CI](https://github.com/rustam-mamedov/alpha-voice-input/actions/workflows/ci.yml/badge.svg)](https://github.com/rustam-mamedov/alpha-voice-input/actions/workflows/ci.yml)

A macOS menu bar app that types what you say into whatever app you are using. Hold a shortcut, speak, let go, and the text appears at the cursor in your editor, browser, chat or terminal. Transcription runs on OpenAI with your own API key.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/overlay-dark.webp">
    <img src="docs/images/overlay-light.webp" width="640" alt="The recording overlay: dictation starts, switches to Prompt input, then the text is transcribed, polished and inserted">
  </picture>
</p>

## What it does

- **Push-to-talk or hands-free.** Hold <kbd>fn</kbd> <kbd>⇧</kbd> while you speak, or tap <kbd>fn</kbd> <kbd>⌃</kbd> once and finish with <kbd>⏎</kbd>. <kbd>esc</kbd> cancels a hands-free recording. Both shortcuts can be changed.
- **Dictation** keeps your wording. **Prompt input** adds a second step that rewrites rambling speech into a clear prompt for an AI assistant and keeps the original next to it. Tap <kbd>⌃</kbd> during a hands-free recording to switch between them.
- **Works where simple text insertion fails:** web editors in the common browsers, terminals, and the terminals inside JetBrains IDEs, including full-screen command-line tools.
- **Mixed Russian and English** in one sentence is kept as spoken, without translation. This is what the app was first built for, and the transcription prompt is written for it. Other languages may work but are not tuned.
- **Searchable history** on your Mac. Text is saved before it is inserted, so it survives a crash of the target app.
- **Usage Insights** without tracking: sessions, durations and app names, computed and stored locally.

<table>
  <tr>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/images/history-dark.webp">
        <img src="docs/images/history-light.webp" alt="Transcription History with a list of dictations and an editor">
      </picture>
    </td>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/images/usage-insights-dark.webp">
        <img src="docs/images/usage-insights-light.webp" alt="Usage Insights with success rate, time saved and top destinations">
      </picture>
    </td>
  </tr>
</table>

The pictures are drawn from the app's own views with invented data. [How to use every feature](docs/usage.md)

## Install

You need macOS 14 or later and an [OpenAI API key](https://platform.openai.com/api-keys). OpenAI bills the usage to your account.

**Build it yourself.** This needs Xcode 26 and nothing else:

```bash
git clone https://github.com/rustam-mamedov/alpha-voice-input.git
cd alpha-voice-input
./scripts/build.sh
```

Move `dist/Alpha Voice Input.app` to `/Applications` and open it. A short setup asks for the API key and three permissions: Microphone, Accessibility (to insert text) and Input Monitoring (to notice the shortcuts).

**Or download the ZIP** from [Releases](https://github.com/rustam-mamedov/alpha-voice-input/releases). It is a universal build, but it is signed ad hoc and **not notarized by Apple**, so macOS blocks the first launch. Read [what that means and how to open it](docs/distribution.md) before you decide to trust it.

## Privacy

| Data | Where it goes |
| --- | --- |
| Recording | Sent to OpenAI for transcription. The local file is deleted afterwards, whether that worked or not. |
| Transcribed text | Saved in the local history. In Prompt input, also sent to OpenAI once for rewriting. |
| Usage statistics | Stay on this Mac. They contain times, durations, app names, word and character counts, languages and outcomes, never text, and can be turned off. |
| API key | macOS Keychain. |

The app has no server of its own, no telemetry and no crash reporting. It contacts only `api.openai.com`. It never records outside a session you start, and it does not send the clipboard, the screen or earlier dictations. History is a plain JSON file, not encrypted by the app. What OpenAI keeps is described in its [data controls](https://developers.openai.com/api/docs/guides/your-data).

## How it works

```mermaid
flowchart LR
    keys["HotkeyManager<br/>global event tap"] --> coordinator["AppCoordinator<br/>one session at a time"]
    coordinator --> recorder["AudioRecorder<br/>temporary .m4a"]
    recorder --> transcription["TranscriptionService<br/>OpenAI"]
    transcription --> history[("Local history")]
    history -->|Dictation| insertion["TextInsertionService<br/>Accessibility or ⌘V"]
    history -->|Prompt input| polishing["PromptPolishingService<br/>OpenAI"]
    polishing --> insertion
```

About 7,000 lines of Swift 6 with strict concurrency checking, SwiftUI for the views, AppKit where macOS requires it, and no third-party packages.

A few problems that turned out to be interesting:

- **There is no single way to insert text.** Accessibility works for native fields. Web editors accept that write on screen but never tell their JavaScript about it, so browsers get a real <kbd>⌘</kbd><kbd>V</kbd>. Terminals get the key press sent straight to their process. [`TextInsertionService`](Sources/TextInsertion/TextInsertionService.swift) picks the strategy per app, and refuses to paste if the wrong app is in front.
- **The clipboard is borrowed.** Every item and type is saved before a paste and put back after it, unless you copied something in the meantime. The temporary text stays out of Universal Clipboard and carries the [markers](https://nspasteboard.org) that clipboard managers use to skip it.
- **A shortcut can lose its key-up.** macOS disables an event tap that responds slowly, and a missed release would leave the microphone on. [`HotkeyManager`](Sources/Hotkey/HotkeyManager.swift) does its work after the callback returns, and checks the physical keyboard whenever macOS has disabled the tap. A lone Control tap is told apart from <kbd>⌃</kbd><kbd>C</kbd> or a Control-click by a small state machine, [`ControlTapGesture`](Sources/Hotkey/ControlTapGesture.swift).
- **The default shortcuts are the beginning of system ones.** macOS tiles windows with <kbd>fn</kbd><kbd>⌃</kbd> and an arrow. When another key joins the held modifiers, the recording that has just started is dropped without a trace and the key goes through.
- **Canceling must win every race.** All state of a recording lives in one `Session` value in [`AppCoordinator`](Sources/App/AppCoordinator.swift). Releasing the key while the microphone is still starting, canceling that start, and pressing the shortcut while the clipboard is being restored each have a defined result and a test.
- **A damaged file must not erase history.** [`JSONFileStore`](Sources/Utilities/JSONFileStore.swift) sets an unreadable file aside instead of replacing it with an empty one.
- **Screenshots come from the test target.** [`LayerRenderer`](Tests/Screenshots/LayerRenderer.swift) draws the live overlay, with its blurs and animations, into a Metal texture off screen. No screen recording permission is needed.

## Development

```bash
./scripts/test.sh          # unit tests
./scripts/lint.sh          # formatting, with the swift-format from Xcode
./scripts/screenshots.sh   # redraw docs/images
```

The tests cover shortcuts, session races, insertion and clipboard rules, network errors and retries, response parsing and storage. They use stubs: no network, microphone or permissions. Debug builds have their own bundle identifier, settings, history and Keychain item, so development never touches an installed copy. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Limitations

- OpenAI only, and it needs a network connection. There is no offline mode.
- A recording is deleted even if its transcription fails, so the words are lost. Short network failures are retried first, for about seven seconds.
- One recording can be at most 25 MB, about 50 minutes, and has to upload within ten minutes. The app does not warn you before that.
- The default shortcuts need an <kbd>fn</kbd> key that macOS can see. Many third-party keyboards do not have one, so choose other shortcuts there.
- After a paste, the app cannot know whether the target accepted the text. History has a copy.
- <kbd>⌘</kbd><kbd>V</kbd> is sent as a physical key, so pasting can fail on layouts that move V, such as Dvorak.
- Pausing background media works only up to macOS 15.3. Later versions hide playback from third-party apps.

## License

[MIT](LICENSE). Not affiliated with OpenAI.

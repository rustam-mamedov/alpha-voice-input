# Changelog

## 1.5.0 - not released yet

### Changed

- Prompt input uses `gpt-6-luna`. OpenAI shuts down the previous model, `gpt-4.1-mini`, on 14 January 2027.
- Short network failures are retried, long recordings get more time to upload, and billing and access errors say what is wrong.
- "Time saved" in Usage Insights subtracts the time spent speaking.
- "Test connection" saves an API key only if it works.
- The option to pause background media is hidden on macOS 15.4 and later, where it cannot work.

### Fixed

- An unreadable history or analytics file is set aside instead of being replaced by an empty one.
- Text is no longer pasted into another app when the original one does not come back to the front.
- System shortcuts that begin like ours, such as Fn-Control-Arrow for window tiling, no longer start a recording.
- Push-to-talk ends even if macOS disabled the event tap while the key was released.
- A held Enter or shortcut key no longer types into the app after the recording ends.
- Quitting right after a paste no longer loses the clipboard.
- Canceling while the microphone is starting can no longer affect the next recording.
- Recordings left behind by a crash are deleted at the next launch.
- Dictated text pasted through the clipboard stays out of Universal Clipboard and clipboard managers.
- Shortcuts keep working after the settings window loses focus while recording a new shortcut.

### Security

- Debug builds and tests have their own identity, settings, history and Keychain item.

## 1.4.1 - 2026-10-11

- `Inserted` appears as soon as the text lands, and the next recording can start sooner.

## 1.4.0 - 2026-10-10

- New Aura overlay. Canceling a recording is confirmed on screen.

## 1.3.0 - 2026-10-10

- Tap Control during a hands-free recording to switch between Dictation and Prompt input.

## 1.2.0 - 2026-10-10

- Prompt input rewrites dictated instructions into a clear prompt and keeps the original.

## 1.1.0 - 2026-09-04

- Both voice shortcuts can be changed.

## 1.0.1 - 2026-08-28

- Text is inserted correctly in browser editors.

## 1.0.0 - 2026-08-26

- First release.

# Using Alpha Voice Input

The app lives in the menu bar and has no Dock icon. The menu holds the default input mode, Transcription History, Usage Insights, Getting Started and Settings.

## First launch

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/onboarding-4-dark.webp">
  <img src="images/onboarding-4-light.webp" width="640" alt="Step 4 of the setup explains push-to-talk and hands-free recording">
</picture>

The setup has five steps: an introduction, the OpenAI API key, permissions, the two ways to record, and a first real dictation. It continues where you left off, because macOS may ask you to restart the app after granting a permission. You can open it again with **Getting Started…** in the menu.

| Permission | Why |
| --- | --- |
| Microphone | Records while a session is active |
| Accessibility | Inserts text and presses <kbd>⌘</kbd><kbd>V</kbd> for you |
| Input Monitoring | Notices the shortcuts while another app is in front |

If the shortcuts do nothing after you grant access, choose **Retry Global Shortcut** in the menu or restart the app.

## Recording

**Push-to-talk:** hold <kbd>fn</kbd> <kbd>⇧</kbd>, speak, release.

**Hands-free:** press <kbd>fn</kbd> <kbd>⌃</kbd> once and take your hands off the keyboard.

Many third-party keyboards do not send <kbd>fn</kbd> to macOS. Choose other shortcuts in Settings if you use one.

| Key during a hands-free recording | Result |
| --- | --- |
| <kbd>⏎</kbd>, or the shortcut again | Finish and insert. This Enter does not reach the app, so it cannot send a half-written message. |
| <kbd>esc</kbd> | Cancel. The audio is deleted and nothing is sent. |
| <kbd>⌃</kbd>, tapped alone | Switch between Dictation and Prompt input for this recording only |

Enter, Escape and Control work normally at all other times. Control combinations, Control-clicks and long presses do not switch the mode.

Push-to-talk has no cancel key, and nothing can be canceled once `Transcribing…` appears.

Some macOS shortcuts begin with the same modifiers, for example <kbd>fn</kbd><kbd>⌃</kbd><kbd>→</kbd> tiles a window and <kbd>fn</kbd><kbd>⇧</kbd><kbd>→</kbd> selects text. They keep working: as soon as the other key is pressed, the recording that has just started is dropped and nothing is sent. For push-to-talk this applies to the first second, so that a stray key cannot discard a long dictation. If a hands-free recording is already running, <kbd>fn</kbd><kbd>⌃</kbd> finishes it, also as part of another shortcut.

The overlay shows the mode, a timer and your microphone level. It then reports `Transcribing…`, in Prompt input also `Polishing prompt…`, and `Inserted` as soon as the text is in place. With **Reduce Motion** turned on in macOS it stops rotating and pulsing.

You can start the next recording while `Inserted` is still visible. If the clipboard is still being restored, the new recording starts right after that, so wait for the overlay to show it. While an error is shown, up to four seconds, the shortcuts do nothing.

Recordings shorter than 0.35 seconds or quieter than −42 dB are treated as silence and are not sent.

## Input modes

**Dictation** transcribes literally. **Dictation cleanup** in Settings, off by default, also allows natural punctuation and capital letters.

**Prompt input** sends the transcription to a language model, which fixes recognition mistakes and grammar and keeps your intent, constraints, technical terms and languages. It rewrites the prompt and does not answer it. This is a second paid request and takes a moment longer. If it fails, the original text is inserted and the overlay says `Original text inserted`. History keeps both versions.

The default mode is set in the menu or in Settings and applies to the next recording.

## Languages

**Auto-detect** suits Russian, English and mixed speech that switches language inside a sentence. **Russian** and **English** in Settings are hints for the model and do not force the result.

## Settings

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/settings-dark.webp">
  <img src="images/settings-light.webp" width="480" alt="Settings with shortcuts, input mode, behavior and language">
</picture>

A shortcut can be a function key, a key with a modifier such as <kbd>⌥</kbd><kbd>Space</kbd>, or at least two modifiers. Enter and Escape are reserved. The two shortcuts must differ.

**Test connection** checks the API key and saves it only if it works, so a typo cannot replace a good key. **Save** stores it without a check.

**Pause background media while listening** appears only on macOS 15.3 and earlier. It pauses the active player and resumes it afterwards, and never starts something that was already paused.

## How text is inserted

The text goes to the app that was in front when you started recording. The app brings it back to the front first.

| App | Method |
| --- | --- |
| Most native apps | Written through Accessibility. If the field refuses, <kbd>⌘</kbd><kbd>V</kbd>. |
| Browsers | <kbd>⌘</kbd><kbd>V</kbd>, because web editors may not notice an Accessibility write |
| Terminals, JetBrains IDEs, Android Studio | <kbd>⌘</kbd><kbd>V</kbd> sent directly to the process |

The clipboard is restored 0.35 seconds after a paste, or 0.7 seconds in browsers and terminals. Pressing <kbd>⌘</kbd><kbd>V</kbd> yourself in that moment pastes the dictation again. If you copy something in that moment, your copy stays.

If insertion fails, the text is still in Transcription History.

## History

You can search, edit, copy and delete entries. An edit is kept only after **Save Changes**. The file is `~/Library/Application Support/Alpha Voice Input/transcriptions.json`: text, time, app name and identifier, duration and detected languages. It is not encrypted by the app and has no size limit. If the file is damaged, the app sets it aside, starts a new one and says so in the history window. **Clear All…** removes such copies too.

## Usage Insights

Success rate, active days, recording length, waiting time, hands-free share, destination apps, failure reasons and an estimate of the typing time saved. All of it is calculated from `usage-analytics.json` in the same folder, which contains no dictated text. You can turn collection off, delete the data, export it as JSON or copy a summary.

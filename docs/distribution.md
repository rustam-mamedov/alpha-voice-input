# Signing and distribution

## What you get

Release builds are universal (Apple silicon and Intel) and **signed ad hoc**. There is no Apple Developer ID behind them and they are not notarized. In practice:

- macOS cannot tell you who made the app, and Apple has not scanned it.
- Gatekeeper blocks a downloaded copy until you allow it.
- The hardened runtime is off, so the app has less protection against code injected by other programs on your Mac.

If that is not acceptable for an app with Accessibility access, build it yourself with `./scripts/build.sh`. A local build is not quarantined.

## Opening a downloaded copy

1. Check the download. This proves that the file is intact, not who made it.

   ```bash
   cd ~/Downloads
   shasum -a 256 -c Alpha-Voice-Input-*-macOS.zip.sha256
   ```

2. Unpack it, move **Alpha Voice Input.app** to `/Applications` and open it. macOS refuses.
3. Go to **System Settings › Privacy & Security**, find the message about Alpha Voice Input and choose **Open Anyway**. On macOS 14 you can instead Control-click the app and choose **Open**.

## Why permissions survive an update

macOS ties permissions such as Accessibility to an app's *designated requirement*. For an ad-hoc signature this is normally the hash of the binary, so every update would lose all permissions. `scripts/build.sh` sets the requirement to the bundle identifier instead.

The price: **any program that signs itself with the same identifier looks like this app to macOS** and can use the permissions you granted to it. Software must already be running on your Mac to exploit that, but it is weaker than a real signature. A Developer ID certificate would close this gap, and it is the right fix if the app gets a wider audience.

## Identity

The Release bundle identifier and Keychain service are `com.local.OpenAIVoiceInput`, from the app's first name. Changing them would cost existing users their settings, API key and permissions, so the identifier stays until there is a migration. History is in `Alpha Voice Input` under Application Support.

| Build | Bundle identifier | Application Support folder |
| --- | --- | --- |
| Release | `com.local.OpenAIVoiceInput` | `Alpha Voice Input` |
| Debug and tests | `com.local.OpenAIVoiceInput.debug` | `Alpha Voice Input Debug` |
| `scripts/package-fresh-install.sh` | `com.local.AlphaVoiceInput.FreshInstall` | `Alpha Voice Input Fresh Install` |

The last one is for trying the first launch next to an installed copy.

## Removing the app

Delete the app, the `Alpha Voice Input` folder in `~/Library/Application Support` and the Keychain item `com.local.OpenAIVoiceInput`. Settings go away with `defaults delete com.local.OpenAIVoiceInput`.

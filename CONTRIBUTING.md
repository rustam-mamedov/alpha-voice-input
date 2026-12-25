# Contributing

Issues and small pull requests are welcome. For a larger change, please open an issue first.

## Setup

You need Xcode 26. [XcodeGen](https://github.com/yonaskolb/XcodeGen) is needed only when you edit `project.yml` or add, move or remove files:

```bash
brew install xcodegen
xcodegen generate
```

Commit the regenerated project together with the change.

## Before you open a pull request

```bash
./scripts/lint.sh     # add --fix to reformat
./scripts/test.sh
```

- Changes to recording, shortcuts, permissions or text insertion need a regression test. Then try them by hand: tests cannot cover how other apps react.
- Debug builds are signed ad hoc and have their own identity. macOS asks for their permissions separately, and asks again after a rebuild.
- If you change a view, run `./scripts/screenshots.sh` and commit the new pictures. It needs `brew install ffmpeg webp`.

## Privacy rules

- Never commit API keys, certificates, recordings or files from Application Support.
- Analytics stay on the Mac and never contain dictated text, audio, clipboard contents or file names.
- Do not log dictated text or API response bodies.

## Releasing

1. Update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`, regenerate the project and move the notes in `CHANGELOG.md` under the new version.
2. Merge to `main` and push a matching tag such as `v1.5.0`.
3. The Release workflow checks the tag, runs the tests and publishes the ZIP with its checksum.

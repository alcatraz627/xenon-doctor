# Xenon Doctor agent guide

Reader: an agent about to change this repo. The folder is `controlelr`; the app
and the GitHub repo are `xenon-doctor`.

Xenon Doctor keeps two Stratos Xenon gamepads working with Steam and four games
on the gaming Mac. It runs there, not on this machine, and reaches it through
its own self-update from GitHub releases.

## Layout

| Part | Code | Job |
|---|---|---|
| Chain | `Sources/XenonDoctor/` (probes, classifier) | Reads Bluetooth, the pad, Steam and each game's input path |
| Repairs | `Sources/XenonDoctor/Repairs/` | One fix per yellow row; every fix re-reads the whole chain |
| UI | `Sources/XenonDoctor/UI/` | Status menu, the four-tab window, app menu |
| Update | `Sources/XenonDoctor/Updater.swift` | Downloads the latest release zip and swaps the app in place |
| Pads | `Resources/pads.json` | The two pads by pencil mark and Bluetooth address |

## Build, run, test

```bash
./build.sh                                  # XenonDoctor.app, ad-hoc signed
.build/release/XenonDoctor --self-test      # parser, pad lookup, classifier
.build/release/XenonDoctor --status         # every row as text
./release.sh                                # the zip for a GitHub release
```

Launching the app on this Mac is not a neutral check: at launch `Pin.heal()`
removes a LaunchAgent and the `SDL_GAMECONTROLLER_IGNORE_DEVICES` launchd
setting (`Sources/XenonDoctor/Steam/Pin.swift`), and the Undertale key mapper
starts. Test with `--self-test` and `--status`
here, and check the UI on the gaming Mac.

## Before calling a change done

1. `--self-test` passes.
2. A UI change is checked on the gaming Mac after the update installs.

## Release

Bump `CFBundleShortVersionString` in `Resources/Info.plist`, add the
`CHANGELOG.md` entry, `./release.sh`, then the GitHub release with the zip
attached. The app's update row finds it from there. `docs/process.md` has the
full steps.

## Constraints

- Built for one household and one pad model, on purpose.
- Steam Input stays off for these games: letting Steam handle the pads caused
  the keyboard mapping and the freeze.
- The app follows the shared Mac app standard:
  `~/.claude/features/macos-menubar-widget.md` §15, except that it keeps
  `LSUIElement`.

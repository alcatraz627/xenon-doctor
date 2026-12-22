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
| UI | `Sources/XenonDoctor/UI/` | The panel and hover card (`Panel.swift`), Settings (`SettingsWindow.swift`, `Prefs.swift`), the four-tab window, app menu, `--snapshot` |
| Update | `Sources/XenonDoctor/Updater.swift` | Downloads the latest release zip and swaps the app in place |
| Pads | `Resources/pads.json` | The two pads by pencil mark and Bluetooth address |

## Build, run, test

```bash
./build.sh                                  # XenonDoctor.app, ad-hoc signed
.build/release/XenonDoctor --self-test      # parser, pad lookup, classifier
.build/release/XenonDoctor --status         # every row as text
XenonDoctor.app/Contents/MacOS/XenonDoctor --snapshot DIR   # every surface as PNGs
tests/run.sh                                # self-test, snapshots, live launch
./release.sh                                # the zip for a GitHub release
```

A plain launch is not a neutral check on a Mac that is not the gaming Mac: at
launch `Pin.heal()` removes a LaunchAgent and the
`SDL_GAMECONTROLLER_IGNORE_DEVICES` launchd setting
(`Sources/XenonDoctor/Steam/Pin.swift`), and the Undertale key mapper starts.
Launch with `--no-repairs` to skip both; `tests/run.sh` does.

## Before calling a change done

1. `tests/run.sh` passes.
2. Read the PNGs `--snapshot` wrote, light and dark, for the surface you changed.
3. Open the changed surface on the real screen (`--no-repairs --panel`, `--settings`, `--window`):
   translucency only shows there.
4. A change to pad or game handling is also checked on the gaming Mac after the update installs.

## Release

Bump `VERSION`, add the `CHANGELOG.md` entry, `./release.sh`, then the GitHub
release with the zip attached. A stable release must not be a pre-release,
because stable copies read `releases/latest`. `docs/process.md` has the full
steps.

## Constraints

- Built for one household and one pad model, on purpose.
- Steam Input stays off for these games: letting Steam handle the pads caused
  the keyboard mapping and the freeze.
- The app follows the shared Mac app standard:
  `~/.claude/features/mac-apps/`, except that it keeps
  `LSUIElement`.
- The app menu, Dock presence and translucent backdrop come from ClaudeMacKit,
  a copy in `Vendor/ClaudeMacKit/` that SwiftPM builds as its own target. Never
  edit it: change the kit (`~/Code/Claude/claude-mac-kit`) and run its
  `scripts/kit-sync.sh`.
- The flair stays: the 3D controller in the tester, the controller map, the button
  shapes floating behind the app's name in Settings, and the
  breathing "Choppa da Wood" row while a game runs. The standard is a floor, not a
  ceiling; never trade these away for uniformity.

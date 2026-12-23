# Xenon Doctor agent guide

Reader: an agent about to change this repo. The folder is `controlelr`; the app
and the GitHub repo are `xenon-doctor`.

Xenon Doctor keeps two Stratos Xenon gamepads working with Steam and three games
on the gaming Mac. It runs there, not on this machine, and reaches it through
its own self-update from GitHub releases.

## Layout

| Part | Code | Job |
|---|---|---|
| Chain | `Sources/XenonDoctor/` (probes, classifier) | Reads Bluetooth, the pad, Steam and each game's input path |
| Repairs | `Sources/XenonDoctor/Repairs/` | One fix per yellow row; every fix re-reads the whole chain |
| Flags | `Sources/XenonDoctor/Flags.swift` | Every flag and how many words follow it. One that is not here is refused, so add a new one here first |
| UI | `Sources/XenonDoctor/UI/` | The panel and hover card (`Panel.swift`), the Status tab's chain (`StatusPane.swift`), the pad's outline for both drawings (`PadShape.swift`), shared motion, battery and buttons (`Flair.swift`), the one window (`DoctorWindow.swift`: six tabs, Settings and About among them), the Settings pages (`SettingsPages.swift`, `PadsSection.swift`, `Prefs.swift`), app menu, `--snapshot`, `--measure` |
| Widget | `Widget/`, `Model/PadState.swift`, `UI/DesktopWidget.swift`, `Vendor/ClaudeMacWidget` | The desktop widget. The app writes what it shows; its button only asks for another check. Built in release only, signed before the app and never with `--deep` |
| Update | `Sources/XenonDoctor/Updater.swift` | Downloads the latest release zip and swaps the app in place |
| Pads | `Resources/pads.json` | The two pads by pencil mark and Bluetooth address |

## Build, run, test

```bash
./build.sh                                  # XenonDoctor.app, ad-hoc signed
.build/release/XenonDoctor --self-test      # parser, pad lookup, classifier
.build/release/XenonDoctor --status         # every row as text
XenonDoctor.app/Contents/MacOS/XenonDoctor --snapshot DIR   # every surface as PNGs
XenonDoctor.app/Contents/MacOS/XenonDoctor --measure tester 30 --pad   # what a surface costs
tests/run.sh                                # self-test, snapshots, live launch
python3 ~/.claude/scripts/suites/suites.py changed   # core, and what your files call for; `breaks` tests the tests (tests/suites.json)
./release.sh                                # the zip for a GitHub release
```

A plain launch is not a neutral check on a Mac that is not the gaming Mac: at
launch `Pin.heal()` removes a LaunchAgent and the
`SDL_GAMECONTROLLER_IGNORE_DEVICES` launchd setting
(`Sources/XenonDoctor/Steam/Pin.swift`), and the Undertale key mapper starts. The Stardew
row clears the same setting on every read, `--status` included.
Launch with `--no-repairs` to skip all of it; `tests/run.sh` does, and `--measure` never repairs.

## Before calling a change done

1. `tests/run.sh` passes.
2. Read the PNGs `--snapshot` wrote, light and dark, for the surface you changed.
3. Open the changed surface on the real screen (`--no-repairs` with `--panel`, `--settings` or `--window`):
   translucency only shows there.
4. A change to pad or game handling is also checked on the gaming Mac after the update installs.

## What it costs

Percent of one core, 2026-12-23, a busy M5 Max (load 50 to 105), old and new side by side.
A change that raises a figure needs a reason in its commit.

| State | 0.6.0 | After the chain and pad rework |
|---|---|---|
| Nothing open, 300 s | 0.150%, 22 MB | 0.046%, 19 MB |
| Status tab | 2.2%, 24 MB | 0.35%, 27 MB |
| Tester, no pad | 8.5%, 167 MB | 0.36%, 58 MB |
| Tester, a pad always moving | 9.5%, 228 MB | 8.4%, 223 MB |
| Map, no pad | 1.6%, 20 MB | 0.34%, 20 MB |
| Panel | 1.6%, 27 MB | 0.39%, 27 MB |

UNCONFIRMED: the finished build has not been measured. The new Status and moving-pad figures
come from a trial copy with the same savings. The others were taken just before the last
change to the tester (no shadow map, the model kept when the window closes).

`--measure` shows a window that is all but invisible and takes no click or key. Run it
only from a bundle `build.sh` finished: macOS takes an unsigned copy for a new app and
asks the owner about Bluetooth. `--measure --pad` and `--snapshot` use two made-up pads, so
a picture holds no real address or note.

## Release

Bump `VERSION`, add the `CHANGELOG.md` entry, `./release.sh`, then the GitHub
release with the zip attached. A stable release must not be a pre-release,
because stable copies read `releases/latest`. `docs/process.md` has the full
steps.

## Constraints

- No repair drops another Bluetooth device unasked: `ReconnectPad` restarts the radio only when nothing else is on it.
- A read that got no answer is `unread`: grey, never fine, and nothing past it is lit.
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
- The flair stays: the 3D controller in the tester, the controller map, the chain on the
  Status tab and in the panel, the mascot at the end of the guide, the button
  shapes floating behind the app's name in the banner, and the
  breathing "Choppa da Wood" row while a game runs. The standard is a floor, not a
  ceiling; never trade these away for uniformity.

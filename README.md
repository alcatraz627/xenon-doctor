<p align="center">
  <img src=".github/readme/banner.svg" alt="xenon-doctor banner: Status window, chain and guide" width="100%">
</p>

<h1 align="center"><img src=".github/readme/favicon.svg" alt="" width="32" height="32"> Xenon Doctor</h1>

<p align="center">
  A macOS menu bar app that keeps two Cosmic Byte Stratos Xenon gamepads working with Steam, Stardew Valley, Factorio and Undertale, and repairs a broken link with one click.
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2014%2B-black">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-5-F05138">
  <img alt="Version" src="https://img.shields.io/badge/version-0.7.0-blue">
  <img alt="Build" src="https://img.shields.io/badge/build-Command%20Line%20Tools%2C%20no%20Xcode-lightgrey">
</p>

---

<details>
<summary>Riddle answer</summary>

Each game row probes the path that game reads the pad through, so green means the game can see the pad, not just macOS.

</details>

## About

Two Stratos Xenon pads, two MacBooks, one game. The pads worked some evenings and not others. A pad would blink and drop, or Steam would show it connected while the game saw a keyboard, and every bad evening ended in restarting Bluetooth, Steam, the game, or the Mac. One evening it ended with the power button.

Xenon Doctor watches the links a play session depends on: the Bluetooth radio, the pad, Steam, and one row per game. Each game row probes the path that game reads the pad through (Stardew through SDL, Factorio through Apple's GameController layer, Undertale through key presses Xenon Doctor makes for it), so a green row means the game can see the pad, not just that macOS can. Each row in its panel is green, yellow with one button, or red with one sentence saying what to press, and every button reads the whole chain again before any row goes green. Its window opens on the same links drawn as one cable, with their full text and buttons, and has a button tester that draws the pad and ticks off each control, a map of what each control does in each game, the guide for this exact pad model, and its settings. A desktop widget shows each pad and its battery. It writes the Steam settings that keep Steam Input out of the games, because letting Steam handle these pads is what produced the keyboard mapping and the freeze, reads the pad's battery from the pad's own report, and updates itself from this repository's releases.

It is built for one household and one pad model, on purpose. The pads are identified by pencil mark and Bluetooth address in a small registry file, so a third pad of the same model is one line, and nothing in it is generic.

## Quick Start

Install from the zip on the Mac that will play:

1. Unzip `XenonDoctor-<version>.zip` and drag `XenonDoctor.app` into Applications.
2. Right-click the app, choose Open, then Open again. This is needed once because the app is signed ad hoc, not notarized.
3. Click the controller icon in the menu bar to open the panel. Click any yellow row's button. Follow any red row's sentence. Hover the icon for a one-line summary.

Build it yourself, with Command Line Tools only:

```bash
git clone https://github.com/alcatraz627/xenon-doctor.git
cd xenon-doctor
./build.sh                                  # XenonDoctor.app, ad-hoc signed
.build/release/XenonDoctor --self-test      # exit 0 means the parser, pad lookup, and classifier pass
./release.sh                                # the zip to carry to the other Mac
```

Command modes, useful from a terminal when the panel is not enough:

```bash
XenonDoctor --status          # every row as text
XenonDoctor --repair K        # one repair, then the whole chain again (--help lists the kinds)
XenonDoctor --check-update    # compare this build with the latest GitHub release
XenonDoctor --update          # install the latest release over this app and exit
XenonDoctor --snapshot DIR    # draw every surface to PNGs, light and dark, touching nothing else
XenonDoctor --measure SURFACE SECONDS [--pad]   # what one surface costs: processor, wake-ups, memory
```

Before calling a change done, run `tests/run.sh`: the self-test, the snapshots, and a live launch that leaves launchd and Steam alone.

Later installs never need the right-click step: the panel's update row downloads the new zip, swaps the app in place, and relaunches it.

## Documentation

| Document | Description |
| --- | --- |
| [How it works](docs/how-it-works.md) | the chain and the three input paths, why Steam Input is kept off, the Undertale key mapper, what each repair does, source layout |
| [Process](docs/process.md) | build and ship, how the diagnosis was done, the clean test before a second Mac, how to resume |
| [Logging](docs/logging.md) | which Steam and Bluetooth logs hold the truth and the lines that matter |
| [Pad registry](docs/pads-registry.md) | the JSON file that names the pads, and how to add a third one without a rebuild |
| [Build plan](.claude/output/20260905-1715-xenon-doctor-change/plan.md) | evidence, parity ledger, directives with checks |
| [The pin](.claude/output/20260905-1715-xenon-doctor-change/pin.md) | the four Steam keys and the one environment variable, how each was found |
| [Game runs](.claude/output/20260905-1715-xenon-doctor-change/A1-matrix.md) | every adverse case tried, with the verdict |
| [The freeze](.claude/output/20260905-1715-xenon-doctor-change/crash-20260905-1721.md) | the 17:21 display freeze, minute by minute |
| [Clean test](.claude/output/20260905-1715-xenon-doctor-change/clean-test.md) | the dress rehearsal protocol run before the second Mac |

## The two things to remember

Pad blinks, connects, then drops: hold Share and PS together until the light bar blinks fast, then let go.

Never use Steam's Stop button on a game. Quit the game from its own menu.

## Contributing

This is a household tool. Issues and pull requests are welcome if you have the same pads and the same problem.

## License

No license file yet. Ask before reusing.

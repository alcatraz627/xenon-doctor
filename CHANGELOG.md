# Changelog

Newest first. The version lives in `VERSION`, and each release is on GitHub
with its zip, which the app's update row installs.

## 0.9.2 (2026-12-25)

### Changed
- A desktop widget says whose it is: the app's icon in its top right corner, the app's colour behind it, and its
  name in the last line.
- The small widget shows the whole of what is wrong, on two lines.

## 0.9.1 (2026-12-24)

### Fixed
- A pad that is on but not recognised yet no longer offers Reconnect, which did nothing for it. The row
  says what does: turn the pad off, then press PS.

## 0.9.0 (2026-12-24)

### Added
- Add and remove a controller in Settings, General. One the Mac has paired is offered by name;
  give it a mark. Each pad shows its charge there.
- The guide opens on what goes wrong: won't connect, connects then drops, wrong pad, game
  ignores the pad. A button goes to each remedy.
- With no pad on, the tester has the button that mends it. With two on, pick which to test.
- Words under the panel's icons. Map opens on the game you are playing.

### Changed
- Under the app's name is the next step, such as "press PS on SQUARE", in place of "one click to fix".
- What only you can finish, such as pairing a pad, is red. Yellow is what a button fixes, or a
  game to set up before you play it.
- The Factorio map stays put while its list scrolls. The map and the guide follow the text size.
- Shortcuts are written ⌘O and ⌃Tab, and each is one key to press in Settings, Keyboard.
  A digit from 1 to 6 always picks a tab.

### Fixed
- Reconnect no longer takes your mouse, keyboard or headphones off Bluetooth. If anything else is
  connected, Restart Bluetooth is a button of its own that says what it drops.
- A check that got no answer is grey and says when it was last read. It used to stay green.
- The tester calls a stick adrift only after you let go of it, and a trigger short only after
  three pulls. Another pad starts with nothing ticked.
- The tester says whether Steam Input is off from the last check, and how the game you are playing
  gets the pad.
- Green on a game means the pad reaches it. Idle games are grey.
- "Up to date" only after GitHub has answered. A change of channel checks again at once.
- Faint words are readable, unassigned controls on the map too.
- A flag the app does not know prints the list and starts nothing.

## 0.8.1 (2026-12-23)

### Fixed
- With two pads on, the widget shows each its own charge.
- A pad the Mac has not recognised yet shows as on, and one that has gone goes off at once.
- A copy started from the build folder and the installed app no longer run side by side.
- A change to a Steam or Factorio file that is a link is seen on the next read.
- A press on the menu bar icon just after a press elsewhere opens the panel.

## 0.8.0 (2026-12-23)

### Added
- Search in Settings: ⌘F, then the arrows or Return. The setting found is lit.
- Five text sizes in place of three, also with ⌘+, ⌘− and ⌘0.

### Fixed
- A system command that hangs is given up after 20 seconds, so a row or a repair no longer waits for ever.
- The desktop widget shows its whole message; the end of a long one was cut off.

## 0.7.0 (2026-12-23)

### Added
- A desktop widget, small and medium: each pad with its battery, how the chain is, and a
  button to check again. Right-click the desktop, Edit Widgets, Xenon Doctor.
- The Status tab is one cable from Bluetooth through the pad and Steam to the three games.
  It is lit while a link holds and parts where one is broken, and the fix is right there.
- The controller in the tester is redrawn. Buttons sink, triggers swing as far as you pull
  them, sticks lean. Point at a part and it lifts and says its name; click it and it presses.
- On the map, point at a control, its label or a chord, and everything it belongs to lights up.
- The battery shows as a picture beside its figure, in the window, the panel and the hover card.

### Changed
- One window. Settings and About are tabs beside the other four, with the live banner, the
  theme and the text size on top. Cmd-, opens it there; no second window opens.
- Open or closed, the app costs far less: 0.05% of a core with nothing open (0.15% before),
  0.4% on the Status tab (2.2%), 0.4% in the tester with no pad on (8.5%).

### Fixed
- Holding R2 alone skips text in Undertale. It waited for another button before.
- A click in the app's own window closes the panel too. Before, only a click in another app did.
- The panel opens with no ring round its first button.

## 0.6.0 (2026-12-22)

### Added
- Settings has an About page: what the app costs, what changed in each version, links,
  where its files are, and the update button.
- The header in Settings is live. A light for each pad is green when that pad is
  connected. Behind it float the shapes on a pad's buttons: as many are in colour as the
  battery is full, and they move out of the pointer's way.
- Theme and text size are at the foot of the Settings sidebar, on every page.
- The Appearance page shows the real hover card, which changes as you choose.
- Cmd-1 to Cmd-5 pick a page in Settings.

### Changed
- The text size reaches the Settings window too.

### Fixed
- The hover card on the menu bar icon opens. It never had, in any version.
- Clicking the icon while the panel is open closes it, and no longer opens it again at once.

## 0.5.1 (2026-12-06)

### Fixed
- The Status tab no longer waits 2.5 seconds on every read when no pad is on. That
  wait was for a freshly started app; it now applies only in its first seconds, so a
  read takes about 0.3 seconds.
- The panel's tooltips never showed, because macOS hides tooltips in a menu bar
  panel. A line at the foot of the panel now says what the pointer is over, and when
  the rows were read the rest of the time.

### Changed
- The first read fills the rows in as each one answers. Rows still out show a grey
  bar, the footer names what it is waiting on, and no state word shows until every
  row is in.
- A fix in progress shows a spinner and "Working" beside its button; restarting
  Steam says it can take 40 seconds.
- The row icons, the Updates page and the Keyboard page have tooltips.
- `--timings` prints how long each check takes, cold and warm.

## 0.5.0 (2026-12-06)

### Added
- Clicking the controller icon opens a panel that hangs under it, in place of
  the drop-down menu. It shows every row with its fix button, and closes on Esc
  or a click outside.
- Hovering the icon shows a small card with the one thing wrong and what
  clears it.
- A Settings window (Cmd-, or the gear in the panel) with four pages: General,
  Appearance, Updates and Keyboard.
- Appearance can be System, Light or Dark, and the text can be small, medium
  or large.
- Updates can follow the beta channel, which also offers pre-releases. The
  page shows the version, when it last checked, and Check now.
- The panel's shortcuts (Cmd-O, Cmd-T, Cmd-M, Cmd-G) can be changed in
  Settings, which also lists the standard ones.
- `--snapshot DIR` draws every surface for three states in light and dark.
  `tests/run.sh` runs the self-test, the snapshots and a live launch.

### Changed
- The window sits on a translucent backdrop with tabs along the top, and the
  rows are on one card, each with its own icon tinted by its state.
- The footer says how long ago the rows were read; the exact time is in its
  tooltip.
- With no panel or window open, the rows are read once a minute instead of
  every five seconds. A pad arriving or leaving still updates the icon at once.
- A second launch shows the running copy's window and exits.
- `--no-repairs` opens the app without its launch-time fixes, for a Mac that
  is not the gaming Mac.

## 0.4.0 (2026-12-03)

### Added
- A standard menu bar while the window is open: Cmd-Q quits, Cmd-H hides,
  Cmd-M minimizes, and copy and paste work in text fields. Cmd-W and Cmd-1 to
  Cmd-4 work as before.
- "Show in Dock and app switcher" in the menu, a check mark that keeps the app
  out of both while its windows are open.
- The app joins the Dock and the app switchers while its window is open, and
  opening the app again shows the window.
- `AGENTS.md`, the setup guide, and an MIT `LICENSE`.

## 0.3.7 (2026-10-02)
- The menu bar speaks only for the game in play.
- No more scanning for wireless controllers.

## 0.3.6 (2026-09-24)
- Factorio touchpad and L3, and a chord grid on the controller map.
- The controller map scrolls and never resizes the window.

## 0.3.3 to 0.3.5 (2026-09-20 to 2026-09-24)
See the GitHub releases for each.

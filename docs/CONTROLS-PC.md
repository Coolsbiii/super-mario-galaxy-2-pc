# Controls on PC (keyboard, mouse and pads)

This is the short version for playing Super Mario Galaxy 2 on a PC. The complete reference, from which this
page's tables come, is [controls.md](controls.md): every binding, the rebinding rules, the pad layouts, the
Switch 2 controllers over Bluetooth and USB, gyro calibration and the scripted-input format.

## Keyboard and mouse

Keys and mouse buttons count only while the game window is in front. The mouse is captured while the window is
focused; `Esc` releases it.

| Switch input | Key or mouse | In Galaxy |
|---|---|---|
| Left stick | `W` `A` `S` `D` | move Mario |
| Right stick | mouse (camera); arrow keys are a second source | camera, star pointer |
| `A` | `E` | jump, talk, confirm |
| `B` | `Left Shift` | run back, cancel |
| `Y` | left mouse button | spin attack |
| `X` | `Space` | crouch, ground pound |
| `ZL` | right mouse button, `Z` | pointer / aim, held |
| `ZR` | `F`, `X` | ground pound, spin drill |
| `L` | `Q` | pointer-centred camera |
| `R` | `R` | show the star pointer and recentre it |
| `+` | `Tab` | pause menu |
| `-` | `M` | map |
| D-pad left, up, right, down | `1` `2` `3` `4` | menus, file select |

**The spin needs `Y` held.** A tap of four frames does nothing: hold the left mouse button (or the pad's west face
button) for about 20 frames (a third of a second) to spin, longer for the long spin.

**The pointer.** Holding `R` shows the Wii star pointer. With no controller gyro, the mouse moves it: while the
cursor is captured, each mouse count turns the virtual controller, about 1000 counts across the screen at
`mouse_sens = 1`. Holding `R` recentres it. A controller with a gyro takes over from the mouse. Release the button
and the pointer hides again.

## Pads

`pad_layout = auto` (the default) sends the face buttons where a Switch pad has them: south `A`, east `B`, west `X`,
north `Y`. That is an Xbox pad's `A B X Y` and a PlayStation pad's cross, circle, square, triangle in the same
positions; a Switch Pro Controller or Joy-Con keeps its own letters. Set `pad_layout = nintendo` or `xbox` to force
one. Switch 2 controllers (Pro Controller 2, Joy-Con 2) work over Bluetooth with `switch2 = 1` and over USB through
libusb (Interface 1 on WinUSB, Zadig once per controller); both are described in [controls.md](controls.md).

A pad without a gyro uses the mouse for the pointer above, exactly as the keyboard does.

## Settings

`galaxy.ini` sits next to `galaxy.exe` (`<install folder>\galaxy.ini`); `galaxy.ini.example` in this repository
lists every key with its default. `F1` (or `Esc`) opens the settings menu: the Controls tabs hold the keyboard and
pad bindings, the controller device, gyro calibration, and the pointer and dead zone rows; the changes are written
to `galaxy.ini`. `F10` cycles the performance overlay. `F11` toggles windowed and full screen.

Every setting also answers to a `GALAXY_` environment variable of the same name, which wins over the file for that
run: `GALAXY_MOUSE_SENS`, `GALAXY_STICK_DEADZONE`, `GALAXY_TRIGGER_THRESHOLD`, `GALAXY_PAD_LAYOUT`, and so on.

The log of the last run is `<install folder>\logs\galaxy.log`; the runs before it are `galaxy.1.log` to
`galaxy.4.log`. `F1` > Advanced > Save bug report writes `reports\galaxy-report-<date>-<time>.zip` beside the game.

## Scripted runs (what CI uses)

`GALAXY_INPUT_SCRIPT=<file>` replays presses with the game's own scheduler (`docs/controls.md`, "Scripted input"):
`<frame> Y 20` holds `Y` for 20 frames, `@<ms> A 133` presses `A` at a time on the world clock,
`wait file <name>` holds the lines after it until the game opens that file (a music stream names a screen), and
`MARK <label>` writes a mark into the log. `GALAXY_SHOT_FRAMES` (added by this fork) lists presented frames to
save as `shot-<frame>.png` in `GALAXY_SHOT_DIR`; `scripts/playtest/run_playtest.py` drives a whole run and writes
the report CI gates on.

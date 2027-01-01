# Galaxy Recomp on Olivia's PC (RX 7900 GRE)

This fork of [Galaxy Recomp](https://github.com/Lucas-blip-png/smg2-pc-recomp) (GPL-3.0-or-later, built on DKB Recomp
and TotK Recomp) adds a one-step setup for Windows and the notes from running it on an AMD card. Everything the
upstream README says about the project, its credits and its licences still stands and is unchanged: read it first.

## Five steps

1. Unzip `galaxy2-pc-setup-<version>.zip` anywhere (for example `C:\Games\Galaxy2\`). It holds `Set-Up.bat`,
   `Set-Up.ps1` and these notes, and no game data.
2. Put your own dump where the setup can read it: a folder holding `exefs\` (with `main`, `sdk`, `subsdk2`,
   `main.npdm` of **update 1.3.1**) and `romfs\` (the base RomFS with the update merged), as folders.
3. Run `Set-Up.bat`: a window opens with your dump folder already filled in if it found it (next to the script, in
   Downloads, on the Desktop, in `C:\Games`). Press **Browse…** to pick it, or drag your dump folder onto
   `Set-Up.bat`. Press **Install and play**; the window shows each step, the installer's own progress and a bar that
   fills up. Arguments work too: `Set-Up.bat C:\Games\Galaxy2\dump C:\Games\Galaxy2\game`.
4. Wait about two to five minutes: the script downloads Galaxy Recomp's own installer from the upstream release,
   which lifts and compiles the game from your dump on this PC, then writes the `galaxy.ini` settings for this card
   and a `Play.bat`.
5. Play with `Play.bat` (it starts `galaxy.exe` in the install folder). The next times, only `Play.bat`.

## Controls (keyboard and mouse)

| Switch | Key / mouse | In the game |
|---|---|---|
| Left stick | W A S D | move Mario |
| Right stick | mouse, or arrow keys | camera / star pointer |
| A | E | jump, talk, confirm |
| B | Left Shift | run back, cancel |
| Y | left mouse button | spin attack (hold for about a second for the long spin) |
| X | Space | crouch / ground pound |
| ZL | right mouse button, or Z | pointer / aim (hold) |
| ZR | F, or X | ground pound, spin drill |
| L | Q | look at the pointer |
| R | R | show the star pointer and recentre it (the mouse moves it when no controller gyro is there) |
| Plus | Tab | pause menu |
| Minus | M | map screen |
| D-pad | 1 2 3 4 | menus |

`F1` (or `Esc`) opens the settings menu: Controls tabs hold every binding, the controller device and gyro
calibration. `F10` cycles the performance overlay. `F11` switches windowed and full-screen.

The full table, the pad layouts (Xbox, PlayStation, Switch Pro, Joy-Con, Switch 2 over Bluetooth and USB) and the
scripted-input format are in [docs/controls.md](docs/controls.md).

## Where things live

| What | Where |
|---|---|
| the game | `<install folder>\galaxy.exe` |
| settings | `<install folder>\galaxy.ini` (the setup adds its defaults there, each after a comment) |
| the log | `<install folder>\logs\galaxy.log` (previous runs: `galaxy.1.log` … `galaxy.4.log`) |
| saves | `<install folder>\profile\` |
| this card's notes | [docs/AMD-7900GRE.md](docs/AMD-7900GRE.md) |

## What is confirmed and what is not

See [docs/AMD-7900GRE.md](docs/AMD-7900GRE.md) for what has been run on the AMD card and what has not. In short:
only the first galaxy has been played by the upstream author (on NVIDIA); the rest of the game, AMD cards and
long sessions are unconfirmed.

## Licence and credits

Galaxy Recomp as a whole is GPL-3.0-or-later ([LICENSE](LICENSE)). Files that came from TotK Recomp keep their MIT
terms ([LICENSE-MIT](LICENSE-MIT)); third-party code keeps its own terms ([THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).
The credit to DKB Recomp and TotK Recomp is part of the licence and is untouched here.

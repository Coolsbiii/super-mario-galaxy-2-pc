# RX 7900 GRE notes (AMD, Windows)

This fork exists because Super Mario Galaxy 2's Switch recompilation (Galaxy Recomp) had only ever been run on an
NVIDIA card when it was released: its author's machine is a Ryzen 7 5700X with an RTX 5060 Ti, and the reports from
AMD cards on RecompLauncher (an RX 7900 XT and a Radeon 780M in 0.1.1) describe graphical glitches nobody had
reproduced or explained yet. Olivia's PC is an **RX 7900 GRE, Ryzen 9 7900, 31.2 GB RAM, Windows**.

This file says what was run, on what, and what the numbers were. Anything not measured is marked so.

## What has been measured here

- **CI (Linux, software Vulkan — Mesa lavapipe, no GPU)**: the port builds from the dump and boots headless; see
  `scripts/playtest/` and the `playtest` release of this repository for the shots and `report.txt` of the last run.
  Lavapipe is not a GPU: its frame rate says nothing about her card, and the AMD driver is not exercised at all.
- **On the RX 7900 GRE itself**: not yet run. The steps below are what to do first, and what to send back if
  something looks wrong.

## Settings the setup writes

`Set-Up.ps1` appends these to `<install folder>\galaxy.ini`, each only if the key is not there yet, so edits made in
the F1 menu are kept on a re-run. Every setting is requested by its full name in `galaxy.ini.example`, which also
lists the defaults.

| Key | Value | Why |
|---|---|---|
| `window_mode` | `borderless` | fills the desktop without a mode switch; `F11` still toggles windowed |
| `window_size` | `1920x1080` | the size of the game's own picture; borderless scales it to the desktop |
| `assume_focus` | `1` | the game keeps running while another window has the focus (the default; explicit so it is not lost) |
| `pad_layout` | `auto` | Nintendo layout on a Switch pad, Xbox layout on an Xbox pad, the same positions on a PlayStation pad |
| `mouse_sens` | `1.0` | about 1000 mouse counts across the screen for the star pointer |
| `stick_deadzone` | `8` | 8 % of stick travel (the default); raise it for a stick that drifts |
| `trigger_threshold` | `50` | ZL/ZR fire at half travel (the default); lower it for a trigger that feels late |
| `renhdrum` | `auto` | HD vibration through RenHDrum when its library is there, the normal rumble otherwise |

Nothing AMD-specific had to be turned on or off for the software-Vulkan runs: the graphics path forwards the game's
own Vulkan calls to the driver, and the AMD driver on Windows is expected to take them directly, as the NVIDIA
driver does. Whether it does is what her card will say first.

## If something looks wrong on her card

1. Run `Play.bat` once with the Vulkan validation layer on: put `vk_validation = 1` in `<install folder>\galaxy.ini`
   (it needs the Vulkan runtime's validation layer installed: the Vulkan SDK, or a driver package that ships it),
   play until the fault shows, then quit.
2. Send back `<install folder>\logs\galaxy.log` (the previous runs are `galaxy.1.log` … `galaxy.4.log`) and say what
   happened and when. `F1` > Advanced > Save bug report writes the same log with the settings and the system
   information into `reports\galaxy-report-<date>-<time>.zip`, with the home folder replaced by `~`.
3. `F10` cycles the performance overlay (off, frame rate, full); `F1` > Display turns on the same overlay.

The log never holds saves or screenshots, and no game files belong in an issue.

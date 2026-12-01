# Printer Hub

[![Latest release](https://img.shields.io/github/v/release/dragonemprorx90/printer-hub?label=release)](https://github.com/dragonemprorx90/printer-hub/releases/latest)
[![Build](https://img.shields.io/github/actions/workflow/status/dragonemprorx90/printer-hub/build.yml?label=build)](https://github.com/dragonemprorx90/printer-hub/actions/workflows/build.yml)
![Platforms](https://img.shields.io/badge/app-iPhone%20%C2%B7%20iPad%20%C2%B7%20Mac-informational)
![Bridge](https://img.shields.io/badge/bridge-Docker%20amd64%20%C2%B7%20arm64-informational)

Watch and control your Klipper / Moonraker 3D printers from your phone or Mac, at home and from anywhere. It works with the Creality K1 / K2 Plus (with CFS), the Snapmaker U1, Voron, and anything else running Moonraker.

**[Setup guide](docs/SETUP.md)** · **[Setup guide (PDF)](docs/Printer-Hub-Setup.pdf)** · **[Changelog](CHANGELOG.md)** · **[Download](https://github.com/dragonemprorx90/printer-hub/releases/latest)**

## What's inside

Printer Hub is one app for every printer in the house: watch, control, slice, plan and keep records, at home or away. Everything runs on your own devices; the only cloud piece is an optional relay that forwards sealed frames.

| Area | What you get |
|---|---|
| [Home](#home-and-printers) | Every printer at a glance, "while you were away", Needs you, groups, wall view |
| [Printer page](#printer-page) | Overview, Control, Files, Tools and History tabs for one printer |
| [Live 3D](#live-3d-view) | A 3D twin of the K2 Plus or U1 that moves with the real one and grows the part as it prints |
| [Slicer](#slice-from-your-phone) | OrcaSlicer on your home bridge, a 3D plate editor and a G-code layer viewer |
| [Tools](#tools-and-calculators) | Calculators, materials, G-code reference, model check, quotes, charts |
| [Workshop](#workshop-and-stats) | Stats, maintenance, spare parts, filament inventory, shopping list |
| [Pen plotter](#pen-plotter) | A writing and drawing studio for a Klipper pen plotter |
| [Alerts](#alerts-and-rules) | Push alerts with pictures, failure detection, rules and webhooks |
| [OrcaSlicer](#orcaslicer-mac) | Send from Orca, and a live printer page in Orca's Device tab |
| [Remote access](#from-anywhere-free-and-end-to-end-encrypted) | Home bridge + free Cloudflare relay, end-to-end encrypted |

Supported printers: Creality K1 / K2 Plus (with CFS), Snapmaker U1 (four toolheads, AFC lanes, its own screen), Voron and anything else on Klipper + Moonraker, plus Klipper pen plotters.

### Home and printers
- One card per printer: state, temperatures, progress ring with the finish time, the file's thumbnail and a progress bar.
- **While you were away**: what finished, failed or paused since you last opened the app.
- **Needs you**: one list of what's paused, failed, offline, damp, due for maintenance or running low.
- Printer groups, sort and hide, long-press quick actions, a camera **wall** for a spare tablet, and **All printers** with combined stats and every queue.
- Add a printer by scanning the network, typing its address, or scanning a QR code.

### Printer page
- **Overview**: camera (Creality and U1 WebRTC, MJPEG) or the Live 3D view, temperatures with gauges and a 10-minute chart, the job with time left that learns from your printer, preheat by material, filament system (CFS slots with humidity, U1 lanes and toolheads).
- During a print: pause at a height, skip a failed object, speed and flow, Z baby-steps, pace against the slicer, cost so far, a pinned note, keep the screen on.
- **Control**: move and home, extrude and retract, fans, lights, bed mesh heat map, calibration wizards, macros with favourites and parameters, console with history and a searchable command reference.
- **Files**: folders, thumbnails, tags, grid view, a print queue with finish times, "start later", tidy-up of old files and copies, and what each file cost and how often it printed.
- **History**: pictures of each print, ratings, notes, search and filters, monthly charts, CSV export, Spoolman spools.
- Pre-print checks: nozzle size, temperatures for the material, TPU on the CFS, and a checklist.

### Live 3D view
- A live 3D model of the printer built from its own data, next to (or instead of) the camera: the toolhead follows X and Y, the gantry follows Y, and the bed moves with Z, like the real machine.
- Models of the **Creality K2 Plus** and **Snapmaker U1** in moving parts; a plain plate for other printers, sized from their axis limits.
- The part grows on the bed move by move from the printing file's G-code, the current layer drawn brighter, the next moves drawn faintly. A finished print stays on the bed until the next job.
- The U1 draws the part in the colour of the filament in the active toolhead. Pen plotters draw the picture from the pen-down moves and show "Pen down / Pen up".
- Heat glow on the nozzle and bed, cutaway view into closed printers, orbit, zoom, front / top / three-quarter views, follow-the-nozzle, full screen, keyboard control.
- Readout: position, layer, percent, time left, paused / error. Smooth: it repaints only when something it draws changes and parses G-code off the UI thread.

### Slice from your phone
- Pick an STL, 3MF or STEP model and see it on your printer's plate in 3D. Move, turn, scale, lay flat on a face, flip, mirror, or let Orca auto-orient it.
- Change what matters (layer height, walls, infill, supports, brim, speed, flow, temperatures, a filament per U1 toolhead), slice on your home bridge with OrcaSlicer, check time, filament and layers, and print.
- **G-code layer viewer** and **inspector**: layer by layer, moves by type, speeds, temperatures, retractions, tool changes, macros linked to their reference.
- **Model check**: size, volume, overhangs, will it fit, rough time and weight for several materials.
- Find models on Printables, Creality Cloud, Thingiverse and MakerWorld inside the app.

### Tools and calculators
- Calculators for calibration (rotation distance, flow, pressure advance, temperature towers, shrinkage), filament (spool weight, length left, cost), speed and flow, layers and walls, size and fit, cost and time, electrics, Klipper config, mechanics and units. Recent and kept answers.
- **Materials reference** with temperatures, drying, notes of your own, and **Fix a print problem** with causes and fixes.
- **G-code and Klipper reference** with Marlin equivalents, error explanations, config sections and a glossary.
- **Quote**: what to charge for a print, minimum order, several copies, saved quotes.

### Workshop and stats
- Odometer, records and streaks, a calendar of print days, success rate by material and month, monthly cost, why prints failed, CSV export.
- Maintenance log with ready-made tasks, nozzle wear, spare parts and reminders.
- Filament inventory (with or without Spoolman), metres left, a shopping list with prices, drying guide and log, colour names, price per gram.

### Pen plotter
- A full page for Klipper pen plotters (built for an Elegoo Neptune conversion): write text in single-line fonts, templates, worksheets, mail merge, multi-page jobs, paper and pen presets, a pen library, history and re-plot.
- Live preview of the pen path and an offline preview before anything moves. Nothing is sent to the plotter without you pressing Plot.

### Alerts and rules
- Alerts with the app closed: finished, failed, paused, CFS humidity, low spool, each with a camera picture. Quiet hours, mute a printer, nozzle temperature drift.
- **Failure detection** on your home bridge spots spaghetti on the camera (Obico's open model, runs on your NAS), alerts you and can pause the print.
- Rules on the bridge: run-out, chamber ready, offline, still paused, bed cooled, queue finished, daily and weekly summaries, webhooks, Discord and Home Assistant (MQTT with auto-discovery). Days and hours, templates, a test run and when each rule last ran.

### Everyday extras
- iPhone: quick actions, `printerhub://` links, open G-code from Files, Siri Shortcuts.
- Mac: a menu-bar menu of printers, Dock badge, open at login, keep on top, watch a folder, keyboard shortcuts (press ⌘/ to see them).
- Text size, high contrast, bold text, larger buttons, reduce motion, VoiceOver labels, °F, 12-hour time, grams, side by side on wide screens, and a search for any setting.
- A built-in Help page with guides, tips and the command reference.

### From anywhere: free and end-to-end encrypted
- A small home bridge on your NAS, Raspberry Pi or PC, plus a free Cloudflare relay. No open router ports.
- The app switches between home and away by itself.

### OrcaSlicer (Mac)
- Send prints straight from Orca to any printer.
- A live printer page in Orca's **Device** tab (or the Orca 2.5+ plugin panel): every printer in a sidebar with state, "Finished 04:10" badges and a reconnecting marker; camera, temperatures with small graphs, controls, filaments, queue, history, rules and stats; number keys switch tabs and `[` `]` switch printers; settings check each printer address before saving.
- 3D bed models of the K2 Plus and U1 for Orca's plate.

## Quick start

1. **App**: install `PrinterHub-x.y.z.ipa` with SideStore or LiveContainer on iPhone, or `PrinterHub-x.y.z.dmg` on the Mac, from the [latest release](https://github.com/dragonemprorx90/printer-hub/releases/latest). Tap **+** and pick your printer.
2. **From anywhere (optional)**: deploy the [relay](docs/SETUP.md#2-relay-once), then on your NAS, Pi or Linux PC run:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/dragonemprorx90/printer-hub/main/deploy/install.sh | sh
   ```
   Paste the pairing code it prints into **Edit printer → Remote access code**.

3. **Find models (optional)**: in **Files**, tap the globe to search Printables, Creality Cloud and Thingiverse, or browse MakerWorld. Ready files print straight away, and for models you choose: slice on your home bridge, open in OrcaSlicer (Mac), or send to your Mac's OrcaSlicer (iPhone).

Every option (NAS web UIs, Docker Desktop, without Docker, alerts, OrcaSlicer, slicing from the app, troubleshooting) is in **[docs/SETUP.md](docs/SETUP.md)**.

## How it works

```
                 at home: direct on your Wi-Fi
   ┌────────┐ ─────────────────────────────────────────▶ ┌─────────┐
   │  App   │                                            │ Printer │
   │ iPhone │      ┌──────────────┐     ┌────────────┐   │Moonraker│
   │  Mac   │ ◀──▶ │ Relay        │ ◀──▶│ Home bridge│◀─▶│         │
   └────────┘      │ (Cloudflare) │     │ NAS/Pi/PC  │   └─────────┘
       away        └──────────────┘     └────────────┘
                   only sealed frames    ChaCha20-Poly1305, keys from
                                         your pairing code
```

The relay only forwards sealed frames. It can't read them or send commands. Only devices with your pairing code can talk to the bridge. See [SECURITY.md](SECURITY.md).

## Project layout

| Folder | What |
|---|---|
| `lib/` | The Flutter app (iOS, iPadOS, macOS) |
| `bridge/` | Home bridge (Dart) and its Docker image |
| `deploy/` | Ready-to-run Docker Compose setup and installer for the bridge |
| `slicer/` | Slicer container for the bridge (OrcaSlicer CLI + a small Python API) |
| `detector/` | Failure detector container for the bridge (Obico's ONNX model, CPU) |
| `relay/` | Cloudflare Worker relay |
| `packages/hub_link/` | Pairing codes and encryption shared by the app and the bridge |
| `orca-plugin/` | OrcaSlicer 2.5+ panel (`printer_hub.py`) |
| `docs/` | Setup guide, PDF, UI style spec (`docs/designs/`) |
| `tool/` | Maintenance scripts (changelog, PDF) |

## Build from source

You need Flutter 3.47+.

```bash
flutter test
flutter build macos            # Mac app
flutter build ios --no-codesign
cd bridge && dart compile exe bin/bridge.dart -o printer-hub-bridge
```

Releases are built by [`.github/workflows/build.yml`](.github/workflows/build.yml). Pushing a `v*` tag publishes the app, the bridge binaries and the multi-arch Docker image (`ghcr.io/dragonemprorx90/printer-hub-bridge`). See [CONTRIBUTING.md](CONTRIBUTING.md) for the release checklist.

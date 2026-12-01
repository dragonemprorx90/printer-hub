# Live 3D view and Orca: improvements

Dev only (nothing released). Each item is real, working and checked: `flutter analyze` clean,
`test/printer_twin_test.dart` passing, plus renders of both printers mid-print
(`/Volumes/MatSideBuild/work/twin/cut_*.png`).

## Audit (before adding)
- The K2 head was stored with the wrong nozzle point (a cover corner, 4.5 mm off): fixed in
  `work/twin/export.py` (the K2 nozzle is the head's lowest point); a test now checks nothing
  hangs below the nozzle for both printers.
- The U1's closed body hid the bed and part at the top of its travel while the part's lines
  still drew on top: fixed with the cutaway view (default on).
- A first G-code move that extrudes from the origin counted as part of the first layer: correct
  (it is), the test was wrong and was fixed.

## Live 3D view (`lib/printer_twin.dart`, printer page)
1. Live 3D view of the printer built from its data, not the camera (Camera | Live 3D switch on the printer page).
2. K2 Plus model in four moving groups (frame, bed, gantry, head) from the user's frame and toolhead CAD.
3. Snapmaker U1 model in four moving groups from kitek's U1 model (CC BY-NC, personal use).
4. The toolhead follows the printer's live X and Y.
5. The gantry beam follows the head's Y.
6. The bed rises and falls with the live Z (bed top = nozzle height minus Z), like the real printers.
7. The job's part is drawn on the bed from the printing file's G-code.
8. The part grows move by move with the file progress, never above the current Z.
9. The layer printing now is drawn brighter than the layers below.
10. Big jobs are thinned to at most 40,000 drawn moves so the view stays smooth.
11. The G-code is parsed off the UI thread (isolate) and only once per job.
12. Files over 60 MB, or jobs while away from home (relay), skip the part and say why.
13. A plain plate and nozzle for printers without a model (plotter, others), sized from their axis limits.
14. Each part has its own colour: frame grey, gantry steel, head accent, bed dark.
15. The head glows from the accent colour to orange as the nozzle heats.
16. The bed glows towards red as it heats.
17. Flat shading with a light over your shoulder, sorted back to front (same renderer style as the slicer).
18. Drag to orbit, pinch or scroll to zoom.
19. Three-quarter view button (also the reset).
20. Front view button.
21. Top view button.
22. Follow-the-nozzle mode keeps the nozzle in the middle and zooms in.
23. Full-screen button opens the view on its own page.
24. Cutaway (default on): the frame's near half is left out so you see into closed printers from any angle; one button turns it off.
25. A drop line and dot under the nozzle show where it is over the bed.
26. Live position readout: X, Y, Z.
27. Layer readout while printing (current / total).
28. Percent done readout while printing.
29. "Loading the part…" while the G-code is fetched; a clear note when it can't be drawn.
30. Offline cover: says the printer is offline and the view shows the last known position.
31. Screen-reader label describing the state, progress and nozzle position.
32. Each printer remembers whether you last chose Camera or Live 3D.
33. The camera keeps running when you switch back (built outside the status stream as before).
34. Out-of-range positions are clamped to the bed so a bad reading can't throw the view off.
35. Models load once per printer type and are cached.
36. App assets are small (1.2 MB K2, 1.8 MB U1) after grid clustering of the many loose CAD parts.
37. The part is shaded by height: lower layers slightly darker, so its shape reads in 3D.
38. Double-tap the view to reset it to the three-quarter view.
39. Keyboard: arrow keys orbit, + and − zoom, R resets (when the view has focus).

40. Pen plotter: the live view draws the picture from the pen-down moves (PEN_DOWN … PEN_UP) as it plots; travel moves are left out.
41. The next moves after the nozzle are drawn faintly, so you can see where it is heading on the layer.
42. A finished print keeps the whole part on the bed (and says "Finished") until the next job starts.
43. The drawn part is rebuilt only when the job, Z or progress changes, not on every temperature update.
44. On narrow phones the view buttons shrink to fit instead of overflowing.
45. The position readout stays on one line and trims with "…" when the view is narrow.
45a. Opening the view after a print has finished still loads and shows that job's part.
45b. Smoothness: the 3D view repaints only when something it draws changes (position, heat, part, camera), so a menu opening or a clock ticking no longer re-sorts the whole printer.
45c. Smoothness: status updates that don't change the view (fans, sensors) no longer rebuild it.
45d. Smoothness: the 3D view, the camera and the 1-second temperature chart each paint on their own layer, so one ticking doesn't repaint the whole printer page.
45e. The next-moves trail is cached per progress step instead of recomputed on every rebuild.
45f. The readout shows the time left while printing ("12 min left", "1 h 05 left").
45g. The readout says "Paused" while paused and "Error: …" with the printer's message on an error.
45h. On the U1 the part is drawn in the colour of the filament in the active toolhead (changes on tool change); near-black filament is lifted so it shows on the dark bed.
45i. Pen plotter: the readout says "Pen down" or "Pen up" from Z against the saved pen-down height.

## Orca plugin and Device-tab page (`orca-plugin/printer_hub.py`)
46. A printer that misses replies shows "Reconnecting…" in the sidebar instead of silently showing old numbers.
47. No polling while the page is hidden (another Orca tab), so the printers aren't asked for nothing.
48. It refreshes at once when the page is shown again.
49. Number keys 1–7 switch tabs.
50. [ and ] step through the printers.
51. Keys are ignored while you type in a field, so editing Settings is never interrupted.
52. The sidebar says "Finished 04:10" in green when a print ends while the page is open, until you pick that printer.
53. Settings checks every row before saving: half-filled rows, bad addresses or ports, and the same address listed twice are named and outlined in red (they used to be dropped silently).
54. Nozzle, bed and chamber tiles show a small graph of the last few minutes (while the page is open).
55. Checked in the browser: a print ending while the page is open turns the sidebar line green with "Finished <time>".
45j. Real colours: the U1 has white covers, black trim, its four coloured spools, a glass door you see the part through and orange toolhead marks; the K2 Plus has a dark frame, black panels and grey parts (colours per part in meta.json, from the CAD part names).
45k. Fixed the broken look: thin covers no longer show their inside faces (back faces of solid parts are skipped) and the U1's inner frame no longer sorts over the closed covers; covers aren't decimated into holes.
45l. "See through the covers" (was cutaway) fades the covers instead of slicing triangles off, so nothing looks torn; the closed printer is the default.
45m. Brighter lighting so colours read as colours, not greys.

## Printer parts (`lib/printer_parts.dart`, Edit printer → Printer parts)
56. Set up a printer's extra temperatures, heaters and fans in the app, no code changes: every one Klipper reports is listed with its live value.
57. Rename any of them (tap), or remove one from the printer page (switch); removed ones can be switched back.
58. Pick the chamber heater and chamber temperature from the printer's own heaters and sensors, or None, or Automatic (the app's guess).
59. Add a Klipper object by name when the printer has one the app doesn't pick up; added ones can be deleted again.
60. Reset puts everything back to the app's defaults. Saved per printer on this device; nothing is sent to the printer.

## Live 3D: approved models and depth-tested drawing (2026-12-01)
45n. New K2 Plus and U1 models, approved by the user: the U1 from kitek's original parts with the user's Bullet Bill door knob, true blacks and a dark smoked door; the K2 Plus from the user's K2_BODY model, silver frame, black walls, smoked door and lid, and the real toolhead.
45o. Drawn with a depth buffer (lib/twin_raster.dart, in a background isolate): parts lying flush on each other can't break through each other any more, at any angle.
45p. The part and the next moves are hidden where a solid part is in front of them, but still show through glass.
45q. The nozzle drop line isn't drawn over these printers any more (it showed through the covers); the toolhead shows where it is.
45r. The camera frames the whole printer body, and a view opened before the printer reported its type switches to the right model once it does.
45s. U1: only one toolhead on the carriage (the original model had a fixed toolhead where the carriage starts, so a second one showed in the middle); the other three stay parked at the back.
45t. "Removed from bed": after a print finishes, one tap clears the part off the 3D bed (remembered per printer until the next job), and the same button turns into Undo.
45u. Looks like the approved renders: a narrow lens (about 30°) from further back instead of a wide-angle one that bent the printer, full sharpness when the view is still (lower resolution only while dragging or the door swings), smoothed edges, and two lights with a little shine.
45v. Door button: the U1 door (with the Bullet Bill knob) and the K2 door swing open and shut on their hinges, animated.
45w. "Removed from bed" clears the printer's finished state after a confirmation (SDCARD_RESET_FILE: back to Ready, nothing moves or heats).
45x. Drawn on the GPU on Mac and iPhone (packages/twin3d: SceneKit on Metal, shown as a Flutter Texture): dragging, zooming and the door swing follow your hand at full sharpness. The CPU renderer (45o) stays as the fallback on other platforms.
45y. Green textured PEI build plates on both printers (the user's plates, approved): a lighter emerald sheet with fine grain, faint glints and a thin edge line, as flat decals on the plate. The plate keeps its colour instead of the old grey that glowed red when hot.
45z. U1 spools show the filament loaded in the printer: each spool on the side is tagged with the toolhead it feeds (left top T0, left bottom T1, right top T2, right bottom T3) and painted with that lane's live colour; a filament change repaints them. Empty or unknown lanes keep the model's colour.
45aa. U1 toolheads sit where they really are: all four docked at the back after a print (the carriage bare), and while printing the picked one rides on the carriage with its dock empty. Follows each extruder's state (PARKED); without it, the active extruder. The original model's carriage head got a copy in the empty leftmost dock (docks T0..T3 left to right), approved by the user.

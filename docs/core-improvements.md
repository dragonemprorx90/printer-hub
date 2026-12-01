# Core screens: improvements

What changed in Printer Hub's core screens in this round: the printer page, Control, Files, History, the console, Settings, notifications, the home screen and printer list, the Wall, the camera, the U1 panels and printer screen, updates, and the shared widgets. Everything is on branch `core-2000`. Nothing here moves or heats a printer by itself: every action still needs your tap, and actions that move, heat or stop a printer ask first as before (more of them now ask during a print).

**2311 numbered items: round 1 has 2018 (272 code features and 1746 content entries), and round 2 adds 293 code features (items 2019–2311).** The bugs found and fixed are listed in the audit below; they aren't counted.

## How this list counts

- **Code features:** each is one control, behaviour, option or shortcut you can use. Tags:
  - `[tool]`: an action, panel or piece of information;
  - `[setting]`: one option (each sort order, filter, size or interval counts once);
  - `[shortcut]`: one key binding;
  - `[a11y]`: accessibility;
  - `[safety]`: a check or confirmation.
- **Content:** each is one entry in a built-in list that the app shows and searches: the command reference, Marlin-to-Klipper hints, error explanations, the filament guide, the glossary, print problems, config sections and settings, guides and tips. These are data, not code, counted one per entry, the same way the plotter rounds counted templates. `test/core_content_test.dart` checks they're unique and well-formed.

## Audit

Three read-only reviews covered the core files (printer, Files and History pages; Control, console, Settings, notifications and U1 panels; main, Wall, camera, discovery, scan, screen, updates, What's new and the shared widgets). Each bug below was fixed and most have a regression test (`test/core_util_test.dart`, `test/core_content_test.dart`).

### Fixed: data loss and wrong results

- Adding a rule after a failed read of the rules could wipe every other rule (U1 panels). Saving now refuses when the read looks failed.
- Moving or renaming a file that failed still moved its tags and star to a file that doesn't exist; bulk Move dropped them altogether.
- Notes, cancel reasons and ratings could be saved on the wrong print (an older print of the same file, or "open History first").
- Restoring a backup was undone by the next printer edit (the old list in memory was written back).
- Editing a printer's address lost its colour, group, notes, maintenance and camera settings; editing it onto another printer's address made two cards share one connection.
- One damaged saved printer stopped the app from starting; damaged JSON in any setting broke the page that read it; whole numbers from a backup file crashed number settings.
- "Failed" in History missed interrupted, disconnected and server-exit prints; History and Workshop showed different success rates.
- The CSV export could run spreadsheet formulas from file names, and didn't quote carriage returns.

### Fixed: alerts

- Editing a printer stopped its alerts until the app restarted; removing it left it in the Mac menu and Siri status.
- Printing the same file again gave no first-layer, almost-done, quarter, drift or failure alerts.
- Daily maintenance and spool reminders ran only once per launch, ignored mutes and quiet hours, and one bad spare-part record stopped them all.
- Turning on quarter alerts mid-print sent the quarters already passed.
- The finish alert's cost ignored the filament diameter and density settings.

### Fixed: crashes, hangs and leaks

- The camera kept streaming (and held single-viewer cameras) after leaving a page during the first seconds; an old stream's error could break the next one.
- A camera stream that ended or froze stayed on its last picture forever.
- The file list spun forever when searching or filtering after a refresh, or when the full list couldn't be read; a slow folder answer could show another folder's files.
- The History slideshow waited forever if one picture failed.
- The Mac update download could hang forever behind a dialog that can't be closed, and leaked the file; an installed update downloaded again every day.
- The home screen added a new set of stream listeners every time the printer list changed; the "printing" dot added a listener every status update.
- The network scan kept probing after the sheet closed; "Scan again" could run two sweeps.
- The printer health panel made a request on every status update and wrote settings during a build.
- High contrast in the dark theme switched the app to light-theme text on a dark background.
- A 0×0 PNG header crashed the printer screen mirror; a cancelled tap could leave the printer's screen pressed.
- Many `setState` calls after a page closed (Files, U1 panels, Settings, printer page).
- Wall tiles and the camera's Adjust sheet overflowed on phones; quick-actions and Find printers sheets overflowed with many rows; the console's top bar overflowed at phone width.

### Fixed: safety and wrong input

- The console's M84 chip turned the motors off mid-print (it bypassed the print lock); refused commands failed silently.
- Pause at layer accepted layers already printed; temperature prompts accepted any number; pressure advance had no upper limit and ignored comma decimals.
- Recent macros and "Run with parameters" skipped the "a print is running" warning.
- Scheduling a print silently replaced an earlier scheduled one.
- Spool weights typed wrong silently became 1000 g; a lane with no colour or an empty heater mode crashed U1 panels; the print setup drop-down could assert.
- The welcome tour mentioned a + button that isn't there.

### Fixed while adding features (not counted)

- ↑ keeps what you were typing and ↓ brings it back
- Phone layout: filters on their own row instead of squeezing the search box
- Note works on a print started after the page opened (it fetches the print's history entry)
- Keep screen on survives rotating the device or resizing the window
- "Cost so far" shows the currency on both amounts
- Rating "How did it turn out?" only appears for this print, not an older one of the same file
- Cancel reason is only asked after the cancel worked
- Failure watch switch shows the printer's real setting if changing it fails
- "Loaded: 1 spool" (singular)
- Temperature chart stops redrawing while another tab is showing (saves battery)
- Speed and flow show the printer's real value even outside the slider's range
- A slider being dragged isn't pulled back by live updates
- Counts say "1 file" / "2 files"
- Searching shows an error with Retry instead of spinning forever when the list can't be read
- A failed refresh keeps the list and shows a banner
- Editing a printer onto another printer's address is refused
- Watch folder waits until a file has finished writing
- Camera errors name the HTTP status instead of a parse error
- "No spool matches …" under the search instead of hiding everything
- Spool weight checked (1–10000 g) instead of silently becoming 1000 g
- An update installed in the background isn't downloaded again every day
- A stalled download fails with a clear message instead of hanging

### Not fixed here (other owners)

- `MoonrakerClient.rules()` and `dbGet()` (in `moonraker.dart`) answer any failed read as "no rules". The U1 panel now refuses to save over rules it could see, but "Copy rule to all printers" can still overwrite another printer's rules if its read fails. The real fix is to throw on anything but 404 there.
- Offline printers still show "Connecting" in the status pill: telling "still trying" from "unreachable" needs a failure count from the client.
- Reading printer.cfg in the app needs a `config` root in the client's download; the Help page's Config tab explains sections and settings instead.

## Code features (272 items)

### Console

1. [tool] Command reference sheet: every G-code and Klipper command with what it does and its usage (? button in the console)
2. [tool] Command reference search across command names, descriptions and usage, commands starting with the query first
3. [setting] Command reference filter: All
4. [setting] Command reference filter: Safe (read-only commands)
5. [setting] Command reference filter: Moves
6. [setting] Command reference filter: Heats
7. [setting] Command reference filter: Stops
8. [setting] Command reference filter: Settings (changes config)
9. [tool] Command reference "Marlin → Klipper" view: each Marlin-only code with the Klipper way to do it, searchable
10. [tool] Command reference lists the printer's own macros first ("Your macros")
11. [tool] Commands the connected printer doesn't have are marked "not on this printer"
12. [tool] Common macros are marked "macro" (only there if the config defines them)
13. [tool] Copy a command's usage from the reference
14. [tool] Tap a command in the reference to put it in the console field
15. [a11y] Reference rows announce what the command risks (moves, heats, stops, settings)
16. [tool] Live help line under the field: the typed command's usage, what it does and what it risks
17. [safety] Typed Marlin-only commands (e.g. M500) show the Klipper way before you send
18. [safety] Warns when the typed command isn't one this printer knows
19. [safety] Asks before sending a command that moves, heats, stops or changes settings while a print is running (typed or quick chip)
20. [tool] After sending a Marlin-only command, a note says how to do it in Klipper
21. [shortcut] Tab completes the first suggested command
22. [shortcut] Esc clears the command field
23. [shortcut] Ctrl+L clears the view (again: shows the cleared lines)
24. [shortcut] Ctrl+F / Cmd+F jumps to "Find in output"
25. [tool] Clear button in "Find in output"
26. [tool] The Errors chip shows how many errors there are
27. [a11y] Tooltips on the Errors and Hide temps chips
28. [tool] "Show cleared lines again" after clearing the view
29. [tool] "Jump to the latest line" button when scrolled up
30. [tool] "N of M lines shown" when filters hide lines
31. [tool] "No lines match the filters" with a Show everything button
32. [tool] Empty console explains how to start (type a command or open the reference)
33. [tool] Copy copies the lines on screen (filters applied) and says how many
34. [tool] Long-press a line to copy it
35. [tool] Select text across several lines
36. [tool] Explain button on error lines: plain-language cause and fix
37. [tool] Explanation dialog with Copy error
38. [tool] Info lines (// ...) are dimmed so replies stand out
39. [a11y] Console colours readable in light mode
40. [tool] Recent chip shows how many commands it holds
41. [tool] "Clear recent commands" in the Recent menu
42. [tool] Quick command chips show what each command does
43. [tool] Quick commands: an empty list goes back to the defaults; repeats are dropped
44. [tool] Suggestions include every command the printer accepts, not only macros
45. [tool] Suggestions show what each command does
46. [tool] Clear button in the command field
47. [tool] Send is greyed out with an empty field
48. [a11y] Send button tooltip
49. [setting] Console text size: Small
50. [setting] Console text size: Normal
51. [setting] Console text size: Large
52. [setting] Console text size: Extra large

### Help page (new)

53. [tool] Help page with search across everything (Settings → About → Help & reference)
54. [tool] Help tab: Print problems (symptom, why, what to try)
55. [tool] Help tab: Guides (step-by-step how-tos)
56. [tool] Help tab: Materials (filament guide)
57. [tool] Help tab: Glossary
58. [tool] Help tab: Errors (every explanation the console knows)
59. [tool] Help tab: Config (printer.cfg and moonraker.conf sections and settings)
60. [tool] Help tab: Tips
61. [setting] Print problems filter: All
62. [setting] Print problems filter: First layer
63. [setting] Print problems filter: Surface
64. [setting] Print problems filter: Extrusion
65. [setting] Print problems filter: Strength
66. [setting] Print problems filter: Shape
67. [setting] Print problems filter: Supports
68. [setting] Print problems filter: Machine
69. [setting] Print problems filter: Temperature
70. [setting] Print problems filter: Multi-colour
71. [setting] Print problems filter: Camera and app
72. [tool] Guides show numbered steps with selectable text
73. [tool] Copy a guide's steps
74. [tool] Materials show family, drying, chamber, enclosure and hardened-nozzle needs as chips
75. [tool] Number of entries shown above each list
76. [tool] Long-press any help entry to copy it
77. [tool] Clear search button and "Nothing matches" with Clear search
78. [tool] Command reference button in the Help app bar
79. [tool] Help opens from History ("What went wrong?") and Settings
80. [a11y] Help page works at phone width (tested)

### Printer page

81. [tool] "What does this mean?" under a Klipper or connection error, with the explanation
82. [shortcut] Ctrl+1…5 (Cmd on a Mac) jump to Overview, Control, Files, Tools, History
83. [tool] "Remind me" shows the reminder time; × cancels it
84. [tool] One reminder per printer that keeps running after leaving the page
85. [tool] Note chip says "Note saved" or "Note removed"
86. [tool] "Pause at layer" shows the current layer and the total
87. [safety] "Pause at layer" refuses layers already printed or past the end
88. [safety] "Pause at height" refuses heights already printed
89. [safety] Temperature prompts refuse values above the heater's limit
90. [a11y] Keep screen on chip tooltip

### Control

91. [tool] "Heat for a material": pick a filament, see the nozzle and bed temperatures, then confirm
92. [tool] Material picker search
93. [tool] Material picker shows each material's range, enclosure and hardened-nozzle needs
94. [tool] "Heat again" chip for the last material used
95. [tool] Home all button
96. [tool] Motors off button (asks first; refused during a print)
97. [tool] A thin progress bar while a move from the pad is running
98. [tool] Offline hint on the move pad; buttons disabled while offline
99. [setting] Jog step remembered per printer
100. [setting] Extrude length remembered per printer
101. [tool] "Length (mm)" caption under the extrude lengths
102. [tool] Heating hint: "Heating: 150 of 210°C. Extruding unlocks at 170°C."
103. [tool] Tap a fan's percentage to type an exact speed
104. [tool] Tap Speed to type an exact percentage (10–300%)
105. [tool] Tap Flow to type an exact percentage (50–150%)
106. [tool] Sliders show their value in a bubble while dragging
107. [a11y] Sliders announce their value as a percentage
108. [tool] Pressure advance shows "off" at 0
109. [safety] Pressure advance: − stops at 0, + stops at 1, "Set exact" accepts 0–1 (comma decimals too) and says why otherwise
110. [tool] Pressure advance "Set exact" hint with typical values
111. [tool] Pressure advance confirmation toast with the new value
112. [tool] Clear button in the macro search
113. [tool] "This printer has no macros" vs "No macro matches" empty states
114. [a11y] Macro chips have tooltips ("long-press for options")
115. [a11y] Macro options reachable by screen readers (custom action)
116. [tool] "Clear" chip for recent macros
117. [safety] Recent macros and "Run with parameters" warn when a print is running
118. [a11y] Position readout has a tooltip and a spoken label

### Files

119. [tool] Invert selection
120. [tool] Bulk delete lists the files it will delete
121. [tool] Clear button in the file search
122. [setting] Sort order remembered per printer
123. [setting] Sort: Name Z–A
124. [setting] Filter: Added in the last 24 hours
125. [shortcut] Ctrl+F / Cmd+F focuses the file search
126. [shortcut] Ctrl+A / Cmd+A selects every file shown
127. [shortcut] Delete (or Cmd+Backspace) deletes the selection (asks first)
128. [shortcut] Esc clears the selection
129. [tool] Queue: Move down
130. [tool] Queue: removing a job names it
131. [tool] Queue panel scrolls when long, so the file list stays visible on a phone
132. [safety] New folder, rename and duplicate names are checked (no /, no . or .., not empty)
133. [tool] "There is already a folder called …"
134. [tool] "Folder … created"
135. [tool] Long-press the copy button for the full path
136. [tool] Remove a single tag with the × on its chip
137. [tool] Send to every printer: skips offline printers, carries on after a failure and says which failed
138. [safety] Scheduling a print says which scheduled print it would replace, and asks
139. [tool] "Saved …" after Save to this device
140. [tool] Layer preview: Retry after a failed download
141. [tool] "No files match …" with Clear search and filters
142. [tool] "No favourite files yet. Open a file and tap its star."
143. [tool] Uploading several files: one summary ("Uploaded 3 of 4 files") and no print prompt per file
144. [tool] Dropping files: says how many weren't G-code or a model
145. [tool] Deleting a file removes its tags and star too

### History

146. [tool] Updates by itself when a print starts or ends
147. [tool] "No prints yet" empty state
148. [tool] "No prints match the filters" with Clear filters
149. [tool] Search also finds notes
150. [tool] Clear button in the search
151. [setting] Sort: Newest first
152. [setting] Sort: Oldest first
153. [setting] Sort: Longest first
154. [setting] Sort: Shortest first
155. [setting] Sort: Most filament
156. [setting] Sort: Most expensive
157. [setting] Sort: By name
158. [setting] "Rated 4+" filter
159. [setting] Status filter, time span and sort remembered per printer
160. [tool] Export button says how many prints it will export
161. [tool] Export disabled with no prints
162. [tool] Copy button in a print's details
163. [tool] "What went wrong?" in a failed print's details opens Help
164. [tool] "Opening…" while a print's details load; a double tap opens one dialog
165. [tool] Phones: Print again, Queue and Remove move into a menu so the name has room
166. [tool] Slideshow: pause and play
167. [tool] Slideshow: tap to step through
168. [tool] Slideshow: plays the pictures that loaded and says how many couldn't
169. [safety] CSV export is safe to open in spreadsheets (no formulas from file names)

### Settings

170. [tool] Number fields show why a value isn't accepted (filament price, diameter 1–3 mm, density 0.8–8, power, electricity price)
171. [tool] Price per material: empty means "use the general price", shown as a hint, and can be cleared
172. [tool] Currency symbol shown in front of price fields
173. [tool] Currency symbol limited to 4 characters
174. [tool] Temperature presets show the allowed range and what's wrong with a bad entry
175. [tool] Update source checked as owner/repo
176. [tool] "Test sent" after Send a test notification, with what to do if nothing shows
177. [tool] Quiet hours pickers open at the saved time
178. [tool] "Set both times to turn quiet hours on" when only one is set
179. [tool] Quiet hours can be cleared when only one time is set
180. [tool] Help & reference chip in About
181. [tool] Settings search finds Help, the filament guide, error explanations, printer.cfg sections, tips and the tip setting
182. [tool] Restoring a backup reloads the printers at once (no restart needed)
183. [setting] Hide the tip of the day
184. [tool] Reset look also resets "keep the screen on" and the tip setting

### Home and printers

185. [tool] Tip of the day on the home screen
186. [tool] Tap the tip for another one
187. [tool] × hides tips for the rest of the day
188. [tool] Printer address can be pasted with http:// and a port (e.g. http://192.168.1.5:7125/)
189. [safety] Port checked (1–65535)
190. [tool] Test says when Moonraker wants an API key
191. [tool] Test says when the address is a web page rather than Moonraker, and which port to try
192. [tool] Find printers: Stop button and percentage
193. [tool] Find printers: "Add all" works while still scanning
194. [tool] Find printers: long result lists scroll inside the sheet
195. [tool] Long-press quick actions scroll on short screens
196. [tool] Changing a printer's address keeps its colour, group, notes, maintenance and camera settings

### Shared

197. [tool] Error messages have a Copy button
198. [tool] A new message replaces the one on screen instead of queueing
199. [tool] Number prompts explain a bad entry instead of silently cancelling
200. [tool] Number prompts show the allowed range
201. [tool] Number prompts accept comma decimals
202. [tool] Text prompts have a Clear button and select the old text
203. [tool] Sizes over 1 GB show as GB
204. [tool] Durations of 2 days and more show as days
205. [tool] Times in the future read "in 2h 5m"
206. [tool] Dates more than a week away show the date, not just a weekday

### Camera

207. [tool] A dropped camera stream reconnects by itself (2 s, 5 s, 15 s, then every 30 s)
208. [tool] A frozen stream (no picture for 10 s) is noticed and reconnected
209. [tool] Retry after "No camera" looks again (a webcam added since is found)
210. [setting] Adjust: Less contrast

### Printer screen (U1)

211. [tool] "Not updating" / "Last picture … ago" badge over a stale picture
212. [tool] Retry button when the screen can't be read
213. [tool] Stops polling while the app is in the background

### Wall

214. [tool] Empty wall says why (busy-only filter, other filters, no printers) with "Show every printer"
215. [setting] Cycle: every 5 s
216. [setting] Cycle: every 15 s
217. [setting] Cycle: every 30 s
218. [setting] Cycle: every 60 s
219. [shortcut] → / ← step through printers in cycle mode
220. [shortcut] Space holds the current printer in cycle mode
221. [tool] Cycle mode shows "2 of 5" (and "paused")

### U1 panels

222. [tool] Undo after removing a rule
223. [tool] Phones: Duplicate, Copy to all and Remove in a menu so the rule text has room
224. [tool] Clear button in the spool search
225. [safety] Drying temperature 30–70 °C and time 1–12 h checked when typed

### Across the app

226. [tool] Right-click on desktop does what a long-press does, on every card and row (printers, files, history)
227. [tool] File rows show their tags (#gifts #parts)
228. [tool] The file printing now shows a "printing" (or "paused") badge in the list
229. [shortcut] Ctrl+N / Cmd+N adds a printer from the home screen
230. [shortcut] Ctrl+F / Cmd+F finds a file on any printer from the home screen
231. [tool] Undo after removing a printer (its colour, notes and settings come back with it)
232. [tool] Console: "What errors mean" button opens Help on the Errors tab
233. [tool] Error explanation: "More help" opens the print problems guide
234. [tool] Long-press a command in the reference to put its whole usage in the field
235. [tool] Settings: "Reset alerts to defaults"
236. [tool] History rows show the time of day as well as how long ago

### Files, History, camera and Settings: more

237. [tool] Files: tap a tag in a file's sheet to list every file with that tag
238. [tool] Files grid: favourites show their star on the tile
239. [tool] Files grid: selected tiles show a check mark
240. [tool] History: tap a material in "By material" to show only its prints (tap again to clear)
241. [tool] History: "Not recorded" instead of "Unknown" for prints without a material
242. [shortcut] Fullscreen camera: + zooms in
243. [shortcut] Fullscreen camera: − zooms out
244. [shortcut] Fullscreen camera: 0 resets the zoom
245. [tool] Fullscreen camera: double-tap zooms 2× where you tap, again to go back
246. [a11y] Printer card menu is labelled "Actions for <printer>"
247. [tool] Settings, Updates: "Last checked … ago"
248. [tool] Settings search: Enter opens the first match
249. [tool] Settings search: "No setting matches" offers to search the help instead
250. [tool] Help, Materials: Copy temperatures
251. [tool] Help, Tips: today's tip first
252. [tool] Command reference shows how many commands match
253. [tool] Wall: printing tiles show the layer (layer 12/80)

### Exports, sorting and small conveniences

254. [setting] Files sort: Printed most recently
255. [tool] History export: choose CSV or JSON
256. [tool] History export as JSON (file, status, start, duration, filament, material, cost)
257. [tool] Console: "Save the lines shown" (filters applied) next to "Save everything"
258. [tool] Settings, About: Copy version (for a bug report)
259. [tool] Update dialog title shows "your version → new version"
260. [setting] U1 spool list sort remembered
261. [tool] Wall: tap a printer's name to open it
262. [tool] Home tip card: "All tips" opens Help on the Tips tab

### Stats and quick copies

263. [tool] Printer page: long-press the title to copy the printer's address
264. [tool] Printing: "Layers left" stat
265. [tool] Printing: "Filament to go" stat (from the slicer's total)
266. [tool] Control: tap the Z offset to copy it
267. [tool] Control: tap the pressure advance value to copy it
268. [tool] History stats: Average print time
269. [tool] History stats: Failed in the last 30 days
270. [tool] History stats: Busiest day of the week (from 5 prints)
271. [tool] Find printers: says how many found printers are already added
272. [tool] Settings search finds the guides, printer.cfg settings, glossary and Copy version

## Content (1746 items)

Each entry is one item in a built-in list the app shows and searches (data, not code), counted one per entry. Sizes and uniqueness are checked by `test/core_content_test.dart`.

### Command reference: G-code and Klipper commands (206)

273. **G0** (`G0 X<pos> Y<pos> Z<pos> F<mm/min>`): Rapid move to a position · moves
274. **G1** (`G1 X<pos> Y<pos> Z<pos> E<pos> F<mm/min>`): Move (and extrude) to a position · moves
275. **G2** (`G2 X Y I J E F`): Clockwise arc move (needs [gcode_arcs]) · moves
276. **G3** (`G3 X Y I J E F`): Counter-clockwise arc move (needs [gcode_arcs]) · moves
277. **G4** (`G4 P<ms>`): Wait (dwell) for a number of milliseconds
278. **G10** (`G10`): Retract with the firmware retraction settings · moves
279. **G11** (`G11`): Unretract with the firmware retraction settings · moves
280. **G17** (`G17`): Arcs in the XY plane
281. **G18** (`G18`): Arcs in the XZ plane
282. **G19** (`G19`): Arcs in the YZ plane
283. **G28** (`G28 [X] [Y] [Z]`): Home all axes, or only the ones given · moves
284. **G90** (`G90`): Absolute positioning for moves
285. **G91** (`G91`): Relative positioning for moves
286. **G92** (`G92 X Y Z E`): Set the current position without moving (often G92 E0) · changes settings
287. **M18** (`M18`): Turn the stepper motors off (same as M84) · moves
288. **M20** (`M20`): List the files on the virtual SD card
289. **M21** (`M21`): Mount the virtual SD card (always mounted in Klipper)
290. **M23** (`M23 <file>`): Select a file on the virtual SD card
291. **M24** (`M24`): Start or resume the selected SD card print · stops
292. **M25** (`M25`): Pause the SD card print · stops
293. **M26** (`M26 S<offset>`): Set the SD card file position · stops
294. **M27** (`M27`): Report SD card print progress
295. **M28** (`M28 <file>`): Start writing to an SD card file (rarely used)
296. **M29** (`M29`): Stop writing to an SD card file
297. **M30** (`M30 <file>`): Delete a file on the virtual SD card · changes settings
298. **M73** (`M73 P<percent> R<minutes>`): Set the progress shown on the display
299. **M82** (`M82`): Absolute extrusion (E values are positions)
300. **M83** (`M83`): Relative extrusion (E values are amounts)
301. **M84** (`M84`): Turn the stepper motors off; homing is lost · moves
302. **M104** (`M104 [T<index>] S<temp>`): Set the nozzle temperature and carry on · heats
303. **M105** (`M105`): Report temperatures
304. **M106** (`M106 S<0-255>`): Set the part cooling fan speed
305. **M107** (`M107`): Turn the part cooling fan off
306. **M109** (`M109 [T<index>] S<temp>`): Set the nozzle temperature and wait for it · heats
307. **M110** (`M110`): Set the line number (ignored by Klipper)
308. **M112** (`M112`): Emergency stop: halts everything at once · stops
309. **M114** (`M114`): Report the toolhead position
310. **M115** (`M115`): Report the firmware version
311. **M117** (`M117 <message>`): Show a message on the display
312. **M118** (`M118 <message>`): Echo a message to the console (needs [respond])
313. **M140** (`M140 S<temp>`): Set the bed temperature and carry on · heats
314. **M190** (`M190 S<temp>`): Set the bed temperature and wait for it · heats
315. **M204** (`M204 S<accel>`): Set the acceleration · changes settings
316. **M220** (`M220 S<percent>`): Set the speed factor · changes settings
317. **M221** (`M221 S<percent>`): Set the extrusion (flow) factor · changes settings
318. **M400** (`M400`): Wait for all moves to finish
319. **M486** (`M486 S<id> / M486 P<id>`): Label or cancel an object (needs [exclude_object]) · stops
320. **STATUS** (`STATUS`): Report whether Klipper is ready
321. **HELP** (`HELP`): List every command Klipper knows right now
322. **RESTART** (`RESTART`): Reload the config and restart Klipper (host only) · stops
323. **FIRMWARE_RESTART** (`FIRMWARE_RESTART`): Restart Klipper and the printer boards; clears a shutdown · stops
324. **SAVE_CONFIG** (`SAVE_CONFIG`): Write calibrated values into printer.cfg and restart · changes settings
325. **GET_POSITION** (`GET_POSITION`): Report positions at every level (stepper, kinematic, gcode)
326. **SET_GCODE_OFFSET** (`SET_GCODE_OFFSET Z=<mm> | Z_ADJUST=<mm> [MOVE=1]`): Shift G-code positions, e.g. live Z offset (babystep) · changes settings
327. **SAVE_GCODE_STATE** (`SAVE_GCODE_STATE NAME=<name>`): Remember the G-code state (positioning, speed, offsets)
328. **RESTORE_GCODE_STATE** (`RESTORE_GCODE_STATE NAME=<name> [MOVE=1]`): Restore a saved G-code state · moves
329. **SET_VELOCITY_LIMIT** (`SET_VELOCITY_LIMIT VELOCITY= ACCEL= SQUARE_CORNER_VELOCITY= MINIMUM_CRUISE_RATIO=`): Change speed and acceleration limits until restart · changes settings
330. **SET_PRESSURE_ADVANCE** (`SET_PRESSURE_ADVANCE [EXTRUDER=] ADVANCE=<value> [SMOOTH_TIME=]`): Set pressure advance until restart · changes settings
331. **SET_HEATER_TEMPERATURE** (`SET_HEATER_TEMPERATURE HEATER=<name> TARGET=<temp>`): Set any heater by name (0 = off) · heats
332. **TURN_OFF_HEATERS** (`TURN_OFF_HEATERS`): Turn every heater off
333. **TEMPERATURE_WAIT** (`TEMPERATURE_WAIT SENSOR=<name> MINIMUM= MAXIMUM=`): Wait until a sensor is inside a range
334. **SET_FAN_SPEED** (`SET_FAN_SPEED FAN=<name> SPEED=<0-1>`): Set a named generic fan
335. **SET_TEMPERATURE_FAN_TARGET** (`SET_TEMPERATURE_FAN_TARGET TEMPERATURE_FAN=<name> TARGET=`): Set the target of a temperature-controlled fan
336. **SET_PIN** (`SET_PIN PIN=<name> VALUE=<0-1>`): Set an output pin (lights, buzzers) · changes settings
337. **SET_LED** (`SET_LED LED=<name> RED= GREEN= BLUE= WHITE=`): Set an LED colour
338. **SET_LED_TEMPLATE** (`SET_LED_TEMPLATE LED=<name> TEMPLATE=<name>`): Drive an LED from a display template
339. **SET_SERVO** (`SET_SERVO SERVO=<name> ANGLE=<deg>`): Move a servo · moves
340. **PID_CALIBRATE** (`PID_CALIBRATE HEATER=<name> TARGET=<temp>`): Tune a heater's PID; heats it repeatedly · heats
341. **ACTIVATE_EXTRUDER** (`ACTIVATE_EXTRUDER EXTRUDER=<name>`): Switch the active extruder · moves
342. **SET_EXTRUDER_ROTATION_DISTANCE** (`SET_EXTRUDER_ROTATION_DISTANCE EXTRUDER= DISTANCE=`): Change extruder steps (rotation distance) until restart · changes settings
343. **SYNC_EXTRUDER_MOTION** (`SYNC_EXTRUDER_MOTION EXTRUDER= MOTION_QUEUE=`): Sync an extruder stepper to another extruder · changes settings
344. **FORCE_MOVE** (`FORCE_MOVE STEPPER=<name> DISTANCE= VELOCITY=`): Move one stepper without homing (needs force_move) · moves
345. **SET_KINEMATIC_POSITION** (`SET_KINEMATIC_POSITION X= Y= Z=`): Tell Klipper where the toolhead is without homing · changes settings
346. **MANUAL_STEPPER** (`MANUAL_STEPPER STEPPER=<name> MOVE=<pos>`): Move a manual stepper · moves
347. **SET_STEPPER_ENABLE** (`SET_STEPPER_ENABLE STEPPER=<name> ENABLE=<0|1>`): Enable or disable one stepper · moves
348. **STEPPER_BUZZ** (`STEPPER_BUZZ STEPPER=<name>`): Wiggle one stepper back and forth to find it · moves
349. **QUERY_ENDSTOPS** (`QUERY_ENDSTOPS`): Report which endstops are triggered
350. **QUERY_ADC** (`QUERY_ADC NAME=<name>`): Report the raw reading of an analog pin
351. **QUERY_BUTTON** (`QUERY_BUTTON BUTTON=<name>`): Report a gcode_button's state
352. **SET_IDLE_TIMEOUT** (`SET_IDLE_TIMEOUT TIMEOUT=<s>`): Change how long before an idle printer turns off motors and heaters · changes settings
353. **SET_GCODE_VARIABLE** (`SET_GCODE_VARIABLE MACRO=<name> VARIABLE=<var> VALUE=<value>`): Set a macro variable · changes settings
354. **UPDATE_DELAYED_GCODE** (`UPDATE_DELAYED_GCODE ID=<name> DURATION=<s>`): Schedule or cancel a delayed G-code · changes settings
355. **SAVE_VARIABLE** (`SAVE_VARIABLE VARIABLE=<name> VALUE=<value>`): Store a value that survives restarts · changes settings
356. **RESPOND** (`RESPOND [TYPE=echo|command|error] MSG=<text>`): Print a message in the console
357. **SET_DISPLAY_TEXT** (`SET_DISPLAY_TEXT MSG=<text>`): Show a message on the display
358. **SET_DISPLAY_GROUP** (`SET_DISPLAY_GROUP [DISPLAY=] GROUP=<name>`): Pick the display data group
359. **PROBE** (`PROBE`): Probe down once at the current position · moves
360. **QUERY_PROBE** (`QUERY_PROBE`): Report whether the probe is triggered
361. **PROBE_ACCURACY** (`PROBE_ACCURACY [SAMPLES=10]`): Probe several times and report the spread · moves
362. **PROBE_CALIBRATE** (`PROBE_CALIBRATE`): Measure the probe's Z offset with the paper test · moves
363. **Z_OFFSET_APPLY_PROBE** (`Z_OFFSET_APPLY_PROBE`): Store the current live Z offset into the probe (then SAVE_CONFIG) · changes settings
364. **Z_OFFSET_APPLY_ENDSTOP** (`Z_OFFSET_APPLY_ENDSTOP`): Store the current live Z offset into the Z endstop (then SAVE_CONFIG) · changes settings
365. **Z_ENDSTOP_CALIBRATE** (`Z_ENDSTOP_CALIBRATE`): Find the Z endstop position with the paper test · moves
366. **MANUAL_PROBE** (`MANUAL_PROBE`): Start the paper test at the current position · moves
367. **TESTZ** (`TESTZ Z=<mm>|+|-`): Nudge the nozzle during a paper test · moves
368. **ACCEPT** (`ACCEPT`): Accept the current height in a paper test or helper
369. **ABORT** (`ABORT`): Stop a paper test or calibration helper
370. **ADJUSTED** (`ADJUSTED`): Tell BED_SCREWS_ADJUST you turned the screw
371. **BED_MESH_CALIBRATE** (`BED_MESH_CALIBRATE [PROFILE=] [ADAPTIVE=1]`): Probe the bed and build a mesh · moves
372. **BED_MESH_PROFILE** (`BED_MESH_PROFILE LOAD|SAVE|REMOVE=<name>`): Load, save or delete a mesh profile · changes settings
373. **BED_MESH_OUTPUT** (`BED_MESH_OUTPUT`): Print the current mesh in the console
374. **BED_MESH_MAP** (`BED_MESH_MAP`): Print the mesh as JSON (for visualisers)
375. **BED_MESH_CLEAR** (`BED_MESH_CLEAR`): Stop applying the mesh · changes settings
376. **BED_MESH_OFFSET** (`BED_MESH_OFFSET X= Y= ZFADE=`): Offset the mesh lookup · changes settings
377. **BED_TILT_CALIBRATE** (`BED_TILT_CALIBRATE`): Probe and compensate for a tilted bed · moves
378. **BED_SCREWS_ADJUST** (`BED_SCREWS_ADJUST`): Guided paper test at each bed screw · moves
379. **SCREWS_TILT_CALCULATE** (`SCREWS_TILT_CALCULATE`): Probe at each screw and say how far to turn it · moves
380. **Z_TILT_ADJUST** (`Z_TILT_ADJUST`): Level the gantry with independent Z motors · moves
381. **QUAD_GANTRY_LEVEL** (`QUAD_GANTRY_LEVEL`): Level a four-motor flying gantry · moves
382. **DELTA_CALIBRATE** (`DELTA_CALIBRATE [METHOD=manual]`): Calibrate a delta printer · moves
383. **DELTA_ANALYZE** (`DELTA_ANALYZE`): Extended delta calibration from measurements · changes settings
384. **AXIS_TWIST_COMPENSATION_CALIBRATE** (`AXIS_TWIST_COMPENSATION_CALIBRATE`): Measure X-axis twist for probe compensation · moves
385. **ENDSTOP_PHASE_CALIBRATE** (`ENDSTOP_PHASE_CALIBRATE STEPPER=<name>`): Report endstop phase for more precise homing
386. **SET_Z_THERMAL_ADJUST** (`SET_Z_THERMAL_ADJUST ENABLE=<0|1> TEMP_COEFF=`): Change Z thermal compensation · changes settings
387. **TEMPERATURE_PROBE_CALIBRATE** (`TEMPERATURE_PROBE_CALIBRATE PROBE=<name> TARGET=<temp>`): Calibrate probe drift against temperature · heats
388. **TEMPERATURE_PROBE_NEXT** (`TEMPERATURE_PROBE_NEXT`): Take the next sample in probe drift calibration · moves
389. **TEMPERATURE_PROBE_COMPLETE** (`TEMPERATURE_PROBE_COMPLETE`): Finish probe drift calibration · changes settings
390. **TEMPERATURE_PROBE_ENABLE** (`TEMPERATURE_PROBE_ENABLE PROBE=<name> ENABLE=<0|1>`): Turn probe drift compensation on or off · changes settings
391. **PROBE_EDDY_CURRENT_CALIBRATE** (`PROBE_EDDY_CURRENT_CALIBRATE CHIP=<name>`): Calibrate an eddy-current probe · moves
392. **LDC_CALIBRATE_DRIVE_CURRENT** (`LDC_CALIBRATE_DRIVE_CURRENT CHIP=<name>`): Calibrate an LDC1612 drive current
393. **LOAD_CELL_TARE** (`LOAD_CELL_TARE [LOAD_CELL=]`): Zero a load cell
394. **LOAD_CELL_CALIBRATE** (`LOAD_CELL_CALIBRATE [LOAD_CELL=]`): Start load cell calibration
395. **LOAD_CELL_READ** (`LOAD_CELL_READ [LOAD_CELL=]`): Report the load cell reading
396. **LOAD_CELL_DIAGNOSTIC** (`LOAD_CELL_DIAGNOSTIC [LOAD_CELL=]`): Report load cell health
397. **BLTOUCH_DEBUG** (`BLTOUCH_DEBUG COMMAND=pin_down|pin_up|reset|self_test`): Send a command to a BLTouch probe · moves
398. **BLTOUCH_STORE** (`BLTOUCH_STORE MODE=5V|OD`): Store the BLTouch output mode · changes settings
399. **SET_SKEW** (`SET_SKEW XY=<ac,bd,ad> [XZ=] [YZ=] [CLEAR=1]`): Set skew correction from measurements · changes settings
400. **GET_CURRENT_SKEW** (`GET_CURRENT_SKEW`): Report the skew correction in use
401. **CALC_MEASURED_SKEW** (`CALC_MEASURED_SKEW AC= BD= AD=`): Work out the skew from a test print
402. **SKEW_PROFILE** (`SKEW_PROFILE LOAD|SAVE|REMOVE=<name>`): Manage skew profiles · changes settings
403. **SET_TMC_CURRENT** (`SET_TMC_CURRENT STEPPER=<name> CURRENT=<A>`): Change a TMC driver's current until restart · changes settings
404. **SET_TMC_FIELD** (`SET_TMC_FIELD STEPPER=<name> FIELD=<field> VALUE=`): Change a TMC driver register field · changes settings
405. **DUMP_TMC** (`DUMP_TMC STEPPER=<name>`): Print a TMC driver's registers
406. **INIT_TMC** (`INIT_TMC STEPPER=<name>`): Re-send a TMC driver's settings · changes settings
407. **SET_INPUT_SHAPER** (`SET_INPUT_SHAPER SHAPER_FREQ_X= SHAPER_FREQ_Y= SHAPER_TYPE=`): Change input shaping until restart · changes settings
408. **SHAPER_CALIBRATE** (`SHAPER_CALIBRATE [AXIS=X|Y]`): Shake the printer and pick input shaper settings · moves
409. **TEST_RESONANCES** (`TEST_RESONANCES AXIS=<X|Y>`): Shake the printer and record resonances · moves
410. **MEASURE_AXES_NOISE** (`MEASURE_AXES_NOISE`): Measure accelerometer noise
411. **ACCELEROMETER_MEASURE** (`ACCELEROMETER_MEASURE [CHIP=]`): Start or stop recording the accelerometer
412. **ACCELEROMETER_QUERY** (`ACCELEROMETER_QUERY [CHIP=]`): Read the accelerometer once (checks wiring)
413. **ACCELEROMETER_DEBUG_READ** (`ACCELEROMETER_DEBUG_READ REG=`): Read an accelerometer register
414. **ACCELEROMETER_DEBUG_WRITE** (`ACCELEROMETER_DEBUG_WRITE REG= VAL=`): Write an accelerometer register · changes settings
415. **ANGLE_CALIBRATE** (`ANGLE_CALIBRATE CHIP=<name>`): Calibrate an angle sensor · moves
416. **ANGLE_CHIP_CALIBRATE** (`ANGLE_CHIP_CALIBRATE CHIP=<name>`): Calibrate an angle sensor chip · moves
417. **ANGLE_DEBUG_READ** (`ANGLE_DEBUG_READ CHIP= REG=`): Read an angle sensor register
418. **ANGLE_DEBUG_WRITE** (`ANGLE_DEBUG_WRITE CHIP= REG= VAL=`): Write an angle sensor register · changes settings
419. **QUERY_FILAMENT_WIDTH** (`QUERY_FILAMENT_WIDTH`): Report the measured filament width
420. **RESET_FILAMENT_WIDTH_SENSOR** (`RESET_FILAMENT_WIDTH_SENSOR`): Clear the width sensor's readings
421. **ENABLE_FILAMENT_WIDTH_SENSOR** (`ENABLE_FILAMENT_WIDTH_SENSOR`): Turn flow correction from the width sensor on · changes settings
422. **DISABLE_FILAMENT_WIDTH_SENSOR** (`DISABLE_FILAMENT_WIDTH_SENSOR`): Turn flow correction from the width sensor off · changes settings
423. **PAUSE** (`PAUSE`): Pause the print · stops
424. **RESUME** (`RESUME [VELOCITY=]`): Resume a paused print · stops
425. **CLEAR_PAUSE** (`CLEAR_PAUSE`): Forget the paused state without resuming
426. **CANCEL_PRINT** (`CANCEL_PRINT`): Cancel the print · stops
427. **SDCARD_PRINT_FILE** (`SDCARD_PRINT_FILE FILENAME=<file>`): Start printing a file · stops
428. **SDCARD_RESET_FILE** (`SDCARD_RESET_FILE`): Unload the current SD card file
429. **SDCARD_LOOP_BEGIN** (`SDCARD_LOOP_BEGIN COUNT=<n>`): Start a repeated section of a file (needs [sdcard_loop])
430. **SDCARD_LOOP_END** (`SDCARD_LOOP_END`): End a repeated section
431. **SDCARD_LOOP_DESIST** (`SDCARD_LOOP_DESIST`): Finish the current loop and stop repeating
432. **SET_PRINT_STATS_INFO** (`SET_PRINT_STATS_INFO TOTAL_LAYER= CURRENT_LAYER=`): Tell Klipper the layer count and current layer
433. **EXCLUDE_OBJECT** (`EXCLUDE_OBJECT NAME=<object>`): Stop printing one object · stops
434. **EXCLUDE_OBJECT_DEFINE** (`EXCLUDE_OBJECT_DEFINE NAME= CENTER= POLYGON=`): Declare an object (slicers add this)
435. **EXCLUDE_OBJECT_START** (`EXCLUDE_OBJECT_START NAME=<object>`): Mark the start of an object's moves
436. **EXCLUDE_OBJECT_END** (`EXCLUDE_OBJECT_END`): Mark the end of an object's moves
437. **SET_RETRACTION** (`SET_RETRACTION RETRACT_LENGTH= RETRACT_SPEED=`): Change firmware retraction · changes settings
438. **GET_RETRACTION** (`GET_RETRACTION`): Report the firmware retraction settings
439. **SET_FILAMENT_SENSOR** (`SET_FILAMENT_SENSOR SENSOR=<name> ENABLE=<0|1>`): Turn a filament sensor on or off · changes settings
440. **QUERY_FILAMENT_SENSOR** (`QUERY_FILAMENT_SENSOR SENSOR=<name>`): Report whether filament is detected
441. **TUNING_TOWER** (`TUNING_TOWER COMMAND= PARAMETER= START= STEP_DELTA=`): Change a value with height for a calibration print · changes settings
442. **SET_DUAL_CARRIAGE** (`SET_DUAL_CARRIAGE CARRIAGE=<0|1> [MODE=]`): Switch the active carriage on an IDEX printer · moves
443. **SAVE_DUAL_CARRIAGE_STATE** (`SAVE_DUAL_CARRIAGE_STATE [NAME=]`): Remember the carriage state
444. **RESTORE_DUAL_CARRIAGE_STATE** (`RESTORE_DUAL_CARRIAGE_STATE [NAME=] [MOVE=1]`): Restore the carriage state · moves
445. **PALETTE_CONNECT** (`PALETTE_CONNECT`): Connect to a Palette 2
446. **PALETTE_DISCONNECT** (`PALETTE_DISCONNECT`): Disconnect the Palette 2
447. **PALETTE_CLEAR** (`PALETTE_CLEAR`): Clear the Palette 2
448. **PALETTE_CUT** (`PALETTE_CUT`): Cut the filament in the Palette 2
449. **PALETTE_SMART_LOAD** (`PALETTE_SMART_LOAD`): Start a Palette 2 smart load
450. **PRINT_START** (`PRINT_START BED= EXTRUDER=`): Start-of-print routine (heats, homes, purges) · heats · macro
451. **START_PRINT** (`START_PRINT BED_TEMP= EXTRUDER_TEMP=`): Start-of-print routine (another common name) · heats · macro
452. **PRINT_END** (`PRINT_END`): End-of-print routine (parks, cools down) · moves · macro
453. **END_PRINT** (`END_PRINT`): End-of-print routine (another common name) · moves · macro
454. **LOAD_FILAMENT** (`LOAD_FILAMENT`): Heat and pull filament into the nozzle · heats · macro
455. **UNLOAD_FILAMENT** (`UNLOAD_FILAMENT`): Heat and push filament out of the nozzle · heats · macro
456. **M600** (`M600`): Filament change: pause and park (a macro in Klipper) · stops · macro
457. **M701** (`M701`): Load filament (a macro in Klipper) · heats · macro
458. **M702** (`M702`): Unload filament (a macro in Klipper) · heats · macro
459. **G29** (`G29`): Bed mesh (a macro in Klipper, usually BED_MESH_CALIBRATE) · moves · macro
460. **M141** (`M141 S<temp>`): Set the chamber temperature (a macro on printers with a heated chamber) · heats · macro
461. **M191** (`M191 S<temp>`): Set the chamber temperature and wait (a macro) · heats · macro
462. **M300** (`M300 S<Hz> P<ms>`): Beep (a macro on printers with a buzzer) · macro
463. **PARK** (`PARK`): Move the toolhead out of the way · moves · macro
464. **PURGE_LINE** (`PURGE_LINE`): Draw a priming line · moves · macro
465. **CLEAN_NOZZLE** (`CLEAN_NOZZLE`): Wipe the nozzle on a brush · moves · macro
466. **CHANGE_FILAMENT** (`CHANGE_FILAMENT`): Pause for a filament change · stops · macro
467. **SET_PAUSE_NEXT_LAYER** (`SET_PAUSE_NEXT_LAYER ENABLE=1`): Pause when the next layer starts (layer macros) · stops · macro
468. **SET_PAUSE_AT_LAYER** (`SET_PAUSE_AT_LAYER LAYER=<n>`): Pause when a given layer starts (layer macros) · stops · macro
469. **TIMELAPSE_TAKE_FRAME** (`TIMELAPSE_TAKE_FRAME`): Take a timelapse frame (moonraker-timelapse) · moves · macro
470. **TIMELAPSE_RENDER** (`TIMELAPSE_RENDER`): Render the timelapse video (moonraker-timelapse) · macro
471. **LINE_PURGE** (`LINE_PURGE`): KAMP adaptive purge line · moves · macro
472. **T0** (`T0`): Switch to tool 0 (a macro on multi-tool printers) · moves · macro
473. **T1** (`T1`): Switch to tool 1 (a macro on multi-tool printers) · moves · macro
474. **T2** (`T2`): Switch to tool 2 (a macro on multi-tool printers) · moves · macro
475. **T3** (`T3`): Switch to tool 3 (a macro on multi-tool printers) · moves · macro
476. **HEAT_SOAK** (`HEAT_SOAK`): Heat the bed and wait so the chamber and frame warm up (a macro) · heats · macro
477. **SET_EXTRUDER_STEP_DISTANCE** (`SET_EXTRUDER_STEP_DISTANCE EXTRUDER= DISTANCE=`): Old name for SET_EXTRUDER_ROTATION_DISTANCE (removed in newer Klipper) · changes settings
478. **SMART_PARK** (`SMART_PARK`): KAMP: park near the print area while heating · moves · macro

### Command reference: Marlin commands and the Klipper way (174)

479. **M0**: Klipper has no M0; use PAUSE.
480. **M1**: Klipper has no M1; use PAUSE.
481. **M3**: Spindle/laser on: use SET_PIN on an output_pin.
482. **M4**: Spindle/laser on (reverse): use SET_PIN on an output_pin.
483. **M5**: Spindle/laser off: use SET_PIN on an output_pin.
484. **M7**: Coolant is not part of Klipper; use SET_PIN.
485. **M8**: Coolant is not part of Klipper; use SET_PIN.
486. **M9**: Coolant is not part of Klipper; use SET_PIN.
487. **M10**: Vacuum/air control: use SET_PIN.
488. **M11**: Vacuum/air control: use SET_PIN.
489. **M16**: Printer model check is not in Klipper.
490. **M17**: Use SET_STEPPER_ENABLE STEPPER=<name> ENABLE=1 (steppers enable on their own when moving).
491. **M22**: The virtual SD card can't be released; nothing to do.
492. **M31**: Print time is in the app (job progress and History).
493. **M32**: Use SDCARD_PRINT_FILE FILENAME=<file>.
494. **M33**: Long file names are always used in Klipper.
495. **M34**: File sorting is done by the app, not the printer.
496. **M42**: Use SET_PIN PIN=<name> VALUE=<0-1> on a pin set up as [output_pin].
497. **M43**: Pin debugging: use QUERY_ADC or QUERY_ENDSTOPS.
498. **M48**: Use PROBE_ACCURACY.
499. **M75**: Print timers are automatic in Klipper.
500. **M76**: Print timers are automatic in Klipper.
501. **M77**: Print timers are automatic in Klipper.
502. **M78**: Print statistics are in the app's History page.
503. **M80**: Power supply on: use the power devices in the app (Moonraker [power]).
504. **M81**: Power supply off: use the power devices in the app (Moonraker [power]).
505. **M85**: Use SET_IDLE_TIMEOUT TIMEOUT=<seconds>.
506. **M92**: Steps per mm are rotation_distance in printer.cfg; for the extruder use SET_EXTRUDER_ROTATION_DISTANCE.
507. **M100**: Free memory report is not in Klipper.
508. **M108**: Klipper has no M108; to stop waiting use M112 or cancel the print.
509. **M111**: Debug level is not in Klipper; see klippy.log.
510. **M113**: Host keepalive is not needed with Klipper.
511. **M119**: Use QUERY_ENDSTOPS.
512. **M120**: Endstops are always on in Klipper.
513. **M121**: Endstops can't be turned off in Klipper.
514. **M122**: Use DUMP_TMC STEPPER=<name>.
515. **M123**: Fan speeds (rpm) show in the app when Moonraker reports them.
516. **M125**: Use PAUSE.
517. **M145**: Heater presets live in the app (long-press a heater).
518. **M149**: Klipper uses Celsius; the app can show Fahrenheit (Settings).
519. **M150**: Use SET_LED LED=<name> RED= GREEN= BLUE=.
520. **M154**: Position auto-report isn't needed; the app gets position live.
521. **M155**: Temperature auto-report isn't needed; the app gets temperatures live.
522. **M163**: Mixing extruders are not supported by Klipper.
523. **M164**: Mixing extruders are not supported by Klipper.
524. **M165**: Mixing extruders are not supported by Klipper.
525. **M166**: Mixing extruders are not supported by Klipper.
526. **M192**: Use TEMPERATURE_WAIT SENSOR=<probe sensor> MINIMUM=.
527. **M193**: Use TEMPERATURE_WAIT on the cooler's sensor.
528. **M200**: Volumetric extrusion is not supported; slice in mm.
529. **M201**: Use SET_VELOCITY_LIMIT ACCEL=<value> (or max_accel in printer.cfg).
530. **M202**: Travel acceleration is not separate in Klipper; use SET_VELOCITY_LIMIT ACCEL=.
531. **M203**: Use SET_VELOCITY_LIMIT VELOCITY=<mm/s> (or max_velocity in printer.cfg).
532. **M205**: Jerk is square_corner_velocity in Klipper: SET_VELOCITY_LIMIT SQUARE_CORNER_VELOCITY=.
533. **M206**: Use SET_GCODE_OFFSET X= Y= Z=.
534. **M207**: Use SET_RETRACTION RETRACT_LENGTH= RETRACT_SPEED= (needs [firmware_retraction]).
535. **M208**: Use SET_RETRACTION UNRETRACT_EXTRA_LENGTH= UNRETRACT_SPEED=.
536. **M209**: Automatic retraction detection is not in Klipper.
537. **M211**: Software endstops are position_min/max in printer.cfg.
538. **M217**: Tool change settings belong in your tool change macros.
539. **M218**: Use SET_GCODE_OFFSET in your tool change macro.
540. **M226**: Waiting on a pin isn't supported; use a gcode_button.
541. **M240**: Camera trigger: use SET_PIN or a timelapse macro.
542. **M250**: LCD contrast is a [display] setting in printer.cfg.
543. **M255**: Display sleep is not in Klipper.
544. **M256**: Backlight: use SET_PIN on the backlight pin.
545. **M260**: Raw I2C writes are not exposed as G-code.
546. **M261**: Raw I2C reads are not exposed as G-code.
547. **M280**: Use SET_SERVO SERVO=<name> ANGLE=<deg>.
548. **M281**: Servo limits are set in printer.cfg.
549. **M282**: Use SET_SERVO SERVO=<name> WIDTH=0 to release it.
550. **M290**: Use SET_GCODE_OFFSET Z_ADJUST=<mm> MOVE=1 (live Z offset).
551. **M301**: Run PID_CALIBRATE HEATER=extruder TARGET=<temp>, then SAVE_CONFIG.
552. **M302**: The cold extrusion limit is min_extrude_temp in printer.cfg.
553. **M303**: Use PID_CALIBRATE HEATER=<name> TARGET=<temp>.
554. **M304**: Run PID_CALIBRATE HEATER=heater_bed TARGET=<temp>, then SAVE_CONFIG.
555. **M305**: Thermistor settings are in printer.cfg (sensor_type).
556. **M306**: Model predictive control is not in stock Klipper; use PID_CALIBRATE.
557. **M350**: Microsteps are set per stepper in printer.cfg.
558. **M351**: Microstep pins are set in printer.cfg.
559. **M355**: Case light: use SET_LED or SET_PIN.
560. **M380**: Solenoids: use SET_PIN.
561. **M381**: Solenoids: use SET_PIN.
562. **M401**: Probe deploy: for a BLTouch use BLTOUCH_DEBUG COMMAND=pin_down.
563. **M402**: Probe stow: for a BLTouch use BLTOUCH_DEBUG COMMAND=pin_up.
564. **M403**: Multi-material settings belong in your MMU software.
565. **M404**: Filament width sensors use QUERY_FILAMENT_WIDTH.
566. **M405**: Use ENABLE_FILAMENT_WIDTH_SENSOR.
567. **M406**: Use DISABLE_FILAMENT_WIDTH_SENSOR.
568. **M407**: Use QUERY_FILAMENT_WIDTH.
569. **M410**: Use M112 for an emergency stop.
570. **M412**: Use SET_FILAMENT_SENSOR SENSOR=<name> ENABLE=<0|1>.
571. **M413**: Power-loss recovery isn't built into Klipper.
572. **M420**: Use BED_MESH_PROFILE LOAD=default.
573. **M421**: Single mesh points can't be set; probe again with BED_MESH_CALIBRATE.
574. **M422**: Z tilt points are z_positions in the [z_tilt] section.
575. **M423**: X twist compensation: AXIS_TWIST_COMPENSATION_CALIBRATE.
576. **M425**: Backlash compensation is not in Klipper.
577. **M428**: Use SET_GCODE_OFFSET.
578. **M430**: Power monitoring is not in Klipper.
579. **M500**: Use SAVE_CONFIG (it writes calibrated values into printer.cfg).
580. **M501**: Settings load from printer.cfg at start; use RESTART to reload.
581. **M502**: Edit printer.cfg and RESTART to go back to defaults.
582. **M503**: Open printer.cfg in the Files page (Config) to see the settings.
583. **M504**: Settings are checked when Klipper starts.
584. **M510**: Machine lock is not in Klipper.
585. **M511**: Machine lock is not in Klipper.
586. **M512**: Machine lock is not in Klipper.
587. **M524**: Use CANCEL_PRINT.
588. **M540**: Not needed: Klipper always stops on a triggered endstop when homing.
589. **M550**: The printer's name is set in the app.
590. **M552**: Networking is the host computer's job, not Klipper's.
591. **M553**: Networking is the host computer's job, not Klipper's.
592. **M554**: Networking is the host computer's job, not Klipper's.
593. **M569**: StealthChop and direction are set in printer.cfg (stealthchop_threshold, dir_pin).
594. **M575**: Serial speed is set in printer.cfg ([mcu] baud).
595. **M592**: Nonlinear extrusion is not in Klipper.
596. **M593**: Use SET_INPUT_SHAPER SHAPER_FREQ_X= SHAPER_FREQ_Y=.
597. **M603**: Filament change lengths belong in your M600 macro.
598. **M605**: Use SET_DUAL_CARRIAGE.
599. **M665**: Delta geometry is set in printer.cfg; use DELTA_CALIBRATE.
600. **M666**: Delta endstop adjustments come from DELTA_CALIBRATE.
601. **M672**: Duet smart effector settings are not in Klipper.
602. **M710**: Controller fan settings are in [controller_fan].
603. **M808**: Use SDCARD_LOOP_BEGIN / SDCARD_LOOP_END (needs [sdcard_loop]).
604. **M851**: Use PROBE_CALIBRATE, or Z_OFFSET_APPLY_PROBE after babystepping, then SAVE_CONFIG.
605. **M852**: Use SET_SKEW (needs [skew_correction]).
606. **M871**: Probe temperature compensation: TEMPERATURE_PROBE_CALIBRATE.
607. **M876**: Host prompts are handled by the app.
608. **M900**: Use SET_PRESSURE_ADVANCE ADVANCE=<value>.
609. **M906**: Use SET_TMC_CURRENT STEPPER=<name> CURRENT=<amps>.
610. **M907**: Use SET_TMC_CURRENT STEPPER=<name> CURRENT=<amps>.
611. **M908**: Digital potentiometers are not supported; use SET_TMC_CURRENT.
612. **M909**: Microstep settings are in printer.cfg.
613. **M910**: Microstep settings are in printer.cfg.
614. **M911**: Use DUMP_TMC STEPPER=<name> to see driver flags.
615. **M912**: Driver flags clear on FIRMWARE_RESTART.
616. **M913**: The hybrid threshold is stealthchop_threshold in printer.cfg.
617. **M914**: Sensorless homing threshold: driver_SGTHRS in printer.cfg (or SET_TMC_FIELD).
618. **M915**: Use SET_TMC_CURRENT, then home the Z axes against the top.
619. **M916**: TMC thermal tuning is not in Klipper.
620. **M917**: TMC current tuning is not in Klipper.
621. **M918**: TMC speed tuning is not in Klipper.
622. **M919**: TMC chopper timing is set in printer.cfg (driver_TOFF and friends).
623. **M928**: Klipper always logs to klippy.log; get it from Files (logs).
624. **M951**: Magnetic parking extruders need your own macros.
625. **M993**: Flash backup is not part of Klipper.
626. **M994**: Flash restore is not part of Klipper.
627. **M995**: Touch screen calibration is not part of Klipper.
628. **M997**: Update Klipper from the app's software updates, then FIRMWARE_RESTART.
629. **M999**: Use FIRMWARE_RESTART to recover from a shutdown.
630. **M7219**: MAX7219 displays are not supported.
631. **G5**: Bezier moves are not supported; slice with arcs or lines.
632. **G6**: Direct stepper moves: use FORCE_MOVE or MANUAL_STEPPER.
633. **G12**: Nozzle cleaning: use a CLEAN_NOZZLE macro.
634. **G20**: Klipper works in millimetres only; slice in mm.
635. **G26**: No built-in mesh validation pattern; print a first-layer test file.
636. **G27**: Use a PARK macro.
637. **G30**: Use PROBE (at the current position).
638. **G31**: Probe docking is handled by your probe macros.
639. **G32**: Probe undocking is handled by your probe macros.
640. **G33**: Use DELTA_CALIBRATE.
641. **G34**: Use Z_TILT_ADJUST (or QUAD_GANTRY_LEVEL).
642. **G35**: Use SCREWS_TILT_CALCULATE.
643. **G38.2**: Probing toward a workpiece is not supported; use PROBE.
644. **G38.3**: Probing toward a workpiece is not supported; use PROBE.
645. **G42**: Moving to a mesh point is not supported; use G1 with coordinates.
646. **G53**: Machine coordinates: use SET_GCODE_OFFSET X=0 Y=0 Z=0.
647. **G54**: Workspaces are not supported; use SET_GCODE_OFFSET.
648. **G60**: Use SAVE_GCODE_STATE NAME=<name>.
649. **G61**: Use RESTORE_GCODE_STATE NAME=<name> MOVE=1.
650. **G76**: Use TEMPERATURE_PROBE_CALIBRATE.
651. **G80**: Canned cycles are not supported.
652. **G425**: Use your tool change calibration macros.

### Error explanations (124)

653. **Not homed**: The printer doesn't know where the toolhead is. Home (G28) first, then try again.
654. **Move outside the build volume**: The move goes past the axis limits (position_min/position_max). Check the coordinates, relative vs absolute mode (G90/G91) and the G-code offset.
655. **Nozzle too cold to extrude**: Klipper refuses to extrude below min_extrude_temp (usually 170 °C). Heat the nozzle first.
656. **Extrude-only move too long**: A single extrude move is longer than max_extrude_only_distance. Extrude in smaller steps, or raise the limit in [extruder] for filament loading macros.
657. **Too much plastic for one move**: The file asks for more plastic than max_extrude_cross_section allows. Usually a slicer setting (very wide lines, wrong filament diameter); a priming blob in a start macro can trigger it too.
658. **Still moving**: The last move hasn't finished. Wait a moment and try again.
659. **Locked during a print**: Moving the toolhead would ruin the print, so the app blocks it. Pause or cancel first.
660. **Locked during a print**: Homing would ruin the print, so the app blocks it. Cancel the print first.
661. **Locked during a print**: Turning the motors off loses the position and ruins the print. Cancel the print first.
662. **Move queue overflow**: Too many tiny moves for the printer board to keep up. Lower the slicer's resolution (or enable arc fitting), and check the host isn't overloaded.
663. **Stepper timing error**: Klipper fell behind scheduling steps. Usually an overloaded host, very high speeds with tiny segments, or too high microsteps. Restart with FIRMWARE_RESTART and lower the load.
664. **Invalid speed**: A move has a speed (F) of zero or below. Check the G-code line that was sent.
665. **Probe never triggered**: The probe went all the way down without triggering. Check the probe works (QUERY_PROBE with and without a trigger), its wiring, and that the bed is in reach.
666. **Probe already triggered**: The probe reads as triggered before moving. Check QUERY_PROBE: a stuck pin, dirty sensor, inverted pin (^/!) or wiring fault.
667. **Probe readings disagree**: Repeated probes at one spot gave different heights. Clean the nozzle and bed, tighten the toolhead, and check with PROBE_ACCURACY.
668. **Endstop never triggered**: The axis moved its full length without hitting the endstop. Check the endstop switch and cable (QUERY_ENDSTOPS), or the sensorless homing sensitivity.
669. **Endstop stuck on**: The endstop still reads as pressed after backing off. Check QUERY_ENDSTOPS: a stuck switch, inverted pin or too short homing_retract_dist.
670. **Paper test already running**: A manual probe is still open. Finish it with ACCEPT or stop it with ABORT.
671. **Bed screws helper already running**: Finish the helper with ACCEPT/ADJUSTED or stop it with ABORT.
672. **Levelling getting worse**: Gantry levelling made things worse between tries. Check the probe is reliable and the Z motors move in the right direction, then try again.
673. **Levelling didn't settle**: The gantry couldn't be levelled within the retry limit. Check the probe and the Z motors, or raise retry_tolerance a little.
674. **Mesh profile not found**: That bed mesh profile doesn't exist. Probe a new mesh (BED_MESH_CALIBRATE) and save it.
675. **Mesh area invalid**: The [bed_mesh] mesh_min/mesh_max don't fit the probe's reach. Adjust them in printer.cfg.
676. **No probe configured**: This command needs a [probe] (or BLTouch/eddy) section in printer.cfg.
677. **Heater not heating fast enough**: Klipper stopped heating as a safety measure. Check the heater cartridge and its wiring, the thermistor seated in the block, a draught or fan cooling the block, or a silicone sock that fell off. FIRMWARE_RESTART to recover.
678. **Temperature reading out of range**: A temperature went past min_temp/max_temp, or the thermistor reads open or shorted. Check the thermistor and its cable; then FIRMWARE_RESTART.
679. **Thermocouple fault**: The thermocouple amplifier reports a fault: open thermocouple, short, or wiring. Check its connector.
680. **Temperature out of range**: That temperature is outside the heater's min_temp/max_temp in printer.cfg.
681. **Unknown heater**: No heater by that name. Names come from printer.cfg, e.g. extruder, heater_bed, heater_generic chamber.
682. **Unknown fan**: No fan by that name. Use the name from the [fan_generic name] section.
683. **Emergency stop**: The printer was stopped with M112. Check it's safe, then FIRMWARE_RESTART.
684. **Emergency stop**: The printer was stopped from an app or web page. Check it's safe, then FIRMWARE_RESTART.
685. **Printer is shut down**: Klipper stopped everything after an error (the message before this explains why). Fix the cause, then FIRMWARE_RESTART.
686. **Klipper isn't ready**: Klipper is starting, shut down or has a config error. Wait a moment, or check the message above and run FIRMWARE_RESTART.
687. **Klipper not connected**: Moonraker can't reach Klipper: it may be restarting or crashed. Wait, or restart Klipper from the printer menu.
688. **Printer busy**: Another print is running or paused. Finish or cancel it first.
689. **Timer too close**: The printer board missed its timing, usually because the host was too busy or the USB link stalled. Check CPU load and the USB cable, then FIRMWARE_RESTART.
690. **Timer in the past**: The board's scheduling fell behind (overload or a too-fast step rate). FIRMWARE_RESTART and lower the load or microsteps.
691. **Missed scheduling**: A pin event came too late: host overload or USB problems. Check the cable and host load, then FIRMWARE_RESTART.
692. **Lost the printer board**: Klipper stopped hearing from a board. Check its USB/CAN cable and power supply; electrical noise from motors can also cause it.
693. **Can't reach a printer board**: Klipper couldn't talk to a board at start. Check the serial path in [mcu], the cable, and that the board is powered and flashed.
694. **Board connection closed**: The link to a printer board dropped. Check the cable and power.
695. **Firmware mismatch**: The board's firmware doesn't match the Klipper version on the host. Reflash the board after updating Klipper.
696. **Board config can't be changed**: A board is shut down, so its config can't be sent. FIRMWARE_RESTART.
697. **Driver overheating**: A stepper driver is too hot. Check the electronics fan and driver current (run_current).
698. **Motor short circuit**: A driver detected a short in a motor or its cable. Power off and check the motor wiring.
699. **Driver undervoltage**: A driver saw its supply drop. Check the power supply and its connections.
700. **Stepper driver error**: A TMC driver reported a fault or reset (often power or wiring). Check with DUMP_TMC, then FIRMWARE_RESTART.
701. **Can't talk to a stepper driver**: Klipper can't reach a TMC driver: check it's seated, the motor power is on, and the uart/spi pins in printer.cfg.
702. **Accelerometer not answering**: Klipper can't read the accelerometer. Check its cable and the [adxl345]/[lis2dw] section (cs_pin, spi bus).
703. **Not enough measurements**: The resonance test didn't collect enough data. Check the accelerometer works (ACCELEROMETER_QUERY) and try again.
704. **Unknown command**: The printer doesn't have that command. It may be a Marlin-only code or a macro your config doesn't define. Check the command reference (?).
705. **Malformed command**: The command couldn't be read. Check spelling and spacing, e.g. SET_FAN_SPEED FAN=name SPEED=0.5.
706. **Missing or bad parameter**: A parameter is missing or isn't a number. Check the command's usage in the reference.
707. **Macro error**: A macro hit an error while running: often it reads a printer object or variable that doesn't exist. Check the macro in printer.cfg.
708. **Internal error**: Klipper hit an unexpected error running the command. The details are in klippy.log (Files, logs).
709. **Shell command problem**: The shell command extension failed or isn't installed. Check the [gcode_shell_command] section.
710. **SAVE_CONFIG conflict**: A value that SAVE_CONFIG wants to save is also set in an included file. Remove it from the included file, then SAVE_CONFIG again.
711. **Missing config setting**: A required setting is missing from printer.cfg. Add it to the section named in the message.
712. **Unknown config setting**: printer.cfg has a setting Klipper doesn't know (typo, or from another firmware). Remove or fix it.
713. **Unknown config section**: printer.cfg has a section Klipper doesn't know. Check the spelling or that the module is installed.
714. **Pin used twice**: Two sections use the same pin. Fix the pins in printer.cfg (or share it deliberately with a ! prefix where allowed).
715. **Invalid pin**: A pin name in printer.cfg is wrong for this board. Check the board's pin map.
716. **Config file missing**: Klipper can't open printer.cfg. Check the file exists and the path is right.
717. **Config error**: printer.cfg has a problem. The line above says where; fix it and RESTART.
718. **Unknown extruder**: There's no extruder by that name in printer.cfg.
719. **Board too slow while homing**: A toolhead or CAN board didn't answer in time during homing. Check the CAN cable and bus speed, and the host's load.
720. **Home before probing**: Probing needs the printer homed. Run G28 first.
721. **A print is using the file list**: Klipper is printing (or paused) from its file list. Finish or cancel that first.
722. **Already paused**: The print is already paused. Resume or cancel it.
723. **Not paused**: Resume only works on a paused print.
724. **Can't open the print file**: Klipper couldn't open that file. It may have been moved, renamed or deleted; refresh the file list.
725. **Object not found**: That object isn't in this print. Objects only exist when the slicer labels them (label objects).
726. **Missing config section**: The command needs a part of printer.cfg that isn't there (for example [probe] or [adxl345]).
727. **Unknown board name in a pin**: A pin like "toolhead:PA1" names a board that isn't defined. Check the [mcu name] sections.
728. **Reserved pin**: That pin is used by the board itself (USB, serial). Pick another pin.
729. **printer.cfg is damaged**: The config doesn't start with a [section]. Check the top of printer.cfg (or an included file).
730. **Config value out of range**: A printer.cfg setting is outside what Klipper allows. The message names the option and the limit.
731. **Bad config value**: A printer.cfg setting couldn't be read (a typo, or text where a number belongs).
732. **Not an allowed value**: A setting has a value Klipper doesn't accept (for example an unknown sensor_type). Check the spelling.
733. **Board not found**: Klipper can't open the board's serial port. Check the [mcu] serial path (ls /dev/serial/by-id/) and the USB cable.
734. **CAN bus problem**: Something is wrong on the CAN bus: the board id, the bus speed, the termination resistor or the cable.
735. **Update running**: The printer is updating its software. Wait for it to finish.
736. **Can't start the print**: The printer isn't ready to start: it may be printing, paused, or Klipper isn't ready.
737. **Camera problem**: The camera stopped answering. The app retries by itself; if it keeps failing, restart the camera service on the printer.
738. **Slicer not reachable**: Slicing runs on your home bridge. Check the bridge is on and paired (printer settings).
739. **Local network access is off**: The system is blocking the app from your home network. Allow Local Network for Printer Hub in the system settings.
740. **Connection dropped**: The connection was cut part-way, often by Wi-Fi or a restart. Try again.
741. **Printer hung up**: The printer closed the connection early; it may be restarting. Try again in a moment.
742. **Unexpected answer**: The address answered with something that isn't Moonraker (often a web page). Check the port: usually 7125.
743. **Request refused**: Moonraker didn't accept the request; a value may be missing or wrong.
744. **Moonraker error**: Moonraker hit an error. Its log (moonraker.log) has the details.
745. **Moonraker is starting**: Moonraker isn't ready yet, usually right after a restart. Wait a moment.
746. **Network error**: The request didn't get through. Check the printer is on and on your network.
747. **Probe can't reach there**: The point is outside where the probe can reach (the probe sits beside the nozzle). Adjust mesh_min/mesh_max or the probe points.
748. **Eddy probe not calibrated**: Run PROBE_EDDY_CURRENT_CALIBRATE before using the eddy probe.
749. **Mesh problem**: The bed mesh doesn't fit the current setup; probe a new one with BED_MESH_CALIBRATE.
750. **Resonance test failed**: Input shaper calibration stopped. Check the accelerometer (ACCELEROMETER_QUERY) and that nothing blocks the toolhead.
751. **Filament sensor triggered**: The filament sensor reported no filament. Load filament or check the sensor, then resume.
752. **Filament jam**: The motion sensor saw no filament movement: a jam or tangle. Clear it and resume.
753. **Chamber heater problem**: The chamber heater reported a problem. Check its sensor and wiring.
754. **Macro not found**: That macro isn't defined in this printer's config.
755. **Macro calls itself**: A macro calls itself (often an override without rename_existing). Check the macro.
756. **Macro override problem**: Overriding a built-in command needs rename_existing in the macro.
757. **Board not ready**: A printer board isn't ready yet. Wait, or run FIRMWARE_RESTART.
758. **USB problem**: The USB link to a board dropped. Try another cable or port, and keep USB cables away from motor wires.
759. **Power too low**: Something reported low voltage (often the host computer's power supply). Use a stronger supply.
760. **Host is throttling**: The printer's computer slowed itself down (heat or low power), which can cause timing errors. Cool it or use a better supply.
761. **Host out of memory**: The printer's computer ran out of memory. Close extra services or restart it.
762. **Needs an API key**: The printer wants an API key. Add it in the printer's settings (from Moonraker's [authorization] or the web UI).
763. **Not allowed**: Moonraker refused the request. Add this device's network to trusted_clients in moonraker.conf, or use an API key.
764. **Not found**: The file or feature isn't there. It may have been moved or deleted, or this printer's Moonraker doesn't have that component.
765. **File too large**: The upload is bigger than Moonraker accepts (max_upload_size in moonraker.conf).
766. **Disk full**: The printer's storage is full. Delete old files or timelapses (Files, Tidy up).
767. **Connection refused**: Something is at that address but Moonraker isn't answering on that port. Check the port (usually 7125, or 4408/80 on some printers) and that Moonraker is running.
768. **Can't reach the printer**: The printer isn't on the network you're on. Check it's on and on the same Wi-Fi, or use the relay when away.
769. **Name not found**: The printer's host name didn't resolve. Use its IP address instead.
770. **Secure connection failed**: The secure (https) connection failed. Use http for printers on your home network.
771. **No answer in time**: The printer didn't answer quickly enough. It may be busy, restarting or on a weak connection; try again.
772. **Disconnected**: The app lost its connection to the printer. It reconnects by itself; check the printer is on.
773. **Update blocked**: The software folder has local changes, so the updater won't touch it. Repair it from the update manager on the printer's web page.
774. **Spoolman problem**: Moonraker couldn't reach Spoolman. Check the [spoolman] server address in moonraker.conf and that Spoolman is running.
775. **Power device problem**: That power device isn't set up in moonraker.conf ([power] sections).
776. **Filament ran out**: The filament sensor saw no filament. Load new filament, then resume.

### Filament guide (100)

777. **PLA** (PLA): nozzle 190–220 °C, bed 50–65 °C, dry 45 °C for 6 h. The easy default. Full part cooling; keep the door open.
778. **PLA+** (PLA): nozzle 200–230 °C, bed 55–65 °C, dry 45 °C for 6 h. Tougher PLA blend; a little hotter than plain PLA.
779. **High-speed PLA** (PLA): nozzle 210–240 °C, bed 55–65 °C, dry 45 °C for 6 h. Flows faster; run it hotter when printing fast.
780. **Matte PLA** (PLA): nozzle 200–225 °C, bed 55–65 °C, dry 45 °C for 6 h. Chalky finish; slightly more brittle.
781. **Silk PLA** (PLA): nozzle 200–230 °C, bed 55–65 °C, dry 45 °C for 6 h. Shiny; print slower and hotter for the best sheen. Weak layer bonds.
782. **Dual-colour silk PLA** (PLA): nozzle 205–230 °C, bed 55–65 °C, dry 45 °C for 6 h. Co-extruded colours; the look depends on the angle of the walls.
783. **Rainbow PLA** (PLA): nozzle 195–225 °C, bed 55–65 °C, dry 45 °C for 6 h. Colour changes along the spool; bigger parts show more of it.
784. **Translucent PLA** (PLA): nozzle 195–220 °C, bed 55–65 °C, dry 45 °C for 6 h. Fewer walls and no infill look clearest.
785. **Sparkle PLA** (PLA): nozzle 195–220 °C, bed 55–65 °C, dry 45 °C for 6 h. Glitter hides layer lines; mildly abrasive over time.
786. **Marble PLA** (PLA): nozzle 195–220 °C, bed 55–65 °C, dry 45 °C for 6 h. Speckled stone look; prints like PLA.
787. **Wood PLA** (PLA): nozzle 190–220 °C, bed 50–60 °C, dry 45 °C for 6 h. Use a 0.6 mm nozzle to avoid clogs; hotter gives darker wood.
788. **Glow PLA** (PLA): nozzle 200–225 °C, bed 55–65 °C, dry 45 °C for 6 h. The glow powder wears brass nozzles quickly.
789. **Metal-filled PLA** (PLA): nozzle 195–220 °C, bed 50–60 °C, dry 45 °C for 6 h. Heavy and abrasive; polish for a metal look.
790. **PLA-CF** (PLA): nozzle 210–240 °C, bed 55–65 °C, dry 50 °C for 6 h. Stiff, matte, abrasive.
791. **PLA-GF** (PLA): nozzle 210–240 °C, bed 55–65 °C, dry 50 °C for 6 h. Glass fibre: stiff, abrasive.
792. **Tough PLA** (PLA): nozzle 205–230 °C, bed 55–65 °C, dry 45 °C for 6 h. Impact-modified; less brittle than PLA.
793. **Heat-resistant PLA** (PLA): nozzle 205–230 °C, bed 55–65 °C, dry 50 °C for 6 h. Anneal after printing for heat resistance; parts shrink a little.
794. **Lightweight PLA** (PLA): nozzle 210–260 °C, bed 55–65 °C, dry 45 °C for 6 h. Foams when hot: higher temperature and lower flow make lighter parts.
795. **Recycled PLA** (PLA): nozzle 195–220 °C, bed 55–65 °C, dry 45 °C for 6 h. Colour and diameter can vary more between spools.
796. **Conductive PLA** (PLA): nozzle 210–230 °C, bed 55–65 °C, dry 45 °C for 6 h. Carbon-filled and brittle; for touch pads and low currents.
797. **Magnetic iron PLA** (PLA): nozzle 195–220 °C, bed 55–65 °C, dry 45 °C for 6 h. Iron powder rusts when wet; abrasive.
798. **Stone PLA** (PLA): nozzle 195–220 °C, bed 55–65 °C, dry 45 °C for 6 h. Mineral filler; use 0.6 mm or bigger.
799. **Cork PLA** (PLA): nozzle 200–220 °C, bed 50–60 °C, dry 45 °C for 6 h. Cork filler; use a 0.6 mm nozzle.
800. **Ceramic-filled PLA** (PLA): nozzle 200–225 °C, bed 55–65 °C, dry 45 °C for 6 h. Mineral look; abrasive.
801. **PETG** (PETG): nozzle 225–250 °C, bed 70–85 °C, dry 65 °C for 6 h. Tough and a bit flexible. Less fan than PLA; use glue or a textured plate, it sticks hard to smooth PEI.
802. **PETG HF** (PETG): nozzle 230–260 °C, bed 70–80 °C, dry 65 °C for 6 h. High-flow PETG for fast printing.
803. **Matte PETG** (PETG): nozzle 230–250 °C, bed 70–80 °C, dry 65 °C for 6 h. Low-gloss PETG.
804. **Translucent PETG** (PETG): nozzle 225–245 °C, bed 70–80 °C, dry 65 °C for 6 h. Clearest with slow speed and no infill.
805. **PETG-CF** (PETG): nozzle 240–270 °C, bed 70–85 °C, dry 65 °C for 8 h. Stiff, matte, abrasive.
806. **PETG-GF** (PETG): nozzle 240–270 °C, bed 70–85 °C, dry 65 °C for 8 h. Glass fibre: stiff, abrasive.
807. **PETG ESD** (PETG): nozzle 240–260 °C, bed 70–85 °C, dry 65 °C for 8 h. Static-dissipative for electronics.
808. **rPETG** (PETG): nozzle 225–250 °C, bed 70–80 °C, dry 65 °C for 6 h. Recycled PETG.
809. **PCTG** (PETG): nozzle 240–265 °C, bed 70–90 °C, dry 65 °C for 6 h. Clearer and tougher than PETG.
810. **CPE** (PETG): nozzle 240–260 °C, bed 70–85 °C, dry 65 °C for 6 h. Co-polyester; chemical resistant.
811. **CPE HT** (PETG): nozzle 270–290 °C, bed 90–100 °C, dry 65 °C for 6 h. High-temperature co-polyester.
812. **PET** (PET): nozzle 240–270 °C, bed 70–85 °C, dry 65 °C for 6 h. Rigid; dries slowly, keep it sealed.
813. **PET-CF** (PET): nozzle 270–300 °C, bed 70–100 °C, dry 80 °C for 8 h. Very stiff, low warp; abrasive.
814. **PET-GF** (PET): nozzle 270–300 °C, bed 70–100 °C, dry 80 °C for 8 h. Stiff; abrasive.
815. **Support PLA** (Support): nozzle 200–225 °C, bed 55–65 °C, dry 45 °C for 6 h. Breakaway interface for PLA parts.
816. **Support PETG** (Support): nozzle 235–255 °C, bed 70–80 °C, dry 65 °C for 6 h. Breakaway interface for PETG parts.
817. **ABS** (ABS): nozzle 240–260 °C, bed 90–110 °C, dry 80 °C for 4 h. Warps without a warm enclosure. Low fan. Fumes: ventilate.
818. **ABS+** (ABS): nozzle 240–260 °C, bed 90–110 °C, dry 80 °C for 4 h. Easier ABS blend; still needs an enclosure.
819. **ABS-GF** (ABS): nozzle 250–270 °C, bed 90–110 °C, dry 80 °C for 4 h. Less warping, stiffer; abrasive.
820. **ABS-CF** (ABS): nozzle 250–270 °C, bed 90–110 °C, dry 80 °C for 4 h. Stiff and matte; abrasive.
821. **ABS ESD** (ABS): nozzle 250–270 °C, bed 95–110 °C, dry 80 °C for 4 h. Static-dissipative.
822. **ABS-FR** (ABS): nozzle 245–265 °C, bed 95–110 °C, dry 80 °C for 4 h. Flame retardant.
823. **ASA** (ASA): nozzle 240–265 °C, bed 90–110 °C, dry 80 °C for 4 h. UV-stable ABS cousin for outdoor parts. Enclosure, low fan.
824. **ASA-CF** (ASA): nozzle 250–270 °C, bed 90–110 °C, dry 80 °C for 4 h. Stiff outdoor material; abrasive.
825. **ASA-GF** (ASA): nozzle 250–270 °C, bed 90–110 °C, dry 80 °C for 4 h. Stiff outdoor material; abrasive.
826. **Lightweight ASA** (ASA): nozzle 230–270 °C, bed 90–105 °C, dry 80 °C for 4 h. Foaming ASA for light parts (RC planes).
827. **HIPS** (HIPS): nozzle 230–250 °C, bed 90–110 °C, dry 70 °C for 4 h. Light; dissolves in limonene, so it doubles as ABS support.
828. **PMMA** (Acrylic): nozzle 240–260 °C, bed 90–110 °C, dry 80 °C for 4 h. Acrylic: clear and hard, brittle.
829. **PC** (PC): nozzle 260–300 °C, bed 100–120 °C, dry 80 °C for 8 h. Very tough and heat resistant. Hot enclosure; warps a lot.
830. **PC-ABS** (PC): nozzle 250–280 °C, bed 100–115 °C, dry 80 °C for 6 h. Easier than pure PC; tough.
831. **PC-CF** (PC): nozzle 270–300 °C, bed 100–120 °C, dry 80 °C for 8 h. Stiff and heat resistant; abrasive.
832. **PC-PBT** (PC): nozzle 250–270 °C, bed 90–110 °C, dry 80 °C for 6 h. Chemical-resistant PC blend.
833. **PC-FR** (PC): nozzle 260–290 °C, bed 100–120 °C, dry 80 °C for 8 h. Flame-retardant PC.
834. **PA6** (Nylon): nozzle 250–280 °C, bed 70–100 °C, dry 80 °C for 12 h. Very tough; soaks up moisture fast. Dry before every print, glue stick on the plate.
835. **PA12** (Nylon): nozzle 240–270 °C, bed 70–90 °C, dry 80 °C for 8 h. Absorbs less water than PA6.
836. **PA11** (Nylon): nozzle 240–270 °C, bed 70–90 °C, dry 80 °C for 8 h. Bio-based nylon; flexible and tough.
837. **PA-CF** (Nylon): nozzle 260–290 °C, bed 80–100 °C, dry 80 °C for 12 h. Stiff, strong, low warp; abrasive.
838. **PA6-CF** (Nylon): nozzle 270–300 °C, bed 80–100 °C, dry 80 °C for 12 h. Stiff and heat resistant; abrasive.
839. **PA6-GF** (Nylon): nozzle 260–290 °C, bed 80–100 °C, dry 80 °C for 12 h. Tough and stiff; abrasive.
840. **PA12-CF** (Nylon): nozzle 250–280 °C, bed 80–100 °C, dry 80 °C for 10 h. Stiff, absorbs less water; abrasive.
841. **PAHT-CF** (Nylon): nozzle 280–310 °C, bed 90–110 °C, dry 80 °C for 12 h. High-temperature nylon; abrasive.
842. **PPA-CF** (Nylon): nozzle 290–320 °C, bed 100–120 °C, dry 100 °C for 8 h. Very stiff and heat resistant; abrasive.
843. **PPA-GF** (Nylon): nozzle 290–320 °C, bed 100–120 °C, dry 100 °C for 8 h. Heat resistant; abrasive.
844. **PPS** (Engineering): nozzle 300–320 °C, bed 100–120 °C, dry 100 °C for 8 h. Chemical and flame resistant.
845. **PPS-CF** (Engineering): nozzle 310–340 °C, bed 110–130 °C, dry 100 °C for 8 h. Needs an all-metal high-temperature hotend; abrasive.
846. **PBT** (Engineering): nozzle 240–270 °C, bed 80–100 °C, dry 80 °C for 6 h. Chemical resistant.
847. **POM** (Engineering): nozzle 210–230 °C, bed 100–130 °C, dry 80 °C for 4 h. Slippery (gears); very hard to stick to the bed.
848. **PVDF** (Engineering): nozzle 240–260 °C, bed 90–110 °C, dry 80 °C for 6 h. Chemical-resistant fluoropolymer.
849. **PP** (Polyolefin): nozzle 220–250 °C, bed 80–100 °C, dry 55 °C for 6 h. Light and chemical resistant; sticks only to PP tape or special sheets.
850. **PP-GF** (Polyolefin): nozzle 230–260 °C, bed 80–100 °C, dry 55 °C for 6 h. Stiffer PP; abrasive.
851. **PP-CF** (Polyolefin): nozzle 230–260 °C, bed 80–100 °C, dry 55 °C for 6 h. Stiffer PP; abrasive.
852. **HDPE** (Polyolefin): nozzle 230–260 °C, bed 90–110 °C, dry 55 °C for 6 h. Waxy; warps and sticks poorly.
853. **PEI 9085** (High temp): nozzle 350–380 °C, bed 140–160 °C, dry 150 °C for 4 h. Needs a 400 °C hotend and a hot chamber; most hobby printers can't.
854. **PEI 1010** (High temp): nozzle 370–400 °C, bed 150–180 °C, dry 150 °C for 4 h. Needs an industrial-class printer.
855. **PEEK** (High temp): nozzle 380–420 °C, bed 120–150 °C, dry 150 °C for 4 h. Needs an industrial-class printer.
856. **PEKK** (High temp): nozzle 350–380 °C, bed 120–140 °C, dry 150 °C for 4 h. Needs an industrial-class printer.
857. **TPU 95A** (Flexible): nozzle 210–240 °C, bed 40–60 °C, dry 55 °C for 6 h. Flexible. Slow down (about 30 mm/s or less), low retraction.
858. **TPU 90A** (Flexible): nozzle 215–235 °C, bed 40–60 °C, dry 55 °C for 6 h. Softer than 95A; slower still.
859. **TPU 85A** (Flexible): nozzle 215–235 °C, bed 40–60 °C, dry 55 °C for 6 h. Very soft; direct drive only, very slow.
860. **TPU 64D** (Flexible): nozzle 220–240 °C, bed 40–60 °C, dry 55 °C for 6 h. Firm flexible; easier than soft TPU.
861. **High-speed TPU** (Flexible): nozzle 220–240 °C, bed 40–60 °C, dry 55 °C for 6 h. TPU made for faster printing.
862. **Foaming TPU** (Flexible): nozzle 220–260 °C, bed 40–60 °C, dry 55 °C for 6 h. Hotter = softer and lighter.
863. **TPU-CF** (Flexible): nozzle 220–245 °C, bed 40–60 °C, dry 55 °C for 6 h. Firmer TPU; abrasive.
864. **TPE** (Flexible): nozzle 210–230 °C, bed 40–60 °C, dry 55 °C for 6 h. Rubber-like; slow and with almost no retraction.
865. **TPC** (Flexible): nozzle 220–240 °C, bed 50–70 °C, dry 55 °C for 6 h. Flexible co-polyester.
866. **PEBA** (Flexible): nozzle 220–245 °C, bed 40–60 °C, dry 60 °C for 6 h. Springy, very light.
867. **PVA** (Support): nozzle 185–215 °C, bed 45–60 °C, dry 50 °C for 8 h. Water-soluble support; keep it very dry.
868. **BVOH** (Support): nozzle 200–220 °C, bed 55–70 °C, dry 50 °C for 8 h. Water-soluble, dissolves faster than PVA.
869. **Breakaway support** (Support): nozzle 220–240 °C, bed 55–80 °C, dry 55 °C for 6 h. Snaps off PLA/PETG/ABS parts.
870. **Support for PA/PET** (Support): nozzle 250–280 °C, bed 70–100 °C, dry 80 °C for 8 h. Interface support for nylon and PET.
871. **PHA** (Bio): nozzle 180–210 °C, bed 50–60 °C, dry 45 °C for 6 h. Biodegradable; a little flexible.
872. **PCL** (Bio): nozzle 60–100 °C, bed 0–30 °C, dry 35 °C for 6 h. Melts in hot water; for 3D pens and moulding.
873. **Copper fill** (Metal fill): nozzle 200–220 °C, bed 50–60 °C, dry 45 °C for 6 h. Very heavy; polishes to a copper shine.
874. **Bronze fill** (Metal fill): nozzle 200–220 °C, bed 50–60 °C, dry 45 °C for 6 h. Very heavy; polishes to a bronze shine.
875. **Steel fill** (Metal fill): nozzle 200–220 °C, bed 50–60 °C, dry 45 °C for 6 h. Heavy; can rust.
876. **316L sinterable** (Metal fill): nozzle 230–250 °C, bed 90–110 °C, dry 60 °C for 4 h. Printed, then sintered by a service; very abrasive.

### Glossary (377)

877. **Nozzle**: The small metal tip the melted plastic comes out of. Common sizes are 0.4 mm and 0.6 mm.
878. **Hotend**: The heated assembly that melts filament: heater, thermistor, heat block, heat break and nozzle.
879. **Heat block**: The metal block that holds the heater cartridge, thermistor and nozzle.
880. **Heat break**: The thin tube between the hot and cold parts of the hotend; it stops heat creeping up.
881. **Heat creep**: Heat travelling up the heat break so filament softens too early and jams. Often a failed hotend fan.
882. **Heater cartridge**: The resistor that heats the heat block.
883. **Thermistor**: A temperature sensor whose resistance changes with heat. Wrong type in the config means wrong readings.
884. **Thermocouple**: A temperature sensor for high temperatures, read through an amplifier board.
885. **PT1000**: A platinum temperature sensor, accurate at high temperatures.
886. **Silicone sock**: A cover for the heat block that keeps temperatures steady and plastic off the block.
887. **Extruder**: The motor and gears that push filament into the hotend. In Klipper, [extruder] also means the hotend heater.
888. **Direct drive**: The extruder sits on the toolhead, right above the hotend. Good for flexible filament.
889. **Bowden**: The extruder sits on the frame and pushes filament through a long PTFE tube to the hotend.
890. **PTFE tube**: The slippery white tube that guides filament.
891. **Toolhead**: Everything that moves with the nozzle: hotend, extruder, fans, probe.
892. **Part cooling fan**: The fan that blows on the freshly printed plastic. Strong for PLA, gentle for ABS.
893. **Hotend fan**: The fan that keeps the top of the hotend cool. It must always run when the hotend is hot.
894. **Auxiliary fan**: An extra side fan that cools the print from further away (common on enclosed printers).
895. **Chamber**: The enclosed space around the print. A warm chamber stops ABS, ASA and nylon warping.
896. **Chamber heater**: A heater that warms the enclosure for engineering materials.
897. **Build plate**: The surface the print is made on. Also called bed or print sheet.
898. **Heated bed**: A bed with a heater so the first layer sticks and the print warps less.
899. **PEI**: A plastic sheet on many beds. Smooth PEI gives a glossy bottom; textured PEI gives grip and a rough look.
900. **Spring steel sheet**: A flexible magnetic plate; bend it to pop prints off.
901. **Glass bed**: A flat glass plate. Very flat but needs glue or a heated bed for grip.
902. **Gantry**: The frame that carries the toolhead across the printer.
903. **Linear rail**: A precise steel rail with a bearing block that axes run on.
904. **Lead screw**: A threaded rod that turns to move an axis, usually Z.
905. **Belt**: Rubber toothed belts that move X and Y. Tension matters for accuracy.
906. **Idler**: A pulley that guides a belt without driving it.
907. **Stepper motor**: A motor that moves in exact small steps; every axis and the extruder have one.
908. **Stepper driver**: The chip that powers a stepper motor (TMC2209, TMC5160 and so on).
909. **Microstepping**: Dividing each full motor step into smaller steps for smoother motion.
910. **Endstop**: A switch or sensor that tells the printer where an axis begins.
911. **Sensorless homing**: Homing by sensing the motor stall instead of a switch.
912. **Probe**: A sensor that measures the bed's height at points (BLTouch, inductive, eddy-current, load cell).
913. **BLTouch**: A popular probe with a small pin that taps the bed.
914. **Inductive probe**: A probe that senses metal beds without touching them.
915. **Eddy-current probe**: A fast contactless probe that can scan the whole bed while moving.
916. **Load cell**: A weight sensor; some printers use it to feel the nozzle touching the bed.
917. **Accelerometer**: A sensor (ADXL345, LIS2DW) that measures vibration for input shaping.
918. **Filament sensor**: A switch or encoder that notices when filament runs out or stops moving.
919. **Mainboard**: The printer's control board (also called MCU in Klipper).
920. **MCU**: Microcontroller: a printer board that Klipper drives. Printers can have several (toolhead, chamber).
921. **Host**: The computer that runs Klipper and Moonraker (a Raspberry Pi or the printer's built-in computer).
922. **CAN bus**: A two-wire link that connects a toolhead board to the host.
923. **PSU**: The power supply.
924. **Enclosure**: A box around the printer that keeps heat in and draughts out.
925. **HEPA filter**: A fine filter that catches particles from the printer's exhaust.
926. **Carbon filter**: A filter that absorbs fumes (VOCs) from ABS and similar materials.
927. **Hardened nozzle**: A steel or coated nozzle that survives abrasive filaments (carbon or glass fibre, glow, metal).
928. **Brass nozzle**: The default nozzle: heats well, wears quickly with abrasive filaments.
929. **High-flow hotend**: A hotend with a longer melt zone so it can melt plastic faster.
930. **Wiper**: A brush or rubber strip the nozzle wipes on to clean it.
931. **Purge bucket**: A place at the edge of the bed where the printer dumps purged plastic.
932. **Multi-material unit**: A box that switches between several filaments (CFS on Creality, AMS, MMU).
933. **CFS**: Creality Filament System: the K2 Plus's multi-spool box that switches filaments automatically.
934. **IDEX**: Independent dual extruders: two toolheads that can print separately or mirror each other.
935. **Tool changer**: A printer that swaps whole toolheads, like the Snapmaker U1.
936. **Spool holder**: Where the filament spool sits while printing.
937. **Dry box**: A sealed box (often heated) that keeps filament dry while printing.
938. **Klipper**: The firmware: the host computes the motion and the boards just follow it.
939. **Moonraker**: The service that lets apps like this one talk to Klipper over the network.
940. **Mainsail**: A web interface for Klipper.
941. **Fluidd**: A web interface for Klipper.
942. **Crowsnest**: The service that streams the printer's camera.
943. **Klippy**: Klipper's host program. "Klippy not ready" means it is starting or stopped on an error.
944. **printer.cfg**: Klipper's main configuration file.
945. **moonraker.conf**: Moonraker's configuration file.
946. **klippy.log**: Klipper's log; the full story of any error.
947. **Macro**: A named list of G-code commands defined in printer.cfg ([gcode_macro]).
948. **PRINT_START**: The usual name of the start-of-print macro that heats, homes and primes.
949. **Jinja**: The template language Klipper macros use for variables and logic.
950. **SAVE_CONFIG**: The command that writes calibrated values into printer.cfg and restarts Klipper.
951. **FIRMWARE_RESTART**: Restarts Klipper and its boards; clears a shutdown.
952. **Shutdown**: Klipper stopping everything after an error. Fix the cause, then FIRMWARE_RESTART.
953. **Virtual SD card**: Klipper's folder of print files (gcodes).
954. **Update manager**: Moonraker's updater for Klipper, Moonraker, web interfaces and the system.
955. **Spoolman**: A spool inventory service that Moonraker can track filament use with.
956. **Timelapse**: A video made from one picture per layer (moonraker-timelapse).
957. **Trusted clients**: Networks Moonraker lets in without an API key.
958. **API key**: A password-like key an app sends so Moonraker lets it in.
959. **Websocket**: The live connection that carries temperatures and progress to the app.
960. **mDNS**: Finding devices by name on the local network (printer.local).
961. **Relay**: Printer Hub's way of reaching your printers when you're away from home, through your home bridge.
962. **Bridge**: The small Printer Hub service at home that relays the app to your printers when away.
963. **Firmware**: The software running on the printer's boards.
964. **Kinematics**: How the motors map to movement: cartesian, CoreXY, delta.
965. **CoreXY**: A design where two motors drive X and Y together through crossed belts; fast and light.
966. **Cartesian**: A design with one motor per axis, often with the bed moving in Y ("bed slinger").
967. **Bed slinger**: A printer whose bed moves back and forth (Y axis).
968. **Delta**: A round printer with three arms; very fast vertical motion.
969. **Exclude object**: Stopping one object mid-print while the others carry on.
970. **G-code**: The text instructions a printer follows: moves, temperatures, fan speeds.
971. **Slicer**: The program that turns a 3D model into G-code (Orca Slicer, PrusaSlicer, Cura).
972. **Slicing**: Cutting a model into layers and paths for the printer.
973. **STL**: A common 3D model file made of triangles.
974. **3MF**: A 3D model file that can also carry colours, plates and settings.
975. **STEP**: A precise CAD file format; most slicers can import it.
976. **Thumbnail**: A small preview picture the slicer stores inside the G-code file.
977. **Plate**: One bed's worth of objects in the slicer.
978. **Layer height**: How thick each layer is. Thinner looks smoother but takes longer.
979. **First layer**: The bottom layer; it decides whether the print sticks.
980. **Line width**: How wide each extruded line is, usually about the nozzle size.
981. **Perimeter**: The outline walls of each layer (also "wall" or "shell").
982. **Infill**: The pattern inside a part. More infill is stronger and heavier.
983. **Infill density**: How full the inside is, in percent.
984. **Top layers**: Solid layers that close the top of a part.
985. **Bottom layers**: Solid layers at the bottom of a part.
986. **Ironing**: A final pass with the hot nozzle that smooths top surfaces.
987. **Supports**: Temporary structures under overhangs, removed after printing.
988. **Tree supports**: Branch-like supports that touch the part in fewer places.
989. **Support interface**: The dense layers between support and part; can be a different material.
990. **Overhang**: A part of the model that sticks out over nothing.
991. **Bridging**: A span printed across a gap between two supports.
992. **Brim**: Extra lines around the first layer that help it stick and stop corners lifting.
993. **Skirt**: A loop printed around the part (not touching) to prime the nozzle.
994. **Raft**: A thick base printed under the part; rarely needed on a good bed.
995. **Seam**: Where each layer's outline starts and ends; it shows as a line or zit.
996. **Retraction**: Pulling filament back before travel moves to stop oozing and strings.
997. **Travel move**: A move without extruding, from one place to another.
998. **Z hop**: Lifting the nozzle a little before travel moves so it doesn't hit the print.
999. **Wipe**: Moving the nozzle along the wall while retracting to clean off ooze.
1000. **Coasting**: Stopping extrusion just before the end of a line to use up the pressure.
1001. **Flow**: How much plastic is pushed, as a percentage of the calculated amount.
1002. **Flow rate**: Same as flow; also the volume per second the hotend melts (mm³/s).
1003. **Volumetric speed**: Melted plastic per second (mm³/s). Every hotend and filament has a limit.
1004. **Extrusion multiplier**: A slicer factor for flow, tuned per filament.
1005. **Pressure advance**: Klipper pushes a little extra when speeding up and a little less when slowing down, for sharp corners.
1006. **Input shaping**: Klipper cancels the printer's vibrations so fast prints don't show ripples.
1007. **Resonance**: A frequency at which the printer's frame shakes; input shaping counters it.
1008. **Ringing**: Ripples after corners caused by vibration (also ghosting).
1009. **Acceleration**: How quickly the toolhead speeds up, in mm/s².
1010. **Jerk**: Marlin's instant speed change at corners; Klipper uses square corner velocity instead.
1011. **Square corner velocity**: The speed Klipper allows at a 90° corner.
1012. **Max velocity**: The fastest the toolhead may move.
1013. **Feed rate**: Speed in G-code, in mm per minute (F).
1014. **Speed factor**: A live percentage that speeds up or slows down the whole print (M220).
1015. **Arc fitting**: Replacing many short lines with G2/G3 arcs to shrink files.
1016. **Adaptive mesh**: Probing only the bed area the print uses, to save time.
1017. **Adaptive purge**: A priming line drawn right next to the print.
1018. **Purge line**: A line of plastic drawn before printing to prime the nozzle.
1019. **Prime tower**: A tower printed beside multi-colour prints to clean the nozzle after each change.
1020. **Purge volume**: How much plastic is flushed when changing colour.
1021. **Flushing**: Pushing out the old colour after a filament change.
1022. **Filament change**: Swapping filament mid-print, by hand (M600) or by a multi-material unit.
1023. **Estimated time**: The slicer's guess at the print time.
1024. **Object**: One separate part on the plate.
1025. **Sequential printing**: Printing objects one after another instead of layer by layer.
1026. **Vase mode**: One continuous spiral wall with no seams (spiralize).
1027. **Fuzzy skin**: Random jitter on outer walls for a textured look.
1028. **Variable layer height**: Thinner layers where detail is needed, thicker elsewhere.
1029. **Modifier**: A shape in the slicer that changes settings in one area.
1030. **Homing**: Moving each axis to its endstop so the printer knows where it is.
1031. **Z offset**: The distance between the probe trigger point and the nozzle touching the bed.
1032. **Live Z / babystep**: Nudging the nozzle height while printing to perfect the first layer.
1033. **Bed mesh**: A height map of the bed; Klipper follows it so the first layer is even.
1034. **Mesh profile**: A saved bed mesh you can load later.
1035. **Bed levelling**: Adjusting the bed (or the mesh) so the nozzle is the same height everywhere.
1036. **Tramming**: Physically adjusting bed screws or gantry so the bed is square to the nozzle.
1037. **Paper test**: Lowering the nozzle until it just grips a sheet of paper to set height.
1038. **Screws tilt**: Klipper probes at each bed screw and tells you how far to turn it.
1039. **Z tilt**: Levelling the bed or gantry with two or three independent Z motors.
1040. **Quad gantry level**: Levelling a gantry carried by four Z motors.
1041. **PID tuning**: Teaching a heater how hard to heat so the temperature stays steady.
1042. **Rotation distance**: How far an axis or the extruder moves per motor turn; Klipper's steps per mm.
1043. **E-steps**: Marlin's extruder steps per mm; in Klipper it's rotation_distance.
1044. **Flow calibration**: Printing tests to find the right flow for a filament.
1045. **Temperature tower**: A test print with each section at a different temperature.
1046. **Retraction test**: A test print with towers to find the retraction that stops strings.
1047. **Skew correction**: Correcting a frame that isn't perfectly square.
1048. **Axis twist**: A small twist along X that makes the probe read wrong; Klipper can compensate.
1049. **Thermal expansion**: Parts growing as they warm up; the Z offset can change once the printer is hot.
1050. **Heat soak**: Letting the printer warm up fully before printing for stable dimensions.
1051. **Dimensional accuracy**: How close printed sizes are to the model's.
1052. **Shrinkage**: How much a material shrinks as it cools; the slicer can scale for it.
1053. **Filament**: The plastic wire the printer melts, usually 1.75 mm across.
1054. **Spool**: The reel filament comes on.
1055. **Hygroscopic**: Absorbs water from the air. Wet filament pops, strings and prints weak.
1056. **Drying**: Heating filament in a dryer to drive out moisture.
1057. **Desiccant**: Moisture-absorbing beads kept with filament.
1058. **Glass transition**: The temperature where a plastic starts to soften (about 60 °C for PLA).
1059. **Annealing**: Baking a printed part to make it stronger and more heat resistant.
1060. **Abrasive filament**: Filament with hard particles that wear brass nozzles.
1061. **Carbon fibre filament**: Plastic with short carbon fibres: stiff, matte, abrasive.
1062. **Glass fibre filament**: Plastic with short glass fibres: stiff, abrasive.
1063. **Engineering filament**: Tougher, heat-resistant materials like PC, nylon and PPS.
1064. **Shore hardness**: How soft a flexible filament is (85A soft, 95A firmer).
1065. **VOC**: Volatile organic compounds: fumes some plastics give off when printed.
1066. **Ultrafine particles**: Tiny particles released when printing; ventilate the room.
1067. **RFID tag**: A chip on some spools that tells the printer the material and colour.
1068. **Warping**: Corners lifting off the bed as the plastic cools and shrinks.
1069. **Stringing**: Thin hairs between parts from oozing during travel.
1070. **Oozing**: Plastic dripping from the nozzle when it isn't meant to extrude.
1071. **Blobs and zits**: Small bumps on the surface, often at the seam.
1072. **Under-extrusion**: Too little plastic: gaps, thin walls, weak parts.
1073. **Over-extrusion**: Too much plastic: blobs, rough surfaces, sizes too big.
1074. **Clog**: Something blocks the nozzle so little or no plastic comes out.
1075. **Grinding**: The extruder gears chewing the filament instead of pushing it.
1076. **Layer shift**: Layers suddenly offset sideways, from skipped motor steps.
1077. **Layer separation**: Layers splitting apart, from poor bonding (too cold, too much fan).
1078. **Elephant foot**: The bottom layers bulging outward.
1079. **Spaghetti**: A print that came loose and turned into a tangle of strands.
1080. **Pillowing**: Bumpy or holey top surfaces over sparse infill.
1081. **Z banding**: Regular horizontal lines from Z wobble or temperature swings.
1082. **Ghosting**: Faint echoes of features after corners (ringing).
1083. **Thermal runaway**: A heater going out of control. Klipper shuts down to stop it.
1084. **Blob of death**: Plastic wrapped around the hotend after a failed first layer.
1085. **Wet filament**: Filament that has absorbed water; it crackles and strings.
1086. **Nozzle drift**: The nozzle height changing during a print (thermal expansion or a loose part).
1087. **Queue**: Files lined up to print one after another.
1088. **Preheat**: Heating the nozzle and bed before starting.
1089. **Cooldown**: Turning the heaters off after a print.
1090. **Emergency stop**: Halts the printer immediately (M112); needs a firmware restart after.
1091. **Power device**: A smart plug or relay Moonraker can switch on and off.
1092. **Snapshot**: A single camera picture.
1093. **Webcam stream**: The live camera video (MJPEG or WebRTC).
1094. **MJPEG**: A camera stream made of a series of JPEG pictures.
1095. **WebRTC**: A low-delay video stream format.
1096. **Job**: One print, from start to end, as recorded in history.
1097. **Print history**: The printer's record of past prints.
1098. **Success rate**: The share of prints that finished without being cancelled or failing.
1099. **Filament used**: Length (or weight) of filament a print consumed.
1100. **Print time**: How long a print took, without pauses.
1101. **Total time**: How long a print took, including heating and pauses.
1102. **Nozzle wipe**: Wiping the nozzle on a brush or the bed edge before printing so ooze doesn't land on the part.
1103. **Cold pull**: Heating, cooling a little, then yanking the filament out to pull debris from the nozzle.
1104. **Partial clog**: A nozzle that lets some plastic through: thin lines and gaps rather than nothing.
1105. **Volcano**: A long heat block design that melts more plastic per second.
1106. **CHT nozzle**: A nozzle that splits the plastic into several channels to melt it faster.
1107. **Bi-metal heat break**: A heat break with a steel and copper section to stop heat creep.
1108. **All-metal hotend**: A hotend without PTFE in the hot zone, so it can go above about 250 °C.
1109. **PTFE-lined hotend**: A hotend with PTFE down to the nozzle; keep it under about 250 °C.
1110. **Thermal runaway protection**: Firmware checks that stop heating if a temperature acts strangely.
1111. **Max temp**: The highest temperature a heater may reach before the printer shuts down.
1112. **Min temp**: The lowest reading allowed; below it the sensor is treated as broken.
1113. **Bang-bang**: Simple on/off heater control (Klipper calls it watermark).
1114. **SSR**: Solid state relay: switches a mains bed heater.
1115. **AC bed**: A mains-powered bed heater switched by an SSR; heats fast.
1116. **Thermal fuse**: A one-time fuse that cuts power if a heater gets dangerously hot.
1117. **Toolhead board**: A small board on the toolhead, so fewer wires run to the mainboard.
1118. **USB serial**: How most printer boards talk to the host computer.
1119. **Firmware flashing**: Writing new firmware onto a printer board.
1120. **Bootloader**: A small program on the board that lets new firmware be flashed.
1121. **Katapult**: A bootloader often used to flash CAN boards (formerly CanBoot).
1122. **KIAUH**: An installer script for Klipper, Moonraker and web interfaces.
1123. **Raspberry Pi**: A small computer often used as the Klipper host.
1124. **Moonraker API**: The web interface apps use to read status and send commands.
1125. **Klipper Screen**: A touchscreen interface for Klipper printers.
1126. **Obico**: An AI failure detection service for 3D printers.
1127. **Spaghetti detection**: Spotting a failed print from the camera so it can be paused.
1128. **Timelapse frame**: One picture taken per layer, at the same spot, for a timelapse.
1129. **Parking**: Moving the toolhead out of the way (for a picture, a pause or the end).
1130. **Ooze shield**: A wall printed around a part to catch dripping from an idle nozzle.
1131. **Draft shield**: A wall printed around a part to keep draughts off it.
1132. **Mouse ears**: Small discs at corners that stop them lifting.
1133. **Chamfer**: A small bevel on an edge; on the bottom it hides elephant foot.
1134. **Fillet**: A rounded edge or inside corner.
1135. **Teardrop hole**: A hole shape that prints sideways without supports.
1136. **Tolerance**: The gap left between parts that must fit together.
1137. **Press fit**: Parts made just tight enough to hold together without glue.
1138. **Heat-set insert**: A threaded brass insert melted into a printed part.
1139. **Print-in-place**: A model with moving parts printed already assembled.
1140. **Multi-part print**: A model split into pieces that are printed separately and joined.
1141. **Cosmetic layer**: The visible outer finish of a print, as opposed to its strength.
1142. **Wall line count**: How many outlines each layer has.
1143. **Top surface pattern**: The path pattern on the top layer (lines, concentric, monotonic).
1144. **Monotonic**: A top surface pattern that fills in one direction for an even look.
1145. **Gyroid**: A wavy infill that is strong in every direction.
1146. **Grid infill**: A simple criss-cross infill.
1147. **Cubic infill**: A 3D cube pattern; strong and quick.
1148. **Lightning infill**: A very sparse infill that only supports the top surfaces.
1149. **Adaptive layer height**: The slicer picks thinner layers on curves automatically.
1150. **Minimum layer time**: The slicer slows down so each layer has time to cool.
1151. **Slowdown for overhangs**: Printing overhangs slower so they droop less.
1152. **Avoid crossing walls**: Travel moves go around walls rather than over them.
1153. **Retraction speed**: How fast filament is pulled back.
1154. **Retraction length**: How far filament is pulled back.
1155. **Combing**: Keeping travel moves inside the part so strings stay hidden.
1156. **Outer wall first**: Printing the visible wall before the inner ones for sharper outsides.
1157. **Filament profile**: The slicer settings for one filament: temperatures, flow, cooling.
1158. **Printer profile**: The slicer settings describing the printer: size, nozzle, limits.
1159. **Process profile**: The slicer settings for how a print is made: layers, walls, speed.
1160. **Plate type**: Which build plate the slicer assumes (smooth, textured, cool plate).
1161. **First layer speed**: A slower speed for the first layer so it sticks.
1162. **Initial layer height**: The height of the first layer, often thicker than the rest.
1163. **Max volumetric speed**: The slicer's cap on how much plastic per second it asks for.
1164. **Linear advance**: Marlin's name for pressure advance.
1165. **Small perimeters**: Slower printing for tiny outlines like holes.
1166. **Detect thin walls**: Lets the slicer print walls thinner than two lines.
1167. **Gap fill**: Small lines that fill narrow gaps between walls.
1168. **Solid infill**: Fully filled layers, like top and bottom.
1169. **Sparse infill**: The partly filled inside of a part.
1170. **Infill overlap**: How much infill overlaps the walls so they bond.
1171. **Support Z distance**: The gap between support and part, so they separate.
1172. **Support blocker**: A shape in the slicer that stops supports in an area.
1173. **Support enforcer**: A shape in the slicer that forces supports in an area.
1174. **Paint-on supports**: Marking with a brush where supports go.
1175. **Seam painting**: Marking with a brush where the seam should go.
1176. **Cut tool**: Splitting a model in the slicer to print it in parts.
1177. **Auto-orient**: The slicer picks the best way to lay a model on the bed.
1178. **Arrange**: The slicer spreads objects out on the plate.
1179. **Instance**: A copy of the same object on the plate.
1180. **G-code viewer**: A preview of the toolpaths, layer by layer.
1181. **Toolpath**: The line the nozzle follows.
1182. **Stepper current**: How much power a driver gives its motor; set by run_current.
1183. **StealthChop**: A quiet driver mode; good at low speed, less torque at high speed.
1184. **SpreadCycle**: The driver mode with full torque; a little louder.
1185. **Stall detection**: The driver noticing a motor stall; used for sensorless homing.
1186. **Skipped steps**: The motor missing steps, so the position is wrong (layer shifts).
1187. **Pulley**: The toothed wheel on a motor shaft that drives a belt.
1188. **Grub screw**: A tiny set screw that holds a pulley on a motor shaft.
1189. **Eccentric nut**: A nut that adjusts how tight V-wheels sit on a rail.
1190. **V-wheel**: A plastic wheel that rolls along an aluminium extrusion.
1191. **Coupler**: Connects a motor shaft to a lead screw.
1192. **Z wobble**: A bent lead screw or coupler pushing the bed or gantry sideways each turn.
1193. **Frame squareness**: Whether the axes meet at true right angles.
1194. **Gantry sag**: A gantry lower on one side, giving uneven first layers.
1195. **Thermal paste**: Paste that helps heat move between parts, e.g. in a heat break.
1196. **Encoder**: A sensor that measures how much filament has moved.
1197. **Buffer**: A spring box that takes up slack between a filament system and the toolhead.
1198. **Filament cutter**: A blade that cuts filament for colour changes.
1199. **Spool weight**: The weight of the empty spool, subtracted to know filament left.
1200. **Tare**: Zeroing a scale or load cell.
1201. **Chamber thermistor**: A sensor that reads the air temperature inside the enclosure.
1202. **Exhaust fan**: A fan that pushes warm, fumy air out of the enclosure.
1203. **Recirculation**: Keeping air inside the enclosure and filtering it.
1204. **Power loss recovery**: Resuming a print after a power cut; Klipper doesn't do this by default.
1205. **UPS**: A battery backup that keeps a printer running through short power cuts.
1206. **Smart plug**: A switchable socket the printer can be turned on and off with.
1207. **Config file**: A text file that sets up the printer, like printer.cfg.
1208. **Include file**: A config file pulled into another with [include].
1209. **Section**: A [named] block in a config file.
1210. **Option**: One setting inside a config section.
1211. **Log file**: A record of what software did, used to find problems.
1212. **Metadata**: Facts about a print file (time, filament, thumbnail) read from it.
1213. **Object processing**: Moonraker reading a file's objects so they can be cancelled one by one.
1214. **File queue**: Moonraker's list of prints to run one after another.
1215. **Print stats**: Klipper's live record of the current print.
1216. **Display status**: Klipper's progress and message for screens and apps.
1217. **Idle timeout**: Time after which an idle printer turns its motors and heaters off.
1218. **Gcode offset**: An offset applied to every move, e.g. the live Z adjustment.
1219. **Gcode state**: Positioning mode, speed and offsets; can be saved and restored.
1220. **Absolute positioning**: Moves go to coordinates (G90).
1221. **Relative positioning**: Moves go by distances from where you are (G91).
1222. **Absolute extrusion**: E values are positions (M82).
1223. **Relative extrusion**: E values are amounts to push (M83).
1224. **Feedrate F**: The speed of a move in mm per minute.
1225. **E axis**: The extruder, treated as an axis in G-code.
1226. **Home position**: Where each axis ends up after homing.
1227. **Build volume**: The space the printer can print in (width × depth × height).
1228. **Print area**: The part of the bed a print uses.
1229. **Ruby nozzle**: A nozzle with a ruby tip: lasts with abrasive filaments and still heats well.
1230. **Tungsten carbide nozzle**: A very hard nozzle for abrasive filaments that conducts heat better than steel.
1231. **Plated copper nozzle**: A copper nozzle with a hard plating: heats well and resists sticking.
1232. **Nozzle cleaning needle**: A fine needle pushed up through a hot nozzle to clear a partial clog.
1233. **Brass brush**: A soft wire brush for cleaning the outside of a warm nozzle.
1234. **Feeler gauge**: A thin metal strip of known thickness, more repeatable than paper for setting Z.
1235. **Calipers**: A measuring tool for checking printed sizes and filament diameter.
1236. **Calibration cube**: A small cube printed to check sizes on X, Y and Z.
1237. **Benchy**: A small boat model widely used to test a printer's overhangs, bridges and details.
1238. **Overhang test**: A print with steeper and steeper overhangs, to see where your cooling gives up.
1239. **Tolerance test**: A print with gaps of different sizes, to see how tight parts can fit.
1240. **First layer test**: A thin square or pattern used to dial in the Z offset.
1241. **Glue stick**: Washable glue used as an adhesion aid, or a release layer for PETG.
1242. **Hairspray**: An adhesion aid sprayed on glass beds.
1243. **Painter's tape**: Blue masking tape on the bed; PLA sticks to it well.
1244. **Garolite**: A G10/FR4 sheet that nylon sticks to well.
1245. **Magnetic base**: The magnetic sticker on the bed that holds a spring steel sheet.
1246. **Bed adhesion**: How well the first layer holds on to the plate.
1247. **Thermal mass**: How much heat something holds; a heavy bed heats and cools slowly.
1248. **Heat-up time**: How long the nozzle and bed take to reach temperature.
1249. **Post-processing**: Work on a print after printing: removing supports, sanding, painting.
1250. **Sanding**: Smoothing a print with sandpaper, often wet, going finer each time.
1251. **Vapour smoothing**: Melting the surface of ABS or ASA with solvent vapour for a glossy finish.
1252. **Filler primer**: A thick primer that fills layer lines before painting.
1253. **Epoxy coating**: A thin resin layer brushed on for a hard, glossy surface.

### Print problems (163)

1254. **Print doesn't stick to the bed** (First layer): Nozzle too high, dirty plate, bed too cold, or the wrong plate for the material. Try: Wash the plate with dish soap and water, check the bed temperature for the material, and lower the Z offset a little (babystep).
1255. **First layer has gaps between lines** (First layer): Nozzle too high or under-extrusion. Try: Lower the Z offset in small steps (0.02 mm) until the lines just touch.
1256. **First layer is rough or scraped** (First layer): Nozzle too low: it ploughs through the plastic. Try: Raise the Z offset in small steps (0.02 mm).
1257. **First layer good on one side, bad on the other** (First layer): The bed isn't level or the mesh is stale. Try: Run a new bed mesh, or level the bed screws (SCREWS_TILT_CALCULATE).
1258. **First layer uneven across the bed** (First layer): Bed mesh not loaded, or a warped plate. Try: Make sure PRINT_START loads or probes a mesh; check the plate sits flat.
1259. **Corners lift (warping)** (First layer): Plastic shrinks as it cools; draughts and a cold chamber make it worse. Try: Use a brim, raise the bed temperature, close the enclosure for ABS/ASA/PC, and cut drafts.
1260. **Print pops off mid-print** (First layer): Weak adhesion plus warping forces. Try: Clean the plate, add a brim, slow the first layer, and check the material's bed temperature.
1261. **Bottom bulges outward (elephant foot)** (First layer): First layer squished too much or the bed too hot. Try: Raise the Z offset slightly, lower the bed temperature 5 °C, or use the slicer's elephant foot compensation.
1262. **PETG rips chunks out of the plate** (First layer): PETG bonds too well to smooth PEI. Try: Use glue stick as a release layer, or a textured plate, and raise Z a little.
1263. **Nozzle drags through the first layer** (First layer): Z offset too low after a nozzle change. Try: Recalibrate the Z offset after changing nozzles.
1264. **Skirt prints but the part doesn't** (First layer): Thin features need more squish or a brim. Try: Add a brim and slow down the first layer.
1265. **First layer fine cold, wrong when hot** (First layer): Thermal expansion changes the nozzle height. Try: Probe and set the Z offset with the bed and nozzle at printing temperature.
1266. **Thin hairs between parts (stringing)** (Surface): Oozing during travel: too hot, wet filament, or too little retraction. Try: Dry the filament, lower the temperature 5-10 °C, and raise retraction a little.
1267. **Blobs or zits on the surface** (Surface): Pressure at the start/end of lines, or a visible seam. Try: Tune pressure advance, use "aligned" or "rear" seams, and check retraction.
1268. **Visible seam line** (Surface): Every layer starts at the same place. Try: Put the seam at the back or in a corner; tune pressure advance and wipe.
1269. **Ripples after corners (ringing)** (Surface): Vibration at speed. Try: Run input shaper calibration (SHAPER_CALIBRATE) and tighten belts and frame screws.
1270. **Horizontal lines every few layers (Z banding)** (Surface): Z wobble, a binding lead screw, or temperature swings. Try: Check the Z screws and couplers, clean and grease them, and PID tune the heaters.
1271. **Wavy pattern on walls (VFA)** (Surface): Motor or belt vibration at certain speeds. Try: Change the outer wall speed; check belt tension and pulleys.
1272. **Rough top surface** (Surface): Too few top layers, over-extrusion, or a too-high flow. Try: Add top layers, calibrate flow, or turn on ironing.
1273. **Holes or bumps on top (pillowing)** (Surface): Too few top layers over sparse infill, or weak cooling. Try: Add top layers (at least 5 for 0.2 mm), raise top infill density, and more fan.
1274. **Fuzzy or hairy surface** (Surface): Wet filament or too hot. Try: Dry the filament and lower the temperature.
1275. **Dull silk PLA** (Surface): Printed too cool or too fast. Try: Print silk PLA hotter and slower, with fewer walls.
1276. **Scars on top from travel** (Surface): The nozzle drags over printed parts. Try: Turn on Z hop or "avoid crossing walls".
1277. **Zebra stripes on multi-colour or silk** (Surface): Inconsistent extrusion. Try: Check the extruder tension and dry the filament.
1278. **Bumpy curves look faceted** (Surface): Low-resolution model or arc segments. Try: Export the model at higher resolution, or turn on arc fitting.
1279. **Gaps in walls, weak thin lines (under-extrusion)** (Extrusion): Partial clog, too fast for the hotend, wet filament or wrong flow. Try: Slow down or lower the volumetric speed, clean or replace the nozzle, dry the filament, calibrate flow.
1280. **Too much plastic, blobby (over-extrusion)** (Extrusion): Flow or extrusion multiplier too high, or the wrong filament diameter. Try: Calibrate flow and check the filament diameter in the slicer.
1281. **Nothing comes out of the nozzle** (Extrusion): Clogged nozzle, empty spool, or a filament break in the path. Try: Heat up and push by hand; try a cold pull; check the filament path.
1282. **Extruder clicks** (Extrusion): The extruder can't push: clog, too fast, or too cold. Try: Raise the temperature, slow down, and check for a partial clog.
1283. **Filament ground down by the gears** (Extrusion): The extruder kept pushing against a blockage. Try: Clear the clog, cut off the chewed part, and reload.
1284. **Extrusion stops partway (heat creep)** (Extrusion): The heat break gets too warm and filament jams. Try: Check the hotend fan runs; lower the chamber temperature for PLA; open the door.
1285. **Under-extrusion only at high speed** (Extrusion): The hotend can't melt plastic fast enough. Try: Lower the maximum volumetric speed or print hotter (within the material's range).
1286. **Popping or hissing while printing** (Extrusion): Water in the filament boiling. Try: Dry the filament.
1287. **Filament tangled on the spool** (Extrusion): The end slipped under other loops. Try: Unwind and rewind the tangled loops; always clip the loose end.
1288. **Flexible filament buckles in the extruder** (Extrusion): Soft filament bends instead of feeding. Try: Slow down a lot, lower retraction, and use a direct drive extruder.
1289. **Nozzle leaks around the threads** (Extrusion): The nozzle wasn't tightened hot. Try: Hot-tighten the nozzle at printing temperature (with care).
1290. **Layers split apart** (Strength): Poor layer bonding: too cold, too much fan, or draughts. Try: Raise the temperature, lower the fan (especially for ABS/ASA), and enclose the printer.
1291. **Parts are brittle** (Strength): Wet filament, old PLA, or printed too cold. Try: Dry the filament and print a little hotter.
1292. **Parts crack while cooling** (Strength): Shrinkage stress in big ABS/ASA/PC parts. Try: Warm chamber, lower fan, and let the part cool slowly in the closed printer.
1293. **Parts too weak in one direction** (Strength): Layers are the weakest direction. Try: Rotate the part so loads run along the layers; add walls rather than infill.
1294. **Screw holes strip easily** (Strength): Too few walls around holes. Try: Add walls (4+) or use heat-set inserts.
1295. **Layers shifted sideways** (Shape): Skipped motor steps: crash into the print, loose belt or pulley, too fast. Try: Check belts and pulley grub screws, lower acceleration, and turn on Z hop if the nozzle hits curled edges.
1296. **Holes come out too small** (Shape): Plastic squeezes inwards on small circles. Try: Use the slicer's hole compensation or scale holes up slightly.
1297. **Parts slightly too big or small** (Shape): Flow, shrinkage or steps. Try: Calibrate flow first, then use the material's shrinkage setting.
1298. **Overhangs curl up or droop** (Shape): Not enough cooling or too steep. Try: More fan, slower overhangs, or add supports beyond about 50°.
1299. **Bridges sag** (Shape): Too slow or too hot for the span. Try: Raise the bridge fan and speed; shorter bridges sag less.
1300. **Small details melt together** (Shape): Layers too short to cool. Try: Set a minimum layer time, print several copies at once, or slow down.
1301. **Tall thin parts wobble or snap** (Shape): The nozzle knocks a flexible column. Try: Add a brim, mouse ears or a support wall; print slower near the top.
1302. **Corners bulge** (Shape): Pressure builds up when slowing into corners. Try: Tune pressure advance.
1303. **Circles look like polygons** (Shape): Low resolution in the model export. Try: Export the model with finer facets.
1304. **Part leans or is skewed** (Shape): The frame isn't square. Try: Measure a skew test print and set skew correction.
1305. **Spaghetti mid-print** (Shape): The part came loose or a section had nothing to sit on. Try: Improve adhesion, add supports, and use the camera failure watch.
1306. **Supports won't come off** (Supports): Interface gap too small. Try: Raise the support Z distance or use a different interface material.
1307. **Surface under supports is rough** (Supports): Interface too sparse or gap too big. Try: Add support interface layers and tune the top Z distance.
1308. **Supports fall over** (Supports): Tall, thin supports with poor adhesion. Try: Use tree supports or add a support brim.
1309. **Supports in places that don't need them** (Supports): Automatic supports with a low threshold. Try: Raise the overhang angle threshold or paint supports by hand.
1310. **Grinding or clicking noise from an axis** (Machine): A belt skipping, a dry rail or a loose pulley. Try: Check belts and pulleys, and clean and lubricate the rails.
1311. **Printer shakes badly at speed** (Machine): Loose frame or feet on a wobbly surface. Try: Tighten the frame and put the printer on a solid surface; rerun input shaping.
1312. **Homing fails** (Machine): Endstop or sensorless homing not triggering. Try: Check QUERY_ENDSTOPS; clean the endstop; check its cable.
1313. **Probe readings vary** (Machine): Dirty nozzle, loose probe or toolhead. Try: Clean the nozzle, tighten the probe, and test with PROBE_ACCURACY.
1314. **Nozzle crashes into the bed** (Machine): Wrong Z offset or the probe didn't trigger. Try: Stop the printer, check the probe with QUERY_PROBE, then recalibrate the Z offset.
1315. **Fan noisy or slow** (Machine): Dust, a bad bearing or plastic in the blades. Try: Clean or replace the fan.
1316. **Belts slip** (Machine): Loose belt tension. Try: Tension the belts as the printer's manual says.
1317. **Bed doesn't heat** (Machine): Heater, wiring, fuse, or the thermistor. Try: Check the temperature graph; if it never rises, check the heater wiring and power.
1318. **Printer turns off by itself** (Machine): Idle timeout, a power problem, or a shutdown error. Try: Check the console for errors; the idle timeout turns motors and heaters off when nothing happens.
1319. **Motors get very hot** (Machine): Driver current set high. Try: Lower run_current in printer.cfg and improve cooling.
1320. **Printer keeps losing Wi-Fi** (Machine): Weak signal or power-saving Wi-Fi. Try: Move the router or printer, use an extender, or a cable if the printer has one.
1321. **Temperature swings up and down** (Temperature): Heater not tuned, or a fan blowing on the block. Try: Run PID_CALIBRATE at printing temperature and use a silicone sock.
1322. **Heater error: not heating at expected rate** (Temperature): Loose thermistor or heater, sock missing, or a fan on the block. Try: Check the hotend wiring and sock, then FIRMWARE_RESTART.
1323. **Bed takes ages to heat** (Temperature): Big bed or a cold room. Try: Preheat early and use an enclosure; the app can preheat from your phone.
1324. **Temperature reads wrong** (Temperature): Wrong sensor type in printer.cfg or a damaged thermistor. Try: Check sensor_type and the thermistor wiring.
1325. **Chamber gets too hot for PLA** (Temperature): Enclosure closed with PLA. Try: Open the door or lid for PLA and PETG; keep it closed for ABS/ASA.
1326. **Colours bleed into each other** (Multi-colour): Not enough purge after a change. Try: Raise the purge volume, especially going from dark to light.
1327. **Filament change fails** (Multi-colour): A bad tip on the filament or a sticky path. Try: Check the tip shape (cooling moves) and that the path is clear.
1328. **Lots of waste** (Multi-colour): Purge per change times many changes. Try: Purge into infill or objects, and group colours to cut the number of changes.
1329. **Prime tower falls over** (Multi-colour): Tall thin tower or poor adhesion. Try: Widen the tower, add a brim, and slow it down.
1330. **Camera shows nothing** (Camera and app): Camera service off, or another app is using it. Try: Check the camera on the printer's web page; some cameras allow one viewer.
1331. **Camera is laggy** (Camera and app): Weak Wi-Fi or a large picture. Try: Lower the camera resolution or frame rate, or use WebRTC when available.
1332. **App says Connecting forever** (Camera and app): Printer off, different network, or the wrong address/port. Try: Check the printer is on, you're on the same Wi-Fi, and the address and port.
1333. **Upload fails** (Camera and app): Disk full or a too-large file. Try: Free space on the printer (Files, Tidy up) and try again.
1334. **Thumbnails don't show** (Camera and app): The slicer didn't add them. Try: Turn on G-code thumbnails in the slicer's printer settings (e.g. 300x300 PNG).
1335. **Print time estimate is way off** (Camera and app): The slicer's acceleration doesn't match the printer. Try: Match the slicer's machine limits to printer.cfg; the app also learns from finished prints.
1336. **No notifications arrive** (Camera and app): Notifications blocked or quiet hours on. Try: Allow notifications for the app and check Settings, Notifications.
1337. **First layer lines are round, not flat** (First layer): Nozzle a bit too high. Try: Lower the Z offset until the lines are slightly flattened.
1338. **Brim won't come off cleanly** (First layer): Brim gap too small or nozzle too low. Try: Use a small brim gap (0.1 mm) or "brim ears" only at corners.
1339. **Print sticks too well and damages the plate** (First layer): Too much squish or a too-hot bed for the material. Try: Lower the bed temperature, use a release layer (glue), and let it cool before removing.
1340. **Small parts get knocked over** (First layer): Tiny contact area. Try: Add a brim and lower the travel speed, or print them with a raft.
1341. **Lines in the first layer have a wavy edge** (First layer): Too much squish pushes plastic sideways. Try: Raise the Z offset a little.
1342. **Bottom surface shows the plate texture unevenly** (First layer): Uneven first-layer height. Try: Re-probe the bed mesh and check the plate is clean and flat.
1343. **Lines on the wall at every layer start** (Surface): Layer changes at the same spot. Try: Set the seam to random or hide it in a corner.
1344. **Diagonal ridges on walls** (Surface): Z or belt issues, or a loose part. Try: Check pulleys, belts and the toolhead for play.
1345. **Moire pattern on walls** (Surface): Motor or driver noise at certain speeds. Try: Try a different outer wall speed; check the driver settings.
1346. **Gaps between walls and top surface** (Surface): Too little overlap or under-extrusion. Try: Raise infill/wall overlap and calibrate flow.
1347. **Holes in thin walls** (Surface): Walls thinner than two lines. Try: Turn on thin wall detection or thicken the model's walls.
1348. **Shiny and matte stripes** (Surface): Speed or temperature changes between features. Try: Keep speeds steadier; set a minimum layer time.
1349. **Ghost image of the infill on the walls** (Surface): Infill showing through thin walls. Try: Add a wall or print infill after walls.
1350. **Fine details look blobby** (Surface): Too hot or too little cooling. Try: Lower the temperature and add fan for that section.
1351. **Top layers have gaps along the edges** (Surface): Pressure lag at the start of lines. Try: Tune pressure advance and turn on gap fill.
1352. **Extrusion gets thinner as the print goes on** (Extrusion): Heat creep or the spool snagging. Try: Check the hotend fan and that the spool turns freely.
1353. **Filament snaps in the tube** (Extrusion): Brittle, old or wet filament (common with PLA). Try: Dry the filament, or replace a very old spool.
1354. **Extruder skips at retractions** (Extrusion): Retraction too fast or too long. Try: Lower retraction speed and length.
1355. **Lines start late after travel** (Extrusion): Ooze during travel empties the nozzle. Try: Lower the temperature a little and tune retraction and wipe.
1356. **Big blob at the start of the print** (Extrusion): Ooze while heating. Try: Use a purge line and a wipe before the first layer.
1357. **Under-extrusion only on one side** (Extrusion): Partial clog or a nozzle not tightened square. Try: Clean or replace the nozzle.
1358. **Infill is weak or stringy** (Strength): Infill printed too fast. Try: Lower the infill speed or the volumetric limit.
1359. **PLA part sags in a hot car** (Strength): PLA softens around 55-60 °C. Try: Use PETG or ASA, or anneal heat-resistant PLA.
1360. **Clips and hinges snap** (Strength): Brittle material or wrong orientation. Try: Use PETG or nylon and print with layers along the bend.
1361. **Threads don't fit** (Shape): Too tight a tolerance for printing. Try: Scale the hole, or tap the thread after printing.
1362. **Parts don't fit together** (Shape): No clearance between parts. Try: Leave 0.2-0.4 mm clearance in the model.
1363. **First few layers wider than the rest** (Shape): Elephant foot. Try: Use elephant foot compensation or a chamfer on the bottom edge.
1364. **Model is smaller in Z than expected** (Shape): Z steps or rotation distance off. Try: Check the Z rotation_distance in printer.cfg.
1365. **Circles come out oval** (Shape): Loose belt or uneven belt tension. Try: Tension both belts evenly; check the frame is square.
1366. **Tall print leans to one side** (Shape): Small layer shifts building up. Try: Lower acceleration and check belts and pulleys.
1367. **Support marks on the part** (Supports): Interface too close or too dense. Try: Raise the Z distance a little; try a breakaway material.
1368. **Tree supports collapse** (Supports): Branches too thin or too steep. Try: Raise branch diameter and lower the branch angle.
1369. **Bed mesh looks very wavy** (Machine): A warped plate, a loose probe or a dirty bed. Try: Clean the plate, check the probe mount, and compare a few meshes.
1370. **Z offset keeps changing** (Machine): Thermal expansion or a loose part. Try: Heat soak before probing; tighten the nozzle and probe.
1371. **Printer is very loud** (Machine): StealthChop off, dry rails, or fans. Try: Lubricate rails; check fans; consider StealthChop for slow moves.
1372. **Toolhead wobbles** (Machine): Loose eccentric nuts or a worn carriage. Try: Adjust the wheels or the carriage so there's no play.
1373. **Hotend fan always on** (Machine): Normal: it runs while the hotend is above 50 °C. Try: Nothing to fix; it protects the hotend.
1374. **Printer shuts down with "ADC out of range"** (Temperature): A thermistor is unplugged, broken or over its limit. Try: Check the sensor wiring; see the console's Explain for details.
1375. **Chamber never gets warm** (Temperature): Open enclosure or a small heater. Try: Close gaps and doors; heat-soak longer with the bed on.
1376. **Nozzle temperature drops when the fan starts** (Temperature): The part fan blows on the block. Try: Use a silicone sock and PID tune with the fan on.
1377. **Colours on the wrong parts** (Multi-colour): Filament mapping doesn't match the slots. Try: Check which slot holds which filament before starting.
1378. **Multi-colour print takes forever** (Multi-colour): Many colour changes per layer. Try: Combine colours, use fewer layers with many colours, or a bigger purge into infill.
1379. **Timelapse is jumpy** (Camera and app): Frames at different places or a moving camera. Try: Park for each frame (hyperlapse off) and fix the camera firmly.
1380. **Camera picture is upside down** (Camera and app): The camera is mounted rotated. Try: Use the camera's Adjust menu to rotate or mirror the picture.
1381. **Can't reach the printer away from home** (Camera and app): No remote access set up. Try: Pair the home bridge (relay) in the printer's settings.
1382. **Top surface has lines going the wrong way** (Surface): Top pattern choice. Try: Use a monotonic top pattern for an even look.
1383. **Walls look wavy near the bottom** (Surface): Bed or frame vibration from the bed moving. Try: Lower acceleration on Y (bed slingers) and tighten the bed.
1384. **Rough patches above supports** (Supports): Support interface too coarse. Try: Add interface layers and lower their spacing.
1385. **Support material fused to the part** (Supports): Too small a gap, or the same hot material. Try: Raise the Z distance, or use a different interface material.
1386. **Print is shifted on the bed** (Shape): Wrong bed size or origin in the slicer. Try: Check the printer profile's bed shape and origin.
1387. **Parts printed in a batch differ in quality** (Shape): Cooling and travel differ across the plate. Try: Spread parts out, or print fewer at once.
1388. **Overhangs fine on one side, curled on another** (Shape): The part fan blows from one side only. Try: Rotate the part so overhangs face the fan, or use a dual fan duct.
1389. **Print gets messy near the top** (Shape): Tiny layers with no time to cool. Try: Set a minimum layer time or print a second copy.
1390. **Extruder motor gets hot** (Machine): High current or constant retractions. Try: Lower the extruder run_current a little and cut needless retractions.
1391. **Bed wobbles** (Machine): Loose wheels or bed screws. Try: Tighten the bed carriage wheels and screws.
1392. **Z axis sticks or chatters** (Machine): Dry or bent lead screw, or a tight coupler. Try: Clean and grease the screw; check it turns freely by hand.
1393. **Homing crashes into the end** (Machine): Endstop or sensorless homing not triggering. Try: Stop at once; check QUERY_ENDSTOPS and the homing sensitivity.
1394. **Printer reboots during heating** (Machine): Power supply struggling. Try: Check the supply and wiring; heat the bed before the nozzle.
1395. **Bed temperature swings** (Temperature): PID not tuned or a mains bed switching slowly. Try: PID tune the bed; for SSR beds raise pwm_cycle_time.
1396. **Colours look muddy after a change** (Multi-colour): Old colour still mixing in. Try: Raise purge volume and purge into infill.
1397. **Filament jams in a multi-material unit** (Multi-colour): A blob or stringy tip on the filament. Try: Tune the cooling moves and cut the tip clean.
1398. **Camera shows a black picture** (Camera and app): Camera covered, dark chamber or wrong camera. Try: Turn the printer's light on and check the camera choice.
1399. **Camera works at home but not away** (Camera and app): Away, video goes through the home bridge. Try: Check the bridge is running; pictures come a few per second.
1400. **Print finished but no alert came** (Camera and app): The app was closed or notifications are off. Try: Alerts need the app running in the background; check notification settings.
1401. **Printer shows offline but works in the browser** (Camera and app): Wrong port or an API key needed. Try: Edit the printer: check the port (often 7125) and the API key.
1402. **Files don't appear after uploading from the slicer** (Camera and app): Uploaded to a different printer or folder. Try: Refresh Files and check the folder; the search looks everywhere.
1403. **Time left jumps around** (Camera and app): Early in a print the estimate is rough. Try: It settles after the first layers; the app also learns from past prints.
1404. **History is empty** (Camera and app): Moonraker's history is off or was cleared. Try: Check [history] in moonraker.conf; new prints will appear.
1405. **Thumbnails show the wrong picture** (Camera and app): A file replaced with one of the same name. Try: Rename the new file, or restart the app to refresh thumbnails.
1406. **Notifications come late** (Camera and app): The phone delays background apps. Try: Allow Printer Hub to run in the background (battery settings).
1407. **Layer lines very visible** (Surface): Thick layers, temperature swings or Z wobble. Try: Print thinner layers, PID tune the heaters, and check the Z axis; sand and prime for a smooth finish.
1408. **Colour looks lighter than the spool** (Surface): Thin walls let light through. Try: Add walls, or use more infill behind thin surfaces.
1409. **Strong smell while printing** (Machine): ABS, ASA and similar give off fumes. Try: Ventilate the room and use an enclosure with a filter.
1410. **Smoke or a burning smell** (Machine): Plastic on the heater block, or a wiring fault. Try: Stop the printer and turn it off at once; check the hotend and heater wiring before using it again.
1411. **Print stops part-way with no error shown** (Machine): Power dip, or the host computer restarted. Try: Check the power supply and the host's power; read klippy.log for what happened.
1412. **Print paused by itself** (Machine): The filament sensor, or a pause in the file or a macro. Try: Check the filament, read the console, then resume.
1413. **First layer prints in the air** (First layer): Z offset far too high, or homing went wrong. Try: Cancel, home again, and check the Z offset with a paper test.
1414. **Nozzle hits the bed clips** (First layer): Printing or probing too close to the edge. Try: Move the print inwards, or mark the clips as a faulty region in the mesh settings.
1415. **Probing the bed takes very long** (Machine): A big mesh probed every print. Try: Use an adaptive mesh so only the print area is probed.
1416. **Spool unwinds by itself** (Extrusion): The loose end wasn't clipped, or the holder spins too freely. Try: Clip the end and add a little friction to the holder.

### Config sections (130)

1417. **[mcu]** (printer.cfg): The main printer board: its serial port or CAN id.
1418. **[printer]** (printer.cfg): Kinematics (cartesian, corexy, delta) and the speed and acceleration limits.
1419. **[stepper_x]** (printer.cfg): The X motor: pins, rotation_distance, endstop and travel limits.
1420. **[stepper_y]** (printer.cfg): The Y motor: pins, rotation_distance, endstop and travel limits.
1421. **[stepper_z]** (printer.cfg): The Z motor (extra ones are stepper_z1, z2...): pins, endstop and limits.
1422. **[stepper_a]** (printer.cfg): A delta tower motor (also stepper_b, stepper_c).
1423. **[extruder]** (printer.cfg): The hotend and extruder: heater and sensor pins, nozzle size, rotation_distance, temperature limits, pressure advance.
1424. **[extruder_stepper]** (printer.cfg): An extra extruder motor that can be synced to an extruder.
1425. **[heater_bed]** (printer.cfg): The heated bed: heater and sensor pins, temperature limits and control.
1426. **[heater_generic]** (printer.cfg): Any other heater, e.g. a chamber heater.
1427. **[verify_heater]** (printer.cfg): The safety check that a heater actually heats; tune it if you get false alarms.
1428. **[homing_heaters]** (printer.cfg): Turns heaters off while homing or probing (for noise-sensitive probes).
1429. **[thermistor]** (printer.cfg): A custom thermistor curve.
1430. **[adc_temperature]** (printer.cfg): A custom temperature sensor made from voltage or resistance readings.
1431. **[temperature_sensor]** (printer.cfg): A read-only temperature sensor (board, host, chamber).
1432. **[temperature_probe]** (printer.cfg): A probe temperature sensor used for drift compensation.
1433. **[temperature_fan]** (printer.cfg): A fan that runs to hold a temperature (e.g. electronics or chamber exhaust).
1434. **[include]** (printer.cfg): Pulls another config file in (macros.cfg, mainsail.cfg...).
1435. **[board_pins]** (printer.cfg): Friendly aliases for board pins.
1436. **[duplicate_pin_override]** (printer.cfg): Allows the same pin in several sections on purpose.
1437. **[multi_pin]** (printer.cfg): Drives several pins as one.
1438. **[safe_z_home]** (printer.cfg): Homes Z at a set XY spot (the bed centre) and lifts Z first.
1439. **[homing_override]** (printer.cfg): Replaces G28 with your own homing steps.
1440. **[endstop_phase]** (printer.cfg): More precise homing using the stepper driver's phase.
1441. **[probe]** (printer.cfg): A generic Z probe: pin, offsets from the nozzle, speed and samples.
1442. **[bltouch]** (printer.cfg): A BLTouch probe: sensor and control pins, offsets.
1443. **[smart_effector]** (printer.cfg): The Duet Smart Effector probe for deltas.
1444. **[probe_eddy_current]** (printer.cfg): An eddy-current probe (LDC1612) for fast bed scans.
1445. **[load_cell]** (printer.cfg): A load cell sensor.
1446. **[load_cell_probe]** (printer.cfg): Probing by feeling the nozzle touch the bed with a load cell.
1447. **[bed_mesh]** (printer.cfg): Bed mesh probing: area, number of points, fade height, algorithm.
1448. **[bed_tilt]** (printer.cfg): Simple tilt compensation from three or more probe points.
1449. **[bed_screws]** (printer.cfg): Positions of the bed screws for the BED_SCREWS_ADJUST paper test.
1450. **[screws_tilt_adjust]** (printer.cfg): Bed screw positions and thread type for SCREWS_TILT_CALCULATE.
1451. **[z_tilt]** (printer.cfg): Z motor positions and probe points for Z_TILT_ADJUST.
1452. **[quad_gantry_level]** (printer.cfg): Gantry corners and probe points for QUAD_GANTRY_LEVEL.
1453. **[skew_correction]** (printer.cfg): Enables SET_SKEW to correct a frame that isn't square.
1454. **[z_thermal_adjust]** (printer.cfg): Corrects Z for frame expansion as the printer warms up.
1455. **[axis_twist_compensation]** (printer.cfg): Corrects probe readings for a twisted X axis.
1456. **[delta_calibrate]** (printer.cfg): Probe settings for DELTA_CALIBRATE.
1457. **[manual_stepper]** (printer.cfg): A stepper you move with MANUAL_STEPPER (e.g. a filament cutter).
1458. **[dual_carriage]** (printer.cfg): The second X carriage of an IDEX printer.
1459. **[input_shaper]** (printer.cfg): Vibration cancelling: shaper type and frequency per axis.
1460. **[resonance_tester]** (printer.cfg): Which accelerometer and points SHAPER_CALIBRATE uses.
1461. **[adxl345]** (printer.cfg): An ADXL345 accelerometer for input shaping.
1462. **[lis2dw]** (printer.cfg): A LIS2DW accelerometer for input shaping.
1463. **[mpu9250]** (printer.cfg): An MPU-9250/6050 accelerometer.
1464. **[angle]** (printer.cfg): A magnetic angle sensor on a stepper.
1465. **[firmware_retraction]** (printer.cfg): Retraction done by the printer (G10/G11) instead of the slicer.
1466. **[gcode_arcs]** (printer.cfg): Enables G2/G3 arc moves.
1467. **[force_move]** (printer.cfg): Allows moving steppers without homing (FORCE_MOVE).
1468. **[exclude_object]** (printer.cfg): Lets you cancel single objects during a print.
1469. **[tmc2209]** (printer.cfg): TMC2209 driver settings: uart pin, run current, stealthChop.
1470. **[tmc2208]** (printer.cfg): TMC2208 driver settings: uart pin, run current.
1471. **[tmc2130]** (printer.cfg): TMC2130 driver settings: SPI pin, run current.
1472. **[tmc2240]** (printer.cfg): TMC2240 driver settings.
1473. **[tmc2660]** (printer.cfg): TMC2660 driver settings.
1474. **[tmc5160]** (printer.cfg): TMC5160 driver settings: SPI pin, run current (high-current drivers).
1475. **[ad5206]** (printer.cfg): A digital potentiometer that sets driver current on older boards.
1476. **[mcp4451]** (printer.cfg): A digital potentiometer for driver current.
1477. **[mcp4728]** (printer.cfg): A DAC that sets driver current.
1478. **[mcp4018]** (printer.cfg): A digital potentiometer for driver current.
1479. **[fan]** (printer.cfg): The part cooling fan (M106/M107).
1480. **[heater_fan]** (printer.cfg): A fan that runs while a heater is hot (the hotend fan).
1481. **[controller_fan]** (printer.cfg): A fan that runs while motors or heaters are on (electronics).
1482. **[fan_generic]** (printer.cfg): A fan you set with SET_FAN_SPEED (chamber, auxiliary).
1483. **[output_pin]** (printer.cfg): A pin you switch with SET_PIN (lights, buzzer).
1484. **[pwm_tool]** (printer.cfg): A pin driven in sync with moves (lasers, spindles).
1485. **[pwm_cycle_time]** (printer.cfg): A PWM pin with a changeable cycle time.
1486. **[static_digital_output]** (printer.cfg): Pins set once at start-up.
1487. **[led]** (printer.cfg): Plain LEDs on PWM pins.
1488. **[neopixel]** (printer.cfg): Addressable RGB LEDs (WS2812).
1489. **[dotstar]** (printer.cfg): Addressable LEDs (APA102).
1490. **[pca9533]** (printer.cfg): An I2C LED driver.
1491. **[pca9632]** (printer.cfg): An I2C LED driver.
1492. **[servo]** (printer.cfg): A servo you move with SET_SERVO.
1493. **[gcode_button]** (printer.cfg): A button that runs G-code when pressed or released.
1494. **[sx1509]** (printer.cfg): An I2C pin expander.
1495. **[filament_switch_sensor]** (printer.cfg): A runout switch: pauses when filament runs out.
1496. **[filament_motion_sensor]** (printer.cfg): A sensor that notices filament stopped moving (jam or runout).
1497. **[hall_filament_width_sensor]** (printer.cfg): Measures filament width with hall sensors.
1498. **[tsl1401cl_filament_width_sensor]** (printer.cfg): Measures filament width with a light sensor.
1499. **[palette2]** (printer.cfg): Mosaic Palette 2 multi-material support.
1500. **[gcode_macro]** (printer.cfg): A macro: a named list of G-code (PRINT_START, PAUSE, M600...).
1501. **[delayed_gcode]** (printer.cfg): G-code that runs after a delay or at start-up.
1502. **[save_variables]** (printer.cfg): A file where SAVE_VARIABLE keeps values across restarts.
1503. **[idle_timeout]** (printer.cfg): What happens (and when) if the printer sits idle: motors and heaters off.
1504. **[virtual_sdcard]** (printer.cfg): The folder of print files; needed to print from the app.
1505. **[sdcard_loop]** (printer.cfg): Repeating parts of a file (belt printers).
1506. **[pause_resume]** (printer.cfg): Enables PAUSE and RESUME.
1507. **[respond]** (printer.cfg): Enables M118 and RESPOND messages in the console.
1508. **[display_status]** (printer.cfg): Tracks M73 progress and M117 messages for apps.
1509. **[print_stats]** (printer.cfg): Tracks the current print (always present).
1510. **[gcode_move]** (printer.cfg): G-code position and offsets (always present).
1511. **[display]** (printer.cfg): An LCD on the printer: type and pins.
1512. **[display_data]** (printer.cfg): What the LCD shows in each spot.
1513. **[display_template]** (printer.cfg): A reusable display or LED template.
1514. **[display_glyph]** (printer.cfg): A custom icon for the LCD.
1515. **[menu]** (printer.cfg): Custom LCD menu entries.
1516. **[samd_sercom]** (printer.cfg): Serial bus pins on SAMD boards.
1517. **[adc_scaled]** (printer.cfg): Scaled analog readings on boards that need it.
1518. **[replicape]** (printer.cfg): The Replicape board for the BeagleBone.
1519. **[gcode_shell_command]** (printer.cfg): Runs a shell command from G-code (a third-party add-on).
1520. **[server]** (moonraker.conf): Moonraker's address, port and Klipper socket.
1521. **[file_manager]** (moonraker.conf): File handling: object processing for cancel-object, upload checks.
1522. **[authorization]** (moonraker.conf): Who may connect: trusted_clients, CORS domains, API keys.
1523. **[database]** (moonraker.conf): Where Moonraker keeps its database.
1524. **[data_store]** (moonraker.conf): How many temperature readings and console lines Moonraker keeps.
1525. **[job_queue]** (moonraker.conf): The print queue: auto-start and the delay between jobs.
1526. **[job_state]** (moonraker.conf): Hooks that react to print state changes.
1527. **[history]** (moonraker.conf): Print history (enabled by default).
1528. **[octoprint_compat]** (moonraker.conf): Lets slicers upload as if this were OctoPrint.
1529. **[update_manager]** (moonraker.conf): What the updater manages: Klipper, Moonraker, web UIs, add-ons.
1530. **[power]** (moonraker.conf): Smart plugs and relays the app can switch (one section per device).
1531. **[webcam]** (moonraker.conf): Camera stream and snapshot addresses.
1532. **[spoolman]** (moonraker.conf): The Spoolman server for spool tracking.
1533. **[notifier]** (moonraker.conf): Push notifications through Apprise.
1534. **[mqtt]** (moonraker.conf): Publishes printer state to an MQTT broker (Home Assistant).
1535. **[timelapse]** (moonraker.conf): moonraker-timelapse settings: frames, output folder.
1536. **[announcements]** (moonraker.conf): News feeds shown in web interfaces.
1537. **[machine]** (moonraker.conf): Host system settings (service provider, validation).
1538. **[secrets]** (moonraker.conf): A file with passwords referenced by other sections.
1539. **[zeroconf]** (moonraker.conf): Announces the printer on the network (mDNS).
1540. **[sensor]** (moonraker.conf): Extra sensors read over MQTT (one section per sensor).
1541. **[simplyprint]** (moonraker.conf): The SimplyPrint cloud connection.
1542. **[ldap]** (moonraker.conf): Sign-in through an LDAP server.
1543. **[button]** (moonraker.conf): A GPIO button on the host that runs a command.
1544. **[wled]** (moonraker.conf): WLED light strips controlled from Moonraker.
1545. **[preprocessor]** (moonraker.conf): Processing run on uploaded files.
1546. **[crowsnest]** (crowsnest.conf): The camera streaming service: resolution, frame rate, mode.

### Config settings (225)

1547. **[printer] kinematics**: How the motors move the toolhead: cartesian, corexy, delta and others.
1548. **[printer] max_velocity**: The fastest the toolhead may move, in mm/s.
1549. **[printer] max_accel**: The highest acceleration, in mm/s². Input shaper calibration suggests a safe value.
1550. **[printer] minimum_cruise_ratio**: How much of each short move must run at full speed; replaces max_accel_to_decel.
1551. **[printer] square_corner_velocity**: Speed allowed through a 90° corner (Klipper's jerk). Default 5 mm/s.
1552. **[printer] max_z_velocity**: The fastest Z may move, in mm/s.
1553. **[printer] max_z_accel**: The highest Z acceleration, in mm/s².
1554. **[stepper_x] step_pin**: The board pin that steps this motor.
1555. **[stepper_x] dir_pin**: The direction pin; add or remove ! to reverse the motor.
1556. **[stepper_x] enable_pin**: The pin that powers the driver; usually inverted (!).
1557. **[stepper_x] microsteps**: Steps per full motor step (16 or 32 are common).
1558. **[stepper_x] rotation_distance**: Distance moved per motor turn: 40 for a GT2 20-tooth pulley, 8 for a T8 lead screw.
1559. **[stepper_x] full_steps_per_rotation**: 200 for 1.8° motors, 400 for 0.9° motors.
1560. **[stepper_x] gear_ratio**: Gear reduction between motor and axis, e.g. 50:10.
1561. **[stepper_x] endstop_pin**: The endstop (or virtual sensorless endstop) for homing.
1562. **[stepper_x] position_endstop**: Where the endstop sits, in mm.
1563. **[stepper_x] position_min**: The lowest position the axis may move to.
1564. **[stepper_x] position_max**: The highest position the axis may move to.
1565. **[stepper_x] homing_speed**: Speed when homing, in mm/s.
1566. **[stepper_x] second_homing_speed**: Slower speed for the second, precise homing touch.
1567. **[stepper_x] homing_retract_dist**: How far to back off after the first homing touch.
1568. **[stepper_x] homing_positive_dir**: True when the endstop is at the maximum end of the axis.
1569. **[stepper_z] position_endstop**: With a Z endstop: the nozzle height when it triggers. Z_ENDSTOP_CALIBRATE sets it.
1570. **[extruder] nozzle_diameter**: The nozzle size in mm (0.4 is common).
1571. **[extruder] filament_diameter**: The filament size in mm (1.75 is common).
1572. **[extruder] rotation_distance**: Extruder steps: filament moved per motor turn. Calibrate it by extruding 100 mm and measuring.
1573. **[extruder] gear_ratio**: The extruder's gear reduction (e.g. 50:10 for many geared extruders).
1574. **[extruder] heater_pin**: The pin that drives the hotend heater.
1575. **[extruder] sensor_type**: The thermistor type. Wrong type = wrong temperatures.
1576. **[extruder] sensor_pin**: The pin the thermistor is read from.
1577. **[extruder] control**: How the heater is controlled: pid or watermark.
1578. **[extruder] pid_kp**: PID tuning (set by PID_CALIBRATE and SAVE_CONFIG); also pid_ki and pid_kd.
1579. **[extruder] min_temp**: Below this the printer shuts down (catches a broken thermistor).
1580. **[extruder] max_temp**: Above this the printer shuts down for safety.
1581. **[extruder] min_extrude_temp**: Extruding is refused below this (default 170 °C).
1582. **[extruder] max_extrude_only_distance**: The longest extrude-only move allowed (raise it for filament load macros).
1583. **[extruder] max_extrude_cross_section**: Limits how much plastic one move may push; protects against slicer mistakes.
1584. **[extruder] pressure_advance**: Pressure advance value (0 = off).
1585. **[extruder] pressure_advance_smooth_time**: Smooths pressure advance changes (default 0.040 s).
1586. **[extruder] instantaneous_corner_velocity**: The extruder's instant speed change allowed at corners.
1587. **[extruder] max_power**: Caps the heater power (0-1).
1588. **[extruder] smooth_time**: Averages temperature readings to cut noise.
1589. **[heater_bed] heater_pin**: The pin (or SSR) that drives the bed heater.
1590. **[heater_bed] sensor_type**: The bed thermistor type.
1591. **[heater_bed] max_temp**: Above this the printer shuts down for safety.
1592. **[heater_bed] pwm_cycle_time**: How often the heater switches; larger for mains SSRs (0.3 s or more).
1593. **[verify_heater] max_error**: How far below target, summed over time, before "not heating at expected rate".
1594. **[verify_heater] check_gain_time**: Seconds the heater has to start warming before it's an error.
1595. **[verify_heater] hysteresis**: Allowed temperature wobble, in °C.
1596. **[verify_heater] heating_gain**: Degrees it must rise within check_gain_time.
1597. **[heater_generic] gcode_id**: The name shown in temperature reports.
1598. **[temperature_sensor] sensor_type**: Type of the sensor: a thermistor, temperature_host, temperature_mcu…
1599. **[temperature_fan] target_temp**: The temperature the fan tries to keep.
1600. **[temperature_fan] max_speed**: The fan's top speed (0-1).
1601. **[fan] pin**: The part cooling fan's pin.
1602. **[fan] kick_start_time**: Runs the fan at full speed briefly to get it spinning.
1603. **[fan] off_below**: Speeds below this are treated as off (fans that stall when slow).
1604. **[fan] max_power**: Caps the fan's power (0-1), e.g. for a 12 V fan on 24 V.
1605. **[fan] cycle_time**: The PWM cycle time; some fans need a longer one.
1606. **[fan] hardware_pwm**: Use the board's hardware PWM for this fan.
1607. **[fan] tachometer_pin**: Reads the fan's speed (rpm) when it has a tach wire.
1608. **[heater_fan] heater**: The heater that turns this fan on (usually extruder).
1609. **[heater_fan] heater_temp**: The fan runs while the heater is above this (default 50 °C).
1610. **[heater_fan] fan_speed**: How fast the fan runs when on.
1611. **[controller_fan] idle_timeout**: Seconds the fan keeps running after motors and heaters stop.
1612. **[controller_fan] stepper**: Which steppers turn this fan on.
1613. **[probe] pin**: The probe's signal pin.
1614. **[probe] x_offset**: How far the probe sits from the nozzle in X.
1615. **[probe] y_offset**: How far the probe sits from the nozzle in Y.
1616. **[probe] z_offset**: The height at which the probe triggers; PROBE_CALIBRATE measures it.
1617. **[probe] speed**: Probing speed, in mm/s.
1618. **[probe] samples**: Probes per point (averaged).
1619. **[probe] sample_retract_dist**: How far to lift between samples.
1620. **[probe] samples_result**: How samples are combined: average or median.
1621. **[probe] samples_tolerance**: Readings further apart than this count as a bad sample.
1622. **[probe] samples_tolerance_retries**: How often to retry when samples disagree.
1623. **[probe] lift_speed**: Speed when lifting between probes.
1624. **[bltouch] sensor_pin**: The BLTouch signal pin (often with a pull-up ^).
1625. **[bltouch] control_pin**: The BLTouch servo pin.
1626. **[bltouch] stow_on_each_sample**: Raise the pin between samples (safer, slower).
1627. **[bltouch] probe_with_touch_mode**: Uses the BLTouch v3 touch mode.
1628. **[safe_z_home] home_xy_position**: Where to home Z, usually the bed centre.
1629. **[safe_z_home] z_hop**: Lift before homing so the nozzle clears the bed.
1630. **[safe_z_home] speed**: Speed when moving to the Z homing spot.
1631. **[bed_mesh] mesh_min**: The front-left corner of the probed area (probe position).
1632. **[bed_mesh] mesh_max**: The back-right corner of the probed area.
1633. **[bed_mesh] probe_count**: Points across and deep, e.g. 5,5.
1634. **[bed_mesh] speed**: Travel speed between mesh points.
1635. **[bed_mesh] horizontal_move_z**: Height while moving between points.
1636. **[bed_mesh] fade_start**: Height where mesh correction starts fading out.
1637. **[bed_mesh] fade_end**: Height where mesh correction has fully faded (0 = never fade).
1638. **[bed_mesh] algorithm**: How the mesh is interpolated: lagrange or bicubic.
1639. **[bed_mesh] mesh_pps**: Extra interpolated points between probed ones.
1640. **[bed_mesh] zero_reference_position**: The spot whose height counts as zero.
1641. **[bed_mesh] adaptive_margin**: Extra margin around the print when probing adaptively.
1642. **[bed_mesh] faulty_region_1_min**: Area of the bed to skip (a magnet or clip).
1643. **[screws_tilt_adjust] screw1**: Where screw 1 is (probe position); screw2, screw3… follow.
1644. **[screws_tilt_adjust] screw_thread**: The screw thread, e.g. CW-M3, so it can say which way to turn.
1645. **[z_tilt] z_positions**: Where each Z motor's pivot is.
1646. **[z_tilt] points**: Where to probe for Z_TILT_ADJUST.
1647. **[z_tilt] retries**: How many times to repeat until within tolerance.
1648. **[z_tilt] retry_tolerance**: Good enough, in mm.
1649. **[quad_gantry_level] gantry_corners**: The two opposite corners of the gantry.
1650. **[quad_gantry_level] points**: The four probe points.
1651. **[tmc2209] uart_pin**: The pin the board talks to this driver on.
1652. **[tmc2209] run_current**: Motor current while moving, in amps (RMS). Too high heats the motor.
1653. **[tmc2209] hold_current**: Current while standing still; usually left unset.
1654. **[tmc2209] stealthchop_threshold**: Below this speed the driver runs silent (StealthChop); 0 = always SpreadCycle.
1655. **[tmc2209] interpolate**: Smooths microsteps to 256; slightly less accurate.
1656. **[tmc2209] diag_pin**: Pin for sensorless homing stall detection.
1657. **[tmc2209] driver_sgthrs**: Stall sensitivity for sensorless homing (higher = more sensitive).
1658. **[tmc5160] cs_pin**: SPI chip select pin for this driver.
1659. **[tmc5160] sense_resistor**: The driver's sense resistor value; check the board's docs.
1660. **[tmc5160] driver_sgt**: Stall sensitivity for sensorless homing on 5160/2130 drivers.
1661. **[input_shaper] shaper_freq_x**: Resonance frequency to cancel on X, in Hz.
1662. **[input_shaper] shaper_freq_y**: Resonance frequency to cancel on Y, in Hz.
1663. **[input_shaper] shaper_type**: The shaper: mzv, ei, 2hump_ei, zv…
1664. **[input_shaper] damping_ratio_x**: How quickly X vibrations die out (default 0.1).
1665. **[resonance_tester] accel_chip**: Which accelerometer to use.
1666. **[resonance_tester] probe_points**: Where to shake the toolhead (usually the bed centre).
1667. **[resonance_tester] max_freq**: Highest frequency tested.
1668. **[adxl345] cs_pin**: The accelerometer's chip select pin.
1669. **[adxl345] axes_map**: Maps the sensor's axes onto the printer's.
1670. **[firmware_retraction] retract_length**: Retraction for G10, in mm.
1671. **[firmware_retraction] retract_speed**: Retraction speed, in mm/s.
1672. **[firmware_retraction] unretract_extra_length**: Extra filament pushed back after a retraction.
1673. **[firmware_retraction] unretract_speed**: Speed of unretracting.
1674. **[gcode_arcs] resolution**: Arc segment length in mm; smaller is smoother.
1675. **[virtual_sdcard] path**: The folder holding print files.
1676. **[virtual_sdcard] on_error_gcode**: G-code run when a print stops with an error.
1677. **[idle_timeout] timeout**: Seconds of nothing happening before the idle G-code runs (default 600).
1678. **[idle_timeout] gcode**: What happens when idle; by default motors and heaters off.
1679. **[pause_resume] recover_velocity**: Speed when moving back to the print after a pause.
1680. **[filament_switch_sensor] switch_pin**: The runout switch pin.
1681. **[filament_switch_sensor] pause_on_runout**: Pause when filament runs out (default true).
1682. **[filament_switch_sensor] runout_gcode**: G-code run on runout (e.g. M600).
1683. **[filament_switch_sensor] insert_gcode**: G-code run when filament is inserted.
1684. **[filament_motion_sensor] detection_length**: Filament that may pass without the sensor seeing movement before it counts as a jam.
1685. **[filament_motion_sensor] extruder**: Which extruder this sensor watches.
1686. **[save_variables] filename**: The file SAVE_VARIABLE writes to.
1687. **[gcode_macro] gcode**: The commands the macro runs (Jinja templates allowed).
1688. **[gcode_macro] description**: Text shown in the command list and web interfaces.
1689. **[gcode_macro] rename_existing**: Keeps the original command under a new name when overriding it.
1690. **[gcode_macro] variable_**: variable_<name> declares a macro variable with a starting value.
1691. **[delayed_gcode] initial_duration**: Seconds after start-up to run it (0 = only when scheduled).
1692. **[output_pin] pin**: The pin to switch.
1693. **[output_pin] pwm**: Allow values between 0 and 1 (dimming).
1694. **[output_pin] value**: The value at start-up.
1695. **[output_pin] shutdown_value**: The value Klipper sets on a shutdown.
1696. **[neopixel] chain_count**: How many LEDs are on the strip.
1697. **[neopixel] color_order**: The strip's colour order, e.g. GRB.
1698. **[neopixel] initial_red**: Red at start-up (0-1); also initial_green, _blue, _white.
1699. **[mcu] serial**: The board's USB serial path, e.g. /dev/serial/by-id/….
1700. **[mcu] canbus_uuid**: The board's CAN id instead of a serial path.
1701. **[mcu] baud**: Serial speed for boards on a UART.
1702. **[mcu] restart_method**: How Klipper resets the board (arduino, command, cheetah).
1703. **[stepper_y] position_max**: How far Y may travel.
1704. **[stepper_y] rotation_distance**: Y distance per motor turn (40 for a GT2 20-tooth pulley).
1705. **[stepper_z] rotation_distance**: Z distance per motor turn (8 for a common T8 lead screw).
1706. **[stepper_z] position_min**: How far below 0 Z may go (needed for negative Z offsets).
1707. **[stepper_z] homing_speed**: Z homing speed; keep it slow.
1708. **[extruder] step_pin**: The extruder motor's step pin.
1709. **[extruder] microsteps**: Extruder microsteps.
1710. **[extruder] full_steps_per_rotation**: 200 for 1.8° motors; some extruders use 0.9° motors (400).
1711. **[extruder] max_extrude_only_velocity**: Speed limit for extrude-only moves.
1712. **[extruder] max_extrude_only_accel**: Acceleration limit for extrude-only moves.
1713. **[heater_bed] control**: pid or watermark.
1714. **[heater_bed] min_temp**: Below this the printer shuts down (a broken thermistor reads very cold).
1715. **[heater_bed] sensor_pin**: The bed thermistor's pin.
1716. **[heater_generic] heater_pin**: The pin driving this heater.
1717. **[heater_generic] max_temp**: Above this the printer shuts down.
1718. **[temperature_sensor] min_temp**: Lowest reading treated as valid.
1719. **[temperature_sensor] max_temp**: Highest reading treated as valid.
1720. **[fan_generic] pin**: The fan's pin.
1721. **[fan_generic] max_power**: Caps the fan's power (0-1).
1722. **[fan_generic] shutdown_speed**: Fan speed set on a shutdown.
1723. **[controller_fan] pin**: The electronics fan's pin.
1724. **[controller_fan] fan_speed**: Speed while running.
1725. **[probe] activate_gcode**: G-code run before each probe (deploy macros).
1726. **[probe] deactivate_gcode**: G-code run after each probe (stow macros).
1727. **[probe_eddy_current] z_offset**: Height of the eddy probe reading relative to the nozzle.
1728. **[bed_mesh] split_delta_z**: How small a height change splits a move (smoother following).
1729. **[bed_mesh] move_check_distance**: How often a long move is checked against the mesh.
1730. **[bed_screws] screw1**: Where bed screw 1 is (nozzle position) for BED_SCREWS_ADJUST.
1731. **[bed_screws] horizontal_move_z**: Height while moving between screws.
1732. **[skew_correction] skew_profile**: Skew profiles are saved under [skew_correction name] sections.
1733. **[z_thermal_adjust] temp_coeff**: How much Z changes per degree of frame temperature.
1734. **[axis_twist_compensation] calibrate_start_x**: Where the twist calibration starts on X.
1735. **[homing_override] gcode**: The G-code that replaces G28.
1736. **[homing_override] set_position_z**: Treat Z as at this height before homing (lets it lift first).
1737. **[dual_carriage] axis**: Which axis the second carriage moves on.
1738. **[manual_stepper] velocity**: Default speed for MANUAL_STEPPER moves.
1739. **[servo] pin**: The servo signal pin.
1740. **[servo] maximum_servo_angle**: The servo's full range in degrees.
1741. **[gcode_button] press_gcode**: G-code run when the button is pressed.
1742. **[gcode_button] release_gcode**: G-code run when the button is released.
1743. **[display] lcd_type**: The kind of LCD on the printer.
1744. **[respond] default_type**: Message type for M118/RESPOND (echo, command, error).
1745. **[sdcard_loop] enable**: Present means SDCARD_LOOP commands work.
1746. **[pause_resume] enable**: Present means PAUSE and RESUME work.
1747. **[force_move] enable_force_move**: Allows FORCE_MOVE and SET_KINEMATIC_POSITION (use with care).
1748. **[stepper_x] homing_retract_speed**: Speed when backing off after the first homing touch.
1749. **[stepper_x] step_pulse_duration**: Minimum step pulse length; some external drivers need more.
1750. **[extruder] pullup_resistor**: The board's thermistor pull-up resistor value (default 4700).
1751. **[extruder] pwm_cycle_time**: How often the heater is switched.
1752. **[extruder] max_delta**: With watermark control: how far above or below target before switching.
1753. **[bltouch] pin_up_touch_mode_reports_triggered**: Set False for clones that report differently in touch mode.
1754. **[bltouch] set_output_mode**: Output mode for BLTouch v3: 5V or OD.
1755. **[bed_mesh] round_probe_count**: Points across the bed on a round (delta) printer.
1756. **[bed_mesh] bicubic_tension**: How tightly the bicubic mesh follows the points.
1757. **[bed_mesh] mesh_radius**: Radius of the probed area on a round bed.
1758. **[bed_mesh] mesh_origin**: Centre of the probed area on a round bed.
1759. **[z_tilt] speed**: Travel speed between probe points.
1760. **[z_tilt] horizontal_move_z**: Height while moving between probe points.
1761. **[quad_gantry_level] max_adjust**: Largest correction allowed; bigger means something is wrong.
1762. **[screws_tilt_adjust] speed**: Travel speed between screws.
1763. **[screws_tilt_adjust] horizontal_move_z**: Height while moving between screws.
1764. **[input_shaper] damping_ratio_y**: How quickly Y vibrations die out (default 0.1).
1765. **[resonance_tester] min_freq**: Lowest frequency tested.
1766. **[resonance_tester] accel_per_hz**: How hard the test shakes per hertz.
1767. **[filament_switch_sensor] event_delay**: Minimum time between runout events.
1768. **[filament_switch_sensor] pause_delay**: Delay between the pause and the runout G-code.
1769. **[temperature_fan] pin**: The fan's pin.
1770. **[temperature_fan] control**: pid or watermark, like a heater.
1771. **[neopixel] pin**: The LED strip's data pin.

### Guides (50)

1772. **Set the Z offset with the paper test** (Calibration)
1773. **Fine-tune the first layer live** (Calibration)
1774. **Make a bed mesh** (Calibration)
1775. **Level the bed screws** (Calibration)
1776. **Tune the nozzle heater (PID)** (Calibration)
1777. **Tune the bed heater (PID)** (Calibration)
1778. **Calibrate input shaping** (Calibration)
1779. **Tune pressure advance** (Calibration)
1780. **Calibrate the extruder (rotation distance)** (Calibration)
1781. **Calibrate flow** (Calibration)
1782. **Find the best temperature for a filament** (Calibration)
1783. **Tune retraction** (Calibration)
1784. **Check the probe is reliable** (Calibration)
1785. **Clear a clog with a cold pull** (Maintenance)
1786. **Change the nozzle** (Maintenance)
1787. **Load filament** (Maintenance)
1788. **Unload filament** (Maintenance)
1789. **Dry filament** (Maintenance)
1790. **Clean the build plate** (Maintenance)
1791. **Check the belts** (Maintenance)
1792. **Clean and lubricate the rails** (Maintenance)
1793. **Clean the extruder gears** (Maintenance)
1794. **Recover from a Klipper shutdown** (Recovering)
1795. **Fix a config error after editing printer.cfg** (Recovering)
1796. **Rescue a print with a bad first layer** (Recovering)
1797. **Add a printer** (App)
1798. **Reach your printers away from home** (App)
1799. **Back up the app's settings** (App)
1800. **Get alerts when a print ends** (App)
1801. **Print several files in a row** (App)
1802. **Print ABS or ASA without warping** (Printing)
1803. **Print TPU (flexible)** (Printing)
1804. **Print PETG cleanly** (Printing)
1805. **Use carbon or glass fibre filament** (Printing)
1806. **Anneal PLA for heat resistance** (Printing)
1807. **Embed nuts or magnets mid-print** (Printing)
1808. **Change filament mid-print** (Printing)
1809. **Cancel one failed object** (Printing)
1810. **Find why a print failed** (Recovering)
1811. **Update Klipper and Moonraker** (Maintenance)
1812. **Back up printer.cfg** (Maintenance)
1813. **Check a printer's camera** (App)
1814. **Use the console safely** (App)
1815. **Share printers with another device** (App)
1816. **Keep the screen on while watching a print** (App)
1817. **Replace a PTFE tube** (Maintenance)
1818. **Read a bed mesh** (Calibration)
1819. **Move a printer to a new address** (App)
1820. **Organise files with stars and tags** (App)
1821. **Clean a dirty probe** (Maintenance)

### Tips (197)

1822. Wash the build plate with dish soap and warm water when prints stop sticking; fingerprints are the usual cause.
1823. Wipe the plate with isopropyl alcohol between prints, and wash it with soap now and then.
1824. Glue stick on the plate helps PETG release and nylon stick.
1825. Preheat the bed before you slice: it is warm by the time the file arrives.
1826. Check the spool has enough filament for the print before you start it.
1827. Clip the loose end of the spool when you unload it, or it tangles.
1828. Dry nylon, TPU and PVA before every print; they soak up water within hours.
1829. If filament pops or crackles as it prints, it is wet. Dry it.
1830. Store spools in a sealed box with desiccant.
1831. A textured PEI plate hides small first-layer flaws and releases parts when cool.
1832. Let the bed cool before removing PLA from a PEI sheet; it often pops off by itself.
1833. Run a bed mesh after moving the printer or changing the plate.
1834. Re-check the Z offset after changing the nozzle.
1835. Print a first-layer test square after any change to the bed or nozzle.
1836. Keep the printer on a solid, level surface; wobbly tables cause ringing.
1837. Close the enclosure for ABS, ASA, PC and nylon; open it for PLA.
1838. Let an enclosed printer warm up for 10 minutes before ABS or ASA.
1839. Use a hardened nozzle for carbon fibre, glass fibre, glow and metal-filled filament.
1840. Brass nozzles wear out: if prints get messy over time, try a new one.
1841. Keep a spare nozzle and a spare PTFE tube in the drawer.
1842. Rotate parts so the forces run along the layers, not across them.
1843. More walls make a part stronger than more infill does.
1844. Put the seam at the back or in a sharp corner so it hides.
1845. Use a brim on tall, thin parts and on materials that warp.
1846. Tree supports touch the part in fewer places and peel off more cleanly.
1847. Five or more top layers stop pillowing on flat tops.
1848. Turn on thumbnails in the slicer to see previews in the app.
1849. Turn on "label objects" in the slicer so you can cancel one part mid-print.
1850. Adaptive bed mesh probes only where the print goes, saving minutes.
1851. Arc fitting makes smaller files with smoother curves.
1852. A 0.6 mm nozzle prints big parts much faster with little visible difference.
1853. Thinner layers look smoother on curves but take much longer.
1854. Variable layer height gives fine detail only where it is needed.
1855. Print several small parts at once: each layer gets more time to cool.
1856. Set a minimum layer time so tiny parts don't melt.
1857. Slow outer walls look better; fast inner walls save time.
1858. Calibrate flow for each new filament brand.
1859. Calibrate pressure advance for sharp corners without blobs.
1860. Use the slicer's estimated filament weight to check the spool has enough.
1861. Watch the first layer: most failures start there.
1862. Babystep the Z offset during the first layer if lines don't touch or look scraped.
1863. If one object fails, cancel just that object instead of the whole plate.
1864. Lower the speed factor for a tricky section and raise it again afterwards.
1865. Pause at a layer to drop in magnets, nuts or a second colour.
1866. The camera's snapshot is a quick way to check a print from another room.
1867. Turn the printer's lights on before watching the camera at night.
1868. If you hear clicking from the extruder, slow down or raise the temperature.
1869. Let PETG and ABS cool on the plate; prying them off hot bends them.
1870. Remove support material with flush cutters and pliers, not fingers.
1871. Anneal PLA in an oven for extra heat resistance; parts shrink slightly.
1872. Rate prints in History to see which settings work best over time.
1873. Add a note to a print in History to remember what you changed.
1874. Clean the extruder gears every few spools; plastic dust makes them slip.
1875. Check the belt tension every few months.
1876. Clean and lightly lubricate the rails and lead screws when they get noisy.
1877. Blow dust out of the fans and electronics now and then.
1878. Look at the nozzle with a torch: plastic wrapped around it means a blob is forming.
1879. Replace a PTFE tube that is brown or melted at the end.
1880. Tighten the frame screws after moving the printer.
1881. Run PID_CALIBRATE after changing the heater, thermistor or nozzle type.
1882. Run SHAPER_CALIBRATE after adding weight to the toolhead.
1883. Update Klipper and Moonraker together, then FIRMWARE_RESTART.
1884. Back up printer.cfg before editing it.
1885. Keep the printer's firmware and the app up to date for fixes.
1886. Type HELP in the console to list every command your printer knows.
1887. Tap ? in the console to search all commands and see what each one does.
1888. Error lines in the console have an Explain button with the likely fix.
1889. Marlin commands like M500 don't exist in Klipper; the console tells you the Klipper way.
1890. Press ↑ in the console to bring back earlier commands.
1891. Press Tab in the console to complete a command name.
1892. SAVE_CONFIG writes calibration results into printer.cfg and restarts Klipper.
1893. FIRMWARE_RESTART clears a Klipper shutdown once the cause is fixed.
1894. QUERY_ENDSTOPS shows whether each endstop is pressed: handy for wiring checks.
1895. QUERY_PROBE tells you whether the probe is triggered right now.
1896. PROBE_ACCURACY shows how repeatable the probe is; under 0.01 mm is great.
1897. GET_POSITION shows where Klipper thinks the toolhead is.
1898. BED_MESH_OUTPUT prints the current mesh in the console.
1899. SET_GCODE_OFFSET Z_ADJUST=0.02 MOVE=1 raises the nozzle by 0.02 mm (babystep).
1900. TURN_OFF_HEATERS switches every heater off at once.
1901. M84 turns the motors off; the printer then needs homing again.
1902. Long-press a printer card for quick actions.
1903. Give each printer a colour in its settings to tell them apart at a glance.
1904. The Wall shows every printer's camera at once.
1905. Search History by file name to find how long a print took last time.
1906. Export History as CSV for your own spreadsheets.
1907. Set filament prices in Settings to see the cost of every print.
1908. Quiet hours keep alerts silent at night; failures still come through.
1909. Use the Help page to look up a term, a material or a print problem.
1910. The material guide fills in a sensible nozzle and bed temperature for you to confirm.
1911. Pull down on a list to refresh it.
1912. Never leave a printer printing while nobody is in the building.
1913. Put a smoke alarm above the printer.
1914. Ventilate the room when printing ABS, ASA and resin-like materials.
1915. Turn the heaters off before working on the hotend, unless a task needs heat.
1916. Unplug the printer before touching its wiring.
1917. The emergency stop halts everything; FIRMWARE_RESTART brings it back.
1918. Print a calibration cube after any big change; it shows problems quickly.
1919. A temperature tower finds the best temperature for a new filament in one print.
1920. Keep a notebook of settings that worked for each filament brand.
1921. Label your spools with the date you opened them.
1922. Silica gel beads that change colour show when the desiccant is used up.
1923. Store flexible filament loosely; tight bends can make it kink.
1924. Cut filament at an angle before loading; it feeds more easily.
1925. Heat the nozzle before unloading so filament doesn't snap off inside.
1926. Check the nozzle is tight while hot after changing it.
1927. After changing a nozzle, re-run a first-layer test.
1928. Wipe the PEI with a little water and dish soap, then dry it fully.
1929. Never touch the build surface with greasy fingers.
1930. Textured plates release parts best once fully cooled.
1931. Brims are easier to remove with a deburring tool.
1932. A small chamfer on bottom edges hides elephant foot.
1933. Design holes as teardrops when printing them sideways.
1934. Leave 0.2-0.4 mm between parts that must fit together.
1935. Heat-set inserts make printed threads last much longer.
1936. Print functional parts with 4 or more walls.
1937. Ironing makes flat top surfaces smooth but adds time.
1938. A brim on PETG helps with corners but is harder to remove.
1939. Supports at 0.2 mm Z distance usually snap off cleanly.
1940. Paint supports only where needed to save cleanup time.
1941. For tall prints, slow down the top so it doesn't wobble.
1942. For clear PETG, print slower with fewer walls and no infill.
1943. Silk PLA looks best printed a little hotter and slower.
1944. Matte PLA hides layer lines well.
1945. Wood PLA can be sanded and stained.
1946. ASA is a good choice for parts that live outdoors.
1947. Use PETG for parts near heat or in a car, not PLA.
1948. TPU prints best slowly, with little or no retraction.
1949. Keep the printer away from windows and air conditioning.
1950. An enclosure keeps ABS from cracking and warping.
1951. Clean the probe tip; dirt makes it read wrong.
1952. A new bed mesh after a big temperature change gives a better first layer.
1953. Heat soak for 10 minutes before probing for big prints.
1954. If prints start failing suddenly, check what changed last.
1955. Watch the first few minutes of a new filament or new settings.
1956. The History page shows how long a file took last time.
1957. Use pause at layer to embed magnets or nuts.
1958. The speed factor changes speed live; it resets for the next print.
1959. The flow factor changes extrusion live; use it to rescue a print.
1960. Keep Z offset changes once you're happy with them (save them on the printer).
1961. Look up any printer.cfg setting in Help, Config.
1962. Look up any Klipper error in Help, Errors.
1963. Search Help, Print problems by what you see, like "stringing".
1964. If a print fails at the same height twice, look at the model there, not the printer.
1965. Thin walls print best when their width is a multiple of the line width.
1966. A slower first layer sticks better than a hotter one.
1967. Raise the bed temperature 5 °C if corners lift on a cold day.
1968. Wipe the nozzle before a print so ooze doesn't land on the first layer.
1969. Check the spool turns freely; a snag pulls the print sideways.
1970. Use a spool holder that sits level, or the spool can walk off.
1971. Keep the area around the printer clear; moving parts catch cables.
1972. Route cables so they can't rub on moving parts.
1973. Tighten the hotend fan and part fan screws now and then.
1974. Listen to the printer: a new noise often means something came loose.
1975. Big flat parts warp less with rounded corners.
1976. Split huge prints into parts that fit flat on the bed.
1977. Orient holes vertically for round holes without supports.
1978. Text on top surfaces prints cleaner than text on walls.
1979. Use a 0.2 mm nozzle for tiny details, a 0.6 mm one for speed.
1980. Change only one setting at a time when tuning.
1981. Keep a test print you trust to compare after changes.
1982. Keep a log of nozzle changes; Z offset usually changes with them.
1983. Use the camera snapshot to check prints overnight without getting up.
1984. Turn the printer's light off when you don't need the camera; it saves the LEDs.
1985. Name your printers clearly; it helps when you have several.
1986. Group printers (e.g. Garage, Office) to filter the home screen.
1987. Pin a note to a printer for things like "nozzle changed to 0.6 mm".
1988. Export your History now and then as a backup.
1989. Back up the app's settings before changing phones.
1990. Use tags on files (#gifts, #parts) to find them again later.
1991. Star the files you print often to find them quickly.
1992. Tidy up in Files finds duplicate and old files taking space.
1993. Queue several files so the next one starts when the plate is clear.
1994. Start a print later so it finishes when you are home.
1995. Heat the chamber first for ABS and ASA, then start the print.
1996. Check the material warning when starting a print; it catches the wrong filament.
1997. The printer page's "Done at" time already allows for this printer's real speed.
1998. If the estimate is always off, match the slicer's machine limits to the printer.
1999. A 0.1 mm feeler gauge gives a more repeatable Z offset than paper.
2000. Measure test prints with calipers to check flow and shrinkage.
2001. Clear a partial clog from below with a fine needle while the nozzle is hot.
2002. Clean the outside of a warm nozzle with a brass brush.
2003. Nylon holds well on a garolite (G10) sheet.
2004. Painter's tape helps PLA stick to a glass bed.
2005. Sand prints wet, going finer each time, for a smooth finish.
2006. Use a filler primer before painting to hide layer lines.
2007. ABS can be smoothed with acetone vapour; do it outdoors.
2008. Brush on epoxy for a glossy, tougher surface.
2009. Let big parts cool slowly to reduce warping and cracks.
2010. Print a calibration cube to check X, Y and Z sizes.
2011. Print an overhang test to see how far your cooling can go.
2012. A tolerance test shows how tight parts can fit on your printer.
2013. Keep the printer's fans clean; dust lowers cooling.
2014. Check the bed screws after moving the printer.
2015. Label the printer with its nozzle size after a change.
2016. Keep paper, cloth and other things that burn away from the hotend.
2017. A switched power strip turns the printer and its lights off together.
2018. Benchy is a quick all-round test after big changes.

## Round 2: code features

Real code features only, no reference entries. Numbering continues from the list above. Every batch passed `flutter analyze` and `flutter test`. The first 110 features then went through a separate review, followed by a phone-layout, large-text, accessibility and error-state audit of every core screen. That audit is now part of the tests in `test/core_layout_test.dart`: each core screen at 320, 360 and 1280 px, with data, empty and with long names, at 1.5× text, with labelled controls and 48 px tap targets, and when the printer fails.
The round stopped short of the planned two halves of about 250. The ideas left for these screens either need files other sessions own, or would be padding:
- `moonraker.dart`: upload progress, a reconnect button, reading printer.cfg, the printer's own extrude limit, and "last seen" for offline printers.
- `charts.dart`: tapping a chart bar, and one-line value labels.

### Audit of round 2 (fixed, not counted)

- The camera said "Reconnecting…" after a failed reconnect when nothing was retrying; a failed reconnect now schedules the next try, and the label shows only while one is pending.
- What's new kept the last search filtering the list with an empty search box; the search now resets when the page closes.
- The History tab dot wasn't cleared when the page opened straight on History, and didn't appear until something else rebuilt the page; both are fixed.
- "What went wrong?" and "Search the help instead" opened Help on whichever tab was used last; they now open on Print problems.
- Hiding or showing a Wall tile's camera did nothing until the next 30-second refresh; it now answers at once.
- The Wall cycle could stay held after the hovered tile disappeared; the hold now resets.
- The fullscreen camera's progress line ran off a phone screen; it now wraps.
- The printer page's Help button crowded the title on phones; it now shows only on screens 600 px and wider.
- "Tell me at…" offered an impossible range at 99%; it's now hidden from 99%.
- A "Tell me at…" alert stayed armed forever after a firmware restart; it now ends on any state other than printing or paused.
- Find highlighting could shift or crash on characters whose lowercase form is a different length; it now matches without lowercasing.
- A printer name with / or : broke the fullscreen snapshot's file name; the name is now sanitised.
- Tidy up counted files in hidden dot folders as deleted and forgot their tags; those folders are now skipped.
- The "back to default" button only appeared after reopening Settings; it now appears as soon as a value changes.
- The restore preview counted the printer list as one of the settings; the count is now correct.
- The printer screen's "Normal" speed was half the old speed; Normal is the old speed again and Fast is quicker.
- Phone layout audit (new test/core_layout_test.dart): the jog pad overflowed 11–51 px on 320–360 px phones and now scales to fit.
- History's charts overflowed on phones; they now use short labels and drop the unit on narrow screens. The real fix in charts.dart was reported to its owner.
- Large text (1.5×): the jog step caption overflowed and now wraps.
- Accessibility: panel header buttons (Export, Objects, Refresh…) had 32–40 px tap targets and now get the full 48 px. Labelled-control and tap-size checks now run on the console, Control, Files and History.
- Error states: Files and History now have tests showing the error with Retry, and no endless spinner when searching, while the printer fails.
- Accessibility: the home screen's sort and hide-offline buttons were 40 px, and the printer title's long-press target was 36 px; all are now 48 px. The printer page (all 5 tabs) and the home screen are now checked by tests.
- Large text: camera messages (No camera, Retry…) overflowed small camera boxes and now scale down. Wall tiles now grow with the system text size, and the Wall title shrinks to fit. Settings, Help and the Wall are now checked at 320 px with 1.5x text.

### Printer page

2019. [tool] "Last print" on an idle printer opens the History tab
2020. [tool] Title bar shows how long the printer has been idle (from 5 minutes)
2021. [tool] Title bar says "offline" when the printer can't be reached
2022. [tool] Tap the pinned note to change or remove it
2023. [tool] Long-press the pinned note to copy it
2024. [tool] Printing: "Layers done" as a percentage
2025. [tool] Objects sheet: how many objects are printing, how many skipped and which one is printing now
2026. [tool] Objects sheet: "Printing now" under the current object
2027. [tool] Objects sheet: tapping an already-skipped object says so instead of asking again

### Files

2028. [tool] Search and filters show as chips with × to remove each one
2029. [tool] Filtered results show how many files and their total size
2030. [tool] Folder rows show how many folders and files they hold, and their size (once opened)
2031. [tool] Queue: tap a thumbnail for a big picture
2032. [tool] Send to another printer: busy printers say when they'll be free
2033. [tool] Tidy up: forget the tags and stars of files deleted elsewhere

### History

2034. [tool] Print details at a glance: status, start, end, print time, slicer estimate, filament, cost and material
2035. [tool] Print details: how many times this file was printed and how many finished
2036. [tool] The print running now shows its live progress in the list
2037. [setting] Slideshow speed: Slow
2038. [setting] Slideshow speed: Normal
2039. [setting] Slideshow speed: Fast

### Control

2040. [tool] Jog step "Other…": any step from 0.01 to 100 mm, remembered per printer
2041. [tool] A large live Z offset (0.3 mm or more) suggests recalibrating, with where to find the guide
2042. [tool] Long-press a recent macro to change its parameters before running it again

### Console

2043. [tool] Search recent commands
2044. [tool] Forget a single recent command

### Settings

2045. [setting] Alert: Filament dryer finished (can now be turned off)
2046. [setting] "Bed counts as cool below" for the bed-cooled alert (20–60 °C)
2047. [tool] Restore says how many printers and settings the backup holds before replacing anything

### Home and printers

2048. [tool] "Lights off" for every printer carries on past one that fails and says which (and says when no light is on)
2049. [tool] "Pause all" carries on past a printer that fails and says which
2050. [tool] Find printers: "Other network…" scans a network you type (e.g. 192.168.2)
2051. [tool] Find printers: results show Klipper's state and Moonraker's version

### QR scanning

2052. [tool] "Paste the code instead" button on the scan screen
2053. [tool] Torch button on the scan screen (phones)
2054. [tool] A frame shows where to hold the code
2055. [tool] Camera access turned off: says how to fix it, and that pasting works

### Camera

2056. [tool] While reconnecting by itself, the camera says which attempt it's on
2057. [tool] Fullscreen camera: Save a snapshot button
2058. [shortcut] Fullscreen camera: S saves a snapshot

### Updates and What's new

2059. [tool] Update check explains GitHub's hourly limit instead of "GitHub returned 403"
2060. [tool] What's new: search every version's changes (with a "no change mentions …" message)

### Wall

2061. [tool] Cycle mode holds while the pointer is over the printer shown
2062. [tool] Tiles show the heater targets while heating (215/215°)
2063. [tool] Hide a tile's camera (saves data); "Show camera" brings it back

### Printer screen (U1)

2064. [setting] Refresh speed: Fast
2065. [setting] Refresh speed: Normal
2066. [setting] Refresh speed: Data saver
2067. [tool] Turn the picture 90° (touches still land in the right place)

### U1 panels

2068. [tool] Timelapses: "Show all" beyond the first 20
2069. [tool] Timelapses: delete every video older than 30 days in one go (asks first, says how much space)
2070. [tool] Spools panel title says how many spools are running low
2071. [tool] Rules: refresh button (also refreshes "Last ran")
2072. [tool] Rules: edit a G-code rule's commands
2073. [tool] Printer health: "Checked at" time

### Printer page (alerts)

2074. [tool] "Tell me at…": an alert when the print reaches a percentage you pick (one per printer, cancellable)
2075. [tool] The alert says so if the print ends before reaching it

### Settings

2076. [tool] Notifications: "Quiet now, until 07:00" while quiet hours are on
2077. [tool] Number fields: a "back to default" button appears once changed
2078. [tool] Share printers: choose which printers go in the code
2079. [tool] Share printers: says when there's too much for one QR code (Copy code still works)

### Material guide in more places

2080. [safety] Printing: a note when the nozzle is set more than 10 °C outside the guide's range for the file's filament
2081. [tool] File details: the guide's temperatures and needs for the file's filament
2082. [tool] Settings, Temperature presets: "Fill from the material guide" (PLA, PETG, ABS, ASA, TPU; shows them first)

### Small conveniences

2083. [tool] Printing: long-press the file name to copy it
2084. [tool] Queue: "+" adds another copy of a job
2085. [tool] Console: pin a recent command to the quick commands (from the recent search)
2086. [setting] Console filter: "Mine" (only the commands you sent)
2087. [setting] Help opens on the tab you used last

### Quick actions (long-press a printer card)

2088. [tool] Files: opens the printer on its Files tab
2089. [tool] History: opens the printer on its History tab
2090. [tool] Console (when online)
2091. [tool] Copy status (while printing)

### More

2092. [tool] Overview quick actions: Light on / Light off
2093. [tool] Control: flow chips 95% / 100% / 105%
2094. [tool] File details from a search: "Open folder" goes to the file's folder
2095. [tool] Wall: right-click a tile for the full-screen camera
2096. [setting] Camera adjust: Rotate 90° left
2097. [tool] Help, Print problems: Copy (symptom, why, what to try)
2098. [tool] History stats: Printed most (file and count)
2099. [tool] History stats: This month (prints and print time)

### Console and Help

2100. [tool] Console: the Send button shows a ring while a command is still running (homing, probing)
2101. [tool] Console: "Find in output" highlights every match in the lines
2102. [setting] Help, Materials: filter by family (PLA, PETG, ABS, nylon, flexible and the rest)

### Files and History

2103. [setting] Files grid: bigger or smaller tiles
2104. [safety] Renaming a file without its .gcode ending asks whether to keep it
2105. [tool] Print details: add or change the note on that print
2106. [tool] History exports are named after the printer

### Printers, Wall and screens

2107. [safety] Printer settings: the API key is hidden like a password, with Show/Hide
2108. [tool] Wall tiles show the printer's colour
2109. [tool] The screen stays on while the fullscreen camera is open
2110. [tool] The screen stays on while using the printer's own screen (U1)

### Overview

2111. [setting] Temperature chart: last 2 minutes
2112. [setting] Temperature chart: last 5 minutes
2113. [setting] Temperature chart: last 10 minutes
2114. [tool] Printing: tap the Speed / flow tile to change them on the Control tab
2115. [tool] Quick actions: Motors off when the printer is idle (asks first)

### Control

2116. [tool] Extruder: "Load filament" and "Unload filament" chips when the printer has those macros (asks first)
2117. [setting] Macros: helper macros (names starting with _) hidden, with Show helpers / Hide helpers

### Files, console and exports

2118. [tool] File details: hover or long-press the age for the exact upload time
2119. [tool] Command reference: the commands you used lately, first
2120. [tool] History exports (CSV and JSON) include your rating and note for each print

### Batch H

2121. [tool] History tab shows a red dot after a print failed, until you open History
2122. [tool] First layer: a reminder to check it, and where babystepping is
2123. [tool] History, Failed filter: remove the shown failed prints from history in one go (asks first; files stay)
2124. [setting] Appearance: Tenths of a degree (214.6° instead of 215°)
2125. [tool] Printer page: Help button in the title bar (screens 600 px and wider)
2126. [tool] Help, Guides: tick steps off as you go
2127. [tool] Fullscreen camera overlay shows the nozzle and bed temperatures too
2128. [tool] Find printers: results in name order

### Errors at a glance

2129. [tool] Home cards show Klipper's error when a printer is in an error state
2130. [tool] Home cards show why an offline printer can't be reached
2131. [tool] Wall tiles show why an offline printer can't be reached
2132. [tool] Help, Errors: paste an error message to get the best-matching explanation first
2133. [tool] Help: the Errors tab's search box says you can paste an error

### Printer link, uploads and config
2134. [tool] Printer page, offline: a "Retry now" button reconnects at once instead of waiting for the next retry (never sends G-code)
2135. [tool] Printer page, offline: shows when the printer was last seen
2136. [tool] Home cards: offline printers show when they were last seen
2137. [tool] Status pill says "Offline" (not "Reconnecting") after three failed tries, on Home, Wall and the printer page
2138. [tool] Files: uploads show a progress ring and percentage on the upload button
2139. [tool] Files: an upload in progress can be cancelled from the upload button; the rest of a multi-file batch stops too
2140. [tool] Control: the cold-extrude check uses the printer's own min_extrude_temp instead of a fixed 170 °C
2141. [tool] Control: the extruder hints quote the printer's real minimum extrude temperature
2142. [tool] Control, Macros: the "Show helpers" toggle now appears when the printer has _helper macros (it never showed before)
2143. [tool] U1 alert rules: a failed read shows the error with Retry instead of an empty list
2144. [tool] Files menu: "Printer config (read-only)" lists printer.cfg first, then included files, backups last
2145. [tool] Config viewer: opens any config file as read-only text with line, section counts and file size
2146. [tool] Config viewer: tap a [section] header to see what it does and its settings from the Help reference
2147. [tool] Config viewer: find-in-file highlights matching lines
2148. [tool] Config viewer: jump to any section from a menu
2149. [tool] Config viewer: copy the whole file
2150. [tool] Config viewer: errors show with Retry
2151. [tool] History: tap a month's bar in Prints per month to show only that month's prints
2152. [tool] History: tap a week's bar in Filament per week to show only that week's prints
2153. [tool] History: the picked month or week shows as a chip you can clear; Clear filters and Export CSV follow it
2154. [tool] Printer health: lists Klipper's config warnings (deprecated options) with section and option
2155. [tool] Printer health: says when calibration results are waiting for SAVE_CONFIG
2156. [tool] Printer health: shows the MCU firmware version and warns when it's a different build from Klipper
2157. [tool] Config viewer: lines Klipper warns about are marked; tap one to read the warning
2158. [tool] Config viewer: a banner says when calibration results are waiting for SAVE_CONFIG
2159. [tool] Config viewer: tap an [include file.cfg] line to open that file
2160. [tool] Config viewer: the SAVE_CONFIG block is coloured, and its marker line explains what it is
2161. [tool] Config viewer: compare a file with another one (e.g. a backup) as a line diff with context
2162. [tool] Config viewer: line height grows with the system text size
2163. [tool] Printer logs: "Problems only" shows just errors, warnings, shutdowns and lost-communication lines
2164. [tool] Printer logs: "Since last restart" hides everything before Klipper or Moonraker last started
2165. [tool] Printer logs: tap a line for its plain-language explanation (when the app knows it) and Copy line
2166. [tool] Printer logs: "Load older" fetches more of the log, up to 1 MB
2167. [tool] Printer logs: copy all the lines shown, oldest first
2168. [tool] Printer logs: shows how many lines and how much of the log is shown; errors have Retry
2169. [tool] Files, Tidy up: shows the printer's free space
2170. [tool] Files: an upload bigger than the printer's free space is refused before sending, with the sizes
2171. [tool] Printer page, Home and Wall: "Klipper shut down", "Klipper error" or "Starting" instead of "Connecting" when the printer answers but Klipper isn't ready, with Klipper's own message
2172. [tool] Printer page: when Klipper is down, the title says so instead of "Connecting to printer", and the error explanation uses Klipper's message
2173. [tool] Alerts: an urgent alert when Klipper shuts down or errors during a print
2174. [tool] Alerts: an alert when a running print has had no answer (or Klipper not running) for 10 minutes
2175. [tool] Alerts: a pause alert names the filament run-out sensor that fired
2176. [tool] Home cards: last seen survives an app restart, with what the printer was doing ("was printing benchy.gcode at 63%")
2177. [tool] Printer page, offline with no remote access code: says how to add one for use away from home
2178. [tool] Files: the list reloads by itself when files change on the printer (an upload from a slicer or another app)
2179. [tool] Control, Macros: a macro's own description shows in its tooltip and options sheet
2180. [tool] Console: suggestions show the printer's own description of a command or macro
2181. [tool] Overview: filament run-out sensors show filament in / no filament / sensor off
2182. [tool] Overview: other temperature sensors (host, MCU, extra heaters and fans) show read-only under the gauges (on the home network)
2183. [tool] Home, first run: "Import its printers" from another device's code, next to Find printers
2184. [tool] Search files on every printer: says which printers couldn't be searched instead of "No file"
2185. [tool] Home cards and Wall tiles: a globe icon when the printer is connected from away through the home bridge
2186. [tool] Alerts (Android): problems, finished prints and progress use separate notification channels, so each can have its own sound
2187. [tool] Overview: "Flow now" uses your filament diameter setting instead of assuming 1.75 mm
2188. [tool] Camera: uses the rotation, mirroring and aspect ratio set for the camera in the printer's web UI, until you adjust it in the app
2189. [tool] Camera: Reset returns to the printer's own camera settings
2190. [tool] Camera: a rotated (90°) camera keeps its proportions
2191. [tool] Add printer: Test shows its result in the dialog with a progress bar, instead of a toast behind it
2192. [tool] Add printer: Test fills an empty Name from the printer's host name
2193. [tool] Add printer: the address field says host names work too ("IP address or name")
2194. [tool] Add printer: API key, camera, connection and slicer are under "More options" (open when editing a printer that uses them)
2195. [tool] Printer health: Moonraker's news (breaking changes, security notices) that aren't dismissed
2196. [tool] Printer health: MCU load, with a warning when it's over 80%
2197. [tool] Settings, Alerts: on iPhone and iPad it says plainly that alerts come only while the app is open or just left
2198. [tool] Alerts (Android): the 25/50/75% progress alert shows a progress bar and updates quietly
2199. [tool] Control, Macros: "Run with parameters" fills in the macro's own parameters with their defaults, read from the printer's config
2200. [tool] Control, Macros: a parameter left empty is left out, so the macro uses its default
2201. [tool] Files: rows show the slicer's print time, material and filament weight (at home, from Moonraker's file details)
2202. [tool] Files: sort by quickest or longest print; files without an estimate go last
2203. [tool] Files: works on older Moonraker versions that don't send file details (asked once, then plain lists)
2204. [tool] Printer health: check the endstops (triggered or open) on demand, when no print is running; press a switch by hand and check again
2205. [tool] Find printers: also finds printers whose API is only reachable through the web UI on port 80, and adds them with that port
2206. [tool] Camera: switch between the printer's cameras when Moonraker lists more than one; the choice is remembered
2207. [tool] Camera: each extra camera keeps its own rotation and mirroring
2208. [tool] Alerts: optional camera picture with "print finished" and "print failed" alerts (off by default; at most 3 seconds' wait, sent without it otherwise)
2209. [tool] Camera pictures for alerts work from away too (through the home bridge) and with cameras whose snapshot address says localhost
2210. [tool] History: after the first load, only the newest page is fetched and joined to what's known (much less over the bridge); a full reload when jobs were deleted elsewhere
2211. [tool] Printer page: hidden tabs no longer rebuild on every status update (about 1,800 widgets per update on a phone before, about 360 now; 2,350 → 330 on a desktop)
2212. [tool] Printer page: the Tools tab is built the first time you open it, not on every status update before that
2213. [tool] Printer page: quick-action buttons rebuild only when what they show changes
2214. [tool] Printer page: the camera and the 1-second temperature chart draw on their own layers, so neither repaints the rest of the page
2215. [tool] Printer page: a page covered by another (Console, Workshop, fullscreen camera) stops rebuilding and catches up once when you come back
2216. [tool] Camera: frames are decoded at the size they're shown and dropped from memory as soon as the next is up (fullscreen keeps full detail for zooming)
2217. [tool] Camera: a hidden camera keeps its stream but stops redrawing
2218. [tool] Printer screen: an unchanged screen costs nothing (4,160 widgets rebuilt over 30 identical pictures before, 8 now)
2219. [tool] Printer screen: looks again quickly for a few seconds after the screen changes or you touch it, so menus and the clock show without delay (not in Saver or from away; at most 6 s while the screen keeps changing)
2220. [tool] Home: Ctrl/Cmd+1–9 open printers in the order the list shows (after group, hide-offline and problems-first)
2221. [tool] Home, first run: the welcome screen scrolls when it doesn't fit (a phone on its side, large text)
2222. [tool] Find printers: when nothing answers, says which network was scanned, or that the device isn't on a home network (and the iPhone Local Network switch)
2223. [tool] Find printers: "Add by address" right in the sheet when nothing was found
2224. [tool] Printer colours: named for screen readers and on hover, with 48 px targets
2225. [tool] Alert rules: the When… and …do this lists scroll on phones instead of cutting off the last choices
2226. [tool] Printer health: says when it couldn't be read, with Retry, instead of disappearing
2227. [tool] Lists: rows scrolled into view show at once instead of fading in late
2228. [tool] Files and other tiles: screen readers hear which are selected
2229. [tool] History: screen readers hear finished / failed / cancelled, when, how long, the reason, the rating and the note instead of symbols
2230. [tool] History: Ctrl/Cmd+F jumps to the search box; Esc clears it
2231. [tool] History: sorting by cost is quicker on long histories
2232. [tool] Camera Wall: tiles have screen-reader actions Open printer and Camera full screen; the name is a button
2233. [tool] Camera: screen readers hear whether the picture is live, paused, connecting or missing
2234. [tool] Home: the list and its summary rebuild only when a printer's state, online status, file or minutes left change (568 → 324 widgets per round of updates from 4 printers)
2235. [tool] Home: the attention badge redraws only when what it lists changes
2236. [tool] Control: the macro and system panels aren't rebuilt on every status update; favourites and recent macros still update at once
2237. [tool] Settings, Alerts: warns when the phone or Mac blocks Printer Hub's alerts, with Check again
2238. [tool] Config viewer: "3 of 12" for matches, Next / Previous buttons and Enter to step through them
2239. [tool] Config viewer: typing in Find no longer re-reads the whole file on every key
2240. [tool] Camera Wall: the title's summary follows the printers live instead of every 30 seconds
2241. [tool] Files and History: long names wrap to two lines on phones, so the end isn't cut off
2242. [tool] Keyboard shortcuts: a list of every shortcut (Help → keyboard button, or Ctrl/Cmd+/ on the home or a printer's screen)
2243. [tool] History: a print's details open at once; its pictures and spools load inside (no more waiting behind "Opening…", and it opens with the printer off)
2244. [tool] Config viewer: long lines scroll sideways instead of being cut off
2245. [tool] Dates: History no longer shows the date twice for prints older than a week
2246. [tool] 12-hour clock: quiet hours, the upload time and History follow the clock setting
2247. [tool] °F: alerts, CFS box, extrude hints, dryer and preheat tooltips follow the temperature setting
2248. [tool] Alerts: show the file's name (not its folder path); failed and cancelled alerts keep the file, progress and time printed
2249. [tool] Alerts: failed and cancelled alerts quote the progress last seen while printing (a cancel resets the file position to 0)
2250. [tool] Alerts: no duplicate 50% or 75% alert when Tell me at is set for the same percent
2251. [tool] Console: command history kept per printer
2252. [tool] Overview and Control: capped width on very wide windows
2253. [tool] Camera Wall: the hide-camera button shows on bright pictures
2254. [tool] Light theme: remote-connection icons, the welcome icon and Add printer errors are readable
2255. [tool] Files: opens in the folder and with the quick filters you used last time (back to the top if that folder is gone)
2256. [tool] History export: times carry the time zone; the slicer's estimate, your failure reason and the printer's name are included; JSON matches the CSV
2257. [tool] History export: CSV opens with accented file names intact in Excel
2258. [tool] Camera: Copy error under a camera problem, with the camera address, for a bug report
2259. [tool] Settings: Copy version adds the system version and how many printers you have
2260. [tool] Backups: record when and from which version they were saved; Restore shows it
2261. [tool] Restore: replaces your settings exactly (sign-ins and this device's own state stay) instead of merging
2262. [tool] Backups: this device's own state (last seen, alerts sent, last tab) isn't carried to another device
2263. [tool] Quiet hours: alerts during them are kept and sent as one summary when they end
2264. [tool] Alerts: no banner for a printer whose page you're looking at (urgent ones still show)
2265. [tool] Removing a printer: once Undo is gone, its mute is forgotten, so adding it again later isn't silently muted
2266. [tool] Console: Clear history stays cleared (the old shared list only seeds a printer once)
2267. [tool] Privacy: connection errors on cards, the printer page and alerts never show the API key, and say what went wrong in plain words
2268. [tool] Privacy: error text anywhere in the app hides tokens, passwords in addresses and remote access codes
2269. [tool] Privacy: the remote access code is hidden like the API key in Edit printer, with a show button
2270. [tool] Privacy: Share printers can leave out API keys and remote access codes
2271. [tool] Camera: Copy error leaves out passwords and tokens in the camera address
2272. [tool] Recovery: a home-network link that went quiet (a laptop that slept, Wi-Fi that changed) reconnects by itself
2273. [tool] Recovery: coming back to the app after a while reconnects links that went quiet, and Clear alerts when I open the app applies again
2274. [tool] Recovery: printers retry at spread-out times, and once a minute after many failures, instead of all together
2275. [tool] Printer page: grams and cost so far use your filament settings, matching History and the finished alert
2276. [tool] Desktop: Ctrl/Cmd+R and F5 refresh Files and History
2277. [tool] °F: the chamber-heating message follows the temperature setting
2278. [tool] Camera Wall from away: each tile fetches a picture every 5 s through the home bridge instead of about 3 a second (full screen stays live)
2279. [tool] Many printers: the background refresh after connecting is spread out and not repeated within 5 minutes of one that worked
2280. [tool] Mac watch folder: checking it no longer stalls the screen on a network or USB folder
2281. [tool] Mac watch folder: a file still being written is left for the next round instead of being sent half-written
2282. [tool] Orca inbox on the Mac: printers reached through the home bridge are checked once a minute, not every 20 s
2283. [tool] While you were away: adds each printer's news as its history arrives (up to 30 s), so slow or remote printers aren't left out; closing it keeps it closed
2284. [tool] Camera: a camera out of sight for 5 s (another tab, a page on top, the Wall behind a printer) stops streaming and starts again when it shows
2285. [tool] Alerts and the Mac menu bar: durations written like the rest of the app ("1h 5m")
2286. [tool] Files and History: searching long lists waits for a pause in typing instead of re-sorting on every key
2287. [tool] Print again and send-and-print: the same checks as printing from Files everywhere (material, nozzle, CFS and temperature warnings, clear plate, your preflight checklist)
2288. [tool] Alert rules: a change saves only if the rules on the printer are still as shown; otherwise it refreshes and asks you to try again (it could overwrite or wipe them before)
2289. [tool] Alert rules: Undo after removing a rule puts it back on the rules as they are now, and says if it couldn't
2290. [tool] Alert rules: Copy to all printers carries on past printers it can't reach and names them
2291. [tool] Mesh history: a failed read shows Retry instead of an empty list, and saving re-reads first, so the history can't be wiped
2292. [tool] Mesh history: shows each saved mesh's profile, compares only with the same profile, and one tap saves one mesh
2293. [tool] Control: Restart Klipper and Firmware restart say they're restarting
2294. [tool] Console: the title and the saved file name say which printer (and the time)
2295. [tool] Console: Show everything also turns off Mine; the error count leaves out cleared lines; copied lines keep the "> " on what you typed
2296. [tool] Printer screen: says when a touch didn't reach the printer (and to update the home bridge if that's why)
2297. [tool] Printer screen: a View only badge on the picture, and screenshots named with the time
2298. [tool] Timelapses: a failed read shows Retry (with a spinner while retrying) instead of hiding the panel; no timelapse plugin still hides it
2299. [tool] Colour pickers for lanes and spools: screen readers hear each colour's name and which is chosen
2300. [tool] Alert rules: Days and hours… in each rule's menu (it was a long-press only); the on/off switch is labelled
2301. [tool] Console: a double tap on a quick command sends it once
2302. [tool] Console: Explain is a full-size button; screen readers can copy a line
2303. [tool] Control: pressure advance ± takes one step at a time, so a quick second tap isn't lost
2304. [tool] Config compare: reads both files once (not on every redraw), works through big files in the background, and has Retry
2305. [tool] Help search: Glossary, Errors, Config and Tips show how many matches they have, and matches in titles come first
2306. [tool] Help, Errors: a pasted error's best match isn't listed a second time below
2307. [tool] Control, Macros: a spinner on a macro's chip while it runs (long ones said nothing until done)
2308. [tool] Printer logs: save the whole log (its last 20 MB) for a bug report, not just the part shown
2309. [tool] Spools: a failed read shows Retry instead of hiding the panel
2310. [tool] Printer logs: searching a big log no longer re-splits it on every key
2311. [tool] Console: the jump-to-latest button says how many new lines came in since you scrolled up
## Studio refresh (2026-12)

- Panel titles in sentence case with an 18 px icon (no more UPPERCASE labels); 20 px padding on wide screens.
- New palette (deeper dark background, quieter borders) and rounder corners (8/12/16/20).
- One Temperatures panel on the Overview: gauges, preheat and the chart together.
- Preheat choices on one row that scrolls sideways.
- No camera: "No camera" with Show Live 3D, never an empty black box.

### Removed duplicates

Each action kept its one home; nothing was removed from the app.

| Removed from | What | Lives on |
|---|---|---|
| Overview, Job panel | Files button | Files tab |
| Overview, Quick actions | Home all | Control, Move |
| Overview, Quick actions | Motors off (two buttons) | Control, Move |
| Overview, Quick actions | Light on/off | Control (Light switch) and the camera's light button |
| Overview, Quick actions | Workshop | Printer page ⋯ menu → Workshop |
| Overview | Separate temperature gauges and chart panels | One Temperatures panel |
| Printer page header | Bell (mute) button | ⋯ menu → Mute this printer's alerts (a small muted icon shows when it's on) |
| Printer page header | Console and Help buttons, Printer screen button | ⋯ menu (Console, Printer screen, Help) |
| Home card, long-press sheet | Light, Pause, Resume, Print again, Heaters off | Printer page (Overview); the sheet's "Overview" row goes there |
| Home card, long-press sheet | Console | Printer page ⋯ menu |
| Home card, long-press sheet | Workshop | Printer page ⋯ menu → Workshop (the sheet has a Tools row) |
| Help → Print problems (its own list) | A second print-problem guide | Help → Print problems now shows the Tools troubleshooter (tickable fixes, calculator links); Tools opens it there |
| Help → Materials (its own guide) | A second materials guide | Help → Materials now shows the Tools materials screen (compare, help me choose, drying); Tools opens it there |

Bug fixed along the way (not counted): a refused websocket handshake no longer raises an uncaught error; its reason shows as the link error
Bug fixed in the audit (not counted): upload progress and Cancel over the home bridge were not real; there it now shows "Uploading · Stop after this file" and stops the rest of a batch
Bug fixed in the audit (not counted): tapping Retry now twice could open a second, leaked websocket
Bug fixed in the audit (not counted): the Offline pill appeared one failed try late, and Retry now didn't reset it at once
Bug fixed in the audit (not counted): Filament-per-week starts and the picked week's end were off by an hour across daylight-saving changes
Bug fixed in the audit (not counted): config files with Windows line endings showed a stray character per line
Bug fixed in the audit (not counted): cancelling after the last byte was sent now says the file may already be on the printer
Bug fixed in the audit (not counted): a Klipper crash (not a shutdown) mid-print never alerted; it now alerts after 10 minutes
Bug fixed in the audit (not counted): a failed subscribe while Klipper was ready showed "Klipper not running"
Bug fixed in the audit (not counted): overlapping Klipper state reads could apply an older answer last
Bug fixed in the audit (not counted): a file-change notice during close could throw
Bug fixed in the audit (not counted): saving printer.cfg reloaded the Files list for nothing
Bug fixed in the audit (not counted): Files kept listening to the old printer link after the printer was edited
Bug fixed in the audit (not counted): last-seen saving rebuilt every settings listener once a minute per printer
Bug fixed in the audit (not counted): Rotate and Mirror ignored the printer's camera defaults (the first tap jumped or did nothing)
Bug fixed in the audit (not counted): camera defaults could apply to a typed or Creality camera on the same host
Bug fixed in the audit (not counted): a Test result stayed on screen after the address was changed
Bug fixed in the audit (not counted): the MCU load query could add up to 10 seconds to Printer health
Bug fixed in the audit (not counted): an alert could be lost if the system refused its picture; it's now sent without
Bug fixed in the audit (not counted): the endstop Check button didn't follow a print starting or ending
Bug fixed in the audit (not counted): Reset notifications didn't cover the new camera-picture option
Bug fixed in the audit (not counted): a removed camera could still be offered in Switch camera
Bug fixed in the audit (not counted): the home list stopped following printers after a settings restore (it kept listening to the old connections)
Bug fixed in the audit (not counted): the "Why did it stop?" row in a failed print's details overflowed by 107 px on phones
Bug fixed (not counted): four places could update a page after it had closed (camera options, timelapse delete, mesh save, Orca switch)
Bug fixed in the audit (not counted): the camera snapshot file name could contain "PM" and a space with the 12-hour clock

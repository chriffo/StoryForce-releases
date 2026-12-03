# Tracker

Hunt hidden transmitters with a **Transmitter Scanner**. A scene holds up to eight transmitters, each with one name that players see. A transmitter can sit on a surface or ride on a director-placed model, NPC or vehicle. A clean scanner chirps every 2.2 seconds at the 2,048-unit reception limit and every 0.4 seconds at the source. Moving upstairs counts, and a passing vehicle changes the beat even when you stand still. Each transmitter can also give scanners a heading-up radar and a brighter chirp when you face it.

## For players

1. Enable **Tracker** in **Settings → Plugins**. A director gives you a **Transmitter Scanner** with the native **Give** tool.
2. Select **Transmitter Scanner** with **Inventory Next/Previous** and press **Use Held Item** to start scanning. Press it again to stow. Selecting another item also stops it.
3. The scanner writes no text on your HUD: the fob face (below) shows the transmitter's name and a five-box strength meter lit from the middle out, which updates with each chirp: one box at the edge of range, five at the source. A scrambled scanner makes no sound at all; its face shows static.
4. To tune, press the key bound to **Tracker** in **Settings → Controls → Plugins**, or enter `plugin open tracker`. The window shows whether the scanner is on, a key for each placed transmitter (click one to tune), any transmitter you carry and your chirp sound. Close it to walk and listen. A new scanner starts on the first transmitter there is. It stays on the transmitter you chose: if a director removes it, the scanner reads **Not tuned** until you pick another, and a new transmitter that takes the same key never retunes it.
5. **The fob face.** On a current game build the scanner draws as a small device in the corner of your HUD: a glass with the tuned transmitter's name on its readout, a lamp and a five-box meter. Every chirp sends a ring out from the centre. When the tuned transmitter has **Radar** on, the glass also shows where the signal is, on four distance rings and one of sixteen directions, with lamps for above, level and below; with **Facing cue** on, facing it lights the forward wedge and brightens the chirp. Scrambled, it shows static and stays silent. Without radar the glass is dark and only flashes with each chirp, never showing a direction; **Still show radar if tracker is audio only** (on by default, saved on your computer) turns that dark face off. The face's size is your `sf_instrumentscale` setting, 75 to 125 percent (default 100). On an older build the scanner shows the plain scope instead, and nothing for an audio-only transmitter.
6. **Chirp sound** picks one of three sets: **Chirp 1** (the default), **Chirp 2** or **Chirp 3**, each with a brighter variant for the facing cue. Click a set while the scanner is stowed to hear it, and **Facing** to hear its bright variant. The choice is saved on your own computer and no director can change it. Chirps play on your **Effects** volume; on a build that cannot play package sounds the scanner uses the game's interface sounds.
7. A transmitter shows as a small chip where it sits: never (**Concealed**), within 256 units (**Up close**) or always (**Always**). Approach a recoverable one within 80 units, face it with a clear line of sight and press ordinary **Use** ("+Use to recover transmitter"). The signal goes quiet while someone carries it. Select **Transmitter** in the inventory and press **Use Held Item** to prepare placement (the chip appears in your hand), aim at a nearby surface, model, NPC or vehicle, and press **Use Held Item** again to plant it. Switching items cancels.

## For directors

Install the same `tracker.pk3` in the server's and participating players' `StoryForce/plugins/` folders, on StoryForce 0.9 or later. Each participant enables **Tracker** and approves it.

As a logged-in director with scene permission, open the window. It opens at full size with two tabs, **Transmitters** and **Receivers**. **My scanner** shows your own scanner window (and **Director** brings the tabs back), so you can issue yourself a scanner with Give and test a hunt.

### Transmitters

- One list of every transmitter: serial (T2) and name, and how it shows (**Up close**, **Hidden**, **Carried**, **Not placed**). Click a row to select it for editing; a click never scrambles. **SCRAMBLE** on the row scrambles it and **RESTORE** brings it back; a scrambled row reads `SCRAMBLED`. Scrambling stays on until switched off.
- The lists keep themselves current: a trigger cue, another director's edit, a pick-up or a new scanner shows within a moment, without **Refresh**. A scramble, or an edit of another transmitter, never cancels what you are doing (a placement in the world, a rename, an Issue, Tag or Remove you are confirming); only a change to the same transmitter does, and then the list says so.
- **+ Place in world** opens the native placement editor with the tracking chip: aim at a surface or a scene model, **Tab** cycles the fields, the **wheel** adjusts the selected one, **Mouse 1** places, **Mouse 2** cancels. Besides scale, rotation and a small nudge, the fields set the transmitter's **Look** (Concealed / Up close / Always), **Recoverable**, **Radar**, **Facing cue** and **Trigger cues**. A new transmitter takes the next free of the eight slots and the name `TX 1` … `TX 8`.
- For the selected transmitter: **Edit in world** opens the same editor with its current settings and moves it (the serial and name stay); **Rename** sets its name (1 to 10 plain characters, no `"` `%` `;` `\` or `|`), which every scanner sees; the **Radar**, **Facing cue**, **Trigger cues** and **Recoverable** switches apply at once; **Issue to me** or **to aimed player** hands a recoverable transmitter to one player (aim, reopen the window and confirm; needs native Give permission); **Remove** retires its serial.
- With **Trigger cues** on, a trigger box can run `plugin tracker jam_t2` and `plugin tracker clear_t2`. The words use the serial, so they survive a rename or a re-placement.
- While this tab is open you see every placed chip, whatever its look, tagged `T2 - Bounty`. The overlay goes away when you change tab, close the window or lose director access.
- Radar and Facing cue belong to each transmitter: a scanner tuned to it gets them, one tuned to another transmitter does not.

### Receivers

One list: **Everyone**, then each player carrying a scanner. **SCRAMBLE** on a row scrambles that scanner, or on Everyone every scanner in the scene, on any transmitter, including scanners given out later; **RESTORE** brings it back, and a click on the row itself does nothing. Scrambling stays on until switched off. A scanner stays scrambled while any of its own row, Everyone or its tuned transmitter is scrambled. Losing the scanner (death, a character change, logging out) ends its own row. Loading a scene clears all scrambling.

### Giving a transmitter

The native **Give** tool lists **Transmitter**. Giving one makes a new transmitter in the next free slot (named `TX n`, Up close, recoverable, radar on, facing cue and trigger cues off) and puts it in that player's inventory, not yet placed. When they plant it, where it went becomes its home, and it then behaves like one you placed. If it is lost before it is planted (death, logging out, a scene load), it is removed. When all eight slots are in use, nothing is given.

### Tagging a player

Select a transmitter and press **Tag aimed player**, aim at another player, reopen the window and **Confirm**: the transmitter now rides on that player, and the list shows `on <name>` (only to directors). **Take off** sends it home. A player carrying a transmitter can do the same in the world: with it armed for planting, face someone within reach and press **Use Held Item** to plant it on them.

The wearer is never told: no message, nothing in their window, and the chip is not drawn on them. It comes off by itself when they die, log out or change character. A director-placed transmitter then goes back to where you placed it; a given one that was planted on a player is removed. A scan follows the wearer as it would any moving transmitter, so a wearer whose own scanner is tuned to it will hear it at point-blank range. A scene save never records the wear.

## What persists

Scene files store each placed transmitter's slot, serial, name, mount and position, surface angles and scale, look and its four switches. A transmitter given out but not yet planted is never saved. Test scenes from earlier versions start empty; the next edit replaces the old block.

A hidden or missing parent goes quiet even if its transmitter is scrambled by a trigger. The list cannot see a parent hide, so use **Refresh** to check. A scene save records your placed homes: a mid-hunt save and reload puts every transmitter back where you placed it, and death, logout or the end of a carrier's plugin session returns a carried transmitter home. On an active Home Map, edits schedule the normal Home Map autosave; for named scenes, use **Save Scene**.

## Art

The chip is `models/plugins/tracker/tracking_chip.md3` (from `tools/gfx/make_tracking_chip.py`), its origin on the mounting face. Its lens flashes red about every 1.4 seconds, a fixed cosmetic cadence: anyone nearby can see a chip, but only a tuned scanner hears it. The inventory icons in `atlas.png` come from `tools/plugins/gen_tracker_icons.py` and the chirps from `tools/plugins/gen_tracker_chirps.py`.

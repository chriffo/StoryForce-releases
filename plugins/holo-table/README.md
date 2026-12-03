# Holo Table

A shared tactical table for StoryForce roleplay. Players open a table, chart a map (the one they
are standing on, or any other map installed on their computer), slice it at any height, drag and
zoom it, draw on it together, drop numbered markers, arrows and labels, ping and measure, and can
choose to show where they are standing. Up to eight people share one table; a server runs up to
four.

The same `holo-table.pk3` goes in `StoryForce/plugins/` on the server and on every client (see
`Plugins/README.md`). Each player enables it once in the plugin manager (ESC, **+ PLUGINS**)
and opens it with **Open** or `plugin open holo_table`, which can be bound to a key.

**0.4.0 needs a current StoryForce build** on both sides: it uses the console scene style with
icon, rule and slider rows, `sf.screen`, the map catalog (`sf.map_pick`, `sf.chart_map`,
`sf.chart_floors`, the `chart_map` and `chart_ready` events) and the engine's column scanner. An
older build refuses the package. 0.4.0 speaks the same message protocol as 0.3.0 (3), but the
package hash keeps different versions apart, so replace it on the server and every client
together. Tables saved by 0.3.0, 0.2.x and 0.1.0 still load.

It asks for two capabilities 0.3.0 did not: **map.catalog** (the PICK MAP list of the maps
installed on this computer; the plugin only ever learns the one map you pick) and **ui.widgets**
(the height bar and the switches).

**0.5.0** adds **PRESENT**: the table shown on a **display**, a world screen a director placed
(Entities > Displays), so everyone in the room sees the board without opening Holo Table. It
asks for one more capability, the server's **world.display**, and needs a StoryForce build with
displays (an older one refuses the package). The message protocol is still 3 (one new request,
`present`, and one new message, `V`; see FORMAT.md).

**0.6.0** keeps saved tables in the game's one plugin data store: the server capability
**storage.player** replaces `storage.boards`, and it needs a StoryForce build with that store
(an older one refuses the package; a newer one refuses 0.5.0). The tables 0.5.0 saved are moved
across by the server once, on its first start with the new build, and load as before. Saving
over a slot now replaces only the table you were shown: if it changed in the meantime (you,
logged in somewhere else), you are asked to look again.

**0.7.0** keeps everything you draw. Scrolling, zooming or charting another map no longer
erases what falls outside the view: it is hidden, kept, and back on the same spot (an arrow or
drawing the view cut comes back whole) when the view returns. Nothing asks you to confirm a
view change any more. UNDO now works across scrolling and says what it undid ("Undone: Marker 3
removed."), even when that is off the view. It also adds **AUREBESH LABELS**, a table setting
that writes the table's labels and marker text in Aurebesh for everyone at it. It needs a StoryForce build with the host's
ink calls (`sf.board_ink`, `sf.board_frame`) and the canvas's Aurebesh option; an older build
refuses the package, and it speaks protocol 4, so replace it on the server and every client
together. Tables saved by every earlier version still load.

**1.0.0** is 0.7.3 under its first public version number, for the StoryForce download page.
No code changed; same message protocol (4) and saved tables. The package bytes differ, so
replace it on the server and every client together.

**0.7.3** fixes four things. REPLACE after logging into another account asks again and names
that account's table, where it could overwrite it unseen. In ERASE a click that wobbles now
erases instead of moving the object. Leaving a new table with nothing drawn on it no longer
warns that ink will be lost. UNDO no longer lights up for an edit the server refused. Same
message protocol (4) and saved tables; replace it on the server and every client together.

**0.7.2** fixes one chart case: picking a map with no spawn points again, after it was already
charted, now lands on its highest floor as the first pick did, instead of the middle of the map.

**0.7.1** shows everyone under the name they have now. Until 0.7.0 the table used the name a
player had when they connected, so after selecting a character (which renames you) the people
list, the lobby's "run by", pings, shared positions and "On screen" still showed the old name.
Now a rename or character switch reaches everyone at your table at once, and the lobby within a
second. It asks for one more capability, the server's **player.identity** (it reads your name,
and since 0.7.3 which account you are logged into, so saved-table confirmations follow a login;
the same capability could also tell it your character and rank, which Holo Table does not use). Same message protocol (4) and saved tables; replace it on the server and
every client together.

## The console

The table fills the screen as a dark holo-console. The map is the product; everything else is
instrumentation around it.

- **The board** is the largest square the screen height allows (the canvas is always square:
  map units are the same across and down), with world coordinates on its rims, a scale bar and
  a north mark.
- **The left rail** is one column of icon buttons, no text: the tools, then marker text, the
  five ink colours and UNDO; at the foot the map controls. Rest the pointer on any icon for its
  name and what it does.
- **The instrument column** beside the board: ZOOM IN / OUT, then the **height bar** between
  UP A FLOOR and DOWN A FLOOR.
- **The right rail**: the table's name, your role and the object count; the people at the
  table; SHARE MY POSITION and (owner) EVERYONE EDITS; "On screen: display N" while the table
  is presented; a line of help for the current tool; ON THE TABLE, the list of everything on the
  board; and at the foot SAVE, RENAME, PRESENT, CLEAR and LEAVE.
- **The title strip** says the table, the map (with "(not your map)" when it is not the one you
  are on), the slice height Z, the span and, on the right, the last answer or alert.

On a widescreen the board is bounded by the height and the group is centred; on 4:3 the board
shrinks just enough to leave the right rail room. The layout is computed from the window's
real size, so icons stay square and the board stays exactly the square the canvas draws.

## Using it

**The lobby** lists the tables on the server: name, how many people are at each, who runs it
and which map it is charted on (with a note when that is not the map you are on). **NEW TABLE**
starts a table in one click, named "Table 1" (or the next free number) and charted where you
stand; rename it later. **JOIN** sits you at a table as a viewer (as an editor when its owner lets
everyone edit). **LOAD SAVED** shows the four tables saved in your StoryForce account and opens
one as a new table; both are greyed, with the reason, while all four tables are in use or all
sixteen seats are taken.

- **Tools** (left rail, top to bottom). PAN (drag the map to move it; chosen for you once a
  table has its first chart), SELECT (click an object to select it; drag a marker, arrow or
  label to move it), DRAW (drag to draw freehand), MARKER (click to drop a marker), ARROW (drag
  from start to end), LABEL (type the text, then click where it goes; it stays ready for more
  until you pick another tool, and clicking LABEL again retypes it), PING (click to flash a
  point for everyone, with your name beside it), MEASURE (drag between two points, or click two
  points as a viewer: the distance in map units shows on your board only) and ERASE (click an
  object to remove it). A click with PING, MARKER or LABEL works on top of an existing object
  too. For editors the mouse wheel zooms where you point, whatever the tool.
- **Marker text** (the icon under the tools) is one click per step: **1 2 3** (the default),
  **A B C**, or none. Markers and arrows each continue from the highest number or letter already
  on the table. Any other words go on a LABEL.
- **Colours**: five inks under it, chosen to stay apart for colour-blind players; the current one
  is outlined.
- **The map** (the four icons at the foot of the left rail). CHART ANOTHER MAP opens PICK MAP, a
  list of the maps installed on your computer (type to find; Enter or a second click chooses):
  the chosen map is charted whole, at the height of its middle spawn point. If it is not read yet
  the status says "Loading <map>" and the chart follows by itself. CHART WHERE YOU STAND charts a
  2048-unit square of the map you are on around you, just above your head (with no position,
  while spectating or dead, the whole map). THE WHOLE MAP charts the full extent of the chart's
  map. AT SPAWN POINT steps through that map's spawn points, a 2048 square around each (the
  hint says which one is next): the way to get around a map you are not standing on.
- **Height** (the instrument column; editors). The height bar scrubs the slice height through the map's
  range; the tick marks are the floors the scan found, and a height close to one snaps to it.
  Everyone at the table sees the slice follow while it is dragged (a height change re-slices the
  picture at once on every client: nothing is scanned again). UP / DOWN A FLOOR step from floor
  to floor. A height change moves nothing on the board, so it keeps your undo.
- **Zoom** (editors): the wheel where you point, or ZOOM IN / OUT about the centre.
- Everything drawn stays on the same place of the map when the view moves. What the view
  leaves is hidden, not erased: ON THE TABLE says how much ("3 more off this view, kept"), and
  it reappears when you scroll or zoom back to it, an arrow or drawing the edge cut whole again.
  The owner's CLEAR OFF VIEW under that line erases just the hidden ones (click it, then
  CONFIRM), for when old ink elsewhere is using up the 48.
  Ink belongs to its map: chart another map and it hides, chart the map again and it is back.
  Something drawn while the map was moving under you is not placed ("The map moved. Try
  again.").
- **Other maps.** The chart is drawn by every player's own game from the map installed on their
  computer. A player who does not have that map sees the grid, the ink and a "MAP NOT
  INSTALLED" tag, and the status line says "<map> is not installed on this computer". YOU and
  shared positions only ever appear on a chart of the map you are on: a chart of another map says
  nothing about where anyone is.
- **ON THE TABLE** lists every object in view in its colour (MARKER 1, ARROW A, LABEL Reactor,
  DRAWING); its count (n/48) includes the ones off the view. Click a row to flash it on your own
  board; editors have an X on each row to erase it, which is the easy way to remove a drawing.
- **AUREBESH LABELS** (right rail; the owner turns it, everyone else sees it greyed) writes the
  table's labels and the marker and arrow text in Aurebesh for everyone at the table, and is
  saved with it. The ON THE TABLE list stays in plain letters as a key, and a display shows
  plain letters (its small room-readable font has no Aurebesh).
- **People.** Everyone at the table with their seat colour (the colour of their position mark)
  and role; a share icon marks who is sharing their position. The owner clicks a row to pick
  someone, then LET EDIT / VIEW ONLY, or MAKE OWNER and CONFIRM to give the table away (the old
  owner stays as an editor). EVERYONE EDITS on lets everyone at the table edit and makes new
  joiners editors; off goes back to new people joining as viewers (nobody is demoted). Viewers
  get PING and MEASURE and see everything, the height bar included, without changing it.
- **Position.** SHARE MY POSITION shows where you stand to the people at your table, refreshed
  every second. It is off until you switch it on, and only covers the charted area on the same
  map and level. While you are hidden (cloaked, Mind Trick) or dead it stops at once. Inside an
  instance (a private room) your position is shown only to people at the table who share too and
  are in the same room. Leaving the table or closing the window switches it off.
- **Table.** SAVE opens the four account slots in the right rail (replacing a saved table asks
  first; anyone at the table may save a copy into their own account). RENAME (owner). UNDO takes
  back your own last edits, one at a time (up to eight), wherever they are now: moving the map
  keeps them, and the status line says what was undone ("Undone: Marker 3 removed.", with ", off
  this view" when you cannot see it). CLEAR (owner) removes every object after a second click, the ones
  off the view included (the second-click prompt says how many). LEAVE takes
  you back to the lobby; if you are the last one there and nobody has saved since the last
  change, it lights up and asks for a second click because the table ends with you. When the
  owner leaves or disconnects, the table carries on: the editor who has been there longest
  becomes the owner (or, with no editors, whoever has been there longest), and everyone is told
  who runs it now.

- **Present** (the screen icon at the foot of the right rail; the owner and editors). Stand by a
  display (within about 768 units, in the same room) and press PRESENT: the display nearest you
  shows the table to everyone in the room, players without Holo Table included, with the chart
  drawn by each of their own games. The icon stays lit and the right rail says "On screen:
  display N" (the number Manage shows for that display) to everyone at the table. Every change
  to the table follows on the screen within about a second, and pings made at the table flash
  on it with the pinger's name. **Only the board goes to the screen**: shared positions never
  do, they stay with the people at the table. Press it again to STOP. A table shows on one
  display, and a display shows one table. It stops by itself, and says why, when the display is
  removed, a director takes it over (CLEAR, LOCK or TEST CARD in Manage), the presenter walks
  far from it, changes room, leaves the table or disconnects, or the table ends. "Stand near a
  display to present.", "That display is showing something else." and "That display is locked or
  out of reach." are the refusals. Viewers cannot present.

The window's minimise control (or Esc) shrinks the table to a small "HOLO" pill at the top of the
screen: you stay at the table, it keeps updating, and a ping from someone else shows their name
on the pill until you open it again. `plugin open holo_table` brings it back. Close closes the
window but keeps your seat (sharing stops); reopening puts you back at the table. A
`vid_restart`, a disconnect or a map change ends your seat: if you were the last one there, the
table and any unsaved ink go with it, so SAVE first.

There is no 3D view any more: 0.3.0's relief was taken out of the plugin. The host's relief tool
(`sf_pluginrelief.c`) stays in the game for other plugins.

## What is stored

Saved tables live in the server's database under your StoryForce account (the plugin data
store, `sf_plugin_data`: account keys `board.1` to `board.4`), so you must be logged in to save
or load. A saved table keeps its name, chart and every object, the ones off the view included;
who was at it, roles, colours and positions are never saved. Tables saved by Holo Table 0.1.0
to 0.6.0 still load. Live tables,
pings and positions end with the map.

## Limits

Four tables, eight people per table, sixteen people seated across the tables, thirty-two
windows open at once (the next one is told the tables are busy and lets you try again), 48
objects per table (counting the ones off the view), 32 points per drawn line. Names are cut to
20 letters, digits, spaces, dots, hyphens and underscores; a ping or a hand-over message keeps
the name it was sent with. The server answers every request; sending too fast gets a short "wait a
moment" (a height change costs half of any other chart change, so scrubbing the height bar
stays within it).

## Files

- `src/board.lua` (shared helpers), `src/client.lua`, `src/server.lua`: bundled into the
  package's `client.lua` and `server.lua` by `tools/pack_plugin.py holo-table`.
- `art/atlas.png` and `art/atlas.txt`: the icons, made by `tools/plugins/gen_holo_art.py`.
  Every icon carries a hover hint, and on a game whose renderer cannot show plugin art each icon
  falls back to a framed square, so the table still works.
- [FORMAT.md](FORMAT.md): the board document, the network messages, limits and budgets.
- `PLAN.md` (in the game's repository): what is built, what is tested where, and what comes next.

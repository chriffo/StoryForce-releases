# Holo Table 1.0.0: data and protocol 4

Everything Holo Table stores or sends is bounded plain text. No path, URL, shader name, console
command, markup or code is ever accepted from the network. The server is the only authority for
tables, members, roles and object ids; clients send intent and draw what the server tells them.

The manifest's `protocol=1` is the plugin framework's host protocol (the `sfp hello` handshake),
which every StoryForce plugin declares as 1. The Holo Table message protocol described here is
version **4**, carried in every message prefix (`HQ4` requests, `HT4` replies); 0.7.0 below says
what moved it from 3. It moved from 2 to 3 because existing messages changed meaning: lobby rows carry the owner and the chart's map
and the lobby carries the seat count, roster rows carry the seat colour and the roster carries
the "everyone may edit" flag and a give-away event, and a chart change is now a re-chart that
moves every object (`D … rechart`). A 0.2 request (`HQ2`) is answered `invalid` and a 0.2 client
ignores `HT3` replies; the package hash keeps mismatched copies apart anyway. The saved board
format did **not** change: 0.3.0 saves HBD2 and loads HBD2 and HBD1 exactly as 0.2.x did.

**0.4.0 keeps protocol 3.** No message changed meaning. Two server rules are new and both only
relax what 0.3.0 did: a re-chart that changes the slice height alone costs 1 token instead of 2,
and it no longer clears undo stacks or makes edits drawn before it `stale` (nothing moved; see
*Charts*). A 0.3.0 client against a 0.4.0 server (or the reverse) would still talk, but the
package hash keeps them apart.

**0.5.0 keeps protocol 3** and only adds: the `present` request, the `V` message, three answer
codes (`dsp_none`, `dsp_busy`, `dsp_denied`) and the server capability `world.display`. Nothing
that existed changed meaning (*Presenting on a display*).

**0.6.0 keeps protocol 3.** The saved tables moved to the game's one data store (`sf.data`,
server capability `storage.player` in place of the retired `storage.boards`); the documents did
not change (*Saved tables*). New: the answer codes `login`, `full` and `changed`, the `S` code
`login` (`unavailable` now means the store could not be reached, no longer "not logged in"), and
the rule that a `replace` overwrites only the version its requester was shown.

**0.7.0 is protocol 4** (`HQ4` / `HT4`): ink no longer falls off the view (*Ink*), undo
survives a view change and says what it did (*Undo*), and AUREBESH LABELS is a table setting
(the `aurebesh` request and a field in `R`). Every object
keeps the chart it was drawn on, a chart change only moves what is SHOWN, and a whole table
travels and saves as an HBW1 ink document. Changed meaning: `B`'s count and the `P` pages are
entries (`<home>~<row>`), `D … set` carries an entry, a re-chart is framed rather than replayed,
and the `drops,<n>` answer and the `!` confirm prefix are gone (a `!` chart is now `invalid`). A
0.6.0 save (HBD2) and a 0.1.0 save (HBD1) still load, as ink homed on their chart. New host
calls: `sf.board_ink`, `sf.board_frame` (both natives) and `sf.board_view`'s `labels` argument
for the AUREBESH LABELS toggle (*Aurebesh*).

**0.7.2 keeps protocol 4.** No message changed. A whole-map chart of a map with no spawn points
settles on its highest floor even when that region was already scanned (picking the same map
again): it reads the known floors instead of waiting for a `chart_ready` that a height-only
change never raises. Client only.

**0.7.1 keeps protocol 4.** No message changed. Names follow a rename (*Names*): the server
capability `player.identity` (`sf.player_info` and the `identity` event) is new, so a server
without it refuses the package.

## Board document (HBD2)

The board format is the host's, specified in `codemp/game/sfp_board.h` and checked natively:

```text
HBD2|<title>|<chart>|<objects>
```

- **title**: 1 to 32 of `A-Z a-z 0-9 space _ . -` with at least one non-space character.
- **chart**: `-` (no map), or `map,cx,cy,z,span`: the BSP name without `maps/` and `.bsp`
  (`[a-z0-9_/-]`, up to 48), the centre and slice height in world units (-131072..131072) and
  the side of the charted square (256..65536).
- **objects**: up to 48 rows joined by `;`, ids unique.
  - token / arrow / label: `id,type,x,y,x2,y2,colour,label` with type `t`, `a` or `l`.
    Coordinates are 0..1000 on a square board, origin top left. Colour 1..5. A token or label
    has `x2,y2` equal to `x,y`. Labels use the title characters, up to 24; a token or arrow may
    have an empty label (an unlabelled marker), a label row may not.
  - stroke: `id,s,colour,<points>`, 2..32 points, each point four characters: x then y, each two
    base-32 digits (`0-9a-v`), most significant first.
- Numbers are canonical (no sign, no leading zero), so every board has exactly one spelling.

Board coordinates against the chart (world +Y is up on the board):

```text
board x = (wx - (cx - span/2)) * 1000 / span
board y = ((cy + span/2) - wy) * 1000 / span
```

The scripts compute this with integers only: `x = ((wx - cx) * 2000 + span * 1000) // (2 * span)`.

An HBD2 document is what a table SHOWS (the canvas, a display); what it KEEPS is its ink.

## Ink (HBW1)

Since 0.7.0 every object keeps the chart it was drawn on (its **home**) and its row in that
chart's board coordinates, so moving the view never changes the ink, only what of it shows. The
format is the host's (`SFP_ParseBoardInk` / `SFP_FrameBoardInk`, `codemp/game/sfp_board.h`):

```text
HBW1|<title>|<chart>|<labels>|<entries>
```

- **title** and **chart** (the view) exactly as HBD2.
- **labels**: `-` or `aurebesh`, the table's AUREBESH LABELS setting (*Aurebesh*), saved with
  it. The frame ignores it.
- **entries**: up to 48 of `<home>~<row>` joined by `;`, ids unique across all of them. `home` is
  a chart field (`-` allowed), `row` an HBD2 row in `home`'s board coordinates. At most
  12,800 bytes (the largest legal ink is about 10,700).

`sf.board_ink(doc)` validates one and answers `{ink, title, chart, labels, entries, rows, ids}`
(canonical; `rows` is each entry's row alone, so a script never splits an entry; an HBD2 or HBD1
document reads as ink homed on its chart, labels `-`). `sf.board_frame(doc)` answers the HBD2
document of what the view shows and how many entries it hides:

| Entry's home | Shown on the view |
|---|---|
| `-` (drawn before the table had a chart) | as it is, on any view |
| another map than the view's, or the view is `-` | hidden |
| the view's map, same centre and span (the height never matters) | as drawn |
| the view's map elsewhere | re-charted exactly as `sf.board_rechart` moves it: a token or label whose anchor is off the view is hidden, an arrow is cut to the view, a stroke shows its longest in-view run; hidden when nothing is left |

The frame never changes the ink: an arrow cut by a zoom is whole again when the view returns,
and a marker panned out of view comes back on the same spot. Ink belongs to its map: charting
another map hides it, charting the map again shows it.

- **Adding or moving** on the current chart homes the object there: an entry
  `<the table's chart>~<row>`. A move re-homes the object (an arrow cut by the view keeps the
  part that showed when it was moved). A delete removes the entry whether it shows or not.
- **The first chart** of a table that had none homes every `-` entry on it, exactly where it
  was on the board (`B.rehome`, run by the server and every client on the same transition).
- **The 48** count every entry, shown or hidden; so does CLEAR (the client says how many of
  them are off the view), and marker and arrow numbering continue past hidden ones. CLEAR OFF
  VIEW (owner, a second click confirms) erases only the hidden ones: the server drops every
  entry its frame hides and sends one `D … clearoff`, and each client drops the entries its own
  identical frame hides, checking the count left.
- The ON THE TABLE list holds what the view shows, with "N more off this view, kept" above it.

A saved slot holds exactly one HBW1 document. **0.6.0 saves (HBD2) and 0.1.0 saves (HBD1)**
still load: `sf.board_ink` reads them as ink homed on their chart (`-` for HBD1, whose image id
is checked and ignored), and a loaded table is saved back as HBW1. Saved documents never contain
members, roles, owner, revision or connection data.

### Aurebesh

AUREBESH LABELS (a toggle in the right rail) is a **table setting**: the owner turns it with an
`aurebesh 0|1` request, every member gets it in the roster (`R`), and everyone else sees the
toggle greyed in its state. It is saved with the table (the ink's `labels` field), so a change
counts as unsaved work. Each client passes `"aurebesh"` as `sf.board_view`'s seventh argument
and the canvas draws the table's own text (label objects, marker and arrow text) in the game's
Aurebesh font, hit-testing labels by the same width. The canvas's words (pings, shared marks,
YOU, the rim) stay plain, as do the ON THE TABLE list (a reading aid) and a **display**: a
display draws with its own 5x7 bitmap font made to be read across a room, which has no
Aurebesh glyphs.

### Saved tables

Slot `n` (1..4) is the requester's account key `board.<n>` in `sf.data` (scope `account`,
`who` = the requester's own peer, never anyone else's), its value the table's whole ink (HBW1)
as a string. 0.5.0's slots (`sf_plugin_boards`) were moved into the same keys, as the same
strings, by the host's one-time upgrade, so they read exactly as before. The server validates
every slot it reads with `sf.board_ink` (HBW1, or an older HBD2 / HBD1 board):

| Read | Slot shows | `load` | `save` | `replace` |
|---|---|---|---|---|
| no key | `-` | `empty` | written (put with version test 0) | written (if shown empty) |
| a board | its title | a new table | `occupied` | written over the version shown |
| anything else, or a key the store cannot decode (`corrupt`) | `!` | `unreadable`, kept | `occupied` | written (no version to test when corrupt) |
| `login` | `?` (S code `login`) | `login` | `login` | `login` |
| `unavailable` | `?` (S code `unavailable`) | `unavailable` | `save_failed`: never written over | `save_failed` |

The server remembers, per connection, the version of each slot it last showed (the `S` answer, or
an `occupied` answer). A `replace` of a slot never shown is answered `occupied` (shown now; the
client asks to confirm); one whose version moved since is answered `changed` and writes nothing
(the client asks for the slots again); otherwise the put carries that version, so a change in
between (the same account in another session) is refused as `changed` too. The versions belong
to the **account** they were read under (0.7.3): `slots`, `save` and `replace` read the live
account with `sf.player_info`, and a different one forgets every shown version, so after logging
into another account a `replace` is answered `occupied` again (the client reads the slots again
and names that account's table) instead of landing on it when the versions happen to match. A refused put is
`full` (the account's quota), `rate_limited`, `login` or `save_failed`; none changes the slot.

## Requests (client to server)

At most 256 bytes:

```text
HQ4|seq|board|rev|action|arg
```

`seq` is 1..1,000,000,000 and strictly increases per session; a repeated or older one is
answered `duplicate` and never applied (the high-water mark is kept per connection, so it
survives a window being closed and reopened). `board` is the table the request is about (0 in
the lobby), `rev` the content revision the client was showing. The server takes the actor from
the session (the host-issued peer handle), never from the payload, and assigns every object id
itself: the client never chooses one.

| Action | Arg | Who | Notes |
|---|---|---|---|
| `sync` | empty | anyone | lobby or the whole table (header, pages, roster) |
| `bye` | empty | anyone | the window closed: a participant not at a table gives its place back |
| `slots` | empty | anyone | titles of the requester's four saved slots |
| `create` | title | lobby | new table, requester is owner |
| `join` | empty | lobby | `board` = table id; joins as a viewer (an editor when the table is open to all) |
| `load` | slot 1..4 | lobby | a saved table as a NEW table, requester is owner |
| `leave` | empty or `1` | member | the last member of a table with unsaved ink is answered `unsaved`; `1` leaves anyway. An owner leaving hands the table over (*Ownership*) |
| `ping` | `x,y` | member | everyone at the table sees it with the sender's name |
| `share` | `0` or `1` | member | the requester's own position sharing |
| `save` / `replace` | slot 1..4 | member | into the requester's OWN account; `save` only fills an empty slot, `replace` only overwrites the version shown (*Saved tables*) |
| `add` | a row without its id | owner, editor | `t,x,y,x,y,colour,label`, `a,...`, `l,...` or `s,colour,points` |
| `move` | `id,x,y` | owner, editor | tokens, arrows, labels (strokes are not movable) |
| `del` | id | owner, editor | |
| `undo` | empty | owner, editor | the requester's own last add, move or delete (*Undo*) |
| `chart` | chart field or `-` | owner, editor | a re-chart (*Charts*): moves the view, never drops ink |
| `title` | title | owner | |
| `role` | `member,edit` or `member,view` | owner | `member` is the roster number |
| `own` | member | owner | gives the table to that member; the old owner becomes an editor |
| `open` | `0` or `1` | owner | everyone may edit: `1` makes every viewer an editor and new joiners arrive as editors; `0` demotes nobody |
| `aurebesh` | `0` or `1` | owner | the table's text in Aurebesh for everyone at it (*Aurebesh*); a change marks the table unsaved |
| `clearoff` | empty | owner | CLEAR OFF VIEW: every entry the view hides, in one `D … clearoff`; `rev` must be the current revision (`stale`); nothing hidden answers `ok` |
| `clear` | empty | owner | every entry, shown or not; `rev` must be the current revision: never wipes ink the owner has not seen |
| `present` | `1` or `0` | owner, editor | `1` shows the table on the display nearest the requester, `0` stops it (*Presenting on a display*) |

Validation: every added or moved row passes `sf.board_row("1,"..arg)` (the native row
parser) before it is stored, a chart passes `sf.board_frame` and `sf.board_parse` and must
come back spelt exactly as sent, titles must already be in the title charset with no edge or
double spaces. A request on a table the requester is not a member of is answered `not_member`,
whatever the board id says.

## Replies and pushes (server to client)

Every message is at most 2048 bytes and starts `HT4|<kind>|<ack>|`. `ack` is the last request
sequence the server processed **for that recipient**, so a push to one member never acknowledges
another member's request. A client ignores a message whose ack is above its own last sequence.

| Kind | Fields after ack | Sent |
|---|---|---|
| `A` | `code` | the answer to a request that has no other reply (refusals, `ok`, `saved`) |
| `L` | `code, seated, rows` | the lobby: `seated` people seated at all tables, then up to four `id,members,owner,map,title` rows joined by `;`, ascending id (`map` is `-` without a chart) |
| `B` | `code, board, rev, role, you, count, pages, title, chart` | the header of a whole table; `count` its entries (shown or not) |
| `P` | `board, rev, index, entries` | one page of entries (at most 1900 bytes, at most 7 pages), `index` 1..pages, in order; the client validates the whole ink once (`sf.board_ink`) and frames it |
| `R` | `board, event, open, aurebesh, members` | the roster: `number,role,share,colour,name` rows (up to 8) in join order, role `owner|edit|view`, share `0|1`, colour the seat colour 1..5; `open` `0|1`; `aurebesh` `0|1` (the table setting); `event` empty, `left,<name>` (the owner left and handed over) or `gave,<name>` (the owner gave the table away); the new owner is the `owner` row |
| `D` | `board, rev, op, arg` | one content edit: `set` (a whole entry `<home>~<row>`, added or replacing the same id), `del` (id), `title`, `rechart` (`count,chart`: `count` the rows the new view shows), `clearoff` (`count`: every entry the view hid is dropped, `count` the entries left, which a client checks), `clear` |
| `G` | `board, x, y, name` | a ping and the sender's name |
| `M` | `board, marks` | shared positions: `x,y,colour,name` rows (up to 7) or empty to clear |
| `S` | `code, s1, s2, s3, s4` | saved slots: `code` `ok`, `login` or `unavailable` (then every slot `?`); `-` empty, `!` unreadable, else its title (*Saved tables*) |
| `V` | `board, display, presenter, event` | the table's display: `display` its number (0 = none), `presenter` the name of who presented it (empty with 0), `event` empty or why it ended: `stop`, `left`, `gone`, `taken`, `released`, `lost` |

`code` values: `ok`, `ready`, `sync`, `update`, `created`, `joined`, `loaded`, `seated`,
`left`, `saved`, `occupied`, `changed`, `save_failed`, `full`, `login`, `unavailable`, `empty`,
`unreadable`, `missing`,
`member_gone`, `not_member`, `table_full`, `tables_full`, `seats_full`, `server_full`,
`objects_full`, `not_movable`, `read_only`, `owner_only`, `stale`, `unsaved`, `undo_empty`,
`undo_gone`, `invalid`, `too_large`, `rate_limited`, `duplicate`,
`id_exhausted`, `dsp_none`, `dsp_busy`, `dsp_denied`. The client words them (`CODES` in `src/client.lua`); they are never shown raw.

### Names

Every name the server sends (members, owners, presenters, pings, marks, hand-overs) is the
player's display name reduced to the title charset, single spaces, no edge spaces, at most 20
characters (`Player` when nothing is left), so a name can neither break a field nor a scene
document.

Since 0.7.1 it is the player's **current** name, not the one they connected under (on
StoryForce most players connect under one name and selecting a character renames them). The
server keeps one name per connection, starting from the `connect` event's, and re-reads it with
`sf.player_info(peer)` (`player.identity`; nil falls back to the kept name):

- on the host's `identity(peer, "")` event (a rename, login, logout or character switch, also a
  rank change that leaves the name alone);
- whenever the player puts their name in front of others: on being seated (join, create, load),
  a `ping`, a `present`, giving the table away (`own`) and, for an owner, leaving (the
  `left,<name>` hand-over), so a rename whose event has not arrived yet is still caught.

When the reduced name differs from the kept one, the server stores it and, if the player is
seated, sends their table one `R` (skipped where the request sends its own `R` anyway), marks
the lobby for the next tick's `L` push when they own the table (lobby rows name owners only),
and sends every member a `V` with event empty when they presented it. Shared positions (`M`)
carry the new name from the next tick. A ping or a hand-over carries the name of its moment and
is not re-sent. **A re-read that changes nothing sends nothing**, and so does a rename of a
player who is not seated (in the lobby, or never opened Holo Table): no one else shows their
name. The client keeps no name of its own: every `R`, `L` and `V` replaces the members, the
lobby rows and the presenter it shows. The plugin adds no rate of its own: renames come as
often as players make them (the game holds a typed `/name` to one change in 5 seconds), the
host's event queue bounds the events, and each costs at most 1 + 8 + 8 host calls.

### Revisions

- The **content revision** counts content changes only: add, move, delete, undo, title,
  re-chart, clear. Each `D` carries the new revision; a client applies it only when it is exactly
  one above its own, ignores older ones, and asks for a `sync` on a gap or on a row it cannot
  validate.
- Joins, leaves, ownership changes, role, sharing and "everyone may edit" changes travel as `R`
  and **never** change the revision, so they cannot cancel a gesture in progress or make anyone's
  pending edit stale.
- Adds, moves and deletes do not require the client's revision to be current: ids are never
  reused, so a move or delete of an object that has gone is answered `missing`, and an add
  never conflicts with another edit. Two checks use the revision:
  - `clear` must name the current revision (`stale`), so nobody wipes ink they have not seen.
    A `chart` needs none: it drops nothing.
  - An `add` or `move` carries the revision its canvas gesture **started** on (not the newest
    one), and one older than the table's last re-chart (a height-only one does not count) is
    answered `stale`: its board points
    belong to the old view and would land on the wrong world place. The client then says "The
    map moved. Try again."

### Charts

Every chart change (WHERE YOU STAND, THE WHOLE MAP, AT SPAWN, a map picked in PICK MAP, ZOOM, a
floor step, the height bar, a pan or a wheel notch) is one `chart` request with the complete new
chart. It moves only the VIEW: the server frames the table's ink on it (`sf.board_frame`, *Ink*)
and applies it at once. Nothing is dropped, so nothing is asked and nothing waits on a question.

- **Height-only.** A chart that differs from the table's in its `z` alone (same map, centre and
  span) shows the same rows, so the server charges it 1 token (`COST_HEIGHT`; every other chart 2),
  keeps every member's undo stack, and does not move the re-chart mark that makes older adds
  and moves `stale`. It is still one `D … rechart` to every member (each client re-slices its
  cached layers at once). The client sends at most one chart request at a time: a height
  reported while one is out (the height bar reports at most every 200 ms while dragged) waits,
  only the newest is kept, and it is sent when the answer arrives, so the last height of a drag
  always goes. A `rate_limited` answer drops what waited instead of sending it straight back.
- Applied, it is one `D … rechart` with `count,chart` to every member. Each client frames the
  same entries on the same chart with the same native (exact integer arithmetic, so the bytes
  match on every platform) and checks the shown-row count; a mismatch asks for a `sync`. Undo
  stacks are kept (*Undo*), and the shared positions are re-sent at once.
- **Pan and zoom** are computed by the client from the chart it shows, in integers (round half
  away from zero). A pan of `dx,dy` board units (content dragged right/down = positive):
  `cx' = cx - dx*span/1000`, `cy' = cy + dy*span/1000`. A wheel notch at board point `x,y`
  halves (in) or doubles (out) the span, clamped 256..65536, and keeps the world point under the
  pointer: `cx' = cx + (x-500)(span-span')/1000`, `cy' = cy - (y-500)(span-span')/1000`. One
  chart request is in flight at a time: a wheel notch made while one is unanswered is dropped,
  pans made meanwhile are summed and sent when the answer arrives (and dropped if that answer
  changed the span, since their board units were measured at the old one); a height made
  meanwhile waits as above (a waiting height goes before a waiting pan).
- **Whole map, other maps, spawns.** The client builds these charts from `sf.chart_map` (the
  host's bounds and up to 16 spawn points of a map): the whole map is
  centred on the bounds with the span of the longer side rounded up to 256, at the median spawn
  height + 40 (or, on a map with no spawn points, the middle of its height range, settled on the
  highest scanned floor + 64 when the region's scan finishes); AT SPAWN is a 2048 span centred on
  the next spawn point at its height + 40. Every member's client draws the chart from its own
  install; the server never reads a map.

### Whole tables in pages

A join, create, load or sync answers with one `B` header and `pages` `P` messages in the same
burst (the transport keeps them in order), followed by an `R`. Rows are opaque canonical
strings, packed into pages of at most 1900 bytes, so a full board (48 strokes of 32 points,
about 6.5 KB) takes four pages. The client joins the pages and validates the whole document
once with `sf.board_parse` (which also gives back the rows); a mismatch in the row count or
chart is treated as damage and the table is fetched again on REFRESH. A `create`, `join` or
`load` from a member who is already seated (a client that believes it is in the lobby) is
answered with the whole table, code `seated`, which puts the client back at its table.

### Pings and positions

- A ping goes to every member as `G` with the sender's name. It changes nothing else: no
  snapshot, no revision.
- Position sharing is **off by default** and per member. Once a second the server's `tick`
  reads `sf.player_origin` for members who switched it on, and only for them: a member who has
  not opted in is never read and never appears in any message. The host answers nil for a
  player who is dead, spectating, following, or hidden from anyone (cloak, `/nodraw`, Mind
  Trick); otherwise `x, y, z, map, instance`. A position is used when the player is on the
  chart's own map, between 240 units below and 160 units above the chart height (one storey
  either way of the slice), and inside the charted square; it becomes a mark
  `x,y,colour,name`, where colour is the member's **seat colour** (the lowest of 1..5 no other
  member uses when they sit down, repeating past five members), so it stays the same while
  they stay seated.
- **Instances.** There is no table instance, so the rule is per receiver: a sharer on the home
  map (instance 0) is shown to every member; a sharer inside an instance only to members who
  also share and were read in that same instance in the same pass. A member who does not share
  is never read, so it only ever receives home-map positions.
- Every member gets their own list **without their own mark** (their canvas draws them as
  "YOU"). A list is sent every tick while it holds marks (they fade three seconds after the
  last send) and once more, empty, when it becomes empty, so a sharer who leaves, stops
  sharing, dies, changes instance or becomes hidden disappears in that same tick. Switching
  off, leaving (or disconnecting, the owner included) or a re-chart sends fresh lists at once;
  positions are never stored.

### Presenting on a display

A **display** is a world screen a director placed (StoryForce's `/add display`). The host
draws the board document it is given on that screen for every player in the display's room,
with or without Holo Table, each player's own game drawing the chart. The server half reaches
it through `world.display` (`sf.display_near`, `sf.display_show`, `sf.display_ping`,
`sf.display_release` and the `display` event; the host's rules are in StoryForce's
`docs/context/plugins.md`).

- `present 1` from an owner or editor (a viewer is answered `read_only`): the server calls
  `sf.display_near(peer)` for the **requester**, who is the message's sender and so the only
  player the host lets it look up. No unlocked display within the host's 768 units in the same
  room answers `dsp_none` (`dsp_denied` when the one in reach is locked by a director). A display
  another table here shows on answers `dsp_busy` (the host binds a display to the PLUGIN, so the
  server keeps its own `display -> table` map; one display per table, one table per display).
  Then `sf.display_show(handle, doc)`; the host's refusals map to `dsp_busy` (a director's test
  card or another plugin), `dsp_denied` (locked, or the requester not by it) and `dsp_none`
  (gone). On success every member gets `V` with the display's number and the presenter's name.
  `present 1` while presenting is `ok`.
- **What is shown is the board document only**: `HBD2|title|chart|objects`, the same string a
  save writes. Members, roles, seat colours and **shared positions never go to a display**:
  positions are opt-in to the people at the table and stay in `M` messages to members.
- Every content change (`D`: add, move, delete, undo, title, re-chart, clear) calls
  `sf.display_show` again with the new document. The host keeps only the newest and sends at
  most one a second, so a busy table costs one call per edit and nothing more. Roster changes,
  pings and ticks never re-show it.
- A `ping` from any member is mirrored with `sf.display_ping(handle, x, y, name)` (the host
  allows two a second per display; a refused one is simply not shown).
- It ends, and every member gets `V` with display 0 and the reason, when: a member sends
  `present 0` (`stop`); the presenter leaves the table (`left`; the table carries on) or the
  table ends (both call `sf.display_release`); a re-show is refused (`lost`, or `gone` when the
  display no longer exists); or the host raises `display(handle, reason)`: `gone` (removed),
  `taken` (a director cleared, locked or tested it), `released` (the presenter disconnected,
  changed room or walked more than 4 x 768 units away). A `display` event for a handle no table
  holds is ignored. The client words each one and keeps it for the next open, as it does a
  hand-over.
- A `sync`, `join` or `seated` reply to a table that is on a display is followed by `V`.

### Ownership and editing

A table always has exactly one owner and lives as long as it has a member. When the owner
leaves (`leave`) or disconnects, the server hands the table over in the same event: to the
**longest-standing editor** if there is one, otherwise to the **longest-standing member**.
"Longest-standing" is join order, which the server keeps explicitly as the order of the
table's member list (appended on join, removed in place; the creator or loader is first), never
a hash-table walk. The owner may also give the table away (`own`): the chosen member becomes
owner and the old owner an editor. Either way every member gets one `R` whose event names the
old owner (`left,<name>` or `gave,<name>`); the content revision does not change. The client
words it as "<name> left. You now run this table." / "<name> left. <new owner> now runs this
table." or "<name> made you the owner of this table." / "<name> made <new owner> the owner.",
and keeps it for the next `open`, so a minimised or closed window shows it on restore; the role
itself always comes from the roster. With **everyone may edit** on (`open 1`), every viewer
becomes an editor and joiners arrive as editors; switching it off demotes nobody. The table ends
only when its last member leaves or disconnects; anyone looking at the lobby gets the updated
lobby on the next tick. There is no kick and no join approval.

### Unsaved ink

The server keeps the content revision of the last successful save by **any** member. A table
whose revision differs from it, and which holds objects, has unsaved ink (0.7.3: a chart alone is
not ink, so leaving a NEW TABLE that was only charted where its owner stands asks nothing). Its last
member's `leave` is answered `unsaved` (the client says "Nobody has saved this table since it
changed. Leaving ends it and the ink is lost." and turns LEAVE into LEAVE ANYWAY); `leave 1`
goes. A disconnect, a `vid_restart` or a map change cannot ask and ends the seat at once.

### Undo

Each member has a stack of their own last 8 edits on their table. `add` pushes "delete it",
`move` and `del` push "put the previous row back". `undo` pops one: a delete of an object that
has gone, or a put-back of a moved object that has gone or a deleted object whose id is back,
is answered `undo_gone`; an empty stack `undo_empty`. A put-back restores the row as it was,
even over another member's later move (last writer wins). The stacks hold **entries** (0.7.0),
so an undo acts on its object wherever it is now: a view change keeps them, and an object
undone out of view is changed there (the first chart of a table re-homes the stacks' `-`
entries with the live ones). The client words the undo's own delta (the first `D` carrying the
undo's sequence): "Undone: Marker 3 removed.", "... put back." or "... moved back.", with ", off
this view" when the view does not show it. Leaving and `clear` clear the stacks.

### Admission and limits

- **Admission is lazy.** `connect` only remembers the peer's name. A peer becomes a
  **participant** with its first request (its window opening asks for the lobby) and stops
  being one when it disconnects or sends `bye` while not seated (its window closed in the
  lobby). Lobby pushes go only to participants that are not seated and whose window has not
  closed.
- 32 participants (windows open in the lobby or seated), 16 **seated** people across all
  tables, 4 tables, 8 members per table, 48 objects per table, 32 points per stroke, 1,000,000
  object ids per table (never recycled).
- Every request is answered. A 33rd participant's requests are answered `server_full`
  (statelessly, never queued; REFRESH asks again); a join, create or load past 16 seats
  `seats_full`; a full table `table_full`; a fifth table `tables_full`.
- Per connected installer, a token bucket of 12 that refills 4 per second (kept on the
  connection, so giving a place back with `bye` and asking again does not refill it). Most
  requests cost 1; `ping`,
  `create`, `join` and `chart` 2 (a height-only `chart` 1); `sync` 3; `slots`, `save`, `replace` and `load` 4 (they read
  or write the database or send a whole table). So a burst of 12 strokes goes through, then 4
  a second; the host's own limit (10 messages a second, burst 20) is looser. A request over the
  budget is answered `rate_limited`; nothing is dropped silently. A request over 256 bytes is
  answered `too_large` from its first 64 bytes without being parsed, before admission (it
  never takes a place).
- The client keeps at most 4 canvas edits and pings in flight without greying anything; only a
  **control** request (save, join, roles, sync …) greys the buttons that depend on the server
  until it is answered. A chart request has its own gate (one in flight) and greys nothing, so
  the rails do not blink while the height bar is scrubbed. REFRESH always works, so a lost reply
  can never strand it.

## Budgets

Every event must stay under 100,000 Lua instructions and 32 (client) / 64 (server) host
calls, in 4 MiB. No loop in either script walks a page or a document: rows and entries are
opaque strings validated and transformed natively (`sf.board_row`, `sf.board_parse`,
`sf.board_ink`, `sf.board_frame`, each one host call), ids are read from the first few
characters of a row (and come back from `sf.board_ink` for a whole table), an entry is split
only at its `~` (a home is at most 78 characters), and every text loop is
bounded by a short field (a request header, a name, a roster, a marks list, one row, up to 64
characters of a name being cleaned). The ON THE TABLE list reads each row's type, colour and
label with one bounded split per row; a stroke row is split into four fields only, so its points
(up to 128 characters) are never walked. Measured with the core suite (`tests/plugins/
board_contract.c` against a scratch copy of the runtime counting at 10-instruction granularity),
worst case per event over every scenario, the largest being two full tables (48 maximal strokes
each, 8 members, all sharing, 16 more windows in the lobby). The figures are 0.6.0's; 0.7.0
replaced the one `board_rechart` with one `board_frame` and added, per content change, one
`board_frame` + `board_parse` pair and loops over at most 48 entries (marker numbering splits
each entry at its `~` and the row at its seventh comma). The core suite fails on ANY budget
overrun, so every scenario it drives still fits; the numbers below were not re-measured:

| Event | Worst case | Instructions | Host calls |
|---|---|---|---|
| server `tick` | 16 `player_origin` + 16 `M` + 16 `L` | about 3,600 | 48 of 64 |
| server `message` | a re-chart of a full board with 8 sharers: `now`, `board_frame`, `board_parse`, 8 `D`, 8 origins, 8 `M` | about 8,700 | 27 of 64 |
| server `identity` (0.7.1, counted, not measured) | the presenting owner of a full table renamed: `player_info`, 8 `R`, 8 `V` | small | 17 of 64 |
| client `message` | a re-chart (or height step) of a full board: `board_frame`, `board_parse`, `board_parse` + `board_view`, `chart_floors`, the largest scene (48 list rows) | about 28,300 | 8 of 32 |
| client `canvas` | a wheel notch or pan on a full board | about 23,300 | 3 of 32 |
| client `action` | a tool change with the canvas ring set, the save page, a height report | about 22,100 | 5 of 32 |
| client `chart_ready` | floors of a full board's region, the scene | about 21,000 | 3 of 32 |
| client `map_pick` / `chart_map` | a map's bounds and the whole-map chart | about 5,600 | 4 of 32 |

Peak Lua memory in that run was about 540 KB per client VM and 320 KB for the server. The
analytic bounds: the server tick reads at most one origin per seated sharer and sends at most
one `M` per seated member plus one `L` per open lobby, and seated + lobby participants are at
most 32 with at most 16 seated, so at most 16 + 16 + 16 = 48 calls; a server message never sends
more than 1 header + 5 pages + 8 roster messages, or 8 `D` + 8 origins + 8 `M` after three codec
calls, and a name re-read (0.7.1, *Names*) adds one `player_info` and, only when the name
changed, at most 8 `R` + 8 `V` (the largest: a renamed presenter's ping, `now`, `player_info`,
8 `R`, 8 `V`, 8 `G`, `display_ping`: 27); a client event makes at most one `board_ink`, one `board_frame`, three `board_parse`, two `board_view`,
one `scene`, one `map` and one `screen` (each once per VM), one `chart_floors` per region asked,
one `chart_map` per map not yet known, one `chart_here`, one `send` and one
`ping`/`marks`/`map_pick`. Saved tables cost at most 4 `sf.data.get` (of 48 data reads) and
1 `sf.data.put` (of 8 data writes) a message, plus one `board_ink` per slot read; `sf.data`
calls are not host calls.

## Host boundary

The host only ever dispatches `message` for network data. `canvas`, `text` and the other
host-only events come from the local canvas and dialogs and are bound to the VM instance that
asked. The canvas reports the board id and revision it showed when a gesture began; the script
checks the board id, and the server decides everything else.

# Turn Tracker

A turn order for a scene, run by the director. Players, NPCs and things that are not there
in person ("Console", "The Door", "Weather") take turns in an order the director sets and can
change at any time. When the last entry has had its turn, the order starts again from the
first. Version 1.0.0.

- **Over every head in the order** floats its place: an arrow marker over the one whose turn it
  is, then **NEXT** over the next, **2** over the one after, and so on round the order. Everyone
  who can see that character sees it, whether or not they installed anything.
- **Everyone in the order** gets a small list on their HUD titled "Turn order", labelled the
  same way (NOW, NEXT, 2, 3...), with their own row marked "(you)". So does every director who
  has changed it.
- **When your turn starts** you get a centred "Your turn. Dax Orrin is next." with a sound; the
  player after you gets a quieter "You are next". The game shows a player at most one such
  line every 1.5 seconds, so when turns move on quickly your "Your turn" can come a moment late,
  but it always comes (0.4.2).
- A **thing** (a console, a door) sits in the order like anyone else. Pin it to a place in the
  world and its marker floats there.

Players need nothing installed. Directors need nothing installed either: everything is the
`/turn` command. A director who installs the package also gets a window for it.

## For directors

"Director" means a player who may use the scene tools right now (the same right as `/scene`).
Only directors can change the order; anyone can look at it with `/turn`.

| Command | What it does |
|---|---|
| `/turn` | show the order |
| `/turn help` | the commands, in a few lines |
| `/turn add` | add the player or NPC you are aiming at |
| `/turn add <name>` | add a player or NPC by name (a unique part of the name is enough) |
| `/turn add <number>` | by player slot or NPC number; `p3` / `n3` when both exist |
| `/turn add me` | add yourself |
| `/turn addall` | add every player in the room with you |
| `/turn thing <text>` | add a thing, e.g. `/turn thing Console` (`/turn note` still works) |
| `/turn pin <n>` | float thing `n`'s marker where you aim (`/turn pin <n> here`: where you stand) |
| `/turn unpin <n>` | take it down again |
| `/turn remove <n>` | take entry `n` out; if it was their turn, the next entry's turn starts (past the end: entry 1's, as `/turn next`) |
| `/turn move <n> <to>` | move entry `n` to place `to` |
| `/turn up <n>`, `/turn down <n>` | move it one place |
| `/turn next`, `/turn back` | the next / previous turn; after the last entry comes entry 1 again |
| `/turn goto <n>` | make it entry `n`'s turn |
| `/turn start` | entry 1's turn |
| `/turn shuffle` | a random order, then entry 1's turn |
| `/turn passing on` / `off` | let the player whose turn it is end it with `/turn done` (off when the map starts) |
| `/turn clear` | empty the order |

**Players** can always type `/turn` to see the order. With `/turn passing on`, the player whose
turn it is can end it with `/turn done` (bind it to a key); their HUD list then reads "Your
turn: /turn done". A press in the turn's first second is ignored, so a double press does not
skip the next player. A director who is also playing can always use `/turn done` on their own
turn.

**Saved orders and rounds are gone in 0.4.0.** The order simply loops, and `/turn save`,
`load`, `saved`, `forget` and `round` are no longer commands. Orders saved by 0.2 or 0.3 stay
on the accounts that saved them, unused.

**Trigger boxes.** A Trigger v2 box can move the order on for you: give it the cue
`plugin turn_tracker next` (also `back`, `start` and `clear`).

**The window** (with the package installed): ESC, then **Direct**, then **Turn Tracker** under
PLUGINS, or `plugin open turn_tracker` (Settings > Controls has a row to bind it). It docks at
the right of the screen so the scene stays in view, is only as tall as it needs to be, and
minimises to a pill at the top right showing whose turn it is, who is next and the key bound to
open it. Three tabs:

- **TURNS** runs the scene: a card for whose turn it is now, one large **NEXT TURN** and a small
  BACK, then the turns to come, starting at NEXT. Each row is a place and a name; a pinned thing
  says "pinned". Select a row (or click the NOW card for the current entry) and one strip of
  actions appears under the list: THEIR TURN, UP, DOWN, MOVE... (a place, 1 is next), PIN...
  (for a thing: where you aim or where you stand) and REMOVE.
- **ADD** lists the players and NPCs near you, nearest first, with a tick box each: tick to add,
  untick to take out. Everyone already in the order is listed too, with their place. It follows
  you as you and they move. Small buttons add who you are aiming at, yourself, or every player
  here; ADD A THING... adds a thing, pinned at once where you aim or stand if you choose that.
- **MORE** holds what a scene needs once, if at all: **Players can end their turn**
  (`/turn passing`), **Back to top** (entry 1's turn), **Shuffle** (a random order) and
  **Clear** (asks before it empties the order).

A result too long for one line, or a refusal, shows in full at the top of the tab until you
press OK or click something else. The window only sends the same commands as `/turn`, with your
rights.

## Limits

- **One turn order per server** in this version, shared by every director.
- At most **24 entries**. The HUD list always starts with the current turn, then NEXT, 2, 3...
  It shows 12 rows: with more entries, the first twelve from now, with the count in its title.
- At most 16 pinned things.
- `/turn add <name>` and `/turn add n<number>` look through every player and NPC on the server,
  however many NPCs the map holds (0.4.1; 0.4.0 could miss NPCs after the first 64 names).
- The order lasts until a director clears it or the map changes. It stays when the director who
  made it leaves. A player who disconnects (or an NPC that is removed) leaves the order by
  itself; if it was their turn, the next entry's turn starts (past the end: entry 1's).
- A player can switch plugin notices off with `sf_pluginNotify 0`; the head markers stay.
- If the server refuses head markers, the tracker tries again every 30 seconds, so the markers
  come back on their own once it takes them again.
- With many players and directors watching, the HUD lists of one change reach everyone over a
  second or two (a server event may send at most 48 notices).

## Installing

Server: put `turn-tracker.pk3` in `<homepath>/StoryForce/plugins/`. Directors who want the
window put the same file in their own `StoryForce/plugins/` and enable it in the plugin manager.
Nobody else needs it.

## 1.0.0

0.4.2 under its first public version number, for the StoryForce download page. No
code changed. The package bytes differ, so replace the old copy everywhere it is installed.

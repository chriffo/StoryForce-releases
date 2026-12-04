# Average Heighterizer

Random heights for the NPCs a director places, so a crowd looks like individuals rather than
copies. Version 1.0.0.

NPCs spawn at scale 100. With the Heighterizer **on**, your in-world NPC **Scale dial** gets an
**AHZ** stop between 100% and 102% (`... 96% 98% 100% AHZ 102% ...`), and every NPC you place
starts on it. An NPC placed at AHZ gets a random height on a bell curve **as it is placed**: by
default an average of 100, a spread of 5 and never below 85 or above 115, so most land between
95 and 105 and a few are noticeably short or tall. Wheel off AHZ (TAB to the Scale dial) to give
a scale yourself: 100% then means exactly 100%. NPCs already in the world are never changed.

- **Saved on your PC, nothing on the server.** Your switch and every height live in one readable
  file on your own computer:

      <your game folder>/StoryForce/plugin-data/average_heighterizer/profile/settings.json

  Copy it to share a set of heights (a Wookiee-tall Chewbacca, short Jawas...) with another
  director: they drop it in the same place on their PC. The same settings follow you to every
  server you play on. The server only holds a copy in memory while you are connected: your game
  sends it when you join and whenever you change something. Nothing is written to the server's
  database, and you need not be logged in to your StoryForce account. The file is only written
  when you change a setting, so joining a server never rewrites a file you copied in. A file the
  game cannot read is replaced only when you change a setting (the window says so until then);
  one saved by a newer version of the plugin is never written over.
- **Only your own spawns.** A placement at AHZ, `/npc spawn` without a scale (or with the word
  `auto` in the scale slot) and a cast spawn whose entry saved no scale are rolled; a scale you
  give is kept (a typed 100 is a choice). NPCs placed by a scene, a trigger box or a prop stamp
  are never changed, and vehicles never. A placement at another plugin's stop on your dial is
  that plugin's, never this one's.
- **Inside each server's limits.** No height goes below or above the model scales the server
  you are on lets a player give themselves (the operator's `sf_minselfsetscale` /
  `sf_maxselfsetscale`), and the window's sliders stop there too. Your file keeps whatever you
  saved, so a value one server does not allow still works on a server that does: its slider
  reaches out to that value, and you can move it anywhere along it.
- **Simple or advanced.** Simple: one average, spread, shortest and tallest for every NPC.
  Advanced: a **model** can have its own average, spread, shortest and tallest (Chewbacca taller,
  a Jawa shorter), even outside the general shortest..tallest. A row is keyed by the model folder,
  so `chewbacca` covers every Chewbacca skin, whatever NPC type wears it. A model without its own
  height uses the general values.

## Who can use it

Directors with the NPC tools permission who have **installed and enabled** this package
(Settings > PLUGINS). Everyone else is never affected. Players need nothing installed.

## Commands

| Command | What it does |
|---|---|
| `/ahz` | the commands |
| `/ahz on`, `/ahz off` | the AHZ stop on your Scale dial, and random heights for your spawns without a scale, on or off (kept in your file). Before your settings have reached the server it says so: nothing rolls until they do |
| `/ahz status` | your settings as the server has them, with its range |

Each height it gives is written to the roleplay log, as a typed `/npc edit scale` would be.

## The window

Open it from Settings > PLUGINS. A switch for on / off, SIMPLE / ADVANCED, sliders for the
average, spread, shortest and tallest, and in advanced mode a list of **models**: every model you
gave its own height and the NPC models placed on this map (listed to directors only; vehicles
never). **ADD MODEL** opens the game's model picker (type in Find to search, click to preview,
APPLY), and the model you pick gets its own row, starting from the general values and selected
(a model that has its row already is only selected). Click a row to set its average, spread,
shortest and tallest (shortest and tallest push each other as the general pair does); USE
GENERAL takes the row away again. The window names the file your settings are saved in.

## How it works (for plugin authors)

Client capabilities `ui.scene`, `ui.widgets`, `ui.input` (`sf.model_pick`), `net.server`,
`storage.local` (`sf.data` scope `profile`, key `settings`) and `clock.timer` (the flush timer).
Server: `npc.events` (`npc_spawned`), `npc.style` (`sf.npc_scale`, `sf.npc_scale_auto`,
`sf.scale_range`), `actor.info` (`sf.actor_info`, `sf.actor_peer`, `sf.actor_of`), `actor.roster`
(`sf.acting`, `sf.actor_can`; `sf.roster` is never called), `command.server`, `player.identity`
(the `identity` event), `net.clients` and `random.secure`. **No server storage.**

- **The settings.** The client owns them. Two debts are kept apart: a **write** (owed only after
  the player changes something: the window, or `/ahz on|off` arriving as `switch`) and a **sync**
  (owed after a change and whenever the server says `hello`). A change is applied in memory and
  **written at once** (the client gets no event as the game unloads it on a map change, so a
  deferred write could be lost; the store allows 40 writes a second, and one refused for `rate`
  waits for the timer), and **sent** 250 ms later (the `flush` timer, so a run of clicks is one
  message); closing the window flushes too. A send lost to an unload costs nothing: the next
  `hello` asks again. A `hello` (connect, map change,
  `vid_restart`) only sends. The file is never written over when its `v` is newer than 4 or the
  store refused it for any reason but `corrupt` (`unavailable`): changes then last the session. A
  `corrupt` file is replaced by the first change; until then the window's status line says it
  could not be read.
- **The server's copy.** `connect` sends `hello`; the client answers with `sync`, which the
  server keeps per peer in memory (dropped on `disconnect`), answering `range`. The window's
  `get` is answered with `range`, or with `hello` while the server holds no copy for that peer,
  so a lost `sync` recovers when the window is opened (what `/ahz status` advises). A director
  whose `sync` has not arrived is never rolled, and `/ahz on` then says so (it still sends
  `switch`, and the stop comes with the sync). `identity` re-offers the stop from the copy (or says hello
  again when there is none). `/ahz on|off` sends `switch` to the client, which saves it and syncs.
- **The AHZ stop.** `sf.npc_scale_auto(actor, "AHZ")` while the synced switch is on, nil when it
  goes off; the host withdraws it itself when the player's session with the plugin ends. A spawn
  at the stop arrives as `npc_spawned` scale `auto`.
- **When it rolls.** `npc_spawned` with source `typed`, `panel` or `cast` makes the spawner the
  acting actor, for that NPC's `npc.style` only. Scale `auto` (said only to the plugin whose stop
  it was) rolls; scale `default` rolls while the switch is on, except from the panel (its 100 is
  a choice now that it has the stop). A typed `auto` with no stop offered arrives as `default`;
  an `auto` at another plugin's stop arrives as `default` with nobody acting, and is never
  rolled. It checks that the acting actor is the spawner, has a peer with a synced copy and
  passes `sf.actor_can(actor, "npc")`. Six host calls and one `npc.style` call a spawn.
- **The model.** `sf.actor_info(npc).model` (the model it wears, the type's own included), cut at
  `/` to its folder; the event's model word when the host names none.
- The roll: average + spread x z, z the sum of four `sf.random` uniforms rescaled to unit
  variance (the sandbox has no `math.log` / `math.sqrt` for Box-Muller), clamped to shortest ..
  tallest (a model row's own pair in advanced mode), rounded to a whole percent, then to
  `sf.scale_range()`.
- Wire (`AHZ1` first line both ways). Server to client: `hello` / `range` `<lo> <hi> <director>`
  then, only when `<director>` is 1, the NPC models placed this map (from every `npc_spawned`
  but a vehicle's, at most 24); `switch <0|1>`. Client to server: `get`; `sync` `<on> <s|a> <mean> <spread> <min> <max>` then `<model>
  <mean> <spread> <min> <max>` per row, at most 24 (a malformed sync is refused whole).
- A model name is a folder: 1..63 of `[a-z0-9_.-]`, not starting with `.`, no `..`
  (the game's rule for one part of a model name), on both halves; ADD MODEL hands `sf.model_pick`
  the selected model only when it passes, `""` otherwise.
- The file's value: `{v=4, on=, mode="simple"|"advanced", mean=, spread=, min=, max=, models={{m=,
  mean=, spread=, min=, max=}, ...}}`. The first 24 model rows are used and synced; further rows
  (up to 200, and while the whole value stays well under the store's 16384 bytes) are kept and
  written back unused, and USE GENERAL on a used row moves the next one up. Read tolerantly (a
  shared or hand-edited file keeps what it can: model names are folded to lowercase folders,
  duplicates and junk dropped, a row without `min` / `max` reads as its average -+ three spreads).
- 0.2.0 and 0.3.0 kept settings in the server's database (`account` scope); 0.4.0 never reads or
  writes them. An operator can remove those rows with `sf_plugin forget average_heighterizer`.

## 1.0.0

0.5.1 under its first public version number, for the StoryForce download page. No
code changed. The package bytes differ, so replace the old copy everywhere it is installed.

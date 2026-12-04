# Items, field inventory and animation

Inventory items a director gives and a player switches on, scene items players carry and plant,
the built-in items `/sfgive` hands out, and the calls that animate and pose characters, NPCs and
vehicles. Everything here is **StoryForce 0.9**.

**Contents**

- [Reading this page](#reading-this-page)
- [Inventory items (`inventory.items`)](#inventory-items-inventoryitems)
- [Field items (`inventory.field`)](#field-items-inventoryfield)
- [Field labels (`ui.hud`, client)](#field-labels-uihud-client)
- [Built-in items (`progress.award`)](#built-in-items-progressaward)
- [Animations and poses: the shared rules](#animations-and-poses-the-shared-rules)
- [Pose reads (`anim.preview` on the client, `anim.self` on the server)](#pose-reads-animpreview-on-the-client-animself-on-the-server)
- [Your own character (`anim.self`)](#your-own-character-animself)
- [Emotes your package supplies](#emotes-your-package-supplies)
- [World actors (`anim.world`)](#world-actors-animworld)
- [The pose preview (`anim.preview`)](#the-pose-preview-animpreview)
- [The pose studio (`anim.studio`)](#the-pose-studio-animstudio)
- [Limits at a glance](#limits-at-a-glance)

## Reading this page

- **Errors stop the plugin.** A wrong argument (wrong type, out of range, malformed), a call
  without the capability (*Capability not declared*), or going past a budget stops that half of
  the plugin, as described under *Limits* in the [guide](../../README.md). The error text is
  quoted where it helps you find the mistake.
- **Refusals do not.** A call that cannot be done right now returns `false` (or `nil`) and, where
  this page says so, a reason word as a second value. Your script decides what to do.
- **Host calls.** Every `sf.*` call on this page counts as one call to the game, out of the 32 a
  client event or the 64 a server event may make. Some calls also have an allowance of their own,
  given in their entry.
- **Peer handles** are the strings your server half receives in `connect`, such as `c3_1`.
  Passing anything else where a peer is expected stops the plugin: usually with *Invalid
  connection handle*, or *Expected bounded plain text* when it is empty, longer than 32
  characters or not printable; an entry that raises another error names it. A pose
  `generation` argument is checked the same way.
- **Event handlers** receive two strings, `value` and `detail`, under the names each event below
  gives them. An empty argument is `""`, never `nil`.
- **The originating-peer rule.** Some server calls act with a player's authority. They work only
  inside that player's own `message` event; from any other event, or for any other peer, they are
  refused. Each entry says when this applies.

## Inventory items (`inventory.items`)

`inventory.items` (server) lets a plugin define items that appear in the game's own inventory. A
director gives them; the player selects one and switches it on. **Tracker** uses one, its
Transmitter Scanner ([`plugins/tracker`](../../../plugins/tracker/)).

**How an inventory item works.**

- Your server half defines up to 8 items (field classes included) while its script first runs.
  The server holds at most 32 definitions across all plugins.
- A player with Give permission gives one with `/sfgive <player> <plugin id>:<item id>` (for
  example `tracker:scanner`) or from the Give menu, where it is listed under its name. The
  recipient must have your plugin turned on and be playing a live, logged-in character of their
  own (not an extra). A player holds at most one of each item.
- The item shows in the player's ordinary item selector, captioned with its name. Its icon is the
  sprite named the same as the item id in your package's `atlas.txt` and `atlas.png`; without one,
  the selector draws a box with the initials of the first two words of the name.
- With the item selected, the player's **Use Held Item** key switches it on (*active*) and off
  again. It cannot be switched on or off during intermission, while a scene is loading, in a vehicle, in
  a duel, or while controlling an NPC. A scene load switches every active item off.
- The item lasts one life. The player loses it when they die, respawn, change character, log
  out, stop playing their own character (spectating, following), turn your plugin off or
  disconnect, and when your server half stops or the map changes.
- There is **no Lua call that grants, removes or switches an item.** Your plugin learns about
  every change through the `item_change` event and reads the state with `sf.item_state`.

**Feeding back while an item is active.** The client half can tie what it shows to the item.
`sf.item_activation(item)` tells it whether the item is on. `sf.item_hud`, `sf.item_game_sound`,
`sf.item_instrument` and `sf.item_instrument_pulse` take the item id and act only while it is
the player's active item, and a HUD line or instrument shown this way goes away when that
activation ends (they are documented with the [HUD line](ui.md#the-hud-line),
[instrument](ui.md#the-instrument) and [sound](chat-sound-media.md#sounds-uisound) calls). On the
server, `sf.point_observe(peer, item, ...)` (`world.observation`,
[Points on the map](world.md#points-on-the-map)) measures from the player holding that active
item. Tracker's scanner uses all of these but `sf.item_hud`.

### `sf.item_define(id, name)`

**Side:** server · **Capability:** `inventory.items` · **Counts as a host call:** yes; allowed only
while the script first runs (its top-level code), never from an event.

Defines one inventory item for this plugin.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | 1 to 24 characters of `a-z`, `0-9` and `_`. Your permanent name for the item; directors type `<plugin id>:<id>`. |
| `name` | string | 1 to 32 printable ASCII characters, no space at either end, none of `^ " \ ; % \|`. Shown in the selector, the Give menu and the "You were given the ..." line. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"taken"` this plugin already defined that id (as an item or a field class);
`"full"` this plugin already has 8 definitions, or the server already holds 32.

**Errors:** *Inventory definition is allowed only while loading* (called from an event);
*Expected item id and name* (not exactly two arguments); *Invalid inventory item id*;
*Invalid inventory item name*.

```lua
assert(sf.item_define("scanner", "Transmitter Scanner"))
```

### `sf.item_state(peer, id)`

**Side:** server · **Capability:** `inventory.items` · **Counts as a host call:** yes

Reads whether one player holds one of your items, has it selected and has it switched on.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer handle. |
| `id` | string | An item this server half defined with `sf.item_define` (not a field class: use `sf.field_state`). |

**Returns:** a table, or `nil, reason`.

| Field | Type | |
|---|---|---|
| `owned` | boolean | The player holds the item. |
| `selected` | boolean | It is their selected item. Only when `owned`. |
| `active` | boolean | It is switched on. Only when `selected`. |
| `grant` | integer | `0` when not owned; otherwise a positive number that changes with every new grant of this item to this player. Two grants in a row (say, after a death) are told apart even if you never saw the item leave. |

**Refusals:** `"none"` the id is not one of your items, or the peer has no live session with your
plugin; `"refused"` the game gave an answer that did not make sense (treat it like `"none"`).

**Errors:** *Expected peer and item id* (not exactly two arguments); *Invalid inventory peer*;
*Invalid inventory item id*.

### `sf.item_activation(item)` (client) · `sf.item_activation(peer, item)` (server)

**Side:** both · **Capability:** `self.state` on the client, `inventory.items` on the server
· **Counts as a host call:** yes

A short-lived number that names one switching-on of an item. Both halves see the same number
for the same activation, so the server can check that a request from the client belongs to the
activation that is running now. Switching the item off and on again gives a new number.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | Server only: a peer handle. |
| `item` | string | The item's id (1 to 24 of `a-z`, `0-9`, `_`). On the server, one of your `sf.item_define` items; field classes are not accepted there. On the client, the id your server half defined. |

**Returns:** a positive integer while the item is the player's active item; otherwise
`nil, "none"`. On the client it is also `nil, "none"` while your plugin has no live connection to
its server half, and while the player is dead, spectating or following someone.

**Errors:** *Expected an inventory item and, on the server, its peer* (wrong number of
arguments: one on the client, two on the server); a malformed peer (*Invalid connection handle*
or *Invalid inventory peer*); *Invalid inventory item id*.

```lua
-- client: stamp a request with the activation it belongs to
local stamp = sf.item_activation("scanner")
if stamp then sf.send("probe\n" .. stamp) end
-- server, in message(peer, payload): ignore requests from an older activation
local fields = sf.split(payload, "\n")
if sf.item_activation(peer, "scanner") ~= tonumber(fields[2]) then return end
```

### Event `item_change(peer, id)`

**Side:** server · **Needs:** an item or field class this server half defined.

Something about that player's copy of the item changed: it was given, lost, selected or
deselected, switched on or off, or a field item was picked up, issued, received or planted. Read
the new state with `sf.item_state` or `sf.field_state`; the event carries no state of its own.
Changes are combined: at most one event per player and item every 100 ms, carrying whatever has
happened since. No event is sent for a player whose session with your plugin has just ended.

## Field items (`inventory.field`)

`inventory.field` (server) lets a plugin place scene items in the world, as numbered *serials*
of a *field class*, which players can pick up, carry in their inventory and plant somewhere else.
Directors can hand one to a player or put one on a player. **Tracker** uses it for its
transmitters ([`plugins/tracker`](../../../plugins/tracker/)).

**How a field item works.**

- Your server half defines a **field class** while its script first runs (`sf.field_define`).
  Field classes and inventory items share the limits of 8 definitions per plugin and 32 on the
  server.
- For each live scene, your plugin submits the class's **layout** (`sf.field_layout`): up to 16
  rows, each one serial with its **home**. The host does not save layouts: your plugin keeps them
  itself (Tracker keeps them in its scene data, `scene.data`) and submits them again after every
  scene load.
- Each serial is in one of three states: **at home**, **planted** somewhere else, or **carried**
  in one player's inventory.
- A player with your plugin turned on picks up a recoverable serial by looking at it within 80
  units, in clear view, and pressing **Use**. The prompt names the item. A character carries at
  most one serial of each class.
- With the item selected, **Use Held Item** arms it; **Use Held Item** again plants it where the
  player aims, within 80 units: on the world, on a scene NPC, vehicle or placed model, or on a
  player in front of them who also uses your plugin (that player is not told).
- A carried serial goes back home when its carrier dies, respawns, changes character, logs out,
  turns your plugin off or disconnects, and when a new layout takes it away. A serial worn by a
  player goes home when that player dies, leaves, changes character or turns the plugin off.
- Carrying, planting and picking up work only on the public map (not inside a private instance),
  for a logged-in player on their own character, out of vehicles and duels, while no scene is
  loading.

**The scene epoch.** Every call that names a serial also takes the scene **epoch**, a positive
integer that names the live scene. It changes whenever a scene is loaded (and when the server
operator clears your plugin's scene data). Read it with `sf.scene_epoch()` (`scene.data`,
[Scene notes](../windows.md#scene-notes-scenedata)); it is also returned by `sf.point_place` and
`sf.point_attach` ([Points on the map](world.md#points-on-the-map)). A call with an old epoch is refused
`"stale"`; while a scene is loading every such call is refused `"busy"`. A scene load also empties
every layout and sends every carried serial home: submit the layout again for the new epoch.

**Models.** A class defined with a model draws each serial that is at home or planted as that
model, to the players its row's **look** allows:

| Look | Who sees the model |
|---|---|
| `"hidden"` | Nobody but a director who turned on `sf.field_reveal`. |
| `"near"` | Every player using your plugin whose eye is within the class's `near` radius. |
| `"shown"` | Every player using your plugin. |

A revealed director sees every serial whatever its look. Nobody inside a private instance sees
them. A serial that is carried, worn by a player, or attached to an NPC is never drawn, and at
most 64 field models are drawn on a server at once, across all plugins.

### `sf.field_define(id, name [, options])`

**Side:** server · **Capability:** `inventory.field` · **Counts as a host call:** yes; allowed only
while the script first runs.

Defines a field class.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | 1 to 24 characters of `a-z`, `0-9` and `_`. |
| `name` | string | As for `sf.item_define`: 1 to 32 printable characters, no space at either end, none of `^ " \ ; % \|`. Shown in the inventory, the recover prompt and, with `give`, the Give menu. |
| `options` | table | Optional. Must hold `model`, `give` or both. |

| Option | Type | Rules |
|---|---|---|
| `model` | string | An `.md3` in your package: `models/plugins/<your id>/<name>.md3`, at most 63 characters, lower-case `a-z`, `0-9`, `_`, `-`, `.` and `/`. |
| `near` | integer | The radius for the `"near"` look, 32 to 2048 world units. Default 256. |
| `give` | boolean | `true` lists the class in the Give menu and `/sfgive`: each Give raises `field_give` (below). |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"taken"` this id is already defined by your plugin; `"full"` 8 definitions in your
plugin or 32 on the server; `"unknown"` the model is not in your package. If the model is
refused, **the class is still defined**, without the model and without the Give listing; if only
the Give listing is refused, the class is defined without it. Either way the call returns `false`
and the reason.

**Errors:** *Inventory definition is allowed only while loading*; *Expected item id and name*
(fewer than two or more than three arguments); *Invalid inventory item id*; *Invalid inventory
item name*; *Invalid field options* (not a table, an unknown key, a wrong type, or neither
`model` nor `give`); *Invalid field model* (not an `.md3` under your own `models/plugins/<id>/`);
*Invalid field near radius*.

```lua
assert(sf.field_define("transmitter", "Transmitter",
    {model = "models/plugins/tracker/tracking_chip.md3", near = 256, give = true}))
```

### `sf.field_layout(id, epoch, map, rows [, rebind])`

**Side:** server · **Capability:** `inventory.field` (attached rows also need
`world.attachments`) · **Counts as a host call:** yes, and **one layout per event**: once a call
has passed its own checks (arguments, epoch, `rebind`) and reached the game, another in the same
event stops the plugin with *Field layout budget exceeded*. Build the whole layout, then send it
once.

Replaces the homes of every serial of one class for this scene. Serials that keep their number
keep their state (carried, planted or at home); a serial left out is gone, and a carrier loses
it. A serial changed to not recoverable goes home.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | One of your field classes. |
| `epoch` | integer | The current scene epoch, 1 or more. |
| `map` | string | The current map's name as `sf.point_origin` returns it: lower case, no `maps/` or `.bsp`, at most 48 characters. `""` only with no rows, which clears the class. |
| `rows` | table | A list of 0 to 16 rows. |
| `rebind` | integer | Optional. A serial in `rows`. If that serial was planted on something that has since been removed, it is sent back to its home in this layout (as happens anyway when its home changes). |

Each row is a list of 6, 10, 11 or 12 values, in this order:

| # | Value | Type | Rules |
|---|---|---|---|
| 1 | serial | integer | 1 to 4294967295, unique in the layout. Keep a serial's number for as long as it exists. |
| 2 | kind | string | `"fixed"` a point in the world; `"npc"`, `"vehicle"` or `"prop"` attached to a keyed scene parent (needs `world.attachments`); `"none"` unplaced: no home, exists only to be handed over with `sf.field_receive`. |
| 3 | key | integer | `0` for `"fixed"` and `"none"`; otherwise the parent's key, 1 to 2147483646, as `sf.point_attach` or `sf.point_place` returned it. |
| 4-6 | x, y, z | integers | `"fixed"`: world coordinates, -131072 to 131072. Attached: offsets in the parent's frame, -4096 to 4096. `"none"`: all `0`. |
| 7 | look | string | `"hidden"`, `"near"` or `"shown"`. Default `"hidden"`. |
| 8-10 | pitch, yaw, roll | integers | Whole degrees, -360 to 360. World angles for `"fixed"`, the parent's frame when attached. Default 0. |
| 11 | recoverable | boolean | `false`: shown by its look but never picked up, issued or tagged. Default `true`. Must be `true` for `"none"`. |
| 12 | scale | integer | The model's size in percent, 25 to 400. Default 100. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` the id is not one of your field classes, or `rebind` is not in the rows;
`"denied"` an attached row without `world.attachments`, a map that is not the current one, or a
row the game will not accept (such as `"none"` with recoverable `false`); `"busy"` a scene is
loading; `"stale"` the epoch is not the current one; `"full"` more than 16 serials across all your
field classes in this scene.

**Errors:** *Expected field id, epoch, map, rows and optional rebind serial*; *Invalid inventory
item id*; *Expected field item integer* (not a Lua integer: a string or a float such as `1.0`
fails too) and *Invalid field item integer* (out of range), for the epoch, rebind and every integer in a row; *Invalid field
map*; *Invalid field rows* (more than 16, or not a plain list); *Invalid field row* (not a list of
6, 10, 11 or 12 values); *Duplicate field serial*; *Invalid field anchor kind*; *Invalid field
look*; *Invalid field recoverable flag*; *Field layout budget exceeded*.

```lua
-- in a director's message: place one transmitter where they aim
local kind, key, x, y, z, map, epoch, pitch, yaw, roll = sf.point_place(peer, px, py, pz, p, yw, r, target)
if kind then
    local ok, why = sf.field_layout("transmitter", epoch, map,
        {{1, kind, key, x, y, z, "near", pitch, yaw, roll, true, 100}})
end
```

### `sf.field_position(id, epoch, serial)`

**Side:** server · **Capability:** `inventory.field` · **Counts as a host call:** yes

Where a serial is now, in world coordinates.

**Returns:** `x, y, z, map` (integers and the map name), or `nil`. `nil` when the serial is
carried or is an unplaced one at home, when what it is planted on or attached to is hidden or gone, for an unknown class or
serial, and for an old or busy epoch. A serial worn by a player reads as that player's position.

**Errors:** *Expected field id, epoch and serial*; *Invalid inventory item id*; the integer errors
above.

### `sf.field_state(peer, id)`

**Side:** server · **Capability:** `inventory.field` · **Counts as a host call:** yes

What one player is carrying of a class.

**Returns:** `serial, selected, armed`: the integer serial they carry, whether it is their
selected item, and whether it is armed for planting. `nil` when they carry none, have no live
session with your plugin, or the class has no layout for the current scene.

**Errors:** *Expected peer and field id*; a malformed peer (*Invalid connection handle* or
*Invalid field item peer*); *Invalid inventory item id*.

### `sf.field_issue(peer, id, epoch, serial, recipient)`

**Side:** server · **Capability:** `inventory.field` · **Counts as a host call:** yes ·
**Originating-peer rule:** yes, `peer` is the director.

A director hands a placed serial straight into a player's inventory.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The director whose `message` you are handling. |
| `id`, `epoch`, `serial` | | As above. |
| `recipient` | string | `"aim"` the player under the director's crosshair, within 256 units and in sight; `"self"` the director. |

The director must be in director mode, allowed to use the scene tools and Give, and standing on
the public map as their own character. The recipient must use your plugin and be able to carry it.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` not this director's own message, the director lacks the permissions or
is not standing on the public map as their own character, or the serial is not recoverable;
`"none"` no such class or serial, no player under the crosshair, a recipient without your plugin
or who cannot carry an item now (in a vehicle, a duel or an instance), or the serial cannot be
seen where it is; `"taken"` the serial is already carried or worn, or the recipient already
carries one of this class; `"login"` the recipient is not playing a live character of their own;
`"busy"`, `"stale"` as for the epoch.

**Errors:** *Expected director, field id, epoch, serial and recipient*; a malformed peer
(*Invalid connection handle* or *Invalid field item peer*); *Invalid recipient mode*; the id and integer errors above.

### `sf.field_tag(peer, id, epoch, serial, on)`

**Side:** server · **Capability:** `inventory.field` · **Counts as a host call:** yes ·
**Originating-peer rule:** yes, for both `true` and `false`.

Puts a serial on a player (`on = true`): the player under the director's crosshair, within 256
units, who uses your plugin. The serial is then **worn**: never drawn, never told to the wearer,
and it goes home when they die, leave, change character or turn your plugin off. `on = false`
sends a worn serial home.

The director must be logged in, in director mode and allowed to use the scene tools.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` not this director's own message, no permission, or the serial is not
recoverable or is unplaced; `"none"` no class or serial, nobody suitable under the crosshair (the
director themselves does not count), or (`false`) the serial is not worn; `"taken"` the serial is
carried; `"busy"`, `"stale"` as for the epoch.

**Errors:** *Expected peer, field id, epoch, serial and true or false*; a malformed peer
(*Invalid connection handle* or *Invalid field item peer*); the id and integer errors above.

### `sf.field_tagged(id, epoch, serial)`

**Side:** server · **Capability:** `inventory.field` · **Counts as a host call:** yes

Who is wearing a serial.

**Returns:** the wearer's actor handle (the kind of handle `actor.info` calls take, see
[Actor handles](actors-abilities.md#actor-handles)), or `nil` when
nobody wears it or the class, serial or epoch is not current.

**Errors:** *Expected field id, epoch and serial*; the id and integer errors above.

### `sf.field_reveal(peer, id, on)`

**Side:** server · **Capability:** `inventory.field` · **Counts as a host call:** yes ·
**Originating-peer rule:** for `on = true` only.

Shows a director every serial of a class that has a model, whatever its look (`true`), or stops
(`false`). A reveal lasts while the director keeps director mode and scene permission, and is
hidden while they are in an instance.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` (`true` only) not this director's own message, not logged in, not in
director mode or no scene permission; `"none"` not one of your classes, or the peer has no live
session; `"unavailable"` the class has no model.

**Errors:** *Expected peer, field id and true or false*; *Invalid inventory item id*; a malformed
peer.

### `sf.field_receive(peer, id, epoch, serial)`

**Side:** server · **Capability:** `inventory.field` · **Counts as a host call:** yes ·
**Only inside `field_give`** for that same peer and class.

Puts an unplaced (`"none"`) serial of the current layout into the player's inventory, answering a
Give. A usual `field_give` handler adds a new `"none"` row to the layout with `sf.field_layout`
(its one layout of the event) and then calls this.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` called outside `field_give` for this peer and class, or the player cannot
carry an item now; `"none"` no class or serial, or the peer has no session; `"taken"` the serial is
not an unplaced one at home, or the player already carries one of this class; `"login"`,
`"busy"`, `"stale"` as above.

**Errors:** *Expected peer, field id, epoch and serial*; a malformed peer (*Invalid connection
handle* or *Invalid field item peer*); the id and integer errors above.

### `sf.field_spot(id, epoch, serial)`

**Side:** server · **Capability:** `inventory.field` · **Counts as a host call:** yes

Where a **planted** serial went, in the form a layout row takes, so you can make that its new home
(Tracker does this for a transmitter given out and then planted).

**Returns:** `kind, key, x, y, z, map, pitch, yaw, roll`. `kind` is `"fixed"` (key `0`, world
coordinates and angles) or `"npc"`, `"vehicle"` or `"prop"` (the parent's scene key and offsets
and angles in its frame). Angles are whole degrees from -180 to 180. `nil` when the serial is not
planted (at home, carried, worn), when what it was planted on has gone, or the epoch is not
current.

**Errors:** *Expected field id, epoch and serial*; the id and integer errors above.

### Event `field_give(peer, id)`

**Side:** server · **Needs:** a field class defined with `give = true`.

A director gave the class to `peer` with `/sfgive` or the Give menu. Answer by handing over an
unplaced serial with `sf.field_receive` inside this event. What the giver is told depends on
your answer:

| Your plugin | The giver sees |
|---|---|
| hands over a serial | the gift succeeds |
| fails in the handler (the plugin stops), or is not running | *The plugin did not answer the Give of the ...* |
| was refused `"busy"` or `"stale"` by `sf.field_receive` | *The scene changed during the Give.* |
| was refused `"taken"` | *... already carries one.* |
| was refused `"denied"` or `"login"` | *... cannot take one in a vehicle, a duel or an instance.* |
| hands over nothing, or has no `field_give` handler | *No ... is free to give.* |

Before raising the event the game refuses on its own a recipient without your plugin turned on,
without a live character of their own, already carrying one, or in a vehicle, a duel or an
instance.

## Field labels (`ui.hud`, client)

`ui.hud` (client) also lets the client half of a field-item plugin write short labels over its
own field models. **Tracker** labels its transmitters for a director with the reveal on.

### `sf.field_labels(labels)`

**Side:** client · **Capability:** `ui.hud`, and the package's server half must declare
`inventory.field` · **Counts as a host call:** yes

Replaces this plugin's set of labels. Each label is drawn above the model of the serial it names,
wherever this player can see that model: accent text, full strength up to 256 units away and
fading out by 1536 units, hidden while the HUD is hidden. `{}` clears them.

| Argument | Type | Rules |
|---|---|---|
| `labels` | table | `{[serial] = text, ...}`: at most 16 entries; serial an integer 1 to 4294967295; text 1 to 40 printable ASCII characters. |

**Returns:** `true`, or `false` when the package's server half does not declare `inventory.field`.

**Errors:** *Expected a table of field labels*; *Invalid field label*; *Too many field labels*.

## Built-in items (`progress.award`)

`progress.award` (server) gives the game's own weapons and items, the ones `/sfgive` knows, on
the authority of the player asking. No official plugin uses it yet. (It cannot give a plugin's
inventory items.)

### `sf.items()`

**Side:** server · **Capability:** `progress.award` · **Counts as a host call:** yes

**Returns:** a list of the item words `/sfgive` accepts, up to 64, each 1 to 24 characters of
`a-z`, `0-9` and `_`; `{}` when there are none. In 0.9: `saber`, `pistol`, `blaster`, `sniper`,
`disruptor`, `bowcaster`, `repeater`, `demp2`, `flechette`, `rocket`, `thermal`, `tripmine`,
`detpack`, `concussion`, `stunbaton`, `bacta`, `medpac`, `bactabig`, `shield`, `seeker`, `sentry`,
`jetpack`, `cloak`, `binoculars`, `eweb`, `flamethrower`, `grapple`. Ask rather than hard-code:
the list can change.

### `sf.item_give(peer, target, item)`

**Side:** server · **Capability:** `progress.award` · **Counts as a host call:** yes, and at most
2 gifts a second per plugin (a refusal, not an error) · **Originating-peer rule:** yes, `peer` is
the giver.

Gives `target` one built-in item exactly as `/sfgive` would: it lasts until they next die, they
are told *You were given the ...* (unless they gave it to themselves), and the gift is logged
under the giver's name. The giver must be allowed to use `/sfgive` right now.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The giver: the player whose `message` you are handling. |
| `target` | string | A peer handle of a player using your plugin; may be the giver. |
| `item` | string | 1 to 24 characters of `a-z`, `0-9`, `_`: one of `sf.items()`. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` not the giver's own message, the giver may not use `/sfgive` now, or the
game refused the gift (intermission, the target is not alive and in the game, on an E-Web, or
already carries all the long weapons they can); `"none"` the target has no session with your
plugin, or the item is not one `/sfgive` knows; `"rate"` more than 2 gifts in the last second;
`"refused"` the giver has no live session with your plugin, or the giver or target is no longer
connected.

**Errors:** a malformed `peer` or `target`; *Invalid item*.

## Animations and poses: the shared rules

Four capabilities animate bodies. They share one vocabulary: an actor is held at a **moment**
(one of its own animations and a frame inside it), and a **pose** adds bone offsets on top.

| Capability | Side | Acts on |
|---|---|---|
| `anim.self` | server | The peer's **own** character: play an emote, hold a pose or a pose sequence, seen by everyone. Only when that player asks. |
| `anim.world` | server | The NPC or vehicle a director aims at or rides: hold it on one frame, or pose an NPC. World state. |
| `anim.preview` | client | A copy of the local player's character shown in your plugin's window, to this player only. |
| `anim.studio` | client | The camera orbits the local player, your preview is shown on their own body (to them only), with handles to drag. |

A plugin never animates another player's character.

**Names.** Animations are named by the game's animation table, such as `BOTH_STAND1`, matched
without regard to case. A **playable name** (`sf.anim_play`, `sf.anim_frames`, `sf.anim_hold` by
name) is 1 to 48 characters: a letter, then letters, digits and `_`. It may be a built-in emote
such as `bow`, an animation name such as `BOTH_STAND1`, or an emote a package supplies (below).
A frame number is never a name: frames are always a separate argument, counted from 0 at the
start of the animation.

**The pose context.** Before posing a character you read its **context**
(`sf.pose_context`, `sf.anim_context`), a table:

| Field | Type | |
|---|---|---|
| `rig` | string | 64 lower-case hex characters: the fingerprint of the skeleton and its animations. |
| `generation` | string | 1 to 32 characters of `a-z`, `0-9`, `_`. Changes whenever the character changes (respawn, new model, death, team...). A pose is accepted only with the current generation. |
| `anims` | integer | One more than the highest animation number this character can be held on. |
| `bones` | table | The list of 1 to 32 adjustable bone names. A pose names a bone by its **index** in this list, from 1. |

**Pose definitions (CP2).** A pose is one line of text, at most 1800 bytes:

```
CP2|<rig>|<legs anim>|<legs frame>|<torso anim>|<torso frame>|<rows>
```

- `<rig>`: the context's `rig`, exactly.
- `<legs anim>`, `<torso anim>`: animation **numbers**, 0 to 2047, as `sf.pose_anims` gives
  them. The legs moment holds the whole body; the torso moment holds the upper body from the
  lower spine up. For a whole-body moment give the same number and frame twice.
- `<legs frame>`, `<torso frame>`: 0 to 65534, counted from the start of that animation, and below
  its frame count in the context (`sf.pose_frames`).
- `<rows>`: empty, or up to 32 rows joined by `;` (no `;` at the end). A row is
  `bone,pitch,yaw,roll,x,y,z`: `bone` the 1-based index into `bones`, strictly increasing from row
  to row; `pitch`, `yaw`, `roll` in tenths of a degree, -1800 to 1800, turning the bone in its own
  frame (children follow); `x`, `y`, `z` in tenths of a model unit, -160 to 160, moving the bone
  in the model's own axes (x the body's left, y its back, z up).
- Numbers are plain decimals: a `-` only on negatives, no `+`, no `-0`, no leading zeros.
- A bone without a row stays as the held moment has it.

```lua
-- the peer stands still on the first frame of BOTH_STAND1, head turned 30 degrees
local ctx = sf.pose_context(peer)
local found = ctx and sf.pose_anims(peer, {"BOTH_STAND1"})
local stand = found and found[1]
local head = nil
for i, name in ipairs(ctx and ctx.bones or {}) do if name == "cranium" then head = i end end
if stand and head then
    local pose = table.concat({"CP2", ctx.rig, stand.anim, 0, stand.anim, 0, head .. ",0,300,0,0,0,0"}, "|")
    sf.pose_apply(peer, ctx.generation, pose)
end
```

(Bone names come from the context; check them rather than assume them.)

**Pose sequences.** `sf.pose_apply_seq` and `sf.pose_preview_seq` take a sequence: `keys`, a list
of 2 to 8 poses that all share the first key's rig and its four moment numbers (a sequence moves
the bones over one held moment; it cannot change the moment); `ms`, a list of exactly as many
whole numbers, each 100 to 10000, where `ms[i]` is the time from key `i` to key `i + 1` and the last
one is from the last key back to the first, used only when looping; and `loop`, a boolean. Each
bone value moves in a straight line between keys. Not looping, the sequence stops on its last key.
Every client plays it on its own clock, so two players may see it at different points.

## Pose reads (`anim.preview` on the client, `anim.self` on the server)

These three reads work on both halves: on the client with `anim.preview`, for the local player;
on the server with `anim.self`, for a peer's own character, which you name as the first
argument. No official plugin uses them.

### `sf.pose_context([peer])`

**Side:** both · **Capability:** `anim.preview` on the client, `anim.self` on the server
· **Counts as a host call:** yes

The context of the local player (client, no argument) or of the peer's own character (server,
`peer` required). In a client plugin with only `anim.studio`, this call still needs
`anim.preview`.

**Returns:** the context table described above, or `nil` when the character cannot be posed now
(dead, spectating, following someone, no supported skeleton) or, on the server, the peer has no
live session with your plugin.

**Errors:** a malformed `peer` (server).

### `sf.pose_anims([peer,] names)`

**Side:** both · **Capability:** `anim.preview` on the client, `anim.self` on the server
· **Counts as a host call:** yes, however many names

Looks animation names up in the current context, to build a pose's moments.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | Server only. |
| `names` | table | A list of 1 to 64 names, each 1 to 48 characters of `A-Z`, `a-z`, `0-9`, `_`. |

**Returns:** `nil` without a context; otherwise a list as long as `names`, each entry either
`{anim = <integer>, frames = <integer>}` (the number to put in a pose, and how many frames this
character has of it) or `false` (no such animation, or this character cannot be held on it).
Emotes a package supplies are not pose moments.

**Errors:** *Invalid animation name list* (empty or more than 64); *Invalid animation name*; a
malformed `peer` (server).

### `sf.pose_frames([peer,] anim)`

**Side:** both · **Capability:** `anim.preview` on the client, `anim.self` on the server
· **Counts as a host call:** yes

**Returns:** the number of frames this character has of animation number `anim` (0 to 2047), or
`nil` when it has none or there is no context.

**Errors:** *Invalid animation number* (not a whole number from 0 to 2047); a malformed `peer`
(server).

### Event `context_changed()`

**Side:** client · **Needs:** `anim.preview`.

The local player's pose context changed (new generation or rig). Read `sf.pose_context()` again:
poses built for the old one are refused.

## Your own character (`anim.self`)

`anim.self` (server) plays emotes and holds poses on a player's **own** character, seen by every
player. **Instruments** plays each instrument's emote with `sf.anim_play`, stands the player still
with `sf.anim_freeze` and listens for `anim_end`
([`plugins/instruments`](../../../plugins/instruments/)). No official plugin uses its pose calls.

Starting something needs that player's own `message` (the originating-peer rule); stopping
what your plugin started works from any event. When your plugin stops, or a player's session with
it ends, everything it started on that player is stopped.

### `sf.anim_play(peer, name)`

**Side:** server · **Capability:** `anim.self` · **Counts as a host call:** yes, and at most 2
starts a second per player (a refusal) · **Originating-peer rule:** yes.

Starts an emote or animation on the peer's own character, through the same rules as the `/emote`
command. It replaces whatever emote was playing.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer handle. |
| `name` | string | A playable name (see *Names*). |

**Returns:** `true` when it started, otherwise `false`. It is refused when: it is not this
player's own message; the peer has no live session; the name is not one this character can play
(or is one the server keeps back, as `/emote` does); the player is dead, spectating, following
someone, downed, in the air (unless riding), controlling an NPC, or held by restraints that do
not allow it; any plugin holds a pose on them; it is intermission; or 2 have started in the last
second.

**Errors:** *Invalid animation name*; a malformed `peer`.

```lua
message = function(peer, text)
    if text == "bow" and not sf.anim_play(peer, "bow") then sf.send_to(peer, "Cannot bow now.") end
end,
```

### `sf.anim_stop(peer)`

**Side:** server · **Capability:** `anim.self` · **Counts as a host call:** yes

Ends the emote your plugin started on that player, if it is still the one running (its own
closing animation plays, if it has one). Another plugin's emote, or one the player chose, is left
alone.

**Returns:** `true` when nothing of your plugin's is playing on them afterwards (also when
nothing was); `false` when the emote cannot be ended now (a restraint holds the player in it) or
the peer has no live session.

**Errors:** a malformed `peer`.

### `sf.anim_freeze(peer, on)`

**Side:** server · **Capability:** `anim.self` · **Counts as a host call:** yes, and at most 4
changes a second per player (a refusal)

`true` holds the player's body still on the frame your plugin's emote is showing, on every
client; `false` lets it play again. Only the look changes: the emote keeps running. The hold ends
by itself when the emote ends, on any new `sf.anim_play`, on `sf.anim_stop`, and when a pose
replaces the emote.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer handle. |
| `on` | boolean | |

**Returns:** `true` when done, or when it was already in that state (free); `false` when the
emote running on the player is not one your plugin started, more than 4 changes were made in
the last second, or the peer has no live session.

**Errors:** a non-boolean `on`; a malformed `peer`.

### `sf.pose_apply(peer, generation, pose)`

**Side:** server · **Capability:** `anim.self` · **Counts as a host call:** yes, and at most 2
poses a second per player (a refusal) · **Originating-peer rule:** yes.

Holds the peer's own character in a pose, seen by every player. Every player sees at least the
legs moment held; the bone offsets are drawn on top.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer handle. |
| `generation` | string | The `generation` of the context the pose was built for. |
| `pose` | string | A CP2 pose definition. |

**Returns:** `true`, or `false`. Refused when: it is not this player's own message; there is no
context, or the generation is not the current one; the pose does not fit the context (another
rig, an animation or frame the character does not have, a bone past the list); another plugin
already holds a pose on the player; the player cannot be posed now (dead, spectating, in the air,
in a vehicle, downed, restrained, controlling an NPC, gripped, in a duel or saber lock, knocked
back); it is intermission; the moment is one the game cannot hold; or 2 poses were applied in the
last second.

The pose ends when the player moves, attacks, is hurt, dies, respawns, changes model or team, or
something else takes over their body; your plugin then hears `actor_reset`.

**Errors:** *Invalid pose definition* (more than 1800 bytes, or not valid CP2; a `pose` that is
not a string stops the plugin with Lua's own *bad argument* error); *Invalid connection handle*
for a malformed `peer` **or** `generation`.

### `sf.pose_apply_seq(peer, generation, keys, ms, loop)`

**Side:** server · **Capability:** `anim.self` · **Counts as a host call:** yes, and at most one
sequence every 2 seconds per player (a refusal) · **Originating-peer rule:** yes.

As `sf.pose_apply`, with a pose sequence (see *Pose sequences*). It replaces any pose of your
plugin's on the player and ends the same way.

**Returns:** `true`, or `false` for the reasons `sf.pose_apply` gives, or when a sequence was
applied to this player less than 2 seconds ago.

**Errors:** *Invalid pose sequence* (`keys` or `ms` not a list, `loop` not a boolean, fewer than
2 or more than 8 keys, `ms` not as long as `keys`, a time outside 100 to 10000, keys that do not
share the first key's rig and moments); *Invalid pose definition* (a key that is not valid CP2);
a malformed `peer` or `generation`.

### `sf.pose_clear(peer)`

**Side:** server · **Capability:** `anim.self` · **Counts as a host call:** yes · any event.

Ends your plugin's pose or sequence on the player. Another plugin's pose is left alone. No
`actor_reset` follows.

**Returns:** `true` (also when there was none); `false` when the peer has no live session.

**Errors:** a malformed `peer`.

### Event `anim_end(peer)`

**Side:** server · **Needs:** `anim.self`.

The emote your plugin started on `peer` with `sf.anim_play` stopped for a reason of the
player's or the game's: they jumped, crouched, pressed Exit Emote or played another emote,
another plugin's emote or a pose replaced it, they died, or an emote that plays once finished.
Raised once, to your plugin only. Not raised for your own `sf.anim_stop`, for your own
`sf.anim_play` replacing it, or when the player disconnects. It may arrive after you have already
started something new; it is dropped if your plugin has an emote running on them again.

### Event `actor_reset(peer, reason)`

**Side:** server · **Needs:** a pose your plugin applied.

The game ended your plugin's pose or sequence on `peer`. `reason` is one of `moved`, `attack`,
`damage`, `death`, `respawn`, `team`, `possession`, `model`, `emote` (another emote or animation
took over the body), `state` (knocked down, restrained, gripped, a duel...) or `actor`. Build a new
pose from a fresh context before applying again.

## Emotes your package supplies

A plugin with a server half and `anim.self` may ship its own humanoid animations, which become
emotes for every player who has the plugin turned on: `sf.anim_play(peer, "<name>")` plays them,
and the game's emote picker lists them. **Instruments** supplies its playing emotes this way.

**Files.** Both or neither, or the package is refused (*Ship clips.cfg and the package's clips.gla
... together*):

| File | |
|---|---|
| `clips.cfg` | At the archive root. Plain text, at most 16 KiB. |
| `models/plugins/<your id>/clips.gla` | The animation library: a Ghoul2 animation file (version 6) with the standard humanoid skeleton, at most 65535 frames, within the 2 MiB entry limit. Frame 0 is the first frame of this file. |

A package with clips but no server half, or whose server half lacks `anim.self`, is refused with
*Plugin clips require server anim.self*.

**`clips.cfg`.** One clip per non-empty line, words separated by spaces:

```text
slot name RAW_NAME first count loop fps [alias ...] [@hands model scale roll]
```

| Field | Rules |
|---|---|
| `slot` | 0 to 63. Unique in the file (*Duplicate plugin animation slot in clips.cfg*), and the server's 64 slots are shared by every running plugin, so no two plugins on a server may use the same slot. Keep a released clip's slot. |
| `name` | The emote name players and `sf.anim_play` use: a lower-case letter, then `a-z`, `0-9`, `_`, at most 48 characters. |
| `RAW_NAME` | The animation name: `BOTH_` followed by `A-Z`, `0-9`, `_`, at most 48 characters. |
| `first` | The clip's first frame in your library, from 0. |
| `count` | How many frames, at least 1; `first + count` may not pass the end of the library. |
| `loop` | Equal to `count` to repeat the clip, or `-1` to hold its last frame. |
| `fps` | Frames a second, 1 to 100. |
| `alias` | Up to 4 more names, each following the `name` rule. |
| `@hands model scale roll` | Optional, last on the line: an `.md3` drawn in each hand while the clip plays. `model` starts with `models/`, uses `a-z`, `0-9`, `_`, `-`, `/`, `.`, at least 12 characters, no `..`, `//` or `/.`; under `models/plugins/` only your own folder. `scale` 1 to 200 (percent), `roll` 0 to 359 (degrees). |

Any malformed line, or a file with no clip line, refuses the package (*Invalid animation
declaration in clips.cfg*). Names may
not clash with the game's animation names, its built-in emotes, the words `none`, `default`,
`stop`, `exit`, `list` and `status`, or another running plugin's names; a clash or a taken slot
stops your server half from starting, with *Invalid clip declaration or emote name / slot already
in use*.

```text
0 strumhigh BOTH_STRUMHIGH 0 60 60 25 strum
1 bowdeep BOTH_BOWDEEP 60 40 -1 20
```

A player's game registers your clips only while your plugin is turned on and connected to its
server half; if it cannot, the player sees a notice that your plugin could not register its
packaged animations.

## World actors (`anim.world`)

`anim.world` (server) lets a director hold the NPC or vehicle they aim at, or ride, on one frame
of one of its animations, and pose an NPC. No official plugin uses it.

Only a player the server lets use `/npc` can direct world actors; for anyone else every call
answers `nil` or `false`. Reads work from any event; changes need that director's own `message`
(the originating-peer rule). Changes (hold, release, pose) have an allowance of 8 at once, then
one more every 250 ms, per director, counted separately for vehicles and for NPCs. An NPC change
uses it up only when it succeeds; a vehicle hold the game then refuses still uses one. What a
director sets is **world state**: it belongs to no plugin and stays after your plugin stops. A
scene save keeps a held frame (for an NPC, as its emote); it does not keep a pose's bone offsets,
and after a scene load `sf.anim_aim` may report a restored NPC as not held.

Actor `id`s are handles the game gives in `sf.anim_aim`; an id stops working when its actor is
removed, so a stale id is refused rather than reaching another actor.

### `sf.anim_aim(peer)`

**Side:** server · **Capability:** `anim.world` · **Counts as a host call:** yes

The actor the director is riding, or else the nearest vehicle or NPC under their crosshair,
within 8192 units, in their own room, not behind walls. Dead NPCs, NPCs a player controls and
players are never targets.

**Returns:** `nil`, or a table:

| Field | Type | |
|---|---|---|
| `id` | string | The actor's handle, for the other calls. |
| `kind` | string | `"vehicle"` or `"npc"`. Treat any other value as a kind you do not know. |
| `name` | string | A display name, `#` with the NPC's number and its type, 1 to 60 characters, safe to put in a scene. |
| `anims` | table | A vehicle's own animations, up to 48 entries `{label = <string>, frames = <integer>}` (label 1 to 32 characters, such as `wings open`; frames 1 to 4096). Always empty for an NPC: hold an NPC by name. |
| `anim` | integer | The held animation's position in `anims`, or `0` (not held, or not listed). |
| `frame` | integer | The held frame, from 0. `0` when not held. |
| `mode` | string | `"hold"`, `"board"`, or `""` when not held. |
| `clip` | string | The held animation's name (a playable name you can pass back to `sf.anim_frames` or `sf.anim_hold`), or `""` when not held. |

**Errors:** a malformed `peer`.

### `sf.anim_frames(peer, id, name)`

**Side:** server · **Capability:** `anim.world` · **Counts as a host call:** yes

**Returns:** how many frames of animation `name` that actor can be held on, 1 to 4096, or `nil`
(no such animation for it, a stale id, or the peer may not direct).

**Errors:** *Invalid animation name*; a malformed `peer` or `id`.

### `sf.anim_hold(peer, id, anim, frame [, mode])`

**Side:** server · **Capability:** `anim.world` · **Counts as a host call:** yes, and the shared
allowance of changes · **Originating-peer rule:** yes.

Holds the actor on one frame.

| Argument | Type | Rules |
|---|---|---|
| `peer`, `id` | string | The director and the actor. |
| `anim` | integer or string | A vehicle: a position in its `anims` list (1 to 48) or a name. An NPC: a name only. |
| `frame` | integer | 0 to 4095, and below that animation's frame count. |
| `mode` | string | Optional. `"hold"` (default): until released or the actor is removed. `"board"`: a vehicle only, until someone boards it. |

An NPC's hold is the NPC's own emote holding that frame: it pauses the NPC's behaviour as
`/npc emote` does, ends when anything else sets the NPC's emote, and ends a pose on that NPC. If
the NPC is in an emote with a closing animation (sitting, say), the frame follows once it has
stood up.

**Returns:** `true`, or `false`: not this director's own message, the peer may not direct, a
stale id, a name or position the actor does not have, a frame out of range, `"board"` on an NPC or
on a vehicle someone is already piloting, a position number for an NPC, or past the allowance.

**Errors:** *Invalid animation* (neither a number nor a string); *Integer out of bounds* (a
position outside 1 to 48 or a frame outside 0 to 4095); *Invalid animation name*; *Hold mode must
be hold or board*; a malformed `peer` or `id`.

### `sf.anim_release(peer, id)`

**Side:** server · **Capability:** `anim.world` · **Counts as a host call:** yes, and the shared
allowance of changes · **Originating-peer rule:** yes.

Lets the actor go, ending a pose on it too. A released vehicle goes back to its own animation; a
released NPC goes back to what it was doing.

**Returns:** `true` (also when it was not held), or `false` (not this director's own message, the
peer may not direct, a stale id, past the allowance).

**Errors:** a malformed `peer` or `id`.

### `sf.anim_context(peer, id)`

**Side:** server · **Capability:** `anim.world` · **Counts as a host call:** yes

The pose context of an NPC, with the same fields as `sf.pose_context`. Its `generation` stays
valid while the NPC is the same live, uncontrolled NPC with the same model; the game keeps
contexts for up to 32 NPCs at once, and an unposed NPC's context may lapse, so read it again
before posing.

**Returns:** the context table, or `nil` (a vehicle, an NPC that cannot be posed, a stale id, or
the peer may not direct).

**Errors:** a malformed `peer` or `id`.

### `sf.anim_pose(peer, id, generation, pose)`

**Side:** server · **Capability:** `anim.world` · **Counts as a host call:** yes, and the shared
allowance of changes, plus at most 2 poses a second per NPC · **Originating-peer rule:** yes.

Poses an NPC with a CP2 pose built from its context: the NPC is held on the legs moment and the
bone offsets are drawn on top, for every player. At most 32 NPCs can be posed at once on a
server. The pose ends when the NPC is released, removed, dies or is controlled, or its emote
changes. A scene save keeps the held frame, not the bone offsets.

**Returns:** `true`, or `false`: not this director's own message, the peer may not direct, a
stale id or generation, a pose that does not fit the context, a legs animation number of `0`, an
NPC riding a vehicle or downed, 32 NPCs already posed, or past an allowance.

**Errors:** *Invalid pose definition*; *Invalid connection handle* for a malformed `peer`, `id` or
`generation`.

## The pose preview (`anim.preview`)

`anim.preview` (client) shows a copy of the local player's character in a pose, to this player
only, beside the text of your plugin's `sf.panel` or `sf.menu` window
([Menus, panels and notices](ui.md#menus-panels-and-notices)), captioned "PREVIEW - drag to
turn". While your pose studio is open the preview is shown on the player's own body instead. One
plugin's preview shows at a time. No official plugin uses it.

### `sf.pose_preview([generation, pose])`

**Side:** client · **Capability:** `anim.preview` · **Counts as a host call:** yes

`sf.pose_preview(generation, pose)` shows a pose (or replaces a sequence); `sf.pose_preview()`
clears your plugin's preview.

| Argument | Type | Rules |
|---|---|---|
| `generation` | string | From the local context. |
| `pose` | string | A CP2 pose definition. |

**Returns:** clearing, `true`. Showing, `true` or `false`: no context, an old generation, a pose
that does not fit the context, another plugin's preview showing, or the local player cannot be
posed now.

**Errors:** *Invalid pose definition*; *Invalid connection handle* for a malformed `generation`.

### `sf.pose_preview_seq(generation, keys, ms, loop)`

**Side:** client · **Capability:** `anim.preview` · **Counts as a host call:** yes

Plays a pose sequence on the preview, on this player's clock. `sf.pose_preview()` clears it.

**Returns:** `true` or `false`, for the reasons `sf.pose_preview` gives, and while the player is
dragging a handle in your studio.

**Errors:** as for `sf.pose_apply_seq`.

## The pose studio (`anim.studio`)

`anim.studio` (client) turns the camera to orbit the local player and shows your plugin's preview
on their own body, to them only, with handles to drag. It also reads the moment the body is in,
and draws posed pictures of the character over your plugin's scene window. No official plugin uses
it. A studio plugin also needs `anim.preview`, to read the context and show the pose being
edited.

### `sf.pose_current()`

**Side:** client · **Capability:** `anim.studio` · **Counts as a host call:** yes

**Returns:** the moment the local player's body is in right now, as
`{legs_anim = , legs_frame = , torso_anim = , torso_frame = }` (integers, frames counted from 0),
ready to start a pose from; or `nil` when it is unknown or not a moment the current context can
hold.

### `sf.pose_studio([level, bone [, hint]])`

**Side:** client · **Capability:** `anim.studio` · **Counts as a host call:** yes

`sf.pose_studio(level, bone [, hint])` opens or refreshes the studio; `sf.pose_studio()` closes
it. It **opens** only from an event that comes straight from the player (`open`, `action`,
`command`, `chat_click`, `use`), like a window; from other events it only refreshes a studio that
is already open. Dragging edits your preview, so show one with `sf.pose_preview` first: without a
preview, a press on a handle is only a `pick`. A new generation keeps the studio open (send your
preview again on `context_changed`); a new rig closes it.

| Argument | Type | Rules |
|---|---|---|
| `level` | string | `"easy"`: hands and feet reach, the head aims, the hips move with the feet kept still. `"joints"`: a handle per joint turns that bone. `"gimbal"`: rings turn the selected bone about each axis, an arrow moves it. |
| `bone` | integer | The selected bone, 1 to the number of bones in the context, or 0 for none. |
| `hint` | string | Optional. Up to 96 printable characters, no `^`, shown on the studio's bottom row. |

**Returns:** opening or refreshing, `true` while the studio is up, otherwise `false` (no context,
`bone` past the list, another plugin's studio or window holds the screen, the player is dead or
spectating). Closing, `true` if your studio was open.

**Errors:** *Invalid studio level* (not a string; a word other than the three stops the plugin
with Lua's own *bad argument* error); *Invalid studio bone*; *Invalid studio hint*.

### `sf.pose_pictures([list])`

**Side:** client · **Capability:** `anim.studio` · **Counts as a host call:** yes, however many
pictures

Replaces your list of pose pictures: each is the local character drawn in a pose inside a
rectangle of your plugin's scene window (`ui.scene`, [Custom windows](../windows.md)), shown only
while that window is. All or
nothing: if any picture is refused, the list is unchanged. `sf.pose_pictures()` or `{}` clears it.

| Field of each picture | Type | Rules |
|---|---|---|
| `x`, `y` | integer | 0 to 6400, in the scene's own units, from the window's top-left. |
| `w`, `h` | integer | 1 to 6400, and `x + w`, `y + h` at most 6400. The game then refuses (returns `false`) a picture narrower or shorter than 80, or reaching past 6000 across or 4400 down. |
| `pose` | string | A CP2 pose definition. |

Up to 12 pictures.

**Returns:** `true`, or `false`: no context, a pose that does not fit it, a rectangle smaller than
80 or outside 6000 by 4400, another plugin's pictures showing, or your plugin has no scene window
open and the event did not come from the player.

**Errors:** *Too many pose pictures*; *Invalid pose picture* (an entry that is not a table);
*Invalid pose picture rectangle*; *Invalid pose definition*.

### Event `studio(kind, detail)`

**Side:** client · **Needs:** `anim.studio`; raised only to the plugin that opened the studio.

| `kind` | `detail` | When |
|---|---|---|
| `"pick"` | the bone index, `"1"` to `"32"` | The player clicked a joint's handle. |
| `"pose"` | a CP2 pose definition | A drag ended; this is the pose the body now shows. |
| `"closed"` | `""` | The game closed the studio (Esc, the context changed, the player died or spectated). |

## Limits at a glance

| What | Limit |
|---|---|
| Item and field-class definitions | 8 per plugin, 32 per server; only while the script first runs |
| Item id / name | 1-24 of `a-z0-9_` / 1-32 printable characters |
| Field layout | 16 rows, 16 serials across a plugin's classes per scene, one layout per event |
| Field near radius | 32-2048 units, default 256 |
| Field coordinates | fixed ±131072; attached ±4096; angles ±360; scale 25-400 % |
| Field models drawn | 64 per server |
| Pick-up and plant reach | 80 units; director's aim for issue and tag 256 units |
| Field labels | 16, each 1-40 characters |
| `item_change` | at most one per player and item every 100 ms |
| `sf.item_give` | 2 a second per plugin |
| `sf.items()` | up to 64 words |
| Playable names | 1-48 characters, a letter first; `sf.pose_anims` up to 64 names |
| `sf.anim_play` | 2 starts a second per player |
| `sf.anim_freeze` | 4 changes a second per player |
| `sf.pose_apply` | 2 a second per player; sequences one per 2 seconds |
| Pose definition | 1800 bytes, 32 bone rows, rotations ±1800 tenths of a degree, moves ±160 tenths of a unit |
| Pose sequence | 2-8 keys, 100-10000 ms each |
| `anim.world` changes | 8 at once, then one per 250 ms, per director (vehicles and NPCs counted apart); 2 poses a second per NPC |
| World actors | aim 8192 units; 48 listed animations; 4096 frames; 32 NPC contexts and 32 NPC poses per server |
| Pose pictures | 12; at least 80 by 80, inside 6000 by 4400 |
| Package clips | `clips.cfg` 16 KiB; 64 slots per server; 4 aliases; 1-100 fps |

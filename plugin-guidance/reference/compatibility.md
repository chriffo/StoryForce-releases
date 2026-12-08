# Versions and feature checks

What a package says about the StoryForce it needs, how a running plugin finds out what the game
in front of it can do, and how to keep working, or stop clearly, when it cannot.

- [The plugin API version](#the-plugin-api-version)
- [StoryForce 0.9 is the baseline](#storyforce-09-is-the-baseline)
- [What 0.9.1 added](#what-091-added)
- [A call the game does not have](#a-call-the-game-does-not-have)
- [Feature checks](#feature-checks)
- [Degrading gracefully](#degrading-gracefully)
- [Client and server on different builds](#client-and-server-on-different-builds)

## The plugin API version

StoryForce 0.9 and 0.9.1 provide **plugin API 2**. A package states it in its manifest, with the package
format and the message protocol beside it:

```
format=2
api=2
protocol=1
```

All three must be exactly these values, or the game refuses the package with *Unsupported package
format (this StoryForce reads format=2)*, *Unsupported plugin API (this StoryForce provides
api=2)* or *Unsupported plugin protocol (this StoryForce speaks protocol=1)*. On a server,
`sf_plugin info <id>` prints them as `(api 2, protocol 1)`.

There is no manifest key for a StoryForce version, and no call that returns one. What a package
needs is said by `api=2` and by its two capability lists: a game that does not know a key, a
capability name or a value in the manifest refuses the package before the player is asked
anything ([packages.md](packages.md#when-a-package-is-refused)). A game that knows a capability
but cannot provide it stops that half as it starts, with *Host does not support capability
&lt;name&gt;*. Everything finer than that, a plugin finds out at run time.

`data_version` in the manifest is not a game version: it numbers the layout of your own saved
data ([Saving data](../README.md#saving-data)).

## StoryForce 0.9 is the baseline

This reference describes 0.9 and what 0.9.1 added to it. Every call, event, option and feature
name documented here exists in every 0.9 game, client and server, except those marked **New in
0.9.1**, which are gathered under [What 0.9.1 added](#what-091-added). A plugin that uses only
the rest never needs to check whether a call exists on 0.9.

In 0.9 every `sf` function is present in both halves, whatever the manifest declares. Calling
one the manifest does not allow stops the plugin with *Capability not declared*. A function only
the other half can use stops it the same way, because a half can declare only its own
capabilities.

The checks below are for two cases: what depends on the player's own computer even in 0.9 (the
renderer's passes for view effects, the typing line in the HUD), and what a later StoryForce
adds, so that a plugin written for a later version can still run on 0.9, or say why it cannot.

## What 0.9.1 added

StoryForce 0.9.1 is still plugin API 2. It added four capabilities, the calls and events below,
and new forms of three calls that 0.9 already had. Nothing 0.9 offered was removed or changed.

| Added | Half | Capability | 0.9 |
|---|---|---|---|
| [Game rules](api/world.md#game-rules): `sf.rule_list`, `sf.rule_get`, `sf.rule_set`, `sf.rule_reset` | server | `game.rules` (new) | The package is refused |
| [Stamps](api/world.md#stamps): `sf.stamp_check`, `sf.stamp_drop`, `sf.stamp_place`, `sf.stamp_remove`, `sf.stamps` | server | `world.stamps` (new) | The package is refused |
| [A model on a body](api/actors-abilities.md#actorattach-a-model-on-a-body): `sf.actor_attach`, `sf.actor_detach` | server | `actor.attach` (new) | The package is refused |
| [Shown names](api/core.md#shown-names): `sf.players`, `sf.player_name_set`, `sf.player_name_clear`, the `players` event | client | `players.names` (new) | The package is refused |
| [A Use prompt for every player](api/ui.md#use-points): the `audience` argument of `sf.use_point_set`, the server `use` event | server | `world.use` | Eight arguments stop the plugin: *Expected key, map, three coordinates, verb and an optional radius* |
| [Slash commands from the client half](api/core.md#the-clients-own-verbs-uicommand): `sf.command_define` in a client half | client | `ui.command` | Stops the plugin: *Capability not declared* |
| `"rules"` as the `what` of [`sf.actor_can`](api/actors-abilities.md#sfactor_canactor-what) | server | `actor.roster` | Stops the plugin: *Invalid director tool* |

**A new capability needs 0.9.1 on that side.** A 0.9 game does not know the four new names, so it
refuses a package that declares one, before the player is asked anything: the manager shows
*Invalid API 2 package manifest or role capabilities*. The whole manifest is read by both sides,
so a package with `game.rules` in its server list is refused by a 0.9 client too. A package that
must still load on 0.9 cannot declare them.

**The three new forms can be tested for.** They need no new capability, so the same package loads
on 0.9, and the script asks before using them. Every one of the new functions is absent on 0.9
and present, in both halves, on 0.9.1, so any of them tells the two apart:

```lua
local has_091 = sf.players ~= nil      -- true on 0.9.1 and later, in either half

if has_091 then
    sf.use_point_set("crate", map, x, y, z, "take a crate", 96, "all")
else
    sf.use_point_set("crate", map, x, y, z, "take a crate", 96)
end
```

Each half answers for its own game: the test in the server half says what the server runs.

## A call the game does not have

A function the running game does not have is simply absent: `sf.name` is `nil`. Calling it raises
an ordinary Lua error, such as `attempt to call a nil value (field 'name')`, and like any error it
stops that half of the plugin. The manager shows it as **Stopped** with the error; other plugins
carry on.

Testing for a function costs nothing: it reads a table and is not a call to the game.

```lua
if sf.anim_freeze then sf.anim_freeze(peer, true) end
```

New words inside a call are a different matter. A scene document with a row kind the game does
not know, a view setting it does not know, or an option word a call does not know (in effect,
tag and ability options, for example) stops the plugin. A HUD layout is the exception: parts and
keys the game does not know are skipped and reported, not fatal. Use the feature checks below
before using anything newer than 0.9 inside a call, and treat a reason word you do not
recognise as a plain refusal.

New events need no check: every handler is optional, and a handler for an event the game never
sends is simply never called ([events.md](events.md)).

## Feature checks

Five calls tell a plugin what the game in front of it supports. Each needs its own capability
(without it, the plugin stops with *Capability not declared*) and counts as one of the event's
calls to the game (32 on the client, 64 on the server). Ask once, when you first need the
answer, and keep it; only the answers that depend on the player's renderer (`grade` and `edges`
below) are worth asking again.

| Call | Half | Capability | Asks about |
|---|---|---|---|
| `sf.scene_supports(kind)` | client | `ui.scene` | Rows and styles of a window's scene document |
| `sf.view_supports(name)` | client | `view.effects` | View effect layers and their settings |
| `sf.hud_supports(element [, key [, value]])` | client | `ui.hudlayout` | HUD parts, their keys and values |
| `sf.hud_schema([element])` | client | `ui.hudlayout` | The HUD layout format version and its whole schema |
| `sf.display_supports(kind)` | server | `world.display` | What a world display can show |

Each call has its full entry in [api/ui.md](api/ui.md); the scene rows are in
[windows.md](windows.md), the HUD parts and keys in [hud-layout.md](hud-layout.md), and the
per-event call counts in [limits.md](limits.md).

### Scene documents: `sf.scene_supports(kind)`

`true` when this game's scene documents accept `kind`, `false` for any other string. `kind` must
be a string (a number is read as its digits); anything else stops the plugin. Use it before
`sf.scene` with anything a game might not know: `sf.scene` stops the plugin on a document it
cannot read.

In 0.9 these twenty answer `true`:

| `kind` | In a scene document |
|---|---|
| `panel` | The window's size and anchor (the second line) |
| `title` | The window title |
| `sub` | The subtitle line |
| `status` | The status line, in a tone |
| `mini` | A segment of the minimised bar; any one lets the window minimise |
| `spr` | A sprite from the atlas |
| `txt` | A line of text |
| `para` | A paragraph the game word-wraps in a box |
| `bar` | A progress bar, which can count down by itself |
| `board` | Where the plugin's board canvas (`ui.board`) is drawn |
| `line` | A left-to-right row of segments |
| `seg` | One segment of a row: text, sprite, gap, hairline, button, switch or slider (a switch or slider needs `ui.widgets`) |
| `list` | A scrolling list box (needs `ui.widgets`) |
| `row` | A row of a list (needs `ui.widgets`) |
| `ico` | An icon button |
| `rule` | A hairline |
| `slider` | A free-standing slider (needs `ui.widgets`) |
| `model` | A 3D model preview the player can turn |
| `console` | The console style: `console` as the `panel` line's fifth field |
| `listscale` | The `list` line's optional eleventh field, its row text scale (30 to 100 percent) |

Turn Tracker asks `sf.scene_supports("listscale")` once and keeps the answer.

### View effects: `sf.view_supports(name)`

`name` is a layer, or a layer and one of its settings joined by `.`. `name` must be a real string
(a number stops the plugin with *Invalid view section*). Any other name answers `false`, never an
error, so a plugin can ask about a setting a later game adds.

For a **layer**, the answer is whether this game draws that layer now. For a **setting**, it is
`true` when the game knows the setting and draws its layer.

| Layer | What it is | Answer in 0.9 |
|---|---|---|
| `grade` | A colour grade over the whole view | `true` only while the player's renderer has its grade pass working |
| `edges` | Lines along edges in the view, the rest dimmed | `true` only while the player's renderer has its edge pass working |
| `overlays` | Full-screen layers under the HUD | `true` |
| `beings` | Shells drawn on living beings | `true` |
| `motes` | Sprites rising off those beings | `true` |
| `wave` | A wave from the player's body, with an optional ground ring | `true` |

The settings it knows in 0.9:

| Ask | Settings |
|---|---|
| `grade.<setting>` | `strength`, `exposure`, `saturation`, `contrast`, `shadows`, `highlights`, `warmth`, `tint`, `sharpness`, `keep`, `breathe` |
| `edges.<setting>` | `level`, `r`, `g`, `b`, `world`, `detail`, `keep`, `shimmer`, `pulse` |
| `overlays.<setting>` | `shader`, `r`, `g`, `b`, `a`, `level`, `breathe` |
| `beings.<setting>` | `r`, `g`, `b`, `strength`, `machines`, `move`, `flare`, `pulse`, `wave`, `shells` |
| `beings.shells.<setting>` | `shader`, `level`, `through`, `grow` |
| `motes.<setting>` | `shader`, `every`, `life`, `rise`, `size`, `level`, `range` |
| `wave.<setting>` | `every`, `first`, `speed`, `reach`, `width`, `ring` |
| `wave.ring.<setting>` | `shader`, `r`, `g`, `b`, `level`, `radius`, `time` |

The settings outside the layers (`motion`, `ease_in`, `ease_out`, `stagger`) are not layers, so
asking about them answers `false`. Because `grade` and `edges` depend on the player's renderer,
the answer can change while the game runs; Miraluka Vision asks `sf.view_supports("edges")`
each time it builds its view.

### HUD parts: `sf.hud_supports(element [, key [, value]])`

Answers `true`, `false`, or `"player"` for a key that exists but only the player can change (a
layout cannot set it). It answers `nil, "unavailable"` when the game has no HUD layout service.

| Argument | Rule (anything else stops the plugin) |
|---|---|
| `element` | 1 to 15 characters of `a-z` and `0-9` (*Invalid HUD element*) |
| `key` | Optional. 1 to 24 characters of `a-z`, `0-9` and `_` (*Invalid HUD key*) |
| `value` | Optional, needs `key` (without one, *Invalid HUD key*). 1 to 64 printable ASCII characters, no `^`, `"`, `\`, space or `;` (*Invalid HUD value*) |

With an element alone, the answer is whether the part exists; with a key, whether the part has
that key; with a value, whether the key accepts it as given.

The parts in 0.9: `chat`, `chat2`, `status`, `selector`, `powers`, `crosshair`, `name`,
`telemetry`, `chips`, `radar`, `clock`, `center`, `pickup`, `bubbles`, `console`, `vehicle`,
`use`, `plines`, `plists` and `input`, and the 24 free blocks `block1` to `block24` (`block` asks
about them all: every block has the same keys). `input`, the typing line, answers `false` when
the player's game does not let the HUD draw it. Each part's keys are listed by `sf.hud_schema`.

### HUD layout format: `sf.hud_schema([element])`

With no argument, a table `{ version = 1, elements = { { name =, count = }, ... } }`: one entry
for each of the twenty parts above with `count` 1, and `block` with `count` 24. `version` is the
layout format this game reads and writes, `1` in 0.9; a layout text may begin `v=1;`, and
`sf.hud_layout` refuses one that names a version the game does not read with `false, "version"`.

With an element, `{ version =, element =, keys = { ... } }`, one entry per key:

| Field | Type | |
|---|---|---|
| `name` | string | The key |
| `kind` | string | `int`, `enum`, `flag`, `text`, `colour`, `channels`, `word`, `label`, `hex` or `path` |
| `lo`, `hi` | integer | Its range |
| `words` | table | Its words, a list of strings (may be empty) |
| `player` | boolean | `true` for a key only the player can change |

`nil, "unknown"` for an element that does not exist, `nil, "refused"` or `nil, "unavailable"`
when the game cannot answer. The element argument follows the rule of `sf.hud_supports`.

### World displays: `sf.display_supports(kind)`

`true` for `"board"` (a board document) and `"scene"` (a window, a scene document starting
`SCN1`), `false` for anything else. `kind` must be a string (a number is read as its digits);
anything else stops the plugin. `sf.display_show` answers `false, "invalid"` for a document a
display cannot show, so ask before sending a kind newer than 0.9.

## Degrading gracefully

Decide for each feature whether the plugin cannot work without it or can work without it.

**Cannot work without it: stop at once, with a message the player can act on.** Test for every
function you need at the very top of the script, before anything else runs. Tracker does this in
both halves:

```lua
assert(sf.item_activation and sf.item_game_sound and sf.item_hud and sf.item_instrument and sf.place_model,
    "Update StoryForce to use the Tracker.")
```

`assert` with a message stops the half with that message after the plugin's id and the line of
the call (`tracker:<line>: Update StoryForce to use the Tracker.`), and the manager shows it under
**Stopped**. Keep the message short and plain: the game keeps at most 220 characters of an error
and replaces `"`, `^`, `%`, `;`, `\` and anything outside printable ASCII with `?`.

**Can work without it: check once, keep the answer, and leave the feature out.**

```lua
-- client.lua
local LIST_SCALE = nil          -- asked on first use: a feature check is a call to the game

local function list_line(key, y, rev)
    if LIST_SCALE == nil then LIST_SCALE = sf.scene_supports("listscale") end
    local line = "list|" .. key .. "|40|" .. y .. "|1100|600|150|0|0|" .. rev
    if LIST_SCALE then line = line .. "|80" end   -- smaller row text where the game allows it
    return line
end
```

When the server half is the one missing something, it can keep running and tell each player,
rather than stop and leave their windows waiting:

```lua
-- server.lua
local READY = sf.field_define ~= nil and sf.field_issue ~= nil

return {
    connect = function(peer)
        if not READY then sf.send_to(peer, "update") end
    end,
}
```

```lua
-- client.lua (with ui.menu)
return {
    message = function(payload)
        if payload == "update" then sf.notice("This server needs a newer StoryForce for this plugin.") end
    end,
}
```

## Client and server on different builds

The two halves never compare game versions. When a player's client half connects, the server
accepts it only if the server runs the same package, with the same plugin API and protocol:
because the package is identified by its SHA-256, that means the byte-for-byte same `.pk3`.
Nothing else about the two games is checked.

So a client half and a server half can run on different StoryForce builds, and each runs only on
its own: a feature check in the client half reports the player's game, one in the server half
reports the server's. If one half needs to know what the other can do, it has to send a message.

What the player sees in the manager when the connection does not happen:

| Manager | Because | The detail says |
|---|---|---|
| **Wrong version** | The server has a different copy of the package, or a different plugin API or protocol | *The server has a different version of this plugin package*, *The server uses a different plugin API* or *The server uses a different version of this plugin's protocol* |
| **Not on server** | The server does not run this plugin, has no server half for it, or did not answer (no plugin support) | *The server does not have this plugin*, *This plugin has no server part*, or *This server has no plugin support or did not answer* |
| **Off on server** | The server's operator turned it, or plugins, off | *The plugin is disabled on this server* |
| **Unavailable** | The server half stopped, for example on its own version check, or the server could not take the session just then | *The plugin failed on the server*, *The server has no room for another plugin session* or *Too many plugin requests; try again shortly* |
| **Not allowed** | The server's allow list (`sf_pluginsallow`) leaves it out | *Turned on, but this server does not allow it. It starts on a server that does.* |

A client half that stops on its own version check shows **Stopped** on that player's computer
only; the server half carries on for everyone else. A client-only plugin never talks to the
server half, so the server's build does not matter to it, only the server's allow list.

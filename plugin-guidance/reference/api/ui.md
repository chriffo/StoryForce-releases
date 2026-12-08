# Interface calls: windows, HUD, notices, markers and views

Every call a StoryForce 0.9 plugin uses to show something to a player: its own windows, the HUD,
notices and lists, tags over heads, markers and beacons in the world, screens and its own view.
Each entry gives the arguments, what comes back, every refusal and every error, and the events
the call leads to.

**Contents**

- [Rules every interface call shares](#rules-every-interface-call-shares)
- [Menus, panels and notices](#menus-panels-and-notices) (`ui.menu`, `ui.panel`)
- [Custom windows](#custom-windows) (`ui.scene`, `ui.widgets`)
- [The HUD line](#the-hud-line) (`ui.hud`)
- [The instrument](#the-instrument) (`ui.instrument`)
- [Callouts](#callouts) (`ui.callout`)
- [The building tools](#the-building-tools) (`ui.tools`)
- [View effects](#view-effects) (`view.effects`)
- [The camera](#the-camera) (`self.view`, `view.render`)
- [The HUD layout](#the-hud-layout) (`ui.hudlayout`)
- [HUD readings](#hud-readings) (`self.state`, `scene.clocks`, `game.telemetry`)
- [Chips and console lines](#chips-and-console-lines) (`ui.chip`, `command.server`)
- [Announcements and lists](#announcements-and-lists) (`ui.notify`)
- [Choice lists](#choice-lists) (`ui.ask`)
- [Tags and spots](#tags-and-spots) (`actor.tag`)
- [World markers](#world-markers) (`world.markers`)
- [Beacons](#beacons) (`world.beacons`)
- [Use points](#use-points) (`world.use`)
- [Displays](#displays) (`world.display`)
- [Scene notes](#scene-notes) (`scene.data`)
- [Budgets and rates at a glance](#budgets-and-rates-at-a-glance)

## Rules every interface call shares

**Errors and refusals.** A wrong argument (a wrong type, a value out of range, text with a byte
it may not hold) is an **error**: it stops that half of the plugin, as any Lua error does, and the
manager shows the message. A **refusal** is a return value, usually `false, reason` or
`nil, reason`: nothing happened, the plugin keeps running, and it can try again later or tell
the player. Every call on this page also raises:

- *Capability not declared* when the manifest does not declare its capability for that half;
- *Too many host calls in one event* past the event's calls to the game: **32 on the client, 64
  on the server**. Every call on this page counts as one, including the ones that only answer a
  question, such as `sf.scene_supports`.

**Reason words.** The words a refusal can carry, with their usual meaning. Each entry lists the
ones its call can actually return.

| Word | Meaning |
|---|---|
| `"rate"` | Too soon: the call's own rate is spent. Try again later. |
| `"denied"` | Not allowed now: the wrong event, the wrong player, or a permission the player lacks. |
| `"none"` | Nothing there: no such player, spot, key, item or display, or nothing at the aim. |
| `"full"` | A limit is reached: too many tags, markers, chips, beacons and so on. |
| `"busy"` | Something else holds it: another plugin, the HUD editor, a scene being replaced. |
| `"unknown"` | A name the game does not know: an icon, a sound, a sprite, a tool. |
| `"stale"` | The scene changed since you read its epoch. |
| `"gone"` | The display no longer exists. |
| `"invalid"` | The document cannot be shown. |
| `"unavailable"` | The game cannot do it here or now. |
| `"refused"` | Any other refusal. |

**Who may open a window.** A client call that takes the screen (a menu, a panel, a custom window,
view effects) only **opens** while the plugin handles an event that comes straight from the
player's own input (see also [Events that may open a window](../events.md#events-that-may-open-a-window)):

| Event | Comes from |
|---|---|
| `open` | The player opened the plugin: OPEN in the manager, `plugin open <id>`, its ESC menu entry. |
| `action` | The player pressed a button or other control in its window. |
| `command` | The player typed or bound `plugin do <id> <text>` (`ui.command`). |
| `chat_click` | The player clicked a chat line in pick mode (`chat.read`). |
| `use` | The player pressed Use at one of its use points (see [Use points](#use-points)). |

In any other event (`message`, `timer`, `key`, `close`, the script's first run) the same call only
**refreshes** what the plugin already has on screen, and answers `false` when it has nothing. A
message from the server can never pop a window up. Even from those events, opening fails while
something else holds the screen: a game menu, the chat prompt, photo mode, a placement tool, or
the console (except after an explicit `plugin open`). An explicit open (OPEN, `plugin open`,
`plugin do`) first moves any other plugin's window aside.

**Text.** These rules recur below.

| Name | Rule |
|---|---|
| Plain text | Printable ASCII (32 to 126) without `^`. |
| Window text | Printable ASCII without `\|` or `^`, and no space at either end. |
| Console text | Printable ASCII without `^`, `"` or `\`. |
| Director text | Printable ASCII without `^`, `"`, `\`, `;`, `%` or `\|`, and no space at either end. |

[`sf.clean(text [, max])`](core.md#sfcleantext--max) turns any text into window text (it may
return `""`).

**Handles.** A *peer* is a connection handle such as `c0_1`, from the server's `connect` and
`message` events. An *actor* is a player or NPC handle, from
[`sf.actor_of`](actors-abilities.md#sfactor_ofpeer), [`sf.acting`](actors-abilities.md#sfacting),
[`sf.roster`](actors-abilities.md#sfrosterkind--from) and the events that carry one. Calls that reach players who never installed the
plugin (chips, console lines, announcements, lists, choice lists, tags) take actor handles.

**The acting player.** Some server calls act only for the player who caused the current event,
the *acting* player: the sender during `message`, the player who typed it during a server
`command`, the player who chose during `answer`. In every other event (`tick`, `cue`, `connect`,
...) nobody is acting, and those calls answer `"denied"`.

## Menus, panels and notices

`ui.menu` (`sf.menu`, `sf.notice`) and `ui.panel` (`sf.panel`), client. In use in **Custom HUD**
(menus and notices), **Instruments**, **Miraluka Vision** and **Pazaak & Sabacc** (notices) and
**Animal Influence Light** (panels).

A plugin shows at most one window at a time: a menu or panel replaces its custom window (shown or
minimised), and a custom window replaces its menu or panel. Neither sends `close`.

**Buttons** are tables `{ id = "wave", label = "Wave" }`:

| Field | Rule |
|---|---|
| `id` | 1 to 32 characters of `a-z`, `0-9` and `_`; no two buttons share one. |
| `label` | Plain text, 1 to 60 characters. |

The player presses a button with the pointer or the number keys 1 to 8. The window is dismissed
**before** the `action` event runs: to keep a window up, the handler shows it again (a new menu,
panel or custom window). If it does not, the window stays closed and no `close` is sent.

**Events these windows cause**

| Event | Arguments | When |
|---|---|---|
| `action(id, detail)` | `id` the button's id, `detail` `""` | A button was pressed. |
| `close(value, detail)` | both `""` | The player closed it with Esc or the right mouse button, or something else took the screen (a game menu, the manager, another plugin's explicit open). |

### `sf.menu(title, buttons)`

**Side:** client · **Capability:** `ui.menu` · **Counts as a host call:** yes

A title and a column of buttons.

| Argument | Type | Rules |
|---|---|---|
| `title` | string | Plain text, 1 to 60 characters. |
| `buttons` | table | A list of 1 to 8 buttons (above). |

**Returns:** `true` when the menu is on screen, `false` when it could not open or refresh (see
*Who may open a window*).

**Errors:** *Expected bounded plain text* (an empty, too long or non-plain title, id or label);
*Menus need 1 to 8 items*; *Invalid action id*; *Duplicate action id*; a `buttons` or button that
is not a table raises a Lua argument error.

```lua
open = function()
    sf.menu("Lights", { { id = "on", label = "Turn on" }, { id = "off", label = "Turn off" } })
end,
```

### `sf.panel(title, lines, buttons)`

**Side:** client · **Capability:** `ui.panel` · **Counts as a host call:** yes

A title, lines of text and a row of buttons.

| Argument | Type | Rules |
|---|---|---|
| `title` | string | Plain text, 1 to 60 characters. |
| `lines` | table | A list of 0 to 12 strings, each plain text of 1 to 96 characters. A line may not be empty: use `" "` for a blank one. |
| `buttons` | table | A list of 1 to 8 buttons (above). |

**Returns:** `true` when the panel is on screen, `false` when it could not open or refresh.

**Errors:** *Expected bounded plain text*; *Panel limits exceeded* (more than 12 lines, or not 1 to
8 buttons); *Invalid action id*; *Duplicate action id*; a non-table `lines`, `buttons` or button
raises a Lua argument error.

### `sf.notice(text)`

**Side:** client · **Capability:** `ui.menu` · **Counts as a host call:** yes

A short message shown as `<plugin name>: <text>` for **6 seconds**: at the bottom centre of the
screen, or inside the plugin's own window while it is open. The line is also printed in the
player's console. There is one notice on screen for all plugins: a new one, from any plugin,
replaces the one showing. Allowed from any event, the first run included.

| Argument | Type | Rules |
|---|---|---|
| `text` | string | Plain text, 1 to 160 characters. |

**Returns:** nothing.

**Errors:** *Expected bounded plain text*.

## Custom windows

`ui.scene`, client; lists, rows, switches and sliders in it also need `ui.widgets`. In use in
**Average Heighterizer**, **Holo Table**, **Instruments**, **Miraluka Vision**, **My Room**,
**Pazaak & Sabacc**, **Text Alerts**, **Tracker** and **Turn Tracker**.

A custom window is described by a text document, up to 16,384 bytes, that the plugin sends whole
every time something changes. The document format (rows, sprites, text, lists, sliders, the
console style) is in [windows.md](../windows.md).

**How a custom window lives.**

- One custom window is on screen at a time, for all plugins. Opening one closes another plugin's
  minimised window first, and that plugin hears `close`.
- A window whose document has `mini` rows can **minimise** to a small pill at the top right: Esc,
  the right mouse button, its minimise control, a game menu, the manager or another plugin's
  explicit open minimise it. No `close` is sent: the plugin keeps running, its refreshes keep
  arriving, and the pill shows the newest document. The player brings it back by opening the plugin
  again (OPEN, `plugin open <id>`, its ESC entry); the plugin's `open` handler calls `sf.scene`
  again, which restores it.
- A window without `mini` rows closes on those same actions, and the plugin hears `close`.
- A refresh of a minimised window that drops every `mini` row closes it, and the plugin hears
  `close`.
- Clicks are queued and handed to the plugin once a frame, at most 8 a frame, as `action`
  events. The window **stays up** while `action` runs, so the handler refreshes it in place. A
  click whose window was minimised or closed before its turn is dropped. Keys never reach a
  custom window (a plugin with `ui.keys` hears `key` events instead), except that an embedded
  board takes Tab, the arrow keys, Enter and Backspace.
- The two reserved actions `host_minimize` and `host_close` are the game's own and never reach the
  plugin.

**Events a custom window causes**

| Event | Arguments | When |
|---|---|---|
| `action(id, detail)` | see below | The player used a control. |
| `close(value, detail)` | both `""` | The window closed for a reason other than the plugin's own call (see above). |

The `action` detail says what kind of control it was. It is never longer than 64 bytes.

| Control | `id` | `detail` |
|---|---|---|
| A button, sprite or icon button | its action | `""` |
| A switch (toggle) | its action | `"on"` or `"off"`: the new state |
| A slider, on release when the value changed (and while dragging, for a live slider) | its action | the value, a whole number from 0 to 1,000,000 |
| A list row | the list's key | `"row <n> <rev>"`: the 1-based row and the list's `rev` |
| A button on a list row | the button's action | `"<listkey> <n> <rev>"` |

### `sf.scene(document)`

**Side:** client · **Capability:** `ui.scene`, and `ui.widgets` for a document holding a list,
row, switch or slider · **Counts as a host call:** yes

Shows, refreshes or closes this plugin's custom window. `sf.scene()` or `sf.scene(nil)` closes it.

| Argument | Type | Rules |
|---|---|---|
| `document` | string or nil | A window document of 1 to 16,384 bytes, in the format of [windows.md](../windows.md). |

**When it opens and when it refreshes.**

- During a player-initiated event (see *Who may open a window*), it opens the window, or restores
  this plugin's minimised one, and takes the pointer.
- During any other event, it refreshes the window this plugin already has, shown or minimised; a
  minimised window stays minimised and its pill updates.
- If the screen is taken when it would open, it answers `false`; a minimised window still takes
  the new document for its pill.

**Returns:** `true` when the window shows (or its pill shows) this document; `false` when there is
no window to refresh and it may not open one, when the screen is taken, or when the refresh closed
it (it then also sends `close`). `sf.scene()` answers `true` when it closed a window, `false` when
there was none; it sends no `close`.

**Errors:** *Invalid scene document* (empty, over 16,384 bytes, or not a valid document);
*Scene widgets need ui.widgets*; *Out of memory*; a non-string raises a Lua argument error.

```lua
message = function(payload)
    state = decode(payload)
    sf.scene(build(state))   -- refreshes an open or minimised window; false when there is none
end,
```

### `sf.scene_supports(name)`

**Side:** client · **Capability:** `ui.scene` · **Counts as a host call:** yes

Whether this game's window parser knows a feature, so a plugin can leave out what an older game
would refuse (it refuses a whole document over one unknown row).

| Argument | Type | Rules |
|---|---|---|
| `name` | string | Any text. |

**Returns:** `true` for exactly these names in 0.9, `false` for anything else:

| Name | What it is |
|---|---|
| `panel`, `title`, `sub`, `status`, `mini` | The window's frame rows. |
| `spr`, `txt`, `para`, `bar`, `board` | Sprites, text, paragraphs, bars, the board canvas. |
| `line`, `seg` | Flowing rows and their segments (text, sprite, gap, fill, button, switch, slider). |
| `list`, `row` | Lists and their rows. |
| `ico`, `rule`, `slider` | Icon buttons, hairlines, free-standing sliders. |
| `model` | A 3D model preview. |
| `console` | The console style of the `panel` row. |
| `listscale` | The optional text scale on a `list` row. |

**Errors:** no argument, or one that is neither a string nor a number, raises a Lua argument error.

## The HUD line

`ui.hud`, client. In use in **Tracker**.

Each plugin may show one short line on the HUD, at the top centre, drawn as
`plugin <name>: <text>` in one of five tones. The game adds the `plugin <name>:` part; the plugin
cannot change or remove it. Lines appear in the order plugins first set them, and **at most 3
plugins' lines show at once** (the player's HUD layout can raise that to 5, or hide them); a
fourth plugin's line waits until one of the first three clears. The lines hide while a game menu,
the scoreboard or a plugin window that holds the pointer is up, while following someone, while
dead and during cinematics. A line goes when the plugin stops.

**Tones** (also used by markers, tags, chips and announcements):

| Tone | Colour |
|---|---|
| `"plain"` (default) | White. |
| `"accent"` | The player's accent colour: their own choice, else the server's clan accent. |
| `"good"` | Green. |
| `"bad"` | Red. |
| `"muted"` | Grey. |

### `sf.hud(text [, tone])`

**Side:** client · **Capability:** `ui.hud` · **Counts as a host call:** yes · **Rate:** 2 writes a
second

Sets this plugin's HUD line; `sf.hud()` clears it. Allowed from any event.

| Argument | Type | Rules |
|---|---|---|
| `text` | string or nil | Window text, 1 to 40 characters. Nil clears the line. |
| `tone` | string or nil | A tone word (above); nil is `"plain"`. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"rate"` past 2 writes a second (a clear never spends the rate and is never
refused); `"refused"`; `"unavailable"`.

**Errors:** *Invalid HUD text*; *Invalid HUD tone*.

### `sf.item_hud(text, tone, item)`

**Side:** client · **Capability:** `ui.hud` · **Counts as a host call:** yes · **Rate:** shared with
`sf.hud`, 2 writes a second

The HUD line, bound to one of this plugin's inventory items: it shows only while that item is the
player's **active** item (selected and in use, the player alive and not following anyone), and
goes away by itself when it stops being. For plugins with inventory items
([`sf.item_define`](items-animation.md#sfitem_defineid-name) on the server half).

| Argument | Type | Rules |
|---|---|---|
| `text` | string | Window text, 1 to 40 characters. |
| `tone` | string or nil | A tone word; nil is `"plain"`. |
| `item` | string | The item's id: 1 to 24 characters of `a-z`, `0-9` and `_`. |

All three arguments must be given (pass `nil` for the tone).

**Returns:** `true`, or `false, reason`.

**Refusals:** `"rate"`; `"none"` when the plugin has no live connection to its server half, or the
item is not the player's active item; `"refused"`; `"unavailable"`.

**Errors:** *Expected HUD text, tone and item* (not exactly three arguments); *Invalid HUD text*;
*Invalid HUD tone*; *Invalid inventory item id*.

## The instrument

`ui.instrument`, client. In use in **Tracker**.

A small read-only polar scope on the HUD, heading-up (the top is where the player faces). The game
chooses its place, size and colours and names the plugin on it. **Two instruments show at once,
for all plugins**; each plugin has at most one. A reading lasts for its **lease** (100 to 4,000 ms,
measured in real time, menus included) unless the plugin sends another; then it goes.

A plugin with a server half can show a reading only while its connection to the server half is
live. A reading bound to an inventory item lasts only while the player keeps that item selected
(for `sf.item_instrument`, active).

**Readings**

| State | Arguments after it | Shows |
|---|---|---|
| `"empty"` | `lease` | A sweep that finds nothing. |
| `"jam"` | `lease` | Interference. |
| `"blind"` | `lease` | The beat alone, no direction. |
| `"contact"` | `sector, ring, altitude, lease` | A contact: `sector` 0 to 15 is the world direction in sixteenths of a turn (0 faces +X, 4 faces +Y), `ring` 1 (near) to 4 (far); or `sector` -1 with `ring` 0 for a contact at the centre. `altitude` -1 below, 0 level, 1 above. |

### `sf.instrument(state, ... [, item])`

**Side:** client · **Capability:** `ui.instrument` · **Counts as a host call:** yes

Shows or renews this plugin's instrument; `sf.instrument()` or `sf.instrument(nil)` clears it.

| Argument | Type | Rules |
|---|---|---|
| `state` | string | `"empty"`, `"jam"`, `"blind"` or `"contact"`. |
| `sector`, `ring`, `altitude` | integers | `"contact"` only: as in the table above. |
| `lease` | integer | 100 to 4,000 ms. |
| `item` | string | Optional, last: an inventory item id (1 to 24 of `a-z`, `0-9`, `_`) of this plugin that the player has selected. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` when a plugin with a server half has no live connection to it, when an item
is given by a plugin without a server half, or when the item is not the player's selected item;
`"full"` when both instruments are taken by other plugins; `"refused"`.

**Errors:** *Invalid instrument state*; *Invalid instrument arguments* (the wrong number for the
state); *Invalid instrument lease*; *Invalid instrument sector*; *Invalid instrument ring*;
*Invalid instrument altitude*; *Invalid instrument center* (`ring` 0 needs `sector` -1, rings 1
to 4 need `sector` 0 to 15); *Invalid inventory item id*.

### `sf.item_instrument(state, ..., item)`

**Side:** client · **Capability:** `ui.instrument` · **Counts as a host call:** yes

The same as `sf.instrument`, but the item is required and must be the player's **active** item
(selected and in use); the reading goes as soon as it is not. It cannot clear: use
`sf.instrument()`.

**Returns, refusals, errors:** as `sf.instrument`, with `"none"` also when the item is not active.

```lua
local ok = sf.item_instrument("contact", sector, ring, 0, 1500, "scanner")
if not ok then sf.instrument() end
```

### `sf.instrument_face(face [, readout])`

**Side:** client · **Capability:** `ui.instrument` · **Counts as a host call:** yes

Chooses how this plugin's instrument looks, for its current and later readings, until changed or
the plugin stops.

| Argument | Type | Rules |
|---|---|---|
| `face` | string | `"scope"` (the default: a plain disc) or `"fob"` (a device with a bezel, glass, a lamp, a readout and an elevation ladder). |
| `readout` | string | Optional: 0 to 10 characters of printable ASCII without `^`, `\|`, `"` or `;`, shown on the fob face only. |

**Returns:** `true`, or `false, "refused"`.

**Errors:** *Expected an instrument face and optional readout* (no argument, or more than two);
*Invalid instrument face*; *Invalid instrument readout*.

### `sf.item_instrument_pulse(item [, bright [, level]])`

**Side:** client · **Capability:** `ui.instrument` · **Counts as a host call:** yes · **Rate:** one
every 200 ms

One chirp on the instrument bound to `item`: a ring goes out from the centre, lights the contact
as it reaches it and flashes the lamp; `bright` also lights the forward wedge.

| Argument | Type | Rules |
|---|---|---|
| `item` | string | An inventory item id: the player's active item, with this plugin's instrument showing for it. |
| `bright` | boolean | Optional, default `false`. Leave it out rather than pass `nil`, which raises. |
| `level` | integer | Optional, 0 to 5: the signal strength the fob's five-box meter shows, lit from the middle out (1 the middle box, 5 all). 0 or absent leaves the meter as it was. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` when there is no live connection to the server half, the item is not
active, or no instrument of this plugin is showing for it; `"rate"` within 200 ms of this
plugin's last pulse; `"refused"`.

**Errors:** *Expected an inventory item, optional brightness and level*; *Invalid inventory item
id*; *Invalid instrument brightness* (not a boolean); *Invalid instrument level*.

## Callouts

`ui.callout`, client. In use in **Text Alerts**.

Large words that appear in the centre of the screen, hold, then shrink and fly to a place on
screen and flash there.

**Colours.** A colour is either one character of `0-9`, `a-z` or `A-Z` (the same codes chat uses
after `^`), or `"#RRGGBB"`: a `#` and six hex digits.

### `sf.callout(text, colour, anchor [, a [, b]])`

**Side:** client · **Capability:** `ui.callout`; the `"chat"` anchor also needs `chat.read` ·
**Counts as a host call:** yes · **Rate:** 2 a second

| Argument | Type | Rules |
|---|---|---|
| `text` | string | 1 to 40 bytes, none below 32, no 127, no `^` or `\|`. Bytes of 128 and above pass (UTF-8). |
| `colour` | string | A colour (above). |
| `anchor` | string | Where it lands: `"chat"`, `"hud"` or `"point"`. |
| `a`, `b` | integers | `"chat"`: `a` a chat line id (1 to 2,147,483,647), `b` a 1-based character in that line's text (1 to 383): it lands on that word and follows it as the chat box scrolls. `"hud"`: both absent or nil; it lands on this plugin's HUD line, or the HUD line area when it has none. `"point"`: `a` = x 0 to 640, `b` = y 0 to 480 on the virtual 640 x 480 screen. |

During a `chat` event, the line being handed over is accepted as a `"chat"` anchor: the callout
lands once the line is in the box, and is dropped if a later plugin hides the line. The game
staggers callouts so two never overlap in the centre, and draws none while the chat box is hidden.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"rate"` past 2 a second for this plugin; `"full"` while 4 callouts, from all
plugins, are in flight; `"none"` for a chat line that is neither the one in hand nor in the box;
`"refused"` (for example an offset past the end of the line).

**Errors:** *Invalid callout text*; *Invalid colour*; *Invalid callout anchor* (an unknown anchor,
or a missing, non-integer or out-of-range `a` or `b`); *Callout anchor chat needs chat.read*.

## The building tools

`ui.tools`, client. In use in **My Room**.

### `sf.tool_open(name)`

**Side:** client · **Capability:** `ui.tools` · **Counts as a host call:** yes

Opens one of the game's own building tools, exactly as the game's menus do. The tool applies its
own permission rules, as always. The plugin's window then gives way to it like to any game menu
(a window that can minimise minimises, anything else closes and hears `close`).

| Argument | Type | Rules |
|---|---|---|
| `name` | string | `"models"`, `"lights"`, `"sounds"`, `"effects"`, `"screens"`, `"signs"`, `"shapes"` (walls and shapes) or `"manage"`. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"unknown"` for any other name; `"refused"`.

**Errors:** *sf.tool_open requires a menu action* when called outside an `action` event (the first
run included); *Invalid tool name* for a non-string.

## View effects

`view.effects`, client. In use in **Miraluka Vision**.

Changes how the world and the living beings in it are drawn on **this player's own screen only**.
Nothing is sent anywhere. One plugin holds the view at a time. The plugin brings every number and
its own art: each shader it names must be one of its own, `models/plugins/<id>/...`.

**Turning effects on** is a window rule: only during a player-initiated event (see *Who may open
a window*). Once a plugin holds the view, it may retune or drop it from any event. Effects ease in
over `ease_in` and out over `ease_out`; a retune eases every number to its new value. They go when
the plugin stops, and are not drawn into clean captures.

**The settings table.** Every section and every key is optional: a section left out is that layer
off, a key left out takes its default. Integers must be whole numbers (no strings, no fractions);
`true`/`false` keys must be booleans. Shader names: `models/plugins/<id>/` and then 1 or more
characters of `a-z`, `0-9`, `_`, `.`, `/` and `-`, at most 63 bytes in all, with no empty, `.` or
`..` path part.

Top level:

| Key | Range | Default | |
|---|---|---|---|
| `motion` | 0 to 100 | 100 | The rate of the one clock every moving part runs on; 0 is still. |
| `ease_in`, `ease_out` | 0 to 5000 ms | 1000, 700 | |
| `stagger` | 0 to 50 | 0 | Percent of `ease_in` by which the world layers lead and the being layers lag. |
| `grade`, `edges`, `overlays`, `beings`, `motes`, `wave` | tables | absent | The layers below, in the order they are drawn. |

`grade`: a trim over the scene's colour grade (needs the game's grade pass).

| Key | Range | Default |
|---|---|---|
| `strength` | 0 to 100 | 100 |
| `exposure` | -200 to 200 (hundredths of a stop) | 0 |
| `saturation` | 0 to 200 (percent) | 100 |
| `contrast` | 50 to 150 (percent) | 100 |
| `shadows`, `highlights`, `warmth`, `tint`, `sharpness` | -100 to 100 | 0 |
| `keep` | `"off"`, `"red"`, `"yellow"`, `"green"`, `"cyan"`, `"blue"`, `"magenta"`: a hue band kept saturated | `"off"` |
| `breathe` | 0 to 100: the grade dips by up to this percent on the clock | 0 |

`edges`: lines along the edges of the picture, the rest dimmed (needs the game's edge pass).

| Key | Range | Default |
|---|---|---|
| `level` | 0 to 100: line brightness | 100 |
| `r`, `g`, `b` | 0 to 255: line colour | 255 |
| `world` | 0 to 100: how much of the picture stays under the lines; 0 is lines only | 100 |
| `detail` | 0 to 100: 0 strong edges only, 100 fine detail too | 50 |
| `keep` | 0 to 100: how readily bright things (lamps, blades) escape the dimming | 0 |
| `shimmer` | 0 to 100: how much the lines waver | 0 |
| `pulse` | boolean: the wave brightens the lines as it passes | `false` |

`overlays`: a list of up to 4 full-screen layers under the HUD, drawn in order. Each entry:

| Key | Range | Default |
|---|---|---|
| `shader` | required | |
| `r`, `g`, `b`, `a` | 0 to 255 | 255 |
| `level` | 0 to 10000 (hundredths of a percent; multiplies all four channels) | 10000 |
| `breathe` | 0 to 100: the level swells by this percent on the clock | 0 |

`beings`: shells drawn on every living being (players and NPCs, not the player, not cloaked or
hidden ones; droids and vehicles only with `machines`).

| Key | Range | Default |
|---|---|---|
| `r`, `g`, `b` | 0 to 255: the colour of every shell and mote | 255 |
| `strength` | 0 to 100 | 100 |
| `machines` | boolean: droids and vehicles count too | `false` |
| `move` | 0 to 100: percent brighter while moving | 0 |
| `flare` | 0 to 100: percent brighter while using a Force power | 0 |
| `pulse` | 0 to 100: depth of a slow pulse on each being | 0 |
| `wave` | 0 to 100: percent brighter as the wave ring passes | 0 |
| `shells` | a list of up to 3 entries, drawn in order | none |

Each shell: `shader` (required); `level` 0 to 100 (default 100); `through` 0 to 512 (default 0:
an ordinary shell; above 0, drawn through walls, fading out at that many units); `grow` 0 to 20
(default 0: percent larger while the being moves).

`motes`: sprites rising off those beings.

| Key | Range | Default |
|---|---|---|
| `shader` | required | |
| `every` | 200 to 20000 ms between motes per being | 1300 |
| `life` | 500 to 10000 ms | 2800 |
| `rise` | 0 to 100 units a second | 14 |
| `size` | 1 to 100 (tenths of a unit) | 19 |
| `level` | 0 to 100 | 55 |
| `range` | 100 to 3000: no motes on beings farther than this | 1000 |

`wave`: a wave that leaves the player's body now and then.

| Key | Range | Default |
|---|---|---|
| `every` | 1000 to 60000 ms between waves | 6000 |
| `first` | 0 to 60000 ms from turning on to the first wave | `every` |
| `speed` | 50 to 5000 units a second | 450 |
| `reach` | 100 to 8000 units: the front stops here | 1400 |
| `width` | 10 to 2000 units: the lit trail behind the front | 260 |
| `ring` | a table: a flat ring on the ground | none |

`ring`: `shader` (required); `r`, `g`, `b` 0 to 255 (255); `level` 0 to 100 (30); `radius` 50 to
4000 (700); `time` 200 to 10000 ms (2200).

### `sf.view(settings)`

**Side:** client · **Capability:** `view.effects` · **Counts as a host call:** yes

Turns this plugin's view effects on, or retunes them; `sf.view()` drops them (they ease out).

| Argument | Type | Rules |
|---|---|---|
| `settings` | table or nil | The settings table above. |

**Returns:** `true`, or `false, reason`. `sf.view()` always answers `false`.

**Refusals:** `"busy"` while another plugin holds the view; `"denied"` when turning on outside a
player-initiated event; `"refused"`; `"unavailable"`.

**Errors:** *Invalid view settings* (not a table); *Unknown view setting* `<table>` (a key the game
does not know; the message names the table that holds it, such as `grade` or `overlays[]`, and
nothing for the top level); *Invalid view setting* `<name>` (a wrong type or a value out of range);
*Missing view setting* `<section>shader`; an invalid shader name names the folder it must be in.

### `sf.view_state()`

**Side:** client · **Capability:** `view.effects` · **Counts as a host call:** yes

**Returns:** `"on"` when this plugin's effects are up, `"other"` when another plugin's are,
`"off"` otherwise. The game may drop a plugin's effects (when it stops, for example), so ask
before relying on them.

### `sf.view_supports(name)`

**Side:** client · **Capability:** `view.effects` · **Counts as a host call:** yes

Whether this game draws a layer, or knows a key, so a plugin can leave out what it would refuse.

| Argument | Type | Rules |
|---|---|---|
| `name` | string | A section, or `<section>.<key>`. |

**Returns:** `true` or `false`, never an error for an unknown name. The names that can answer
`true` in 0.9:

| Name | |
|---|---|
| `grade` | True when the game's grade pass is available. |
| `edges` | True when the game's edge pass is available. |
| `overlays`, `beings`, `motes`, `wave` | Always true. |
| `grade.` + `strength`, `exposure`, `saturation`, `contrast`, `shadows`, `highlights`, `warmth`, `tint`, `sharpness`, `keep`, `breathe` | As `grade`. |
| `edges.` + `level`, `r`, `g`, `b`, `world`, `detail`, `keep`, `shimmer`, `pulse` | As `edges`. |
| `overlays.` + `shader`, `r`, `g`, `b`, `a`, `level`, `breathe` | True. |
| `beings.` + `r`, `g`, `b`, `strength`, `machines`, `move`, `flare`, `pulse`, `wave`, `shells` | True. |
| `beings.shells.` + `shader`, `level`, `through`, `grow` | True. |
| `motes.` + `shader`, `every`, `life`, `rise`, `size`, `level`, `range` | True. |
| `wave.` + `every`, `first`, `speed`, `reach`, `width`, `ring` | True. |
| `wave.ring.` + `shader`, `r`, `g`, `b`, `level`, `radius`, `time` | True. |

The top-level keys (`motion`, `ease_in`, `ease_out`, `stagger`) are not sections and answer
`false`; every 0.9 game accepts them.

**Errors:** *Invalid view section* for a non-string.

```lua
local look = { motion = 60, beings = { r = 120, g = 200, b = 255 } }
if sf.view_supports("edges") then look.edges = { world = 30, detail = 70 } end
local ok, why = sf.view(look)
```

## The camera

`self.view` (`sf.camera_view`) and `view.render` (`sf.camera_preview`), client. No official plugin
uses them yet.

**Camera text** is how both calls describe a camera: six numbers joined by commas with no spaces,
`x,y,z,pitch,yaw,roll`, for example `1024.5,-312.125,96,12.5,90,0`. Positions are map units,
rounded to the nearest eighth and within 1,048,576 either way; angles are degrees, rounded to
the nearest hundredth and within 360 either way (positive pitch looks down, yaw 0 faces +X and 90
faces +Y). Each number is written in its shortest exact form: no `+`, no exponent, no trailing
zeros after the point, never `-0`. At most 62 characters. `sf.camera_preview` accepts exactly
what `sf.camera_view` writes and nothing else.

### `sf.camera_view()`

**Side:** client · **Capability:** `self.view` · **Counts as a host call:** yes

The camera the player saw this frame, as camera text: for example to remember a view the player
chose with a button.

**Returns:** a camera text, or `nil, reason`.

**Refusals:** `"no_view"` when there is no world view this frame; `"outside"` when the camera is
beyond the bounds above; `"not_shown"` for a plugin that also holds `net.service` while its window
is neither shown nor minimised; `"not_allowed"` outside this plugin's own `action` (in practice
the call raises first, below); `"unavailable"`.

**Errors:** *Service call needs a menu action* when called outside an `action` event.

### `sf.camera_preview(text)`

**Side:** client · **Capability:** `view.render` · **Counts as a host call:** yes

Binds this plugin's live preview to a camera: the `cameraview` sprite in its custom window then
draws the world from there (world only, 16:9 at a horizontal field of view of 90, letterboxed into
the sprite). `sf.camera_preview()` unbinds it. Nothing is read back. Up to 16 plugins can hold a
binding; past that the oldest is dropped. The binding goes when the plugin stops.

| Argument | Type | Rules |
|---|---|---|
| `text` | string or nil | A camera text. |

**Returns:** `true` when bound (or unbound), `false` otherwise.

**Errors:** *Camera preview takes a camera text*; *Service calls need an event* when called from
the script's first run.

## The HUD layout

`ui.hudlayout`, client. In use in **Custom HUD**.

The player's HUD is made of **parts**: 20 fixed elements and 24 free blocks (`block1` to
`block24`). Each part has at most one owner, one plugin; a part nobody owns draws exactly as
StoryForce ships it. A plugin takes parts by setting a layout that names them, and gives them back
by leaving them out, releasing them, or stopping.

**A layout** is text of at most 10,000 bytes, printable ASCII without `"`, `\` or `^`: an
optional `v=1;` first, then parts separated by `;`, each the part's word followed by
space-separated `key=value` settings applied on top of the part's normal look. For example:

```
v=1;chat x=30 y=350 w=300 size=60 lines=8 plate=solid;block1 src=self.health form=bar anchor=bl x=20 y=-40
```

Reading is tolerant: an unknown part, key or word is skipped, a number out of range is brought
into range, and the **report** says what happened. Only three things refuse a whole layout: past
10,000 bytes, a forbidden byte, or a version other than 1.

**The parts and their keys.** `sf.hud_schema(part)` gives each key's kind, range and words at run
time; `sf.hud_supports` checks one. Keys marked *player* are the player's own settings and are
never read from a layout.

| Part | Keys |
|---|---|
| `chat` | `style` `x` `y` `w` `size` `lines` `grow` `plate` `shadow` `stamps` `tags` `above` `gap` `life` `history` `alpha` |
| `chat2` | the `chat` keys, and `channels` |
| `status` | `style` `arr` `dx` `dy` `size` `plate` `readout` `captions` `portrait` `ground` `shape` `psize` `react` `name` `rings` `beside` `show` `after` `fadeto` `pin` `keep` `healthx` `healthy` `shieldx` `shieldy` `kitx` `kity` `forcex` `forcey` `namex` `namey` `portx` `porty` `alpha` |
| `selector` | `style` `look` `place` `dx` `dy` `size` `side` `names` `highlight` `backing` `info` `empty` `stay` `rest` `loadout` `alpha` |
| `powers` | `style` `place` `dx` `dy` `size` `timer` `names` `backing` `rage` `alpha` |
| `crosshair` | `style` `shape` `size` `colour` `alpha` `outline` `open` `third` `dx` `dy` `show` `still` `rest` `aim` `saber` `unarmed` `react` `bar`, and `hit` (*player*) |
| `name` | `style` `look` `size` `colour` `edge` `role` `for` `fyi` `open` `dwell` `long` `note` `typing` `fade` `after` `place` `dy` `shrink` `dx` `alpha` |
| `telemetry` | `style` `fps` `ping` `maptime` `timer` `debug` `loss` `clock` `mapname` `players` `speed` `tick` `rate` `inst` `look` `size` `caps` `value` `warn` `show` `pingbad` `fpsbad` `place` `dx` `dy` `alpha` |
| `chips` | `style` `dir` `stunt` `rec` `notes` `lang` `com` `fyi` `kit` `marks` `shield` `plug` `restr` `down` `cloak` `inst` `poss` `follow` `auto` `look` `size` `colour` `words` `show` `flash` `most` `place` `vote` `keep` `dx` `dy` `alpha` |
| `radar` | `style` `players` `npcs` `names` `veh` `poi` `marks` `chat` `speak` `edge` `walls` `range` `look` `north` `size` `ground` `colours` `rings` `letters` `show` `alarm` `place` `dx` `dy` `alpha` |
| `clock` | `style` `look` `size` `colour` `title` `count` `spent` `pulse` `word` `plate` `show` `hold` `camera` `flight` `done` `halted` `place` `lists` `chat` `long` `timer` `clocks` `desc` `labels` `mover` `scene` `dx` `dy` `alpha` |
| `center` | `style` `look` `size` `edge` `wrap` `back` `fade` `floor` `left` `second` `place` `plook` `kills` `maptext` `history` `keep` `echo` `notes` `hints` `dx` `dy` `alpha` |
| `pickup` | `style` `icon` `words` `repeats` `given` `xp` `level` `hilts` `low` `lowat` `click` `look` `size` `colour` `pulse` `place` `stay` `leave` `most` `dx` `dy` `alpha` |
| `bubbles` | `style` `on` `menu` `kinds` `away` `spoke` `npc` `whose` `chan` `long` `look` `size` `colour` `blend` `motion` `fade` `far` `walls` `height` `own` `dx` `dy` `alpha`, and `mine` `mychan` `mylong` (*player*) |
| `console` | `style` `ground` `stars` `alpha` `ink` `colour` `tags` `lines` `leave` `shows` `place` `plate` `size` `dx` `dy` |
| `vehicle` | `style` `damage` `turbo` `speed` `target` `lock` `locking` `hyper` `passline` `aboard` `rider` `wings` `explode` `regen` `look` `size` `captions` `name` `plate` `show` `pin` `place` `clear` `dx` `dy` `alpha` |
| `use` | `style` `look` `size` `edge` `key` `words` `place` `show` `rest` `dx` `dy` `alpha` |
| `plines` (the plugins' HUD lines) | `style` `look` `size` `edge` `place` `most` `announce` `dx` `dy` `alpha`, and `show` (*player*) |
| `plists` (the plugins' HUD lists) | `style` `look` `size` `place` `w` `most` `order` `stack` `mark` `dx` `dy` `alpha`, and `show` (*player*) |
| `input` (the chat typing line) | `style` `place` `w` `size` `font` `look` `prompt` `tint` `lines` `dx` `dy` `alpha` |
| `block1` to `block24` (kind `block`) | `src` `form` `anchor` `x` `y` `w` `h` `size` `colour` `rgb` `plate` `alpha` `show` `max` `label` `img` `fit` `layer` `under` `zoom` `vehicle` |

**Free blocks** are the parts a plugin builds its own HUD from: each draws one HUD reading (see
[HUD readings](#hud-readings)) in one form at one place.

| Key | Values |
|---|---|
| `src` | A HUD reading's name, such as `self.health` or `clock1.deadline`. |
| `form` | `text`, `number`, `bar`, `pips`, `ring`, `icon`, `label`, `image` |
| `anchor` | `tl`, `t`, `tr`, `l`, `c`, `r`, `bl`, `b`, `br`: the screen point it hangs from |
| `x`, `y` | -640 to 640 / -480 to 480 from the anchor |
| `w`, `h` | 0 (the form's natural size) or 4 to 640 / 4 to 480 |
| `size` | 50 to 300 percent |
| `colour` | `white`, `accent`, `health`, `force`, `warn`, `own`, `hex` |
| `rgb` | `RRGGBB`, with `colour=hex` |
| `plate` | `none`, `plate`, `pill` |
| `alpha` | 0 to 100 |
| `show` | `always`, `context`, `chat`, `change` |
| `max` | 0 to 32: pips shown (0: the reading's maximum, at least 1 and at most 10) |
| `label` | 0 to 23 printable characters without `"`, `\`, `;` or `=` (`_` shows as a space): the text of a `label`, else a caption |
| `img` | `<pack>/<name>`, each part of `a-z`, `0-9`, `_`, `-`, 3 to 47 characters: a HUD image the player has installed (one they lack draws nothing) |
| `fit` | `keep`, `stretch`, `fill` |
| `layer` | `front`, `back` (drawn before every HUD element) |
| `under` | 0 to 100: with a `src`, only while it reads below this percent of its maximum (0 always). A `label` block never reads its `src`, so leave `under` at 0 on one |
| `zoom`, `vehicle` | `auto`, `hide`, `show`: in a scope or binoculars; riding or piloting |

**Report tokens**, comma separated, at most 512 characters of `A-Z`, `a-z`, `0-9`, `_`, `:`, `.`
and `,`; `""` when everything was read as written:

| Token | Meaning |
|---|---|
| `skipped:<part>` | An unknown part word. |
| `skipped:<part>.<key>` | An unknown key, a pair without `=`, or an unknown word. |
| `skipped:v` | A `v=` that was not first. |
| `clamped:<part>.<key>` | A value brought into range. |
| `player:<part>.<key>` | A player's own key: ignored. |
| `busy:<part>` | Another plugin holds that part: left alone. |
| `skipped:style<n>`, `limit:<part>`, `limit:styles` | `sf.hud_edit` only: a style that could not be read, or one past a limit. |
| `more` | Last: the report was cut. |

**Events of the HUD layout** (to a plugin holding `ui.hudlayout`)

| Event | Arguments | When |
|---|---|---|
| `hud_layout(layout, report)` | this plugin's layout after the edit, up to 10,000 bytes (the one event value that may pass 2,048), and its report | The HUD editor closed with this plugin's parts changed. Store the layout. |
| `hud_edit(value, detail)` | `"closed"`, `""` | The HUD editor closed (after any `hud_layout`); also to every plugin whose `sf.hud_layout` or `sf.hud_release` was refused with `"editing"` while it was open: ask again now. |
| `hud_free(parts, detail)` | a comma-separated list such as `"chat,block3"`, `""` | Parts another plugin released are free. To every other plugin holding `ui.hudlayout`, at most 2 a second each (what waits is merged). |

### `sf.hud_layout(layout)`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes, and against
the instruction budget by length · **Rate:** 2 a second

Makes this plugin's layout exactly `layout`: the parts it names are taken (unless another plugin
holds them) and set; the parts it held and no longer names go back to StoryForce, and the other
plugins hear `hud_free`. `""` releases everything. Sending the same text again still counts against the rate. The full format is in
[HUD layouts](../hud-layout.md).
Allowed from any event, the first run included, so a plugin restores its saved layout as it
starts. `sf.hud_layout()` with no argument reads this plugin's own parts back as a layout.

| Argument | Type | Rules |
|---|---|---|
| `layout` | string or nil | A layout (above). |

**Returns:** `true, report`; or `false, reason`. With no argument: the layout text, or
`nil, reason`.

**Refusals:** `"length"` past 10,000 bytes; `"byte"` for a forbidden byte; `"version"` for a
`v=` other than 1; `"editing"` while the HUD editor is open (`hud_edit("closed")` follows);
`"rate"`; `"denied"`; `"refused"`; `"unavailable"`. Reading back: `"refused"`, `"unavailable"`.

**Errors:** an argument that is neither nil, a string nor a number raises a Lua argument error.

### `sf.hud_edit([styles])`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes

Opens the HUD editor: the player clicks a part, cycles its styles and changes its options. Opening
claims nothing; a part becomes this plugin's when the player changes it, and a part another plugin
holds shows as locked. The plugin's window hides while the editor is up. When it closes the plugin
hears `hud_layout` (if its parts changed) and `hud_edit("closed")`.

| Argument | Type | Rules |
|---|---|---|
| `styles` | table | Optional: a list of strings `"<part>\|<Name>\|<settings>"` the editor offers as templates. `<part>` a part word (`block1`, not `block`); `<Name>` 1 to 24 of `A-Z`, `a-z`, `0-9`, `_` inside (shown as a space); `<settings>` as in a layout. Each string at most 200 characters. At most 128 styles, and 8 for one part. |

A style the game cannot use is reported (`skipped:style<n>`, `limit:<part>`, `limit:styles` and
its settings' own tokens), never refused.

**Returns:** `true, report`, or `false, reason`.

**Refusals:** `"busy"` while the editor or another of the game's editors, dialogs or pickers is
open, or the screen cannot be taken; `"unavailable"` with no world view, a cinematic camera or
photo mode; `"denied"`.

**Errors:** *Dialog requires a menu action* outside an `action` event; *Invalid HUD style* for a
style that is not a string; a non-table raises a Lua argument error.

### `sf.hud_release(part)`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes

Gives one part back to StoryForce. The other plugins hear `hud_free`.

| Argument | Type | Rules |
|---|---|---|
| `part` | string | 1 to 15 characters of `a-z` and `0-9`: a part word such as `chat` or `block3`. |

**Returns:** `true` when this plugin held it, `false` when it did not (or no such part);
`false, "editing"` while the HUD editor is open.

**Errors:** *Invalid HUD element*.

### `sf.hud_owner(part)`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes

Who holds a part. Never another plugin's name.

| Argument | Type | Rules |
|---|---|---|
| `part` | string | As `sf.hud_release`. |

**Returns:** `"self"`, `"other"` or `"none"`; or `nil, reason`: `"unknown"` for no such part (the
kind `block` alone is not a part), `"denied"`, `"unavailable"`.

**Errors:** *Invalid HUD element*.

### `sf.hud_supports(part [, key [, value]])`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes

Whether this game knows a part, a key of it, and a value for that key.

| Argument | Type | Rules |
|---|---|---|
| `part` | string | A part word from the table above, or the kind `block` (every block has the same keys). 1 to 15 of `a-z`, `0-9`. |
| `key` | string | Optional: 1 to 24 characters of `a-z`, `0-9` and `_`. |
| `value` | string | Optional, needs `key`: 1 to 64 characters of printable ASCII without `"`, `\`, `^`, `;` or a space. |

**Returns:** `true` when the game knows it (with a value: when the value would be taken exactly as
written, neither skipped nor brought into range; for `src`, when it names a HUD reading);
`"player"` for a key only the player sets; `false` otherwise, and for `input` on a game whose
engine draws the typing line itself. `nil, "unavailable"` without support.

The names that answer `true` in 0.9 are every part in the table above (plus `block`) and, for each,
exactly the keys listed there (the keys marked *player* answer `"player"`).

**Errors:** *Invalid HUD element*; *Invalid HUD key*; *Invalid HUD value*.

### `sf.hud_schema([part])`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes, and against the
instruction budget by size

The layout format this game reads, for building a settings screen.

| Argument | Type | Rules |
|---|---|---|
| `part` | string | Optional: a part word or `block`, as `sf.hud_supports`. |

**Returns:** without a part, `{ version = 1, elements = { { name =, count = }, ... } }`: the 21
kinds, `chat` to `input` with `count` 1 and `block` with `count` 24. With a part,
`{ version = 1, element = part, keys = { ... } }`, one entry per key:

| Field | Type | |
|---|---|---|
| `name` | string | The key. |
| `kind` | string | `"int"`, `"enum"`, `"flag"` (0 or 1), `"text"`, `"colour"`, `"channels"`, `"word"`, `"label"`, `"hex"` or `"path"`. |
| `lo`, `hi` | integers | The range of an `int`; for the other kinds, internal bounds. |
| `words` | table | The words the key accepts, in order (a `colour` key also lists `RRGGBB`). |
| `player` | boolean | Only the player sets it. |

Or `nil, reason`: `"unknown"` for no such part, `"refused"`, `"unavailable"`.

**Errors:** *Invalid HUD element*.

## HUD readings

Any of `self.state`, `scene.clocks` and `game.telemetry`, client. No official plugin calls these
yet; **Custom HUD**'s free blocks show the same readings.

The game names every reading its own HUD draws. Each is in a **group**, and a plugin reads a
group only with its capability:

| Group | Capability | Readings |
|---|---|---|
| `self` | `self.state` | The player's own status (the followed player's while following). |
| `powers` | `self.state` | The Force powers running now. |
| `vehicle` | `self.state` | The vehicle the player rides or pilots. |
| `clock` | `scene.clocks` | The mission clocks a director shows the player. |
| `net` | `game.telemetry` | Frame rate, ping, loss, map and level time. |

Each reading answers four fields: `value`, `max`, `ms` (time left, where that applies) and `text`.
A field a reading does not use is 0 or `""`.

| Reading | Fields |
|---|---|
| `self.name` | `text` the name shown; `value` the player's client number. |
| `self.health`, `self.armor`, `self.force` | `value` the figure, `max` its maximum, `text` the HUD's word for it. |
| `self.ammo` | `value` the ammunition of the weapon in hand, `max` its maximum (0 none), `text` the HUD's word. |
| `self.weapon` | `value` the weapon's number, `text` its name. |
| `self.saber_style` | `value` the saber style, `text` the HUD's word; only with a saber in hand. |
| `self.level` | `value` the character's level. |
| `self.xp` | `value` the XP left to spend, `max` all the character has earned; the player's own only. |
| `self.speed` | `value` the speed over the ground, `max` the player's normal speed (units a second). |
| `self.instance` | `value` the private copy the player is in, 0 for none. |
| `self.cuffed`, `self.blindfolded`, `self.automove` | `value` 1 or 0; the player's own only. |
| `self.downed`, `self.cloaked`, `self.director` | `value` 1 or 0. |
| `self.following` | `value` 1 while following someone, `text` their name. |
| `power.active` | `value` how many Force powers are running. |
| `power.rage_recovery` | `value` 1 and `ms` the time left, only while recovering from rage. |
| `power.heal`, `power.jump`, `power.speed`, `power.push`, `power.pull`, `power.mindtrick`, `power.grip`, `power.lightning`, `power.rage`, `power.protect`, `power.absorb`, `power.team_heal`, `power.team_force`, `power.drain`, `power.sight`, `power.saber_offense`, `power.saber_defense`, `power.saber_throw` | Only while running: `value` its level, `ms` the time left of the player's own timed powers, `text` its name. |
| `vehicle.mounted` | `value` 1 or 0. |
| `vehicle.name` | `text`. |
| `vehicle.hull`, `vehicle.shield`, `vehicle.speed` | `value`, `max` and the HUD's word in `text`; `vehicle.shield` only with a shield. |
| `vehicle.turbo` | `value` the turbo charge in percent (0 while boosting), `max` 100, `text` `"burning"`, `"ready"` or `""`; only with a turbo. |
| `vehicle.role` | `value` 0, 1 or 2, `text` `"pilot"`, `"gunner"` or `"passenger"`. |
| `vehicle.target` | `value` the target's percentage, `text` its figures; only with a target. |
| `vehicle.incoming` | `value` 1 while a missile is incoming. |
| `clock1.title` to `clock4.title` | `text` the clock's title. Clock 1 is the scene's clock, 2 to 4 the others. |
| `clockN.progress` | `value` the progress, `max` the beats. |
| `clockN.beats` | `value` the beats. |
| `clockN.state` | `value` 0 to 3, `text` `"running"`, `"paused"`, `"complete"` or `"cancelled"`. |
| `clockN.deadline` | `ms` the time left to its deadline; only with a deadline. |
| `net.fps` | `value` frames a second. |
| `net.ping` | `value` ping in ms. |
| `net.loss` | `value` packet loss in percent, `max` 100. |
| `net.maptime` | `value` the Home Map's clock in minutes of the day, `max` 1440, `text` `"HH:MM"`. |
| `net.leveltime` | `value` seconds since the map started, `text` `"M:SS"`. |

A plugin that also holds `net.service` reads nothing here while its window is neither shown nor
minimised. The same capabilities bring events with them: `hit`, `gain` and `given` (`self.state`),
`clock` (`scene.clocks`), and `notice` (`chat.notices`), each at most 4 a second of each kind.

### `sf.hud_value(name)`

**Side:** client · **Capability:** any of `self.state`, `scene.clocks`, `game.telemetry` ·
**Counts as a host call:** yes

| Argument | Type | Rules |
|---|---|---|
| `name` | string | 1 to 32 characters of `a-z`, `0-9`, `_` and `.`. |

**Returns:** `{ value =, max =, ms =, text = }`: three integers within 1,000,000,000 either way,
and text of 0 to 63 bytes with no control bytes and no colour codes. Or `nil, reason`.

**Refusals:** `"unknown"` for no such reading; `"denied"` when the plugin lacks the reading's
group capability; `"none"` when there is nothing to show now (not mounted, no clock, dead...);
`"not_shown"` (`net.service`, above); `"refused"`; `"unavailable"`.

**Errors:** *Invalid HUD value name*.

### `sf.hud_values([group])`

**Side:** client · **Capability:** any of `self.state`, `scene.clocks`, `game.telemetry` ·
**Counts as a host call:** yes, and against the instruction budget

The names of the readings this plugin may read, in the order above, at most 128.

| Argument | Type | Rules |
|---|---|---|
| `group` | string | Optional: `"self"`, `"powers"`, `"vehicle"`, `"clock"` or `"net"`. |

**Returns:** a list of names (only the groups the plugin may read), or `nil, "unavailable"`.

**Errors:** *Invalid HUD value group*.

## Chips and console lines

`ui.chip` (`sf.chip`, `sf.tell`, `sf.tell_lines`) and `command.server` (`sf.tell`,
`sf.tell_lines`), server; `ability.define` also grants `sf.tell`. In use in **Animal Influence
Light** (chips), **Average Heighterizer** and **My Room** (console lines).

Both reach players who never installed the plugin. Targets are actor handles of players; bots and
NPCs have no screen.

### `sf.chip(actor, slot, label [, tone [, secs]])`

**Side:** server · **Capability:** `ui.chip` · **Counts as a host call:** yes · **Budget:** 8
`sf.chip` calls an event, clears included

A small status chip on one player's HUD, beside the game's own. Each plugin has 4 slots per player;
**a player shows at most 6 chips from all plugins**. `sf.chip(actor, slot)` clears a slot.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | A player's actor handle. |
| `slot` | integer | 1 to 4. |
| `label` | string or nil | Console text, 1 to 24 characters, no space at either end. It may hold `{force}` once: the player's client replaces it with their own Force points, every frame. Nil clears the slot. |
| `tone` | string or integer | Optional: a tone word, or 1 to 5 (1 `plain`, 2 `accent`, 3 `good`, 4 `bad`, 5 `muted`). Default `plain`. |
| `secs` | integer | Optional, 0 to 3600: above 0 the chip counts down and goes; 0 (the default) until cleared. |

Setting a slot again replaces it; an identical repeat changes nothing.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` when the actor is not a connected human player; `"full"` when the player
already shows 6 chips; `"unavailable"`; `"refused"`.

**Errors:** *Invalid actor handle*; *Invalid chip slot*; *Invalid chip label* (also `{force}` twice);
*Invalid chip tone*; *Invalid chip seconds*; *Chip budget exceeded* past 8 an event.

```lua
sf.chip(actor, 1, "Light {force}", "accent")
sf.chip(actor, 2, "Calm", "good", 30)
```

### `sf.tell(actor, text)`

**Side:** server · **Capability:** any of `command.server`, `ui.chip`, `ability.define` · **Counts
as a host call:** yes · **Budget:** 8 `sf.tell` and `sf.tell_lines` calls an event together ·
**Rate:** 4 a second for each player from this plugin, and 12 a second for each player from all
plugins

One line in one player's console, marked `[plugin: <name>]` with the plugin's name.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | A player's actor handle. |
| `text` | string | Console text, 1 to 200 characters. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` when the actor is not a connected player; `"rate"`; `"refused"`;
`"unavailable"`.

**Errors:** *Invalid actor handle*; *Invalid tell text*; *Tell budget exceeded*.

### `sf.tell_lines(actor, lines)`

**Side:** server · **Capability:** any of `command.server`, `ui.chip` · **Counts as a host call:**
yes · **Budget and rate:** counts as **one** `sf.tell`

Several console lines printed together, in order, each with the plugin's mark. For help texts and
lists.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | A player's actor handle. |
| `lines` | table | A list of 1 to 16 strings (keys exactly 1 to n), each console text of 1 to 200 characters. |

**Returns:** `true`, or `false, reason`.

**Refusals:** as `sf.tell`.

**Errors:** *Invalid actor handle*; *Invalid tell lines*; *Tell budget exceeded*.

## Announcements and lists

`ui.notify`, server. In use in **My Room** and **Turn Tracker**.

Both reach players who never installed the plugin, and each player can turn plugin announcements
and lists off. They hide with the HUD (menus, the scoreboard, cinematics, death), but stay while
following someone.

### `sf.announce(actor, text [, options])`

**Side:** server · **Capability:** `ui.notify` · **Counts as a host call:** yes · **Budget:** 48
`sf.announce` and `sf.list_show` calls an event together · **Rate:** one to the same player from
this plugin every 1.5 seconds

One centred line on one player's screen, with `plugin: <name>` small under it, for a few seconds.
A new announcement, from any plugin, replaces the one showing.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | A player's actor handle. |
| `text` | string | Director text, 1 to 80 characters. |
| `options` | string | Optional: nil, `""`, or space-separated `key=value` words, each key at most once, at most 128 bytes. |

| Option | Values | Default |
|---|---|---|
| `tone` | `plain`, `accent`, `good`, `bad`, `muted` | `plain` |
| `secs` | 1 to 10 (no leading zero) | 3 |
| `sound` | `chime` (a rising chime), `turn` (a short blip), `alert` (a sensor ping), `soft` (a soft tick), `console` (a console tone) | none |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"rate"`; `"none"` when the actor is not a connected human player; `"unknown"` for
another sound name; `"unavailable"`; `"refused"`.

**Errors:** *Invalid actor handle*; *Invalid announce text*; *Invalid announce options* (an unknown
or repeated key, a bad value, or over 128 bytes); *Notify budget exceeded*.

```lua
sf.announce(actor, "Your turn", "tone=accent secs=4 sound=turn")
```

### `sf.list_show(actor, title, rows [, mark])`

**Side:** server · **Capability:** `ui.notify` · **Counts as a host call:** yes · **Budget:**
shared with `sf.announce`, 48 an event · **Rate:** 2 changes a second for each player from this
plugin

A small list in the top-right of one player's HUD, one per plugin per player: a second call
replaces it. The list carries no plugin name. **A player holds lists from at most 4 plugins and
sees at most 2** (their HUD layout can show up to 4), the most recently shown first.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | A player's actor handle. |
| `title` | string | Director text, 1 to 24 characters. |
| `rows` | table | A list of 1 to 12 strings (keys exactly 1 to n), each director text of 1 to 32 characters. |
| `mark` | integer | Optional, 0 to the number of rows: the row drawn highlighted. 0 (the default) is none. |

An identical repeat sends nothing, spends no rate and answers `true`.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"rate"`; `"full"` when the player already holds lists from 4 plugins; `"none"`;
`"unavailable"`; `"refused"`.

**Errors:** *Invalid actor handle*; *Invalid list title*; *Invalid list rows*; *Invalid list
mark*; *Notify budget exceeded*.

### `sf.list_hide(actor)`

**Side:** server · **Capability:** `ui.notify` · **Counts as a host call:** yes

Removes this plugin's list from one player's HUD.

**Returns:** `true`, also when none was shown; or `false, reason`: `"none"` when the actor is not
a connected human player, `"unavailable"`.

**Errors:** *Invalid actor handle*.

## Choice lists

`ui.ask`, server. In use in **My Room**.

A short list of choices on one player's screen, always shown with the plugin's name. It reaches
players who never installed the plugin. One choice list per player at a time, for all plugins.

**Event**

| Event | Arguments | When |
|---|---|---|
| `answer(actor, detail)` | the player's actor handle; `"<id> <n>"`: the ask's id and the row chosen (1 to the number of rows), or 0 | The player chose (`n` 1 or more) or dismissed it (0): that player is the acting player of the event. Also `n` 0, with nobody acting, when it timed out after 60 seconds, the player died or left. Not sent for an ask the plugin cancelled or replaced. |

### `sf.ask(actor, id, title, rows)`

**Side:** server · **Capability:** `ui.ask` · **Counts as a host call:** yes · **Rate:** 2 a second
to each player, from all plugins together (an ask made while handling that player's own `answer`
is not counted)

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | A player's actor handle. |
| `id` | string | 1 to 16 characters of `a-z`, `0-9` and `_`: comes back in `answer`. |
| `title` | string | Director text, 1 to 32 characters. |
| `rows` | table | A list of 1 to 8 strings (keys exactly 1 to n), each director text of 1 to 40 characters. |

A second ask by the same plugin replaces its own open one. It closes when the player chooses,
dismisses it, dies, or after 60 seconds.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` when the actor is not a connected human player; `"full"` while another
plugin's choice list is open for that player; `"busy"` while the player is dead; `"rate"` past the
rate, or within 2 seconds of the player dismissing this plugin's last choice list unless they have
acted since (a command, a message, a Use at a doorway); `"refused"`; `"unavailable"`.

**Errors:** *Invalid actor handle*; *Invalid ask id*; *Invalid ask title*; *Invalid ask rows*.

```lua
sf.ask(actor, "door", "Where to?", { "My room", "Shared rooms" })
-- server event
answer = function(actor, detail)
    local f = sf.split(detail, " ")
    if f[1] == "door" and f[2] == "1" then enter(actor) end
end,
```

### `sf.ask_cancel(actor)`

**Side:** server · **Capability:** `ui.ask` · **Counts as a host call:** yes

Closes this plugin's open choice list for that player, silently (no `answer`).

**Returns:** `true`, also when none was open; or `false, "none"` when the actor is not a player.

**Errors:** *Invalid actor handle*.

## Tags and spots

`actor.tag`, server. In use in **Instruments** and **Turn Tracker**.

A **tag** is a small label that floats over a player's or NPC's head, or at a spot, for every
player who can see that body, installed or not. It is hidden exactly when the body is (cloaked,
Mind Tricked, not drawn). One tag per target per plugin: a second put replaces it. **Each plugin
may hold 32 tags, and the server 64 from all plugins.**

A **spot** is a fixed place a tag can sit on: pinned where the acting player stands or aims, never
at coordinates the plugin chooses, and no coordinate is ever returned. A spot handle looks like
`s3_17`. Each plugin may hold 16 spots; they go when the plugin stops or the map changes.

**Counting tags.** The game counts a target's tag from the first successful put until a clear of
it (or of everything), the end of its `secs`, or a `"none"` answer to a put or clear of that
target. The tag of an actor who leaves disappears, but its count stays until the plugin clears or
puts it again and hears `"none"`: a plugin that tags actors should clear departed ones, or it
meets `"full"`.

**Tag options** (a string of space-separated `key=value` words, each key at most once, at most
128 bytes):

| Option | Values | Default |
|---|---|---|
| `tone` | `plain`, `accent`, `good`, `bad`, `muted` | `plain` |
| `icon` | `arrow`, `star`, `dot`, `ring`, `flag`, `skull`, `hourglass`, `eye`, `bolt`, `shield`, `heart`, `cross`, `check`, `question`, `exclaim`, `crown` | none |
| `art` | A sprite name from this plugin's own `atlas.txt` (1 to 24 of `a-z`, `0-9`, `_`). Drawn in place of the icon only for players who have the plugin installed and turned on; everyone else sees the icon, or the text alone. | none |
| `size` | `small`, `normal`, `large` | `normal` |
| `secs` | 0 to 3600 (no leading zero): above 0 the tag goes after that many seconds | 0 (until cleared) |

### `sf.tag_put(target, text [, options])`

**Side:** server · **Capability:** `actor.tag` · **Counts as a host call:** yes · **Budget:** 40
`sf.tag_put` calls an event

| Argument | Type | Rules |
|---|---|---|
| `target` | string | An actor handle (player or NPC), or a spot of this plugin. |
| `text` | string | Director text, 0 to 8 characters. `""` shows the icon or art alone. |
| `options` | string | Optional: nil, `""` or the options above. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` for an actor who is gone or a spot that is not a live spot of this plugin;
`"full"` past 32 tags for this plugin, 64 on the server, or when the server has no room; `"unknown"`
for an icon or art name that does not exist; `"unavailable"`; `"refused"`.

**Errors:** *Invalid tag target* (neither an actor nor a spot handle); *Invalid tag text* (also
`""` with no icon and no art); *Invalid tag options*; *Tag budget exceeded*.

```lua
local ok, why = sf.tag_put(actor, "NEXT", "tone=accent icon=arrow secs=30")
if not ok and why == "none" then forget(actor) end
```

### `sf.tag_clear([target])`

**Side:** server · **Capability:** `actor.tag` · **Counts as a host call:** yes

Removes this plugin's tag from a target; `sf.tag_clear()` removes every tag of this plugin.

| Argument | Type | Rules |
|---|---|---|
| `target` | string | Optional: an actor or spot handle. Leave it out entirely to clear everything: `nil` raises. |

**Returns:** `true`, also when the target had none; or `false, reason`: `"none"` for an actor who
is gone or a spot that is not this plugin's (its count is freed), `"unavailable"`, `"refused"`.

**Errors:** *Invalid tag target*.

### `sf.spot_pin(where)`

**Side:** server · **Capability:** `actor.tag` · **Counts as a host call:** yes · **Acting:** needs
an acting player

Pins a spot where the acting player stands (`"here"`, at their feet) or aims (`"aim"`, where their
crosshair meets the world, within 4,096 units). The aim passes through players and things drawn for
nobody, so a spot is always on the world or a visible object.

| Argument | Type | Rules |
|---|---|---|
| `where` | string | `"here"` or `"aim"`. |

**Returns:** a spot handle, or `nil, reason`.

**Refusals:** `"full"` past 16 spots; `"denied"` with no acting player, or one who is hidden from
anyone (cloaked, not drawn, Mind Tricking); `"unavailable"` when they are not in the world, during
the intermission, or aiming while controlling another body; `"none"` when the aim meets nothing
(or the sky); `"refused"`.

**Errors:** *Invalid place*.

### `sf.spot_clear(spot)`

**Side:** server · **Capability:** `actor.tag` · **Counts as a host call:** yes

Removes a spot of this plugin, and its tag with it.

| Argument | Type | Rules |
|---|---|---|
| `spot` | string | A spot handle. |

**Returns:** `true`, or `false, reason`: `"none"` when it is not a live spot of this plugin,
`"unavailable"`, `"refused"`.

**Errors:** *Invalid spot*.

## World markers

`world.markers`, server. No official plugin uses it yet.

A marker is a small diamond in the world with a label and the distance above it and the plugin's
name below it, shown to players who use the plugin. A plugin can never place one at a position it
chose: only where the calling player stands or aims, at that moment, and it does not move
afterwards. Each plugin may hold 8 markers. A player's game draws at most 16 at once (the nearest),
hides them with the HUD, and each player can turn plugin markers off. A marker shows only to
viewers in the same room (instance) it was placed in.

A marker ends at its time, when cleared, when the plugin stops (or the map changes), and for one
viewer when that viewer's connection to the plugin ends.

### `sf.marker_put(peer, id, spec)`

**Side:** server · **Capability:** `world.markers` · **Counts as a host call:** yes · **Rate:** one
a second for each peer · **Only for the sender:** `peer` must be the player whose `message` is
being handled

Creates marker `id`, or replaces it (place, label, viewers and time).

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The connection handle of the player whose `message` this is. |
| `id` | string | 1 to 16 characters of `a-z`, `0-9` and `_`. |
| `spec` | table | The keys below; any other key, or a key that is not a string, raises. |

| Key | Type | Rules | Default |
|---|---|---|---|
| `label` | string | Required: 1 to 32 characters of director text. | |
| `where` | string | `"here"` (the player's feet) or `"aim"` (where their crosshair meets the world, within 4,096 units). | `"here"` |
| `tone` | string | A tone word. | `"plain"` |
| `seconds` | integer | 1 to 3600. | 300 |
| `to` | table | A list of 1 to 32 peer handles (keys exactly 1 to n, no repeats). Only those with a live connection to the plugin, in the same room, see it. | Everyone using the plugin, including later arrivals. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` outside that peer's own `message`, or when the player is hidden from
anyone (cloaked, not drawn, Mind Tricking); `"rate"`; `"full"` past 8 markers; `"none"` when the aim
meets nothing, or no listed viewer qualifies; `"unavailable"` when the player is not in the world,
during the intermission, or aiming while controlling another body; `"refused"`.

**Errors:** *Invalid connection handle*; *Invalid marker id*; *Invalid marker spec*; *Invalid
marker place*; *Invalid marker label*; *Invalid marker tone*; *Invalid marker seconds*; *Invalid
marker viewers*.

```lua
message = function(peer, payload)
    if payload == "mark" then
        sf.marker_put(peer, "rally", { label = "Rally here", where = "aim", tone = "accent", seconds = 120 })
    end
end,
```

### `sf.marker_clear([id])`

**Side:** server · **Capability:** `world.markers` · **Counts as a host call:** yes

Removes one marker of this plugin, or all of them with no id. Allowed from any event.

**Returns:** `true`, also when there was none; or `false, "refused"`.

**Errors:** *Invalid marker id*.

## Beacons

`world.beacons`, server. No official plugin uses it yet.

A beacon is a looping glow at a point on the map, so players can see something is there. Points
come from a director's placement ([`sf.point_capture`](world.md#sfpoint_capturepeer-where),
[`sf.place_point`](world.md#sfplace_pointkey--spec)) or the plugin's own saved data. Each plugin may hold 16 beacons, and the **server 16 from all plugins**. Changes reach
players at most twice a second. Beacons go when the plugin stops: set them again when it starts.

**Map names** are the map's canonical name: lower case, without `maps/` and `.bsp`, 1 to 48
characters of `a-z`, `0-9`, `_`, `/` and `-` (for example `mp/ffa3`).

### `sf.beacon_set(key, map, x, y, z, kind [, audience])`

**Side:** server · **Capability:** `world.beacons` · **Counts as a host call:** yes

Shows a beacon, or moves or restyles the one with this key. An unchanged repeat sends nothing.

| Argument | Type | Rules |
|---|---|---|
| `key` | string | 1 to 24 characters of `a-z`, `0-9` and `_`, unique within the plugin. |
| `map` | string | A canonical map name; it must be the map now loaded. |
| `x`, `y`, `z` | integers | -131,072 to 131,072. Lua integers: a float such as `2.0` raises (use `math.floor`). |
| `kind` | string | `"sense"` (blue motes) or `"gold"` (the same, golden). |
| `audience` | string | Optional: `"plugin"` (the default: players using this plugin) or `"all"` (every player). |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"unavailable"` when `map` is not the loaded map; `"full"` past 16 for this plugin or
the server; `"none"`; `"refused"`.

**Errors:** *Expected key, map, three coordinates, kind and an optional audience* (not 6 or 7
arguments); *Invalid beacon key*; *Invalid beacon map*; *Expected field item integer* (a coordinate
that is not an integer); *Invalid field item integer* (out of range); *Invalid beacon kind*;
*Invalid beacon audience*.

### `sf.beacon_clear([key])`

**Side:** server · **Capability:** `world.beacons` · **Counts as a host call:** yes

Removes one beacon of this plugin, or all of them with no key (or nil).

**Returns:** `true`.

**Errors:** *Expected at most a key*; *Invalid beacon key*.

## Use points

`world.use`, server. No official plugin uses it yet.

A use point gives players the game's own prompt, **Press Use to** *verb*, at a point on the map.
A player sees it when they are alive, not a spectator and not in a private copy of an area, are
within the point's radius of their eye, are looking towards it (within about 37 degrees of the
centre of the view) and have a clear line to it. When several points qualify, the one nearest the
centre of the view wins. The prompt is checked ten times a second. Each plugin may hold 16
points, and the server 32 from all plugins. Points go when the plugin stops.

Each point has an **audience**, which decides who is offered the prompt and where the press goes:

| Audience | Who sees the prompt | The press raises |
|---|---|---|
| `"plugin"` (the default) | Players with a live connection to this plugin | `use(key)` in that player's **client** half, which must declare `ui.scene` to receive it |
| `"all"` (new in 0.9.1) | Every player, with or without the plugin | `use(actor, key)` in the **server** half, with the presser as the acting actor |

**Events**

| Event | Arguments | When |
|---|---|---|
| `use(key, detail)` (client) | the point's key; `""` | The player made a fresh Use press at a `"plugin"` point while the prompt was on screen and nothing else held the input. It counts as the player's own input: the handler may open a window. |
| `use(actor, key)` (server) | the presser's actor handle; the point's key | A player pressed Use at an `"all"` point. The server takes the press only when that point is the prompt it last showed that player and they still qualify for it; at most 2 a second from one player. See [events](../events.md#useactor-key). |

### `sf.use_point_set(key, map, x, y, z, verb [, radius [, audience]])`

**Side:** server · **Capability:** `world.use` · **Counts as a host call:** yes

Creates a use point, or changes the one with this key (players already shown it see the new verb).

| Argument | Type | Rules |
|---|---|---|
| `key` | string | 1 to 24 characters of `a-z`, `0-9` and `_`, unique within the plugin. |
| `map` | string | A canonical map name (see [Beacons](#beacons)); it must be the map now loaded. |
| `x`, `y`, `z` | integers | -131,072 to 131,072. Lua integers: a float such as `2.0` raises. |
| `verb` | string | 1 to 24 characters of `a-z`, `0-9`, space, `'` and `-`, no space at either end. |
| `radius` | integer or nil | Optional, 32 to 256 units from the eye, a Lua integer. Default 96; `nil` is the default too, to reach `audience`. |
| `audience` | string | Optional, **new in 0.9.1**: `"plugin"` or `"all"` (see the table above). A new point starts as `"plugin"`. Setting a point again without it keeps the audience the point has. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"unavailable"` when `map` is not the loaded map; `"full"` past 16 for this plugin or
32 on the server; `"none"`; `"refused"`.

**Errors:** *Expected key, map, three coordinates, verb and an optional radius and audience* (not 6
to 8 arguments); *Invalid beacon key*; *Invalid use map*; *Expected field item integer*; *Invalid
field item integer* (a coordinate or radius out of range); *Invalid use verb*; *Invalid use
audience* (any other word).

On StoryForce 0.9 the call takes 6 or 7 arguments, and an eighth stops the plugin: see
[What 0.9.1 added](../compatibility.md#what-091-added) for the test.

```lua
-- server: a point for players who run the plugin
sf.use_point_set("console", map, x, y, z, "read the console")
-- client (declares ui.scene)
use = function(key) if key == "console" then sf.scene(console_window()) end end,
```

```lua
-- server: a point for every player (0.9.1)
sf.use_point_set("crate", map, x, y, z, "take a crate", nil, "all")

return {
    use = function(actor, key)
        if key == "crate" then give_crate(actor) end
    end,
}
```

### `sf.use_point_clear([key])`

**Side:** server · **Capability:** `world.use` · **Counts as a host call:** yes

Removes one use point of this plugin, or all of them with no key (or nil).

**Returns:** `true`.

**Errors:** *Expected at most a key*; *Invalid beacon key*.

## Displays

`world.display`, server. In use in **Holo Table**.

A display is a flat screen a director placed in the world. A plugin can show a board, or a still
picture of one of its windows, on it, to everyone in the display's room, including players without
the plugin. A display handle looks like `d12_345` (`d`, the display's number 1 to 9999, `_`, a
serial): a display removed and placed again is a new handle.

**Event**

| Event | Arguments | When |
|---|---|---|
| `display(handle, why)` | the handle; `"gone"`, `"taken"` or `"released"` | To the plugin holding it. `gone`: the display was removed. `taken`: a director cleared, locked or tested it. `released`: the presenter left, changed room or walked more than 3,072 units away. Not sent for the plugin's own `sf.display_release`. |

After `taken` or `released`, the plugin must call `sf.display_near` again before it can show on
that display. Displays the plugin holds go back to idle when it stops.

### `sf.display_near(peer)`

**Side:** server · **Capability:** `world.display` · **Counts as a host call:** yes · **Acting:**
`peer` must be the acting player

The nearest display within 768 units of that player, in the same room, not locked by a director.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A connection handle, or a player's actor handle (the typist of a server command). |

**Returns:** a display handle, or `nil, reason`.

**Refusals:** `"denied"` when the peer is not the acting player, or every display in reach is
locked by a director; `"none"` when there is none in reach; `"unavailable"`; `"refused"`.

**Errors:** *Invalid connection handle*.

### `sf.display_show(handle, document)`

**Side:** server · **Capability:** `world.display` · **Counts as a host call:** yes

Shows a document on a display. The **first** show binds the display to this plugin, with the
acting player as its presenter (they must be in the same room and within 768 units, and the display
not locked); later shows by the same plugin need nobody acting. Cheap to call on every edit: the
game keeps only the newest document and sends at most one a second per display.

| Argument | Type | Rules |
|---|---|---|
| `handle` | string | A display handle. |
| `document` | string | A board document (up to 8,192 bytes, as the board calls take it), or a window document starting `SCN1` and a newline (up to 16,384 bytes, [windows.md](../windows.md)). A window shows as a still picture with the plugin's art; lists and sliders need no `ui.widgets` here. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"invalid"` for a document that cannot be shown (too long, or not a valid board or
window); `"gone"` when the display no longer exists; `"busy"` while another plugin, or a director's
test picture, holds it; `"denied"` for a first show with nobody acting, the presenter out of reach or
in another room, a director lock, or after losing the display until `sf.display_near` is called
again; `"unavailable"`.

**Errors:** *Invalid display* (not a handle); *Invalid board document* (not a string); *Out of
memory*.

```lua
local d, why = sf.display_near(peer)          -- in that player's own message
if d then sf.display_show(d, board_text) end
```

### `sf.display_ping(handle, x, y [, label])`

**Side:** server · **Capability:** `world.display` · **Counts as a host call:** yes · **Rate:** 2 a
second per display

A ping on a board this plugin shows, at board coordinates.

| Argument | Type | Rules |
|---|---|---|
| `handle` | string | A display handle this plugin holds. |
| `x`, `y` | integers | 0 to 1000. |
| `label` | string | Optional: 0 to 20 characters of `A-Z`, `a-z`, `0-9`, space, `_`, `.` and `-`, with at least one non-space when not empty. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"busy"` when this plugin does not hold the display; `"gone"`; `"rate"`; `"invalid"`;
`"unavailable"`.

**Errors:** *Invalid display*; *Invalid display ping* (coordinates or label).

### `sf.display_release(handle)`

**Side:** server · **Capability:** `world.display` · **Counts as a host call:** yes

Lets go of a display: it goes back to idle for everyone.

**Returns:** `true`, also when this plugin did not hold it but it exists; or `false, "gone"`;
`false, "unavailable"`.

**Errors:** *Invalid display*.

### `sf.display_supports(kind)`

**Side:** server · **Capability:** `world.display` · **Counts as a host call:** yes

Whether this game shows a kind of document on displays.

| Argument | Type | Rules |
|---|---|---|
| `kind` | string | Any text. |

**Returns:** `true` for exactly `"board"` and `"scene"` (a window) in 0.9, `false` for anything
else.

**Errors:** no argument, or one that is neither a string nor a number, raises a Lua argument error.

## Scene notes

`scene.data`, server. In use in **Tracker**.

A plugin can keep one small note, up to 2,048 bytes, in the director's current **scene**: it is
saved with the scene and comes back when the scene loads. All plugins' notes in one scene share
32,768 bytes, and a scene holds notes for at most 128 plugins.

The **scene epoch** is a number that changes whenever the scene is replaced (a scene loads, the
plugins start, or the server operator clears this plugin's note). Pass it to `sf.scene_put` so a
note written for one scene never lands in the next.

**Event**

| Event | Arguments | When |
|---|---|---|
| `scene_load(text, detail)` | the plugin's note in the scene just loaded (`""` when it has none); `""` | After a scene loads, and when the operator clears this plugin's note. A plugin that starts after the map's scene loaded hears it too. |

### `sf.scene_put(text [, epoch])`

**Side:** server · **Capability:** `scene.data` · **Counts as a host call:** yes · **Budget:** one an
event

Writes this plugin's note into the current scene; `""` removes it. An unchanged note is accepted
and does nothing.

| Argument | Type | Rules |
|---|---|---|
| `text` | string | 0 to 2,048 bytes; no control bytes except newline, no byte 127. |
| `epoch` | integer | Optional, a Lua integer of 1 or more: write only if the scene epoch is still this. Leave it out to write whatever the epoch; `nil` (or a float such as `7.0`) raises. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"busy"` while a scene is being replaced; `"stale"` when `epoch` no longer matches;
`"full"` past the scene's 32,768 bytes or 128 plugins; `"refused"`; `"unavailable"`.

**Errors:** *Invalid scene data* (not one or two arguments, not a string, too long, or a forbidden
byte); *Invalid scene epoch* (not a Lua integer of 1 or more, `nil` included); *Scene data budget exceeded* on a
second write in one event (a call refused for its epoch does not count).

```lua
local epoch = sf.scene_epoch()   -- nil while a scene is being replaced
-- ... later, when the director changes something
if epoch then
    local ok, why = sf.scene_put(encode(layout), epoch)
    if why == "stale" then layout = decode(sf.scene_get() or "") end
end
```

### `sf.scene_get()`

**Side:** server · **Capability:** `scene.data` · **Counts as a host call:** yes

**Returns:** this plugin's note in the current scene as it stands now, or `nil` when it has none.

### `sf.scene_epoch()`

**Side:** server · **Capability:** `scene.data` · **Counts as a host call:** yes

**Returns:** the current scene epoch, a whole number of 1 or more, or `nil` while a scene is being
replaced.

## Budgets and rates at a glance

**Per event.** Past any of these the plugin stops.

| Limit | Calls |
|---|---|
| 32 calls to the game an event (client), 64 (server) | Every call on this page. |
| 8 an event | `sf.chip` (clears included). |
| 8 an event, together | `sf.tell`, `sf.tell_lines`. |
| 40 an event | `sf.tag_put`. |
| 48 an event, together | `sf.announce`, `sf.list_show`. |
| 1 an event | `sf.scene_put`. |

**Over time.** Past these the call answers `"rate"` (or the game paces it, where said).

| Call | Rate |
|---|---|
| `sf.hud`, `sf.item_hud` | 2 writes a second per plugin; clears are free. |
| `sf.callout` | 2 a second per plugin; 4 in flight from all plugins (`"full"`). |
| `sf.item_instrument_pulse` | One per 200 ms per plugin. |
| `sf.hud_layout` | 2 a second per plugin. |
| `sf.tell`, `sf.tell_lines` | 4 a second per player from one plugin; 12 a second per player from all plugins. |
| `sf.announce` | One per 1.5 seconds per player from one plugin. |
| `sf.list_show` | 2 changes a second per player from one plugin. |
| `sf.ask` | 2 a second per player from all plugins; 2 seconds after a dismissal. |
| `sf.marker_put` | One a second per peer. |
| `sf.display_ping` | 2 a second per display. |
| `sf.display_show` | Never refused for speed: at most one document a second per display is sent. |
| `sf.beacon_set` | Never refused for speed: changes are sent at most twice a second. |
| `sf.notice` | No rate: each notice replaces the last. |

**At once.**

| What | Limit |
|---|---|
| Custom windows on screen | 1, for all plugins. |
| HUD lines shown | 3 (up to 5 with the player's HUD layout). |
| Instruments | 2, for all plugins. |
| Chips | 4 slots per plugin per player; 6 shown per player. |
| Announcements | 1 per player; a new one replaces it. |
| Lists | 1 per plugin per player; 4 held and 2 shown per player (up to 4 with the HUD layout). |
| Choice lists | 1 per player, for all plugins. |
| Tags | 32 per plugin; 64 on the server. |
| Spots | 16 per plugin. |
| Markers | 8 per plugin; 16 drawn per player. |
| Beacons | 16 per plugin; 16 on the server. |
| Use points | 16 per plugin; 32 on the server. |
| Camera previews | 16 bindings. |
| Scene notes | 2,048 bytes per plugin; 32,768 bytes and 128 plugins per scene. |

See also: [the guide](../../README.md) for events and limits in general, [events.md](../events.md)
for every event, [options.md](../options.md) for the option strings and settings tables,
[limits.md](../limits.md) for every limit in one place, and
[plugin-capabilities.md](../../../plugin-capabilities.md) for every capability and the words
players see. The official plugins' Lua is in [plugins](../../../plugins/).

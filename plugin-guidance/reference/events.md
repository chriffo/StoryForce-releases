# Events

Every event the game can send to a plugin in StoryForce 0.9, on both halves: what each one
carries, which capability brings it, when it fires and how long its handler may run.

Each script returns a table of handlers (see *Scripts and events* in the
[guide](../README.md)). An event whose handler is missing is skipped; nothing else happens.

**Contents**

- [How a handler is called](#how-a-handler-is-called)
- [Time limits](#time-limits)
- [Events that may open a window](#events-that-may-open-a-window)
- [Client events](#client-events), then [each in detail](#client-event-details)
- [Server events](#server-events), then [each in detail](#server-event-details)
- [Order and lifecycle](#order-and-lifecycle)

## How a handler is called

- **Every handler gets exactly two strings.** The game calls `handler(value, detail)`. An event
  with nothing to say passes `""`. So `open()` is really `open("", "")`, and you may declare
  fewer parameters than that. Numbers arrive as decimal text: use `tonumber`.
- **The headings below name the two arguments.** A heading `chat(text, detail)` means the first
  argument is the line's text and the second is the packed detail. Where an event names only a
  first argument, the second is always `""`. Where the first is always `""`, the heading shows
  `_`.
- **A handler must be a function.** Any other value under an event's name stops the plugin when
  that event arrives. What a handler returns is ignored.
- **The game looks the handler up each time.** It reads the name from the table your script
  returned, at the moment the event fires.
- **Events never run inside each other.** Anything that happens while a handler runs (a dialog
  closing, a timer falling due, a player leaving) is held and delivered after the handler
  returns, usually on a later frame. A few exceptions drop instead, and say so below.
- **No capability, no event.** An event that needs a capability your half did not declare is
  simply never delivered. It is not an error.
- **The shapes below are what the game sends.** It builds every argument in the form each entry
  describes, and for most events checks the form again before delivery, refusing one that breaks
  it. Text a person typed or chose (`message`, chat lines, `text`, `command`, names) is theirs:
  clean it with `sf.clean` before you show it.
- **Splitting packed fields.** Several events pack fields into one string separated by spaces
  (or commas, or `|`). Split with `sf.split(text, sep, max)`. When only the LAST field may
  contain the separator, pass the field count as `max`: the last piece then holds the rest
  unsplit.

```lua
local f = sf.split("say basic hello there", " ", 3)
-- f[1] = "say", f[2] = "basic", f[3] = "hello there"
```

## Time limits

Each event, and the script's first run, has a wall-clock limit. Going past it stops that half
with an error ending *Plugin time budget exceeded*.

| Half | Event | Limit |
|---|---|---|
| Client | `timer`, `key`, `chat`, `chat_click` | 20 ms |
| Client | `message` | 50 ms |
| Client | The first run, `migrate` and every other client event | 250 ms |
| Server | The first run and every server event | 50 ms |

- **Database time is given back.** Time the game spends answering `sf.data` calls and
  `sf.player_info` is added back to the event's limit, up to 200 ms per event.
- **Slow events on the client.** A `timer`, `key`, `chat`, `chat_click` or `message` event that
  runs for half its limit or more (10 ms, or 25 ms for `message`) earns a strike, at most one a
  frame. Five strikes with no gap of more than 10 seconds between them stop the client half with
  *its timer, key, chat or message events kept running too long*. A quiet 10 seconds clears them.
- **The other per-event limits** apply to every event too: 100,000 Lua instructions, 32 calls to
  the game on the client and 64 on the server, 48 data reads and 8 data writes, and 4 MiB of
  memory for the half. See [Limits](limits.md) and *Saving data* in the [guide](../README.md).

## Events that may open a window

A client half may open or bring back a window (`sf.panel`, `sf.menu`, `sf.scene`, a board, the
pose studio) only while handling an event that comes from the player's own input. In every other
event the same call only refreshes a window that is already up. See
[Windows](windows.md#opening-refreshing-and-closing).

| Event | Own input | Notes |
|---|---|---|
| `open` | yes | |
| `action` | yes | The only event in which the action-only calls work (see [`action`](#actionid-detail)). |
| `command` | yes | Not `action`: the action-only calls raise. |
| `chat_click` | yes | Not `action`: the action-only calls raise. |
| `use` | yes | Not `action`: the action-only calls raise. |
| everything else | no | Refresh only. A message from the server can never pop a window up. |

`sf.chat_compose` works in `action`, `command` and `chat_click`, and answers `false, "denied"`
elsewhere.

The server half has no windows. Its equivalent is the **acting actor**: the player on whose
behalf certain calls act. Only `message` (the sender), the server `command` (the player who typed
it), `answer` (the player who chose or dismissed), some `npc_spawned` events (the director who
spawned the NPC) and the server `use` (the player who pressed) have one. For the last four the
game checks, when the event is delivered, that the same player is still connected. Every other
server event has none.

## Client events

| Event | Arguments | Capability | When |
|---|---|---|---|
| [`open`](#open) | none | none | The player opened the plugin. |
| [`action`](#actionid-detail) | `id`, `detail` | none | The player pressed something in its window. |
| [`close`](#close) | none | none | Its window closed. |
| [`message`](#messagepayload) | `payload` | none (a server half) | The server half sent a message. |
| [`session`](#sessionstate) | `"up"` | `net.server` | The connection to the server half went live. |
| [`migrate`](#migratefrom-to) | `from`, `to` | `storage.local` | The manifest's `data_version` changed. |
| [`timer`](#timerid) | `id` | `clock.timer` | A timer set with `sf.timer` fell due. |
| [`key`](#keyname-state) | `name`, `state` | `ui.keys` | The player pressed or released a key over its window. |
| [`command`](#commandtext) | `text` | `ui.command` | The player ran `plugin do <id> <text>`, or typed one of its own verbs. |
| [`chat`](#chattext-detail) | `text`, `detail` | `chat.read` | A chat line is about to enter the chat box. |
| [`chat_click`](#chat_clicktext-detail) | `text`, `detail` | `chat.read` | The player clicked a chat line in pick mode. |
| [`self_spawn`](#self_spawn) | none | `self.state` | The player spawned. |
| [`self_death`](#self_death) | none | `self.state` | The player died. |
| [`self_character`](#self_characterslug-name) | `slug`, `name` | `self.state` | The player's character or name changed, and once at start. |
| [`hit`](#hitcount) | `count` | `self.state` | The player's attacks landed. |
| [`gain`](#gainamount-reason) | `amount`, `reason` | `self.state` | The player gained or lost XP. |
| [`given`](#givenitem-detail) | `item`, `detail` | `self.state` | The player was given an item. |
| [`notice`](#noticetext-detail) | `text`, `detail` | `chat.notices` | A centred notice appeared. |
| [`clock`](#clockid-detail) | `id`, `detail` | `scene.clocks` | A director's mission clock changed. |
| [`focus`](#focusstate) | `state` | `self.focus` | The game window's focus changed, and once at start. |
| [`players`](#players) | none | `players.names` | Who is connected, or what one of them is called, changed. New in 0.9.1. |
| [`text`](#textid-text) | `id`, `text` | `ui.input` | The player submitted an `sf.input` dialog. |
| [`text_cancel`](#text_cancelid) | `id` | `ui.input` | The player cancelled it. |
| [`emote_pick`](#emote_pickid-name) | `id`, `name` | `ui.input` | The player chose an emote in `sf.emote_pick`. |
| [`emote_pick_cancel`](#emote_pick_cancelid) | `id` | `ui.input` | The emote picker closed without a choice. |
| [`model_pick`](#model_pickid-model) | `id`, `model` | `ui.input` | The player chose a model in `sf.model_pick`. |
| [`model_pick_cancel`](#model_pick_cancelid) | `id` | `ui.input` | The model picker closed without a choice. |
| [`sound_pick`](#sound_pickid-path) | `id`, `path` | `ui.sound` | The player chose a sound in `sf.sound_pick`. |
| [`sound_pick_cancel`](#sound_pick_cancelid) | `id` | `ui.sound` | The sound browser closed without a choice. |
| [`file_pick`](#file_pickname-size) | `name`, `size` | `file.pick` | The player picked a file in `sf.file_pick`. |
| [`file_pick_cancel`](#file_pick_cancelreason) | `reason` | `file.pick` | The file picker ended without a usable file. |
| [`prop_adjust`](#prop_adjustkey-value) | `key`, `value` | `prop.adjust` | The player saved a prop placement. |
| [`prop_adjust_end`](#prop_adjust_endkey) | `key` | `prop.adjust` | The prop editor or browser closed. |
| [`map_pick`](#map_pickid-map) | `id`, `map` | `map.catalog` | The player chose a map in `sf.map_pick`. |
| [`map_pick_cancel`](#map_pick_cancelid) | `id` | `map.catalog` | The map list closed without a choice. |
| [`chart_map`](#chart_mapmap-state) | `map`, `state` | `map.layout` | A map `sf.chart_map` was loading is now known. |
| [`chart_ready`](#chart_readymap) | `map` | `map.layout` | The chart on its board has been scanned. |
| [`place`](#placekey-detail) | `key`, `detail` | `ui.scene` | The player placed something in the placement editor. |
| [`place_cancel`](#place_cancelkey) | `key` | `ui.scene` | The placement editor closed without placing. |
| [`use`](#usekey) | `key` | `ui.scene` | The player pressed Use at one of its use points (a point for the plugin's own players). |
| [`canvas`](#canvaskind-detail) | `kind`, `detail` | `ui.board` | The player made a gesture on its board. |
| [`capture`](#captureticket-result) | `ticket`, `result` | `capture.clean` | A clean screenshot finished. |
| [`import`](#importdata) | `data` | `presets.exchange` | The player picked a preset file to import. |
| [`import_cancel`](#import_cancel) | none | `presets.exchange` | The import picker closed without a file. |
| [`context_changed`](#context_changed) | none | `anim.preview` | The player's pose context changed. |
| [`studio`](#studiokind-detail) | `kind`, `detail` | `anim.studio` | Something happened in the pose studio. |
| [`media`](#mediahandle-state) | `handle`, `state` | `media.playback` | A media session changed state. |
| [`media_pick`](#media_picktoken-name) | `token`, `name` | `media.playback` | The player picked a media file. |
| [`media_cancel`](#media_cancel) | none | `media.playback` | The media picker closed without a file. |
| [`service`](#servicekind-detail) | `kind`, `detail` | `net.service` | Something happened with the plugin's site. |
| [`hud_layout`](#hud_layoutlayout-report) | `layout`, `report` | `ui.hudlayout` | The HUD editor closed with its layout changed. |
| [`hud_edit`](#hud_editstate) | `"closed"` | `ui.hudlayout` | The HUD editor closed. |
| [`hud_free`](#hud_freeparts) | `parts` | `ui.hudlayout` | HUD parts another plugin held are free. |

## Client event details

### `open()`

**Half:** client · **Capability:** none · **Time limit:** 250 ms · **Own input:** yes

The player opened the plugin: **OPEN** in the plugin manager, `plugin open <id>` typed or bound
to a key, or the plugin's row in the ESC menu (`ui.entry`). Show your window here. It is also how
a minimised window comes back: send your window again in `open` and it is restored.

The player sees a notice instead, and the event is not sent, when the plugin is turned off, not
allowed on this server, or stopped.

### `action(id, detail)`

**Half:** client · **Capability:** none · **Time limit:** 250 ms · **Own input:** yes

The player pressed a button, sprite or control in the plugin's window.

| Argument | Type | Contents |
|---|---|---|
| `id` | string | The id your window gave the button or control. |
| `detail` | string | `""` for a button, menu item or sprite; what a widget reports otherwise (below). At most 64 bytes. |

What `detail` holds (widgets need `ui.widgets`):

| The player used | `id` | `detail` |
|---|---|---|
| A button, menu item or sprite | the button's id | `""` |
| A list row (not one of its buttons) | the list's key | `"row <n> <rev>"` |
| A button on a list row | the button's action | `"<listkey> <n> <rev>"` |
| A toggle | its action | `"on"` or `"off"`: the NEW state |
| A slider (on release, if it moved; a live slider also while it is dragged) | its action | `"<value>"`, a whole number 0 to 1,000,000 |

`n` is the 1-based row (1 to 256), `rev` the list's `rev` from the window the click was made on
(0 to 999,999,999). All numbers are plain decimals. The game refuses any other shape.

```lua
action = function(id, detail)
    local f = sf.split(detail, " ")
    if f[1] == "row" then
        local row, rev = tonumber(f[2]), tonumber(f[3])
        if rev ~= myRev then return end   -- the list changed since the click
    end
end
```

- **A panel or menu closes before `action` runs.** Call `sf.panel` or `sf.menu` again in the
  handler to keep it up. A scene stays up: refresh it in place.
- **Scene clicks** are delivered once a frame, up to 8 a frame. A click on a scene that has since
  been minimised, closed or replaced is dropped, as are clicks while a placement editor, the
  prop editor or prop browser, or a site window is open.
- **Action-only calls.** These raise an error anywhere but `action`: `sf.input`, `sf.capture`,
  `sf.import_preset`, `sf.export_preset`, `sf.media_pick`, `sf.sound_pick`, `sf.emote_pick`,
  `sf.model_pick`, `sf.file_pick`, `sf.prop_pick`, `sf.prop_adjust`, `sf.hud_edit`,
  `sf.place_model`, `sf.place_point`, `sf.tool_open`, `sf.camera_view` and the `net.service`
  calls that need a click. `sf.map_pick` works in `action` and `open`.

### `close()`

**Half:** client · **Capability:** none · **Time limit:** 250 ms · **Own input:** no

The plugin's window closed: the player pressed Esc, the right mouse button or the window's close
button, or the window gave way to a game menu, the plugin manager or another plugin's window.

- **A window that can minimise does not close.** When Esc, the right button, a game menu, the
  plugin manager or another plugin's window takes over from a scene that has a minimised form,
  the scene becomes a small pill instead and `close` is not sent. `open` brings it back. Its own
  close button still closes it.
- **Not sent when the half itself stops or restarts.** A failure, the player turning the plugin
  off, a map change or a restart after the server ended the session all remove the window
  silently.
- Closing the window also closes its board and its pose studio.

### `message(payload)`

**Half:** client · **Capability:** none on the client (the server half sends with `net.clients`)
· **Time limit:** 50 ms · **Own input:** no

The server half sent this player a message with `sf.send_to` or `sf.send_all`. Any plugin with a
server half can receive it; to answer with `sf.send`, and to hear `session`, the client half needs
`net.server`.

| Argument | Type | Contents |
|---|---|---|
| `payload` | string | 1 to 2048 bytes, no control characters except newline. |

- **In order, never early.** Messages arrive in the order they were sent, and, with
  `net.server`, never before [`session("up")`](#sessionstate).
- **Paced, never dropped.** Once 8 ms of `message` handling has run in a frame (all plugins
  together), further messages wait for later frames, in order. The first of each frame always runs.
- Counts toward the slow-event strikes (see [Time limits](#time-limits)).
- A plugin that declares `net.service` never receives `message`.

### `session(state)`

**Half:** client · **Capability:** `net.server` · **Time limit:** 250 ms · **Own input:** no

The connection to the plugin's server half is live: `sf.send` can now reach it. `state` is always
`"up"`.

There is no `"down"`. When the server ends the session (a map change, the operator disabling or
reloading the plugin, its server half failing), the client half is restarted from the top, and a
new session brings a new `session("up")`. So `session` arrives at most once per run of the
client half.

### `migrate(from, to)`

**Half:** client · **Capability:** `storage.local` · **Time limit:** 250 ms · **Own input:** no

The manifest's `data_version` differs from the version saved on this computer for the plugin.

| Argument | Type | Contents |
|---|---|---|
| `from` | string | The saved version, a whole number 1 to 1,000,000 (1 when none was saved). |
| `to` | string | The manifest's `data_version`. |

- Runs once, right after the script's first run and before any other event. `from` may be larger
  than `to` when an older release is installed again.
- The new version is saved only if the handler finishes without an error. An error stops the
  half, and the next start tries again. With no `migrate` handler, the new version is simply
  saved.
- A client half without `storage.local` never receives it. See [`migrate` on the
  server](#migratefrom-to-1) for the other half.

### `timer(id)`

**Half:** client · **Capability:** `clock.timer` · **Time limit:** 20 ms · **Own input:** no

A timer set with `sf.timer(id, ms)` fell due.

| Argument | Type | Contents |
|---|---|---|
| `id` | string | The id you gave it: 1 to 32 of `a-z`, `0-9`, `_`. |

- One-shot: the timer is gone once its event runs. Set it again in the handler to repeat.
- Delivered only to the run of the client half that set it.
- Timers and keys of all plugins share 8 ms of each frame, and at most 8 timers fire a frame,
  one per plugin per pass, the most overdue first. A timer not reached stays due for the next
  frame, so a busy frame can delay it.
- Counts toward the slow-event strikes.

### `key(name, state)`

**Half:** client · **Capability:** `ui.keys` · **Time limit:** 20 ms · **Own input:** no

The player pressed or released a key while the plugin's scene was on screen.

| Argument | Type | Contents |
|---|---|---|
| `name` | string | `a` to `z`, `0` to `9`, `up`, `down`, `left`, `right`, `space`, `enter`, `backspace`, `tab`, `pageup`, `pagedown`, `home`, `end`, `f1` to `f12`. |
| `state` | string | `"down"` or `"up"`. |

- Only while the plugin's scene is shown (not minimised) and holds the input, with no dialog or
  picker open and no console, chat prompt or game menu up.
- Letters are always lower case, whatever Shift does. Auto-repeat is never sent: one `"down"`,
  then one `"up"`.
- A key bound to a chat prompt, the console or the menu is never sent. A key the board or the
  pose studio uses is theirs.
- Every `"down"` that was delivered gets its `"up"`, even if delivery stops first (the window
  minimises, a dialog opens).
- At most 16 key events a frame; the rest wait, in order. Shares the frame budget with `timer`.
- Counts toward the slow-event strikes.

### `command(text)`

**Half:** client · **Capability:** `ui.command` · **Time limit:** 250 ms · **Own input:** yes

The player typed or bound `plugin do <id> <text>`, or, from 0.9.1, typed `/<verb>` for a verb the
client half defined with [`sf.command_define`](api/core.md#the-clients-own-verbs-uicommand).

| Argument | Type | Contents |
|---|---|---|
| `text` | string | Everything after the id, the words joined by single spaces, cut to 256 bytes, trimmed. Printable ASCII only (anything else becomes a space). May be `""`. For one of the plugin's own verbs: the verb in lower case, then a space and what followed it, if anything. |

- It may open a window. It is not `action`: the action-only calls raise.
- A plugin without `ui.command` does not receive it; the player sees *does not take commands*.
- No rate of its own: a held key bound to it repeats at the keyboard's repeat rate.

### `chat(text, detail)`

**Half:** client · **Capability:** `chat.read` · **Time limit:** 20 ms · **Own input:** no

A chat line is about to enter this player's chat box. Your handler can mark it (`chat.mark`),
change or hide it (`chat.edit`), but only during this event.

| Argument | Type | Contents |
|---|---|---|
| `text` | string | The line as it will be shown, speaker prefix included: 0 to 383 bytes, colour codes removed, no newline, no control bytes. Bytes 128 and above (UTF-8) pass through. |
| `detail` | string | Four fields separated by single spaces, below. |

`detail` is `"<id> <channel> <own> <body>"`:

| Field | Type | Meaning |
|---|---|---|
| 1. `id` | decimal 1 to 2147483647 | The line's id, unique until the next map change or video restart. Pass it to `sf.chat_line`, `sf.chat_mark`, `sf.chat_replace`, `sf.chat_hide` and `sf.callout`. |
| 2. `channel` | word | `say`, `me`, `tell`, `team`, `ooc`, `com`, `whisper`, `shout`, `npc`, `dn`, `roll` or `other`. |
| 3. `own` | `0` or `1` | `1` when this player is the speaker (or the body they possess, or their own NPC persona). |
| 4. `body` | decimal 0 to the length of `text` | The 1-based position in `text` where the message starts, after the speaker's prefix. `0` when the game cannot tell. |

None of the four fields contains a space, so `sf.split(detail, " ")` gives exactly four pieces.
The detail never names the speaker: ask `sf.chat_line(id)`.

```lua
chat = function(text, detail)
    local d = sf.split(detail, " ")
    local id, channel, own, body = tonumber(d[1]), d[2], d[3] == "1", tonumber(d[4])
    if own then return end
    local said = body > 0 and string.sub(text, body) or text
end
```

- **Every plugin holding `chat.read`** hears the line, one after another in plugin id order. Each
  sees the text as the previous one left it. A plugin that hides the line ends the chain.
- **Not every line is offered.** Lines the player will not see (out of range, chat box off,
  filtered) and the console copy are never offered, and when chat is busy some lines go to the
  chat box without reaching any plugin. A plugin that marks, changes or hides lines is a
  convenience for the player: never rely on it to silence or moderate another player.
- `sf.chat_mark`, `sf.chat_replace` and `sf.chat_hide` naming any other line, or called in any
  other event, answer `false, "none"`.
- Counts toward the slow-event strikes.

### `chat_click(text, detail)`

**Half:** client · **Capability:** `chat.read` · **Time limit:** 20 ms · **Own input:** yes

In chat pick mode (`plugin chatpick`, which a player can bind to a key), the player clicked a
line in the chat box. `text` and `detail` have exactly the shapes of [`chat`](#chattext-detail).

- It may open a window and allows `sf.chat_compose`. It is not `action`: the action-only calls
  raise.
- The line is already in the box, so `sf.chat_mark`, `sf.chat_replace` and `sf.chat_hide` answer
  `false, "none"`.
- Every running plugin holding `chat.read` hears the click, in plugin id order.
- Counts toward the slow-event strikes.

### `self_spawn()`

**Half:** client · **Capability:** `self.state` · **Time limit:** 250 ms · **Own input:** no

The player spawned or respawned. Never sent when the half starts: only for a spawn seen after the
half received its first [`self_character`](#self_characterslug-name).

### `self_death()`

**Half:** client · **Capability:** `self.state` · **Time limit:** 250 ms · **Own input:** no

The player died. Never sent when the half starts. When a death and a spawn are both waiting,
`self_death` comes first.

### `self_character(slug, name)`

**Half:** client · **Capability:** `self.state` · **Time limit:** 250 ms · **Own input:** no

The player's character or display name changed. Also sent once to every new run of the client
half, on its first frame with a settled snapshot, so you learn the character without asking.

| Argument | Type | Contents |
|---|---|---|
| `slug` | string | The character, as `sf.self().character` gives it: `""` for none, else 1 to 32 of `A-Z`, `a-z`, `0-9`, `_`, `*`, `-`. |
| `name` | string | The display name: 1 to 60 bytes, colour codes removed, no control bytes. Bytes 128 and above pass through. |

Never sent twice in a row with the same pair.

### `hit(count)`

**Half:** client · **Capability:** `self.state` · **Time limit:** 250 ms · **Own input:** no

The player's own attacks landed (never those of a player they are following).

| Argument | Type | Contents |
|---|---|---|
| `count` | string | How many hits, 1 to 9999. |

At most 4 `hit` events a second. Hits that arrive while one waits are added to its count.

### `gain(amount, reason)`

**Half:** client · **Capability:** `self.state` · **Time limit:** 250 ms · **Own input:** no

The player's XP changed.

| Argument | Type | Contents |
|---|---|---|
| `amount` | string | A signed whole number, `-9999999` to `9999999` (`"-25"`, `"40"`). |
| `reason` | string | 0 to 64 bytes of text, may contain spaces. |

At most 4 a second. Gains that arrive while one waits are added together; the newest reason is
kept.

### `given(item, detail)`

**Half:** client · **Capability:** `self.state` · **Time limit:** 250 ms · **Own input:** no

The player was given an item.

| Argument | Type | Contents |
|---|---|---|
| `item` | string | The item's name, 1 to 64 bytes. |
| `detail` | string | `"<amount> <giver>"`, below. |

| Field | Type | Meaning |
|---|---|---|
| 1. `amount` | whole number | How many: always `1` in 0.9. |
| 2. `giver` | text, 0 to 64 bytes | Who gave it: their character name (their player name when they have none), when the giver is a player in the game beside this player (not spectating, same instance). Empty otherwise, for example for a trigger or a director giving while spectating. May contain spaces. |

Split with `sf.split(detail, " ", 2)`. At most 4 a second; a newer one replaces one still waiting.

### `notice(text, detail)`

**Half:** client · **Capability:** `chat.notices` · **Time limit:** 250 ms · **Own input:** no

A centred notice appeared on the player's screen (from a director or the game).

| Argument | Type | Contents |
|---|---|---|
| `text` | string | 1 to 255 bytes, colour codes removed, line breaks turned into spaces, no control bytes. |
| `detail` | string | `"<kind> <priority>"`, below. |

| Field | Type | Meaning |
|---|---|---|
| 1. `kind` | word | `announce` (a director, a trigger box or a plugin), `hint` (something locked refused the player), `reveal` (a point of interest or an inspection) or `system` (such as the welcome on joining). |
| 2. `priority` | digit, 0 to 3 in 0.9 | Higher is more important: `3` for `announce`, `2` `system`, `1` `reveal`, `0` `hint`. A notice of lower priority than the one on screen waits for it. |

At most 4 a second; a newer notice replaces one still waiting.

### `clock(id, detail)`

**Half:** client · **Capability:** `scene.clocks` · **Time limit:** 250 ms · **Own input:** no

One of the mission clocks a director shows this player changed.

| Argument | Type | Contents |
|---|---|---|
| `id` | string | Which clock, `1` to `4`. |
| `detail` | string | `"<progress> <beats> <state>"`, below. |

| Field | Type | Meaning |
|---|---|---|
| 1. `progress` | whole number | 0 to `beats`. |
| 2. `beats` | whole number | 1 to 64: the clock's size. |
| 3. `state` | word | `running`, `paused`, `complete` or `cancelled`. |

At most 4 a second for each clock; a newer change replaces one still waiting.

**For `hit`, `gain`, `given`, `notice` and `clock`:** a plugin that declares `net.service`
receives them only while its window is shown or minimised.

### `focus(state)`

**Half:** client · **Capability:** `self.focus` · **Time limit:** 250 ms · **Own input:** no

The game window's focus changed.

| Argument | Type | Contents |
|---|---|---|
| `state` | string | `"focused"`, `"unfocused"` or `"minimised"`. |

- A state must hold for 250 ms before it is reported, so a quick Alt+Tab does not send two.
- Also sent once to every new run of the client half, on its first frame.
- Never the same state twice in a row.

### `players()`

**Half:** client · **Capability:** `players.names` · **Time limit:** 250 ms · **Own input:** no ·
**New in 0.9.1**

What [`sf.players`](api/core.md#sfplayers) returns has changed: someone joined or left, switched
character, was renamed, or changed species. It carries nothing; call `sf.players()` for the list.

- At most once a frame, however many changes there were.

### `text(id, text)`

**Half:** client · **Capability:** `ui.input` · **Time limit:** 250 ms · **Own input:** no

The player submitted the dialog opened with `sf.input`.

| Argument | Type | Contents |
|---|---|---|
| `id` | string | The dialog id you passed to `sf.input`. |
| `text` | string | What the player typed: 0 up to the limit you gave `sf.input` (at most 128) characters of printable ASCII. May be `""`. May contain any printable character, `^` and `"` included. |

### `text_cancel(id)`

**Half:** client · **Capability:** `ui.input` · **Time limit:** 250 ms · **Own input:** no

The `sf.input` dialog `id` closed without being submitted: Esc, or the window giving way.

### `emote_pick(id, name)`

**Half:** client · **Capability:** `ui.input` · **Time limit:** 250 ms · **Own input:** no

The player chose an emote in the picker opened with `sf.emote_pick`.

| Argument | Type | Contents |
|---|---|---|
| `id` | string | The id you passed to `sf.emote_pick`. |
| `name` | string | The emote: a letter, then up to 47 of letters, digits and `_`. |

### `emote_pick_cancel(id)`

**Half:** client · **Capability:** `ui.input` · **Time limit:** 250 ms · **Own input:** no

The emote picker for `id` closed without a choice. Also sent to the first `id` when a second
`sf.emote_pick` from the same half replaces it.

### `model_pick(id, model)`

**Half:** client · **Capability:** `ui.input` · **Time limit:** 250 ms · **Own input:** no

The player chose a player model in the picker opened with `sf.model_pick`.

| Argument | Type | Contents |
|---|---|---|
| `id` | string | The id you passed to `sf.model_pick`. |
| `model` | string | `"<model>"` for its default skin, else `"<model>/<skin>"`: 1 to 63 of `a-z`, `0-9`, `_`, `.` and `-` (always lower case) with at most one `/`, which is neither first nor last; no part starts with `.`. Split with `sf.split(model, "/")`. |

### `model_pick_cancel(id)`

**Half:** client · **Capability:** `ui.input` · **Time limit:** 250 ms · **Own input:** no

The model picker for `id` closed without a choice. Also sent to the first `id` when a second
`sf.model_pick` from the same half replaces it.

### `sound_pick(id, path)`

**Half:** client · **Capability:** `ui.sound` · **Time limit:** 250 ms · **Own input:** no

The player chose a sound in the game's sound browser opened with `sf.sound_pick`.

| Argument | Type | Contents |
|---|---|---|
| `id` | string | The id you passed to `sf.sound_pick`. |
| `path` | string | A game sound such as `sound/weapons/foo.wav`: starts `sound/`, ends `.wav` or `.mp3`, at most 64 characters of `a-z`, `0-9`, `_`, `/`, `.`, `-`. Ready for `sf.game_sound`. |

### `sound_pick_cancel(id)`

**Half:** client · **Capability:** `ui.sound` · **Time limit:** 250 ms · **Own input:** no

The sound browser for `id` closed without a choice.

### `file_pick(name, size)`

**Half:** client · **Capability:** `file.pick` · **Time limit:** 250 ms · **Own input:** no

The player picked a file in the picker opened with `sf.file_pick`. The file is now held: read it
with `sf.file_read`, and release it with `sf.file_close`.

| Argument | Type | Contents |
|---|---|---|
| `name` | string | The file's name, 1 to 48 characters of printable ASCII, no `/` or `\`. Any other byte is shown as `?`. |
| `size` | string | Its size in bytes, 0 to 1048576. |

### `file_pick_cancel(reason)`

**Half:** client · **Capability:** `file.pick` · **Time limit:** 250 ms · **Own input:** no

The file picker ended without a usable file.

| Argument | Type | Contents |
|---|---|---|
| `reason` | string | `""` (the player cancelled), `"too_big"` or `"unreadable"`. |

### `prop_adjust(key, value)`

**Half:** client · **Capability:** `prop.adjust` · **Time limit:** 250 ms · **Own input:** no

The player saved a changed placement in the prop editor opened with `sf.prop_pick` or
`sf.prop_adjust`. It may come several times in one editing session.

| Argument | Type | Contents |
|---|---|---|
| `key` | string | The key you passed when opening the editor. |
| `value` | string | `"<model>\|<placement>"`, below. |

| Part | Meaning |
|---|---|
| `model` | The model file: starts `models/`, ends `.md3` or `.glm`, at most 63 characters. |
| `placement` | `"<bone>,<x>,<y>,<z>,<pitch>,<yaw>,<roll>,<scale>"`: a mount point, three offsets (-64 to 64), three angles (-360 to 360) and a scale percentage (1 to 400). At most 95 characters. |

Split with `sf.split(value, "|")`, then the placement with `sf.split(placement, ",")`.

### `prop_adjust_end(key)`

**Half:** client · **Capability:** `prop.adjust` · **Time limit:** 250 ms · **Own input:** no

The prop flow for `key` is over: the editor closed, or the model browser ended without opening
it. Sent once per flow, so you can undo what you set up for it.

### `map_pick(id, map)`

**Half:** client · **Capability:** `map.catalog` · **Time limit:** 250 ms · **Own input:** no

The player chose a map in the list opened with `sf.map_pick`. That map is now this half's picked
map, which `sf.chart_map` may then read.

| Argument | Type | Contents |
|---|---|---|
| `id` | string | The id you passed to `sf.map_pick`. |
| `map` | string | The map's name: 1 to 48 of `a-z`, `0-9`, `_`, `/`, `-`, without `maps/` or `.bsp`. |

### `map_pick_cancel(id)`

**Half:** client · **Capability:** `map.catalog` · **Time limit:** 250 ms · **Own input:** no

The map list for `id` closed without a choice.

### `chart_map(map, state)`

**Half:** client · **Capability:** `map.layout` · **Time limit:** 250 ms · **Own input:** no

`sf.chart_map(map)` answered `nil, "loading"` earlier; the game now knows the answer.

| Argument | Type | Contents |
|---|---|---|
| `map` | string | The map you asked about. |
| `state` | string | `"ready"` (`sf.chart_map` now answers at once), `"missing"` (not installed here) or `"invalid"`. |

### `chart_ready(map)`

**Half:** client · **Capability:** `map.layout` · **Time limit:** 250 ms · **Own input:** no

The region of `map` that the plugin's board chart shows has been scanned: `sf.chart_floors()`
now answers for it. Sent once per region (map, centre and span) of each board you open; a change
of height alone sends nothing.

### `place(key, detail)`

**Half:** client · **Capability:** `ui.scene` · **Time limit:** 250 ms · **Own input:** no

The player placed the model or point in the editor opened with `sf.place_model` or
`sf.place_point`.

| Argument | Type | Contents |
|---|---|---|
| `key` | string | The key you passed when opening the editor. |
| `detail` | string | 8 to 14 whole numbers separated by single spaces, at most 160 bytes, below. |

| Field | Range | Meaning |
|---|---|---|
| 1 to 3. `x y z` | -131072 to 131072 | Where it was placed, in world units. |
| 4 to 6. `pitch yaw roll` | -360 to 360 | Its final angles in degrees. |
| 7. `scale` | 25 to 400 | Size in percent (100 for a point). |
| 8. `target` | -1 to 1023 | What it was placed on: an entity number, or -1 for the world. |
| 9 onward | 1 to 6 each | For each of your editor's fields, in order, the chosen option (1-based). |

```lua
place = function(key, detail)
    local n = sf.split(detail, " ")
    local x, y, z = tonumber(n[1]), tonumber(n[2]), tonumber(n[3])
    local firstChoice = tonumber(n[9])   -- nil when the editor had no fields
end
```

### `place_cancel(key)`

**Half:** client · **Capability:** `ui.scene` · **Time limit:** 250 ms · **Own input:** no

The placement editor for `key` closed without placing.

### `use(key)`

**Half:** client · **Capability:** `ui.scene` on the client half; the server half sets the points
with `world.use` · **Time limit:** 250 ms · **Own input:** yes

The player pressed Use at one of the plugin's use points, while its prompt *Press Use to ...* was
on screen.

| Argument | Type | Contents |
|---|---|---|
| `key` | string | The point's key, as the server half gave it to `sf.use_point_set`: 1 to 24 of `a-z`, `0-9`, `_`. |

It may open the window, as `open` and `action` can. It is not `action`: the action-only calls
raise. Sent only while the client half has a live session with its server half. A press at a
point set for `"all"` players does not raise it: that press goes to the server half as
[`use(actor, key)`](#useactor-key).

### `canvas(kind, detail)`

**Half:** client · **Capability:** `ui.board` · **Time limit:** 250 ms · **Own input:** no

The player made a gesture on the plugin's board. Every detail starts with the board id and
revision that were showing when the gesture began, so you can ignore one made on an older board.
Fields are separated by commas. Coordinates are 0 to 1000 on both axes, from the top left.

| `kind` | `detail` |
|---|---|
| `"point"` | `"<board>,<revision>,<x>,<y>"` |
| `"select"` | `"<board>,<revision>,<object>"` |
| `"move"` | `"<board>,<revision>,<object>,<x>,<y>"` |
| `"line"` | `"<board>,<revision>,<x>,<y>,<x2>,<y2>"` |
| `"stroke"` | `"<board>,<revision>,<points>"`: 2 to 32 points, each four characters, `x` then `y` as two base-32 digits (`0-9`, `a-v`) each |
| `"pan"` | `"<board>,<revision>,<dx>,<dy>"`, each -1000 to 1000; dragging right or down is positive |
| `"zoom"` | `"<board>,<revision>,<dir>,<x>,<y>"`: `dir` 1 in or -1 out; `x`, `y` the point under the pointer |

`board` and `revision` are the values you passed to `sf.board_view`. Split with
`sf.split(detail, ",")`. A detail is at most 159 bytes.

### `capture(ticket, result)`

**Half:** client · **Capability:** `capture.clean` · **Time limit:** 250 ms · **Own input:** no

A clean screenshot started with `sf.capture` has finished.

| Argument | Type | Contents |
|---|---|---|
| `ticket` | string | The ticket `sf.capture` returned. |
| `result` | string | `"saved"` or `"failed"`. |

### `import(data)`

**Half:** client · **Capability:** `presets.exchange` · **Time limit:** 250 ms · **Own input:** no

The player picked a file in the picker opened with `sf.import_preset`.

| Argument | Type | Contents |
|---|---|---|
| `data` | string | The file's contents, at most 1850 bytes, with any final newlines removed. It may hold anything: validate it yourself. |

### `import_cancel()`

**Half:** client · **Capability:** `presets.exchange` · **Time limit:** 250 ms · **Own input:** no

The import picker closed without a file.

### `context_changed()`

**Half:** client · **Capability:** `anim.preview` · **Time limit:** 250 ms · **Own input:** no

The player's pose context changed (model, skeleton or animations). Read it again with
`sf.pose_context` before previewing another pose. Sent to every running plugin holding
`anim.preview`.

### `studio(kind, detail)`

**Half:** client · **Capability:** `anim.studio` · **Time limit:** 250 ms · **Own input:** no

Something happened in the pose studio opened with `sf.pose_studio`.

| `kind` | `detail` | Meaning |
|---|---|---|
| `"pick"` | `"<bone>"`, 1 to 32 | The player clicked a joint handle. |
| `"pose"` | a pose, 1 to 1800 bytes | A drag ended; this is the pose the body now shows, in the text form `sf.pose_preview` takes. |
| `"closed"` | `""` | The game closed the studio (Esc, minimising, the context lost). Closing the whole window sends `close` instead. |

### `media(handle, state)`

**Half:** client · **Capability:** `media.playback` · **Time limit:** 250 ms · **Own input:** no

A media session opened with `sf.media_open` changed.

| Argument | Type | Contents |
|---|---|---|
| `handle` | string | The session's handle, as `sf.media_open` returned it, in decimal. |
| `state` | string | `"ready"`, `"ended"` or `"failed"`. |

### `media_pick(token, name)`

**Half:** client · **Capability:** `media.playback` · **Time limit:** 250 ms · **Own input:** no

The player picked a file in the media picker opened with `sf.media_pick`.

| Argument | Type | Contents |
|---|---|---|
| `token` | string | An opaque token for the file, to pass to `sf.media_open`. The plugin never sees the file's path. |
| `name` | string | The file's name, for showing. |

### `media_cancel()`

**Half:** client · **Capability:** `media.playback` · **Time limit:** 250 ms · **Own input:** no

The media picker closed without a file.

### `service(kind, detail)`

**Half:** client · **Capability:** `net.service` · **Time limit:** 250 ms · **Own input:** no

Something happened with the site the plugin signs in to. Numbers are 1 to 10 digits with no
leading zero.

| `kind` | `detail` | Meaning |
|---|---|---|
| `"response"` | `"<ticket>"` | A request finished. Read it with `sf.response(ticket)` during this event: a response not read here is discarded. |
| `"timer"` | `"<tag>"` | A timer set with `sf.service_after` fell due. `tag` is 1 to 32 of `a-z`, `0-9`, `_`. |
| `"confirm"` | `"sent <ticket> <task>"`, `"cancelled"` or `"refused <word>"` | The outcome of the window opened with `sf.service_confirm`. `task` is the new task's id; `word` a reason of up to 31 of `a-z`, `_`. Always arrives before the `response` of the request it sent. |
| `"send"` | `"<job> <state>"` | A file-sending job changed state: `checking`, `sending`, `waiting`, `interrupted`, `done`, `failed` or `cancelled`. Progress is read with `sf.sendfile`. |
| `"status"` | `"<sequence>"` | The service status moved on: read `sf.service()`. At most every 250 ms. |
| `"identity"` | `"none"`, `"refused"`, `"hashing"` or `"ready"` | The loaded map's identity changed. Only to a plugin that also declares `map.file`. |

`timer` goes to the run of the half that set it; `status` to every running plugin holding
`net.service`; the rest to the run that is current when they arrive.

### `hud_layout(layout, report)`

**Half:** client · **Capability:** `ui.hudlayout` · **Time limit:** 250 ms · **Own input:** no

The HUD editor opened with `sf.hud_edit` closed, and this plugin's layout changed in it. Store the
layout if you want to keep it.

| Argument | Type | Contents |
|---|---|---|
| `layout` | string | The whole layout, in the form `sf.hud_layout` takes: up to 10,000 bytes. The only event argument that may pass 2048 bytes. |
| `report` | string | `""` when clean, or `"error:length"`. At most 512 bytes of `A-Z`, `a-z`, `0-9`, `_`, `:`, `.`, `,`. |

### `hud_edit(state)`

**Half:** client · **Capability:** `ui.hudlayout` · **Time limit:** 250 ms · **Own input:** no

The HUD editor closed. `state` is always `"closed"`. It comes after any `hud_layout`. It is also
sent to every plugin whose `sf.hud_layout` or `sf.hud_release` was refused with `"editing"`
while the editor was open: try again now.

### `hud_free(parts)`

**Half:** client · **Capability:** `ui.hudlayout` · **Time limit:** 250 ms · **Own input:** no

HUD parts that another plugin held are free again.

| Argument | Type | Contents |
|---|---|---|
| `parts` | string | Part names separated by commas, such as `"chat,block3"`: each 1 to 15 of `a-z`, `0-9`; at most 512 bytes. Only parts still free when sent. |

Sent to every other plugin holding `ui.hudlayout`, at most 2 a second; parts freed while one
waits are merged into it.

## Server events

`peer` is a connection handle such as `c3_12`: one player's session with this plugin. `actor` is
an actor handle such as `a5_k2x9`: a player or NPC, whether or not they installed anything. The
other functions take both as they arrive.

| Event | Arguments | Capability | When |
|---|---|---|---|
| [`connect`](#connectpeer-name) | `peer`, `name` | none | A player's client half connected. |
| [`message`](#messagepeer-payload) | `peer`, `payload` | none | That player's client half sent a message. |
| [`disconnect`](#disconnectpeer) | `peer` | none | That session ended. |
| [`tick`](#tick) | none | none | Once a second. |
| [`shutdown`](#shutdown) | none | none | The server half is stopping. |
| [`migrate`](#migratefrom-to-1) | `from`, `to` | none | The manifest's `data_version` changed. |
| [`chat`](#chatpeer-detail) | `peer`, `detail` | `game.events` | That player spoke. |
| [`spawn`](#spawnpeer) | `peer` | `game.events` | That player spawned. |
| [`death`](#deathpeer-detail) | `peer`, `detail` | `game.events` | That player died. |
| [`downed`](#downedpeer-state) | `peer`, `state` | `game.events` | That player went down or got up. |
| [`identity`](#identitypeer) | `peer` | `player.identity` | What `sf.player_info` reports for that player changed. |
| [`config`](#configkey) | `key` | `config.operator` | The operator changed one of its settings. |
| [`story`](#storyname) | `name` | `story.vars` | A scene story variable changed. |
| [`trigger`](#triggeractor-box) | `actor`, `box` | `story.vars` | A trigger box fired. |
| [`scene_load`](#scene_loadtext) | `text` | `scene.data` | A director's scene loaded. |
| [`cue`](#cueactor-word) | `actor`, `word` | `trigger.cues` | A trigger box cued this plugin. |
| [`command`](#commandactor-detail) | `actor`, `detail` | `command.server` | A player typed one of its commands. |
| [`ability_use`](#ability_useactor-detail) | `actor`, `detail` | `ability.define` | A player used one of its abilities. |
| [`ability_end`](#ability_endactor-detail) | `actor`, `detail` | `ability.define` | A sustained ability ended. |
| [`ability_level`](#ability_levelactor-detail) | `actor`, `detail` | `ability.define` | A player's level in one of its abilities changed. |
| [`npc_calm`](#npc_calmnpc-detail) | `npc`, `detail` | `npc.mood` | An NPC's calm ended. |
| [`possess_end`](#possess_endactor-reason) | `actor`, `reason` | `npc.possess` | A possession it started ended. |
| [`hurt`](#hurtactor-detail) | `actor`, `detail` | `combat.events` | A watched actor was hurt. |
| [`slain`](#slainactor-detail) | `actor`, `detail` | `combat.events` | A watched actor was killed. |
| [`dealt`](#dealtactor-detail) | `actor`, `detail` | `combat.events` | A watched actor hurt someone. |
| [`attack`](#attackactor-weapon) | `actor`, `weapon` | `combat.events` | A watched actor fired or swung. |
| [`npc_spawned`](#npc_spawnednpc-detail) | `npc`, `detail` | `npc.events` | A director-placed NPC came into the world. |
| [`npc_gone`](#npc_gonenpc-reason) | `npc`, `reason` | `npc.events` | An NPC died or was removed. |
| [`areas`](#areas) | none | `world.areas` | The map's areas changed. |
| [`link_use`](#link_useactor-detail) | `actor`, `detail` | `world.areas` | A player pressed Use at a link of a claimed area. |
| [`instance_left`](#instance_leftactor-detail) | `actor`, `detail` | `world.instance` | A player left one of its instances without it asking. |
| [`actor_identity`](#actor_identityactor) | `actor` | `actor.identity` | A player logged in, out or switched character. |
| [`actor_gone`](#actor_goneactor) | `actor` | `actor.identity` | A player disconnected. |
| [`character_deleted`](#character_deleted_-character) | `""`, `character` | `actor.identity` | A character was deleted. |
| [`answer`](#answeractor-detail) | `actor`, `detail` | `ui.ask` | A player answered or dismissed `sf.ask`. |
| [`use`](#useactor-key) | `actor`, `key` | `world.use` | A player pressed Use at one of its points for every player. New in 0.9.1. |
| [`display`](#displayhandle-reason) | `handle`, `reason` | `world.display` | A display it held was lost. |
| [`item_change`](#item_changepeer-id) | `peer`, `id` | `inventory.items` or `inventory.field` | A player's state of one of its items changed. |
| [`field_give`](#field_givepeer-id) | `peer`, `id` | `inventory.field` | A director gave a player one of its field items. |
| [`anim_end`](#anim_endpeer) | `peer` | `anim.self` | An emote it played on a player stopped. |
| [`actor_reset`](#actor_resetpeer-reason) | `peer`, `reason` | `anim.self` | The game ended a pose it applied to a player. |
| [`prop_dropped`](#prop_droppedpeer-reason) | `peer`, `reason` | `prop.show` | The game took down a prop it showed on a player. |

## Server event details

### `connect(peer, name)`

**Half:** server · **Capability:** none · **Time limit:** 50 ms · **Acting actor:** none

A player's client half connected to this server half: they turned the plugin on, joined, or
their client half restarted.

| Argument | Type | Contents |
|---|---|---|
| `peer` | string | A new handle for this session, `c<slot>_<serial>`. Use it to reply with `sf.send_to`. |
| `name` | string | The player's name: colour codes removed, printable ASCII without `^`, `"`, `\`, `;`, `%` or `\|`, single spaces, trimmed, 1 to 32 characters. `Player <slot>` when nothing is left. The player chose it: never trust it to identify them. |

- Each session gets a new handle; a handle is never reused while the server half runs. A
  restarted server half starts its numbering again, so never keep handles across a restart.
- If the same player connects again, the old session ends first (`disconnect` of the old handle,
  then `connect` of the new one).

### `message(peer, payload)`

**Half:** server · **Capability:** none · **Time limit:** 50 ms · **Acting actor:** the sender

That player's client half sent a message with `sf.send`.

| Argument | Type | Contents |
|---|---|---|
| `peer` | string | The sender's handle. The game, not the payload, says who sent it. |
| `payload` | string | Up to 2048 bytes, no control characters except newline. A modified client can send anything in that shape, an empty string included: check it. |

- Some calls act in a player's name and work only here, for this peer: for example `sf.act`,
  `sf.story_write` and `sf.anim_play`. In any other event, or for any other peer, they refuse
  (`sf.act` and `sf.story_write` with `"denied"`, `sf.anim_play` with a plain `false`). The
  director tools' calls that need an acting actor also work in `command`, `answer` and some
  `npc_spawned` events.
- The server takes at most 10 messages a second (bursts of 20) and 8 KiB a second (bursts of
  16 KiB) from each session. More are dropped before they reach you; a client half's `sf.send`
  answers `"rate"` before that point.

### `disconnect(peer)`

**Half:** server · **Capability:** none · **Time limit:** 50 ms · **Acting actor:** none

That session has ended: the player left the server, turned the plugin off, their client half
stopped or restarted, or the operator is disabling or reloading this plugin (see
[Order and lifecycle](#order-and-lifecycle)). The handle is already dead: `sf.send_to` to it
fails.

Not sent at a map change, and not sent when the server half itself stops after an error.

### `tick()`

**Half:** server · **Capability:** none · **Time limit:** 50 ms · **Acting actor:** none

Once a second of real time. After a short stall the missed ticks follow one a frame; after a
stall of more than 3 seconds they are skipped. Do heavy work a little at a time here.

### `shutdown()`

**Half:** server · **Capability:** none · **Time limit:** 50 ms · **Acting actor:** none

The server half is stopping in good order: a map change, the server quitting, or the operator
disabling or reloading it. It is the last event that run will get. What it made in the world
(effects, chips, tags, abilities, commands, area claims) is cleared after it returns, so you may
still tidy up here; `sf.npc_calm_end` is not rate-limited during `shutdown`.

Not sent when the server half stops after an error.

### `migrate(from, to)`

**Half:** server · **Capability:** none · **Time limit:** 50 ms · **Acting actor:** none

The manifest's `data_version` differs from the version this server saved for the plugin.
Arguments as on the [client](#migratefrom-to).

- Runs once, right after the script's first run and before any other event, whatever
  capabilities the server half declares. Skipped when the server's database is unavailable.
- The new version is saved only if the handler finishes without an error. An error stops the
  server half, and the next start tries again.
- Account and character data of players who are not online cannot be reached here.

### `chat(peer, detail)`

**Half:** server · **Capability:** `game.events` · **Time limit:** 50 ms · **Acting actor:** none

That player said something. Only players with a session with this plugin are reported.

| Argument | Type | Contents |
|---|---|---|
| `peer` | string | The speaker's handle. |
| `detail` | string | `"<type> <language> <text>"`, below. |

| Field | Type | Meaning |
|---|---|---|
| 1. `type` | word, 1 to 12 of `a-z` | The kind of chat: `say`, `me`, `ooc`, `whisper`, `shout` or `spectate`. |
| 2. `language` | word | The language the character spoke in, 1 to 32 of `a-z`, `0-9`, `_`; or `-` for none. |
| 3. `text` | text | What they typed (never a translation): 1 to 480 characters of printable ASCII, colour codes removed, trimmed. May contain spaces. |

```lua
chat = function(peer, detail)
    local f = sf.split(detail, " ", 3)   -- the text keeps its spaces
    local kind, language, text = f[1], f[2], f[3]
end
```

- Never raised for private messages, team chat in team games, lines a trigger box puts in a
  player's mouth, or a plugin's own `sf.act` lines.
- Queued with `spawn`, `death`, `downed` and `anim_end`: when too many are waiting, extra events
  are dropped.

### `spawn(peer)`

**Half:** server · **Capability:** `game.events` · **Time limit:** 50 ms · **Acting actor:** none

That player entered the world or respawned. Not raised for a spectator.

### `death(peer, detail)`

**Half:** server · **Capability:** `game.events` · **Time limit:** 50 ms · **Acting actor:** none

That player died.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `cause` | word | `player`, `npc`, `world` or `self`. |
| 2. `killer` | handle or `-` | The killer's `peer` handle with THIS plugin, or `-` (not a player, or a player without a session here). |

Split with `sf.split(detail, " ")`.

### `downed(peer, state)`

**Half:** server · **Capability:** `game.events` · **Time limit:** 50 ms · **Acting actor:** none

That player entered (`state` `"1"`) or left (`"0"`) the downed state.

### `identity(peer)`

**Half:** server · **Capability:** `player.identity` · **Time limit:** 50 ms · **Acting actor:** none

Something `sf.player_info(peer)` reports changed for that player: login, logout, character
switch, rename, director or rank change. Read it again. Never dropped: changes while one is
waiting are folded into it.

### `config(key)`

**Half:** server · **Capability:** `config.operator` · **Time limit:** 50 ms · **Acting actor:** none

The operator set or removed one of the plugin's settings with `sf_plugin set` or
`sf_plugin unset`. `key` is 1 to 32 of `a-z`, `0-9`, `_`. Read the new value with
`sf.config(key)` (nil when removed). Not sent at start: read your settings in the first run.
Repeated changes of the same key while one waits send one event.

### `story(name)`

**Half:** server · **Capability:** `story.vars` · **Time limit:** 50 ms · **Acting actor:** none

A SCENE story variable changed. `name` is 1 to 24 of `A-Z`, `a-z`, `0-9`, `_`, `-`. Read the
value with `sf.story_read`; it is `nil` when the variable no longer exists. Repeated changes of
one name while it waits send one event, and no change is lost.

### `trigger(actor, box)`

**Half:** server · **Capability:** `story.vars` · **Time limit:** 50 ms · **Acting actor:** none

A trigger box fired (never a rehearsal). Every running plugin holding `story.vars` hears it.

| Argument | Type | Contents |
|---|---|---|
| `actor` | string | The player who set it off, or `""` for a box no player fired. |
| `box` | string | The box number, 1 to 32. |

### `scene_load(text)`

**Half:** server · **Capability:** `scene.data` · **Time limit:** 50 ms · **Acting actor:** none

A director's scene finished loading. `text` is the note this plugin saved with that scene
(`sf.scene_put`), 0 to 2048 bytes, newlines allowed; `""` when the scene has none. A server half
that starts after this map's scene loaded receives it too. Several loads in a row deliver the
newest only.

### `cue(actor, word)`

**Half:** server · **Capability:** `trigger.cues` · **Time limit:** 50 ms · **Acting actor:** none

A trigger box ran the cue `plugin <this plugin's id> <word>`.

| Argument | Type | Contents |
|---|---|---|
| `actor` | string | The player who set the box off, or `""`. |
| `word` | string | 1 to 24 of `a-z`, `0-9`, `_`. |

There is no acting actor: a box is never a director typing. A rehearsal never raises it. A cue
that fires while a scene is loading, or that is still waiting when another scene loads, is
dropped.

### `command(actor, detail)`

**Half:** server · **Capability:** `command.server` · **Time limit:** 50 ms · **Acting actor:** the player who typed it

A player typed one of the commands this plugin defined with `sf.command_define`.

| Argument | Type | Contents |
|---|---|---|
| `actor` | string | The typist's actor handle. |
| `detail` | string | `"<verb>"` or `"<verb> <args>"`, below. |

| Field | Type | Meaning |
|---|---|---|
| 1. `verb` | word | The command as you defined it: 3 to 16 of `a-z`. |
| 2. `args` | text, optional | The rest of the line: up to 200 characters of printable ASCII without `^`, `"` or `\`, single spaces, trimmed. Absent when nothing printable was typed. |

```lua
command = function(actor, detail)
    local f = sf.split(detail, " ", 2)
    local verb, args = f[1], f[2] or ""
end
```

- Only verbs this half defined reach it. A player may run at most 4 plugin commands a second,
  across all plugins; past that the command is dropped silently. When the event queue is full it
  is dropped too, and the player is told the plugin is busy.

### `ability_use(actor, detail)`

**Half:** server · **Capability:** `ability.define` · **Time limit:** 50 ms · **Acting actor:** none

A player used one of this plugin's abilities. The game has already checked that they own it, are
alive and logged in, and that cooldown, `need=` and any target allow it.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `id` | word | The ability's id: 1 to 24 of `a-z`, `0-9`, `_`. |
| 2. `level` | 1 to 5 | Their level in it. |
| 3. `target` | actor handle, optional | Only for an ability defined with `target=`: who they aimed at. Absent when a toggle is being pressed off. |

Split with `sf.split(detail, " ")`.

### `ability_end(actor, detail)`

**Half:** server · **Capability:** `ability.define` · **Time limit:** 50 ms · **Acting actor:** none

A sustained ability ended.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `id` | word | The ability's id. |
| 2. `reason` | word | `force` (the Force pool ran dry, or the player can no longer use the Force), `death`, `logout`, `level` (the level changed) or `off` (your own `sf.ability_off(actor, id, true)`). |

A plain `sf.ability_off` raises nothing.

### `ability_level(actor, detail)`

**Half:** server · **Capability:** `ability.define` · **Time limit:** 50 ms · **Acting actor:** none

A player's level in one of this plugin's abilities changed: a purchase, a refund, lowering or raising it in the menu, a login, a logout or a
character switch. Also raised, a few a frame, for players already logged in with a level of 1 or
more when the server half defines the ability mid-map.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `id` | word | The ability's id. |
| 2. `level` | 0 to 5 | The new level. |

Any level change first ends a sustained ability with `ability_end` `"level"`, then raises this.

### `npc_calm(npc, detail)`

**Half:** server · **Capability:** `npc.mood` · **Time limit:** 50 ms · **Acting actor:** none

An NPC's calm ended. Every running plugin holding `npc.mood` hears it, whoever calmed the NPC.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. | `end` | Always the word `end`. |
| 2. `reason` | word | `time`, `hurt`, `clear`, `gone` or `possess` (a possession of the NPC began). |
| 3. `token` | 1 to 9999999 | The token of the calm that ended, as `sf.npc_calm` returned it. Ignore the end of a calm older than the one you track. |

### `possess_end(actor, reason)`

**Half:** server · **Capability:** `npc.possess` · **Time limit:** 50 ms · **Acting actor:** none

A possession this run of the plugin started with `sf.npc_possess` ended. `actor` is the
possessing player; `reason` is `release`, `hurt`, `force`, `range`, `dead`, `gone` or `other`.

### `hurt(actor, detail)`

**Half:** server · **Capability:** `combat.events` · **Time limit:** 50 ms · **Acting actor:** none

An actor this plugin watches (`sf.combat_watch`) was hurt.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `amount` | 1 to 999999 | Damage taken. |
| 2. `cause` | word | `player`, `npc`, `world` or `self`. |
| 3. `attacker` | actor handle or `-` | Who did it, when known. |

### `slain(actor, detail)`

**Half:** server · **Capability:** `combat.events` · **Time limit:** 50 ms · **Acting actor:** none

A watched actor was killed.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `cause` | word | `player`, `npc`, `world` or `self`. |
| 2. `attacker` | actor handle or `-` | Who did it, when known. |

### `dealt(actor, detail)`

**Half:** server · **Capability:** `combat.events` · **Time limit:** 50 ms · **Acting actor:** none

An actor watched with `"dealt"` damaged another being.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `amount` | 1 to 999999 | Damage dealt. |
| 2. `kind` | word | `player` or `npc`: what the target is. |
| 3. `target` | actor handle | Who was hit. |

At most one a quarter of a second per watched actor; later ones inside that window are dropped.

### `attack(actor, weapon)`

**Half:** server · **Capability:** `combat.events` · **Time limit:** 50 ms · **Acting actor:** none

An actor watched with `"dealt"` fired a weapon or began a saber swing.

| Argument | Type | Contents |
|---|---|---|
| `weapon` | string | `none`, `stun_baton`, `melee`, `saber`, `pistol`, `blaster`, `disruptor`, `bowcaster`, `repeater`, `demp2`, `flechette`, `rocket`, `thermal`, `trip_mine`, `det_pack`, `concussion`, `bryar`, `emplaced`, `turret` or `other`. |

At most one a quarter of a second per watched actor.

### `npc_spawned(npc, detail)`

**Half:** server · **Capability:** `npc.events` · **Time limit:** 50 ms · **Acting actor:** the spawner, for `typed`, `panel` and `cast` only

A director-placed NPC came into the world. Every running plugin holding `npc.events` hears it.
It arrives once the NPC has begun (about a frame after the spawn), never for one removed before
that. A map's own NPCs never raise it.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `source` | word | `typed`, `panel`, `cast`, `trigger`, `scene`, `prop` or `other` (another director tool). |
| 2. `scale` | 25 to 400, or a word | The size asked for in percent; `default` when none was; `-` for a vehicle; `auto` when the director chose this plugin's automatic-height stop (`sf.npc_scale_auto`; every other plugin hears `default`). |
| 3. `type` | word | The NPC type, 1 to 32 of `a-z`, `0-9`, `_`, `-`. |
| 4. `model` | text | `-` for the type's own model, else `model` or `model/skin` as asked, lower case. |
| 5. `spawner` | actor handle or `-` | The director who spawned it; always `-` for `trigger` and `scene`, for a director who has already left, and when no player placed it. |

None of the fields contains a space: `sf.split(detail, " ")` gives exactly five.

For `typed`, `panel` and `cast`, the spawner is the acting actor in this event, for THAT NPC only:
the `npc.style` calls may dress it under the director's own permission, and every other acting
call answers `"denied"`. Nobody acts for the other sources.

### `npc_gone(npc, reason)`

**Half:** server · **Capability:** `npc.events` · **Time limit:** 50 ms · **Acting actor:** none

An NPC died or left the world. Any NPC, the map's own included.

| `reason` | Meaning |
|---|---|
| `killed` | It died. The handle still names its body. |
| `body_cleared` | A dead NPC's body was removed. The handle is now dead. |
| `removed` | A living NPC was removed (by a director, a scene clear, a trigger, an undo). The handle is now dead. |

### `areas()`

**Half:** server · **Capability:** `world.areas` · **Time limit:** 50 ms · **Acting actor:** none

The map's areas changed: one was marked, removed, or a scene loaded. Read `sf.areas()` again. A
claim that was lost is not made again for you. Also sent when the server half starts on a map
that already has areas. Only one waits at a time.

### `link_use(actor, detail)`

**Half:** server · **Capability:** `world.areas` · **Time limit:** 50 ms · **Acting actor:** none

A player (installed or not) pressed Use at a link of an area this plugin claims. The game does
nothing else: the plugin decides what happens.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `area` | 1 to 2147483646 | The area's id. |
| 2. `slot` | 1 to 3 | Which of its links. |
| 3. `side` | word | `out` (the player is outside, in the public world) or `in` (inside an instance). |

### `instance_left(actor, detail)`

**Half:** server · **Capability:** `world.instance` · **Time limit:** 50 ms · **Acting actor:** none

A player is no longer in one of this plugin's instances, and the plugin did not ask for it. Not
raised for `sf.instance_leave`, or for a move made by `sf.instance_enter`.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `instance` | 1 to 2147483646 | The instance. |
| 2. `why` | word | `respawn`, `bounds` (left the area), `state` (became a spectator, or lost what the instance needs), `restore` (the world was replaced), `claim` (the claim ended), `gone` (disconnected) or `recover` (its layout is being recovered). |

For a disconnect, `instance_left` `"gone"` comes before `actor_gone`.

### `actor_identity(actor)`

**Half:** server · **Capability:** `actor.identity` · **Time limit:** 50 ms · **Acting actor:** none

Something `sf.actor_key(actor)` reports changed for that player: login, logout, character switch,
a rename, or the account's standing. Sent while the player is still connected. Never dropped: one
waits per player. When the server half starts, it is sent once for every player already logged
in, a few a frame.

### `actor_gone(actor)`

**Half:** server · **Capability:** `actor.identity` · **Time limit:** 50 ms · **Acting actor:** none

That player disconnected; the handle is dead. Never dropped. It comes after every other waiting
event about that player, such as `instance_left` `"gone"` and `answer` with `0`.

### `character_deleted(_, character)`

**Half:** server · **Capability:** `actor.identity` · **Time limit:** 50 ms · **Acting actor:** none

A character was deleted from the game. It had no hold (`sf.character_hold`), and any hold on it
is already lifted. The first argument is always `""`; `character` is its id, 1 to 2147483647, as
`sf.actor_key` reports it.

### `answer(actor, detail)`

**Half:** server · **Capability:** `ui.ask` · **Time limit:** 50 ms · **Acting actor:** the player, when they answered or dismissed it themselves

A player answered the list opened with `sf.ask`, or it closed.

| Field of `detail` | Type | Meaning |
|---|---|---|
| 1. `id` | word | The id you passed to `sf.ask`: 1 to 16 of `a-z`, `0-9`, `_`. |
| 2. `n` | 0 to 8 | The row chosen (1-based), or `0` when it closed without a choice. |

- **Who acts.** When the player chose a row or dismissed the list, they are the acting actor.
  When it closed on its own (60 seconds passed, they died, they left), `n` is `0` and nobody acts.
- **Not sent** when your own `sf.ask_cancel` closes it, when your next `sf.ask` to that player
  replaces it, or when the server half stops.
- An `sf.ask` to the same player made while handling their `answer` (a follow-up question) is not
  rate-limited.

### `use(actor, key)`

**Half:** server · **Capability:** `world.use` · **Time limit:** 50 ms · **Acting actor:** the player who pressed · **New in 0.9.1**

A player pressed Use at a point this plugin set with the audience `"all"`
([`sf.use_point_set`](api/ui.md#sfuse_point_setkey-map-x-y-z-verb--radius--audience)). The player
need not have the plugin.

| Argument | Type | Contents |
|---|---|---|
| `actor` | string | The actor handle of the player who pressed. |
| `key` | string | The point's key: 1 to 24 of `a-z`, `0-9`, `_`. |

- The press counts only when that point is the prompt the server last showed that player, and
  they still qualify for it at that moment (in range, facing it, with a clear line to it).
- At most 2 presses a second from one player; more are dropped.
- A point with the default audience, `"plugin"`, never raises it: its press goes to the presser's
  client half as [`use(key)`](#usekey).

### `display(handle, reason)`

**Half:** server · **Capability:** `world.display` · **Time limit:** 50 ms · **Acting actor:** none

A display this plugin held was lost. Not raised for `sf.display_release`.

| Argument | Type | Contents |
|---|---|---|
| `handle` | string | The display, `d<id>_<serial>` (id 1 to 9999). |
| `reason` | string | `gone` (it was removed), `taken` (a director cleared, locked or tested it) or `released` (the presenter left, changed instance or walked too far away). |

### `item_change(peer, id)`

**Half:** server · **Capability:** `inventory.items` or `inventory.field` · **Time limit:** 50 ms · **Acting actor:** none

That player's state of one of this plugin's items changed: they gained or lost it, selected it,
or started or stopped using it. Read the state now with `sf.item_state(peer, id)`.

| Argument | Type | Contents |
|---|---|---|
| `id` | string | One of the item ids this half defined: 1 to 24 of `a-z`, `0-9`, `_`. |

At most one per item and player every tenth of a second; changes in between are folded into it.

### `field_give(peer, id)`

**Half:** server · **Capability:** `inventory.field` · **Time limit:** 50 ms · **Acting actor:** none

A director used the game's Give on one of this plugin's giveable field classes (defined with
`give=true`), for the player `peer`. To hand them an item, call `sf.field_receive` for that peer
inside this event; if you hand over nothing, the Give fails. `id` is the class's id. This event
runs at once, inside the director's Give, not later.

### `anim_end(peer)`

**Half:** server · **Capability:** `anim.self` · **Time limit:** 50 ms · **Acting actor:** none

An emote this plugin started on the player with `sf.anim_play` stopped for a reason of the
player's or the game's: they pressed the Exit Emote key, jumped or crouched, another emote or a pose replaced it, they died.
Not raised for your own `sf.anim_stop` or a replacing `sf.anim_play`.

### `actor_reset(peer, reason)`

**Half:** server · **Capability:** `anim.self` (only the plugin whose pose it was) · **Time limit:** 50 ms · **Acting actor:** none

The game ended a pose this plugin applied to the player with `sf.pose_apply` or
`sf.pose_apply_seq`.

| `reason` | Meaning |
|---|---|
| `moved`, `attack` | The player moved, or attacked or used a power. |
| `damage` | They were hurt. |
| `death`, `respawn` | They died or respawned. |
| `team`, `possession`, `model` | They changed team or spectating, possession, or model. |
| `emote`, `state` | Another emote took the body, or its state no longer allows the pose. |
| `actor` | Anything else. |

The reason is always 1 to 32 of `a-z`, `_`. Not raised when the session ends: the pose just
ends with it.

### `prop_dropped(peer, reason)`

**Half:** server · **Capability:** `prop.show` · **Time limit:** 50 ms · **Acting actor:** none

The game took down a prop this plugin showed on the player with `sf.prop_show`.

| `reason` | Meaning |
|---|---|
| `death` | They died. |
| `spectator` | They stopped playing (spectating). |
| `character` | They logged out or changed character. |
| `instance` | They changed instance. |
| `intermission` | The map reached its intermission. |
| `gone` | They left. |

The reason is always 1 to 16 of `a-z`, `_`, and new words may follow: treat any reason as "the
prop is down". Not raised after your own `sf.prop_hide`, the session's end or the plugin stopping.

## Order and lifecycle

### A client half's run

1. **Start.** A client half starts when a map loads (including after a video restart), when the
   player turns the plugin on, after a rescan finds a changed file and the player allows it
   again, when the server's allow list starts allowing it, and after the server ends its session.
2. **First run.** The script's top-level code runs (250 ms) and must return the handler table.
3. **`migrate`**, if due (only with `storage.local`), before any other event.
4. **First frame.** `self_character` (with `self.state`) and `focus` (with `self.focus`).
5. **Session.** For a plugin with a server half, the client half says hello once the map has
   settled. When the server accepts, the server half hears `connect`, and then the client half
   hears `session("up")` (with `net.server`). Messages the server half sent in `connect` arrive
   after that.
6. **From then on**, events in the order the game sees them. Each frame the game runs, in turn:
   clicks on the window, the queued results (dialogs, pickers, `self_*`, `focus`, the HUD
   events), waiting messages, then timers and keys. `chat` runs whenever a line arrives.
   `open`, `command`, `use` and panel button presses run at once.

A client half's run ends **without any event**: at a map change, when the player turns the
plugin off, when the server's allow list stops allowing it, when the server ends the session
(it then starts again from step 1), and when it stops after an error. Its window, timers, HUD
line, sounds and pickers go with it, and it never hears `close`.

### A server half's run

1. **Start.** At map load, every server half that is allowed and not disabled starts. Also on
   `sf_plugin enable`, `sf_plugin reload`, and when `sf_plugins` is turned on.
2. **First run.** The script's top-level code runs (50 ms). Abilities, commands and items can be
   defined only now.
3. **`migrate`**, if due, before any other event.
4. **Owed events.** `scene_load` (with `scene.data`, if this map's scene already loaded), `areas`
   (with `world.areas`, if the map has areas), and `actor_identity` for everyone already logged in
   (with `actor.identity`). They arrive over the next frames, in no fixed order among themselves
   or with `connect`.
5. **`connect`** for each player whose client half says hello, then their `message` events.
   `tick` every second.

How it ends:

| What happens | Events |
|---|---|
| Map change, or the server quits | `shutdown`. No `disconnect` events. |
| `sf_plugin disable`, `sf_plugin reload`, `sf_plugins` turned off or on, `sf_pluginsallow` changed | `disconnect` for every connected player, then `shutdown`. |
| An error or a broken limit | Nothing. No `shutdown`, no `disconnect`. |

A player leaving, turning the plugin off, or their client half restarting sends `disconnect` for
that session only.

### When the other side goes away

- **The client half stops after an error:** the server half hears `disconnect` for that player.
  Everything else carries on.
- **The server half stops after an error:** every connected client half is told, closes its
  window without `close`, and starts again from the top with no session; `sf.send` answers
  `"offline"`. The server half stays stopped until the next map load, `sf_plugin enable` or
  `sf_plugin reload`.
- **A stopped client half** starts again on the next map load, when its file is replaced, or when
  the player turns it off and on.

### Order guarantees

- **Never nested.** One event at a time per half. Anything raised during a handler waits.
- **Per session, in order.** Messages between the two halves keep their order. A client half
  with `net.server` hears `session("up")` before any `message`.
- **Delivered to the run that asked.** Dialog, picker, timer and placement results go only to the
  run of the half that opened them. If the half restarted in between, they are dropped.
- **Server events are queued and paced.** `connect`, `message`, `disconnect`, `tick`,
  `shutdown`, `migrate` and `field_give` run at once. Every other server event is queued where it
  happens and delivered on the next frames, at most 32 a frame and 8 ms a frame for all plugins
  together (the first always runs), the kinds taking turns.
- **What may be dropped on the server.** When a plugin falls behind, `chat`, `spawn`, `death`,
  `downed`, `anim_end`, `ability_use`, `command`, `hurt`, `slain`, `dealt`, `attack`, `trigger`,
  `cue`, `areas`, `link_use` and `npc_spawned` can be dropped. `ability_end`, `ability_level`,
  `npc_calm`, `possess_end`, `instance_left`, `answer`, `display` and `npc_gone` have room kept
  for them and are dropped only in the worst case. `config`, `actor_reset`, `prop_dropped` and
  `character_deleted` wait in queues of their own and are dropped only if those fill. Never
  treat a server event as a complete record: check the state it describes. `identity`, `actor_identity` and `actor_gone` are
  never dropped.
- **For a player who disconnects:** `disconnect` for their session, if they had one, runs at
  once. Then, with `actor.identity`, `instance_left` `"gone"` and any `answer` `0` arrive, and
  `actor_gone` last.

# Core calls: messages, time, data, text, the player and the map

The exact reference for the everyday `sf` calls of StoryForce 0.9.1: every argument, return value,
refusal reason, event and limit. Read [the guide](../../README.md) first; this page assumes it.

## Contents

- [How to read this page](#how-to-read-this-page)
- [Talking between the halves](#talking-between-the-halves): `net.server`, `net.clients`
- [Time and chance](#time-and-chance): `clock.timer`, `clock.monotonic`, `clock.wall`, `random.secure`
- [Text helpers](#text-helpers): no capability
- [Operator settings](#operator-settings): `config.operator`
- [Commands](#commands): `command.server`, `ui.command`
- [Windows and attention](#windows-and-attention): `ui.scene`, `self.focus`, `ui.attention`
- [Dialogs and files](#dialogs-and-files): `ui.input`, `presets.exchange`, `file.pick`, `capture.clean`
- [Saving data](#saving-data): `storage.local`, `storage.player`, `storage.server`
- [The player](#the-player): `self.state`, `players.nearby`, `player.identity`, `player.origin`, `player.near`
- [Shown names](#shown-names): `players.names`
- [The map](#the-map): `map.info`, `self.view`, `map.layout`, `self.position`, `map.catalog`, `map.file`
- [Unique ids](#unique-ids): `net.service`

## How to read this page

- **Errors** stop that half of the plugin, as any error does (see *Limits* in the
  [guide](../../README.md#limits)). They
  come from a malformed argument, a capability the manifest does not declare (*Capability not
  declared*), a call made from the wrong event, or a budget that ran out. Quoted error text is
  what the manager shows.
- **Refusals** are returned to the script, which carries on: `false, reason` or `nil, reason`.
  A reason is one lower-case word. A refusal changes nothing.
- **Host calls.** Each event, and the script's first run, may make 32 calls to the game on the
  client and 64 on the server. The next one stops the plugin with *Too many host calls in one
  event*. Each entry says whether it counts; some calls have a budget of their own instead (see
  [Limits and budgets](../limits.md#calls-to-the-game)).
- An **id** is 1 to 32 characters of `a-z`, `0-9` and `_`. A **peer** is a connection handle
  such as `c0_1`, as the server's `connect` event gives it; it has the same shape. An **actor**
  is a handle such as `a12_k3x9`, which names a player (or NPC) whether or not they use the
  plugin.
- **Plain text** here means printable ASCII (bytes 32 to 126) without `^`.
- A **whole number** must be a Lua number with a whole value (`3` or `3.0`). A string such as
  `"3"` stops the plugin wherever this page says *whole number*.
- Every handler receives two strings, `(value, detail)`; events on this page list both. A
  handler written with one parameter simply ignores the second.

## Talking between the halves

`net.server` (client) and `net.clients` (server). Every official plugin with a server half uses
them except Animal Influence and Force Light; Tracker uses `sf.send_all`. The guide's Hello World
example shows the whole round trip.

Payload rules, shared by all three calls: a string of 1 to 2048 bytes, with no byte below 32
except newline (`\n`), and no byte 127. Bytes 128 and above are allowed. An empty or longer
payload stops the plugin with *Invalid message length*; a forbidden byte with *Invalid message
bytes*.

Sending counts as a host call, but a send never stops the plugin for the budget: once the event
has used its host calls, the send answers `"budget"` and nothing is sent.

### `sf.send(payload)`

**Side:** client · **Capability:** `net.server` · **Counts as a host call:** yes (past the budget
it answers `false, "budget"` instead of stopping)

Sends one message to this plugin's server half, which receives it as `message(peer, payload)`.

| Argument | Type | Rules |
|---|---|---|
| `payload` | string | 1 to 2048 bytes, the payload rules above |

**Returns:** `true` when the message is queued, or `false, reason`.

**Refusals:** `"offline"` when there is no live connection to the server half: not yet (wait for
the `session` event), the server does not run this plugin, or the package has no server half.
`"full"` when the connection's outgoing queue has no room for this message right now. `"rate"`
when the client half is sending faster than 10 messages a second (bursts of 20) or 8 KiB a second
(bursts of 16 KiB). `"budget"` as above.

**Errors:** *Capability not declared*, *Invalid message length*, *Invalid message bytes*.

**Events.** `session("up", "")`: the connection to the server half is now live, so `sf.send` can
reach it. Only for a client half with `net.server`. There is no "down" event.
`message(payload, "")`: the server half sent this client half a message. On the client a
`message` event may run for at most 50 ms; one that takes 25 ms or more counts as slow, and
five slow `timer`, `key`, `chat` or `message` events, each within 10 seconds of the one before,
stop the client half with *its timer, key, chat or message events kept running too long*. When
many messages arrive in one frame, the later ones wait for the next frames, in order; none is
dropped.

### `sf.send_to(peer, payload)`

**Side:** server · **Capability:** `net.clients` · **Counts as a host call:** yes (past the
budget it answers `false, "budget"` instead of stopping)

Sends one message to one player's client half, which receives it as `message(payload, "")`.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer from `connect` or `message` |
| `payload` | string | 1 to 2048 bytes, the payload rules above |

**Returns:** `true` when queued, or `false, reason`.

**Refusals:** `"offline"` when `peer` is not a live connection of this plugin (the player left,
turned the plugin off, or the handle is stale). `"full"` when that player's outgoing queue has no
room right now. `"rate"` when sending to that player faster than 64 messages a second or 32 KiB a
second. `"budget"`.

**Errors:** *Capability not declared*; *Expected bounded plain text* when `peer` is empty, longer
than 32 characters or not plain text; *Invalid connection handle* when it is not an id; the
payload errors.

The server's events from the client half are `connect(peer, name)`, `message(peer, payload)` and
`disconnect(peer)` (see [Events](../events.md#server-events)). A server event may run for at
most 50 ms.

### `sf.send_all(payload)`

**Side:** server · **Capability:** `net.clients` · **Counts as a host call:** yes, once however
many players there are (past the budget it answers `0, "budget"` instead of stopping)

Sends the same message to every player whose client half is connected to this plugin.

| Argument | Type | Rules |
|---|---|---|
| `payload` | string | 1 to 2048 bytes, the payload rules above |

**Returns:** the number of players it was queued for: `0` when nobody is connected. A player
whose queue is full or who is over the rate is skipped without a word, so the count can be lower
than the number connected.

**Refusals:** `0, "budget"` past the host-call budget.

**Errors:** *Capability not declared*, *Invalid message length*, *Invalid message bytes*.

```lua
-- server.lua: tell everyone, and say how many heard it
local n = sf.send_all("round\n" .. round)
```

## Time and chance

`clock.timer` (client), `clock.monotonic`, `clock.wall` and `random.secure` (server). Timers:
Average Heighterizer, Instruments, Text Alerts, Tracker. `sf.now` on the server: Holo Table,
Instruments, My Room, Pazaak and Classic Sabacc, Tracker. `sf.wall` on the server: My Room.
`sf.random`: Average Heighterizer, Pazaak and Classic Sabacc, Turn Tracker.

### `sf.now()`

**Side:** both · **Capability:** `clock.monotonic` on the server, `clock.timer` on the client ·
**Counts as a host call:** yes

Seconds on a clock that only moves forward, for timing and rate limits.

**Returns:** a number of seconds with a fractional part, counted from an arbitrary starting
point: only the difference between two readings means anything. `nil, "unavailable"` when the
game has no clock to offer.

**Errors:** *Capability not declared*; *Invalid monotonic clock* when the game's clock gives a
reading that is negative or not a number.

```lua
local last = {}
-- in message(peer, payload): at most one wave per player every two seconds
local t = sf.now()
if last[peer] and t - last[peer] < 2 then return end
last[peer] = t
```

### `sf.wall()`

**Side:** both · **Capability:** `clock.timer` on the client, `clock.wall` on the server ·
**Counts as a host call:** yes

The date and time.

**Returns:** a table, or `nil` when the clock cannot be read.

| Field | Type | |
|---|---|---|
| `epoch` | integer | Seconds since 1970-01-01 00:00:00 UTC |
| `year` | integer | 1970 and later, UTC |
| `month` | integer | 1 to 12, UTC |
| `day` | integer | 1 to 31, UTC |
| `hour` | integer | 0 to 23, UTC |
| `minute` | integer | 0 to 59, UTC |
| `second` | integer | 0 to 60, UTC (60 only for a leap second) |
| `weekday` | integer | 1 = Monday to 7 = Sunday, UTC |
| `offset_minutes` | integer | **Server only.** The server's time zone, minutes east of UTC, -720 to 840 |
| `localtime` | table | **Server only.** The same instant in the server's zone: `year`, `month`, `day`, `hour`, `minute`, `second`, `weekday` with the meanings above |

A client never learns the player's time zone: on the client there is no `offset_minutes` and no
`localtime`.

**Errors:** *Capability not declared*.

### `sf.timer(id, ms)`

**Side:** client · **Capability:** `clock.timer` · **Counts as a host call:** yes

Calls your `timer` event once, `ms` milliseconds from now.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | An id. The `timer` event hands it back |
| `ms` | whole number | 100 to 600,000 (10 minutes) |

**Returns:** `true`, or `false, reason`.

Setting an `id` that is already pending moves it to the new delay: there is never more than one
timer per id. At most 8 different ids can be pending at once.

**Refusals:** `"full"` when 8 other timers are pending. `"refused"` or `"unavailable"` if the game
cannot set it.

**Errors:** *Capability not declared*, *Invalid timer id* (not a string, or not an id), *Invalid
timer delay*.

**Event `timer(id, "")`:** once, on the first frame after the delay. Timers can run a frame or
two late when many are due: at most 8 timer events are delivered in one frame across all
plugins. A `timer` event may run for at most 20 ms; one that takes 10 ms or more counts as slow,
and five slow `timer`, `key`, `chat` or `message` events, each within 10 seconds of the one
before, stop the client half. Pending timers end with the client half: a restarted half starts
with none.

```lua
return {
    open = function() sf.timer("blink", 500) end,
    timer = function(id)
        if id == "blink" then blink = not blink; draw(); sf.timer("blink", 500) end
    end,
    close = function() sf.timer_cancel("blink") end,
}
```

### `sf.timer_cancel(id)`

**Side:** client · **Capability:** `clock.timer` · **Counts as a host call:** yes

Cancels the pending timer `id`, if there is one.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | An id |

**Returns:** `true`, also when nothing was pending. `false, reason` only if the game cannot do it.

**Errors:** *Capability not declared*, *Invalid timer id*.

### `sf.random(n)`

**Side:** server · **Capability:** `random.secure` · **Counts as a host call:** no; its own
budget of 256 calls per event

A fair random whole number from 1 to `n`, from the operating system's secure generator: for dice,
draws and shuffles.

| Argument | Type | Rules |
|---|---|---|
| `n` | whole number | 1 to 1,000,000 |

**Returns:** an integer from 1 to `n`, every value equally likely.

**Errors:** *Capability not declared*; *Random unavailable or invalid bound* when `n` is out of
range or not a whole number; *Random budget exceeded* on the 257th call in one event; *Host
random failed* if the generator fails.

```lua
-- a fair shuffle of a deck (Fisher-Yates); 51 calls for 52 cards
for i = #deck, 2, -1 do
    local j = sf.random(i)
    deck[i], deck[j] = deck[j], deck[i]
end
```

## Text helpers

No capability, both halves. None of them is a host call except `sf.find_words`. `sf.split` and
`sf.clean` charge their work to the event's 100,000-instruction budget instead: `sf.split` one
unit per piece plus one per 64 bytes of that piece, `sf.clean` one unit plus one per 64 bytes it
reads. Almost every official plugin uses `sf.split` and `sf.clean`; Text Alerts
uses `sf.find_words`.

### `sf.split(text, sep [, max])`

**Side:** both · **Capability:** none · **Counts as a host call:** no

Splits `text` on one separator byte. Lua has no string patterns here; this is the way to take a
payload apart.

| Argument | Type | Rules |
|---|---|---|
| `text` | string | Any bytes. A number is not accepted |
| `sep` | string | Exactly one byte |
| `max` | whole number or nil | The most pieces to return, 1 or more; nil and anything over 256 mean 256 |

**Returns:** a list of strings. Empty fields are kept (`"a,,b"` gives three pieces), an empty
`text` gives `{ "" }`, and when there are more separators than `max` allows, the last piece holds
the rest of the text unsplit.

**Errors:** *Invalid split text*, *Invalid split separator*, *Invalid split count* (`max` below 1
or not a whole number); the instruction budget.

```lua
sf.split("move\n3\n4", "\n")   -- { "move", "3", "4" }
sf.split("say,hi,there", ",", 2) -- { "say", "hi,there" }
```

### `sf.clean(text [, max])`

**Side:** both · **Capability:** none · **Counts as a host call:** no

Turns any text into one safe line for a window: what to do with every name and payload before
you show it.

| Argument | Type | Rules |
|---|---|---|
| `text` | string or number | Any bytes |
| `max` | whole number or nil | The longest result, 1 or more; nil means 96; anything over 480 means 480 |

**Returns:** a string. Every byte outside 32 to 126, every `|` and every `^` becomes a space;
leading spaces are dropped; runs of spaces become one; the result is cut to `max` bytes and
trailing spaces are trimmed. It may be `""`, which most window text does not accept: check it.
Colour codes are not removed, only their `^`, so `"^1Kyle"` becomes `"1Kyle"`.

**Errors:** *Invalid clean text* (not a string or number), *Invalid clean length*; the
instruction budget.

```lua
local shown = sf.clean(name, 32)
if shown == "" then shown = "someone" end
```

### `sf.find_words(text, words [, opts])`

**Side:** both · **Capability:** none · **Counts as a host call:** yes, one per call; it also
spends the event's search allowance (below)

Finds whole words, or parts of words, in a piece of text: for highlighting names in chat, or
matching keywords in a message.

| Argument | Type | Rules |
|---|---|---|
| `text` | string | 0 to 1,024 bytes, any bytes. A number is not accepted |
| `words` | table | A list of 1 to 64 entries and no other keys. Each entry is a string of 1 to 64 bytes without a NUL byte, or a table `{ word, inside = true }` (only those two keys; `inside` may be `true`, `false` or left out) |
| `opts` | table or nil | Only these keys: `from`, `max`, `nocase` |

| Option | Type | Default | |
|---|---|---|---|
| `from` | whole number, 1 to 1,025 | 1 | The byte where the search starts. Past the end of `text` gives `{}` |
| `max` | whole number, 1 to 64 | 16 | The most matches returned |
| `nocase` | boolean | `true` | ASCII letters match without regard to case. Bytes 128 and above always compare exactly |

**The word rule.** A *word byte* is an ASCII letter, an ASCII digit or any byte 128 or above.
Everything else (space, punctuation, the apostrophe, the hyphen, `_`) is a boundary. A plain
entry matches only as a whole word: the byte before it must not be a word byte (or the match
starts at the start of `text` or at `from`), and the byte after it must not be a word byte (or
the match ends at the end of `text`). An entry with `inside = true` skips both tests, so it also
matches inside longer words. An entry's own bytes are compared as given, so a word may contain
an apostrophe, a hyphen or a space. So `"Kyle's"` and `"Kyle-like"` contain the whole word
`"Kyle"`; `"Kyle2"`, and `"Kyle"` followed by a UTF-8 letter, do not.

**The search.** Left to right from `from`. At each position the longest entry that matches wins;
between entries of the same length, the one earlier in `words` wins. A match moves the search
past its last byte, so matches never overlap (but two touching matches are both found). No match
moves it on one byte. The search stops after `max` matches.

**Returns:** a list of matches in order, each `{ s =, e =, i = }`: `s` and `e` the 1-based first
and last byte of the match in `text`, `i` the 1-based index of the entry in `words`. `{}` when
nothing matches. `nil, "rate"` when the search allowance is spent.

**The search allowance.** A call costs (the bytes it searches, `#text - from + 1`) times (the
number of entries) units, taken before it searches; each event has 262,144 units. A call that
would go past them answers `nil, "rate"` and does nothing. For scale: a full 383-byte chat line
against 64 words costs 24,512 units, so ten fit in one event.

**Errors:** *Invalid find text*, *Invalid find words*, *Invalid find options*, *Too many host
calls in one event*. Arguments are checked before the allowance, so a malformed call stops the
plugin even when the allowance is spent.

```lua
local hits = sf.find_words("Kyle's here, kyle2 too", { "kyle", { "her", inside = true } })
-- { { s = 1, e = 4, i = 1 }, { s = 8, e = 10, i = 2 } }   "kyle2" is not the word "kyle"
```

## Operator settings

`config.operator`, server. Animal Influence and Force Light and Instruments use it.

A server operator gives a plugin settings with `sf_plugin set <plugin id> <key> <value...>` and
removes one with `sf_plugin unset <plugin id> <key>`. The key is an id; the value is the rest of
the line, joined by single spaces: 1 to 256 printable ASCII characters (bytes 32 to 126, so it
may contain `^`, quotes and the like), with no space at either end. A plugin may have up to 32
settings. Settings are kept for the plugin id, even while no package with that id is installed.

### `sf.config(key)`

**Side:** server · **Capability:** `config.operator` · **Counts as a host call:** yes

Reads one operator setting.

| Argument | Type | Rules |
|---|---|---|
| `key` | string | An id |

**Returns:** the value, a string of 1 to 256 printable ASCII characters; `nil` when the operator
has not set that key. Run it through `sf.clean` before showing it, and check its shape before you
use it: it is whatever the operator typed.

**Errors:** *Capability not declared*, *Invalid config key*.

**Event `config(key, "")`:** the operator set or removed `key` while the server half was running.
Read it again with `sf.config`. Two changes to the same key before the event is delivered give
one event. Not raised when the server half starts: read your settings then.

```lua
local function limit()
    local v = tonumber(sf.config("max_players") or "")
    return v and v >= 1 and v <= 64 and math.floor(v) or 8
end
```

### `sf.config_keys()`

**Side:** server · **Capability:** `config.operator` · **Counts as a host call:** yes

**Returns:** a list of the keys the operator has set for this plugin (up to 32), in the order the
server keeps them; `{}` when there are none.

**Errors:** *Capability not declared*.

## Commands

`command.server` (server) adds slash commands that any player on the server can type; Average
Heighterizer, My Room and Turn Tracker use it. `ui.command` (client) lets the player send their
own client half a command; My Room uses it. From 0.9.1 a client half with `ui.command` can also
add slash commands, for its own player only: see
[The client's own verbs](#the-clients-own-verbs-uicommand).

### `sf.command_define(verb, usage, help)`

**Side:** server (`command.server`); from 0.9.1 also client (`ui.command`, described
[below](#the-clients-own-verbs-uicommand)) · **Counts as a host call:** yes

In a server half, adds the slash command `/<verb>` for every player on the server. Players see it, with its usage
and help, under the plugin in `/serverplugins`. **Only while the script's top level runs**: call
it before `return { ... }`, never from an event.

| Argument | Type | Rules |
|---|---|---|
| `verb` | string | 3 to 16 lower-case letters `a-z` only |
| `usage` | string | 0 to 60 characters: printable ASCII without `^`, `"` or `\`. What follows the verb, such as `"<name> [count]"`; may be `""` |
| `help` | string | 1 to 80 characters, the same characters as `usage` |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"taken"` when this plugin already defined the verb, when another plugin on the
server has it, or when it is already a game command, a console command or a setting name a
player's game knows (such as `bind`, `status` or `rate`): pick another word. `"full"` when this
plugin already has 4 verbs. `"unavailable"` if the server does not offer commands.

**Errors:** *Capability not declared*; *sf.command_define is allowed only while loading*;
*Invalid command verb*, *Invalid command usage*, *Invalid command help*.

**Event `command(actor, line)` (server):** a player typed `/<verb>`, in any mix of case.

| | |
|---|---|
| `actor` | The actor handle of the player who typed it. They need not use the plugin, so this is not a peer. While the event runs, calls that may act only for the player behind the current event (the [director tools](world.md#the-directors-show), for example) act for this player |
| `line` | The verb as you defined it (lower case), then, when anything followed it, one space and the arguments: up to 200 characters of printable ASCII without `^`, `"` or `\` (other bytes are dropped), runs of spaces made one, no space at either end. So `/Dice  20 ` arrives as `"dice 20"`, and `/dice` alone as `"dice"` |

Only this plugin's own verbs reach it. A player can type plugin verbs at most 4 times a second
across all plugins; more are ignored. When the plugin's event queue is full the player is told
the plugin is busy and the command is dropped.

`sf.tell` is on [Interface calls](ui.md#chips-and-console-lines).

```lua
-- server.lua, with command.server
local ok, why = sf.command_define("dice", "[sides]", "Roll a die for the table")

return {
    command = function(actor, line)
        local parts = sf.split(line, " ", 2)        -- { "dice" } or { "dice", "<the rest>" }
        local sides = tonumber(parts[2] or "") or 6
        sf.tell(actor, "Rolling a d" .. tostring(sides))
    end,
}
```

### `sf.page_size(actor)`

**Side:** server · **Capability:** `command.server` · **Counts as a host call:** yes

How many rows that player wants per page of a list (their own results-per-page setting), so a
plugin's lists page like the game's.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | An actor handle, such as the one a `command` event gave |

**Returns:** an integer from 1 to 100; 10 when the game cannot tell (an NPC, or an unknown or
departed player).

**Errors:** *Capability not declared*, *Invalid actor handle*.

### The client's own verbs (`ui.command`)

**New in 0.9.1.** A client half that declares `ui.command` may call
`sf.command_define(verb, usage, help)` too, with the same arguments, the same limit of 4 verbs
and the same rule that it works only while the script's top level runs. The player who runs the
plugin can then type `/<verb> <args>`, and the client half receives the
[`command`](#the-client-command-event-uicommand) event with the text `"<verb> <args>"`, exactly as
if they had typed `plugin do <id> <verb> <args>`.

- **The verb is the last thing tried.** What the player types goes to the server as usual. Only
  when the server knows no such command, neither one of the game's nor a server plugin's verb,
  is the word offered to client plugins. So a client verb can never take over a game or server
  command, and it works only while connected to a server.
- The verb reaches the plugin in lower case, whatever case the player typed. What followed it is
  cut to fit 256 bytes with the verb; bytes outside printable ASCII become spaces.
- When no running client plugin has the word, the player sees *Unknown command*, as before.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"taken"` when this plugin, or another client plugin in this game, already has the
verb; `"full"` past 4 verbs; `"unavailable"` on a game without client verbs.

**Errors:** as on the server. On StoryForce 0.9 a client half cannot call it at all (*Capability
not declared*): see [What 0.9.1 added](../compatibility.md#what-091-added).

```lua
-- client.lua, with ui.command
if sf.players then                         -- 0.9.1 or later
    sf.command_define("met", "", "Remember the character you are looking at")
end

return {
    command = function(text)
        if text == "met" then remember_target() end
    end,
}
```

### The client `command` event (`ui.command`)

Apart from `sf.command_define` in a client half (above), `ui.command` has no function. The player types, or binds to a key, `plugin do <plugin id> <text>`
in their console, and the client half receives `command(text, "")`:

| | |
|---|---|
| `text` | The rest of the line after the plugin id, its words joined by single spaces, cut to 256 bytes, every byte outside printable ASCII turned into a space, then trimmed at both ends. May be `""` (`plugin do <id>` with nothing after it) and may contain `^` |

It reaches the client half only while the plugin is turned on and running, and only with
`ui.command`; without it the player sees that the plugin does not take commands. A `command`
event counts as the player's own action for windows: it may open one, like `open` and `action`.
It is not an `action`, though: the calls this page marks *only from `action`* stop the plugin
there. There is no rate: a held key repeats at the keyboard's repeat rate.

```lua
-- the player binds:  bind F6 "plugin do my_tool next"
return {
    command = function(text)
        if text == "next" then page = page + 1; show() end
    end,
}
```

## Windows and attention

`ui.scene` (`sf.screen`: Holo Table), no capability (`sf.open_key`: Tracker, Turn Tracker),
`self.focus` and `ui.attention` (Text Alerts). All client.

### `sf.screen()`

**Side:** client · **Capability:** `ui.scene` · **Counts as a host call:** yes

The game window's size in pixels, so a scene can be laid out for the real aspect ratio (scene
coordinates are a 640 x 480 area stretched over the window: see
[Widescreen](../windows.md#widescreen)).

**Returns:** two integers, `w, h`, each 1 to 16,384; `nil` when the size is not known. The size
does not change while the client half runs: changing the video mode restarts it.

**Errors:** *Capability not declared*; *Too many host calls in one event*.

### `sf.open_key()`

**Side:** client (on the server it always answers `nil`) · **Capability:** none · **Counts as a
host call:** yes

The key the player bound to `plugin open <this plugin's id>`, so the plugin can say which key
opens it.

**Returns:** a short upper-case name: `A` to `Z`, `0` to `9`, `KP 0` to `KP 9`, `F1` to `F12`,
`MOUSE1` to `MOUSE5`, `TAB`, `ENTER`, `SPACE`, `INS`, `DEL`, `HOME`, `END`, `PGUP`, `PGDN`,
`SHIFT`, `CTRL` or `ALT`. `nil` when nothing is bound, the key has no short name, or the plugin
has none of `ui.menu`, `ui.panel`, `ui.scene` and `ui.board`.

**Errors:** *Too many host calls in one event*.

### `sf.focus()`

**Side:** client · **Capability:** `self.focus` · **Counts as a host call:** yes

Whether the game window is in front.

**Returns:** `"focused"`, `"unfocused"` (another window is in front) or `"minimised"`.
Minimised wins over unfocused. This is the settled state: one that has held for 250 ms, so a
quick alt-tab does not count. `nil, reason` only if the game cannot tell (`"unavailable"`,
`"denied"`, `"refused"`).

**Errors:** *Capability not declared*.

**Event `focus(state, "")`:** `state` is one of the three words. Raised once when each run of the
client half starts (so it learns the state without asking), and then whenever the settled state
changes. Never twice in a row with the same state.

### `sf.attention([mode])`

**Side:** client · **Capability:** `ui.attention` · **Counts as a host call:** yes

Flashes the game's taskbar button (on macOS, bounces its Dock icon) while the player is in
another window. Allowed from any event.

| Argument | Type | Rules |
|---|---|---|
| `mode` | string or nil | `"brief"` (the default: a few flashes) or `"until_focused"` (until the player comes back) |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` when the game window is in front right now (the raw state, not the
settled one). `"rate"` when this plugin flashed less than 5 seconds ago; the limit holds across
restarts of the plugin. `"unavailable"` when this computer or game cannot flash.

**Errors:** *Capability not declared*, *Invalid attention mode*.

```lua
-- in a chat event: flash once when someone says the player's name
if sf.focus() ~= "focused" then sf.attention() end
```

## Dialogs and files

`ui.input` (Average Heighterizer, Holo Table, Instruments, My Room, Text Alerts, Tracker, Turn
Tracker), `file.pick` (Instruments), `presets.exchange` and `capture.clean` (none yet). All
client.

**Only from `action`.** Every call in this group except `sf.file_read` and `sf.file_close` may
be made only while the client half handles an `action` event (the player pressed something in
its window). Anywhere else, `open`, `command` and the top level included, the call stops the
plugin with the error its entry names. Only one dialog or picker is open at a time, across all
plugins.

### `sf.input(id, title, initial, limit)`

**Side:** client · **Capability:** `ui.input` · **Counts as a host call:** yes

Opens a one-line text box over the game, for a name, a number or a short note. Typing replaces
the selected starting text; Enter sends it.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | An id. The events hand it back |
| `title` | string | 1 to 60 characters of plain text |
| `initial` | string | The starting text: plain text, at most `limit` bytes, may be `""` |
| `limit` | integer | 1 to 128: the most bytes the player may type |

**Returns:** `true` when the box opened; `false` when another dialog or picker is already open,
or the plugin cannot take the screen right now. No reason word.

**Errors:** *Capability not declared*; *Dialog requires a menu action* outside `action`;
*Expected bounded plain text* for a bad `id` or `title`; *Invalid text input* when `id` is not an
id, `limit` is out of range, or `initial` is too long or not plain text.

**Event `text(id, text)`:** the player pressed Enter. `text` is 0 to `limit` bytes of printable
ASCII (bytes 32 to 126; it may contain `^`). **Event `text_cancel(id, "")`:** the box closed
without Enter.

```lua
action = function(id)
    if id == "rename" then sf.input("name", "Name your table", name, 24) end
end,
text = function(id, text)
    if id == "name" then name = sf.clean(text, 24); show() end
end,
```

### `sf.import_preset(kind)`

**Side:** client · **Capability:** `presets.exchange` · **Counts as a host call:** yes

Opens a list of this plugin's exchange files of one kind, so the player can load one: a way to
share small presets between players as files. The files live in a folder of the plugin's own on
the player's computer; exporting tells the player where.

| Argument | Type | Rules |
|---|---|---|
| `kind` | string | 1 to 8 characters of `a-z` and `0-9`. The files are `<name>.sf<kind>`, so `"pose"` lists `.sfpose` files |

**Returns:** `true` when the list opened; `false` when another dialog or picker is open or the
plugin cannot take the screen. No reason word.

**Errors:** *Capability not declared*; *Dialog requires a menu action*; *Invalid exchange kind*.

**Event `import(text, "")`:** the player chose a file. `text` is its whole contents with any
final newlines removed, at most 1,850 bytes. A larger file is not loaded: the player is told and
the list stays open. **The file can hold anything**, whoever wrote it: check every byte of it
before you use it. **Event `import_cancel("", "")`:** the player closed the list.

### `sf.export_preset(kind, name, data)`

**Side:** client · **Capability:** `presets.exchange` · **Counts as a host call:** yes

Writes `data` to a file in the plugin's exchange folder, named after `name`.

| Argument | Type | Rules |
|---|---|---|
| `kind` | string | 1 to 8 characters of `a-z` and `0-9` |
| `name` | string | 1 to 32 characters of `A-Z`, `a-z`, `0-9`, space, `_` and `-`, with no space at either end |
| `data` | string | 1 to 1,850 bytes of printable ASCII (32 to 126; `^` allowed) |

**Returns:** `true` when the file was written, or when one of its names already holds exactly
`data`; `false` when it could not be written. When it writes, the player sees a short notice
naming the file and its folder. If `<name>.sf<kind>` exists with other contents the game writes
`<name> (2).sf<kind>`, then `(3)` and so on up to `(99)`, and refuses after that. A name the
operating system reserves (such as `con` or `lpt1`) is written as `preset_<name>`.

**Errors:** *Capability not declared*; *Dialog requires a menu action*; *Invalid exchange kind*,
*Invalid preset name*, *Invalid preset*.

### `sf.file_pick(kinds)`

**Side:** client · **Capability:** `file.pick` · **Counts as a host call:** yes

Opens a list of the files in the player's plugin-media folder with the given extensions. The
plugin learns only the file the player chooses: the game reads that file, up to 1 MiB, and keeps
the copy for `sf.file_read`. When the list opens, any file the plugin held before is let go.

| Argument | Type | Rules |
|---|---|---|
| `kinds` | string | 1 to 4 extensions without the dot, each 1 to 8 characters of `a-z` and `0-9`, separated by single spaces, such as `"mid midi"` |

**Returns:** `true` when the list opened, or `false, reason`.

**Refusals:** `"refused"` when another dialog or picker is open or the plugin cannot take the
screen right now. `"unavailable"` if the game cannot pick files.

**Errors:** *Capability not declared*; *Dialog requires a menu action*; *Invalid file
extensions*.

**Event `file_pick(name, size)`:** the player chose a file and it was read. `name` is its file
name without the folder, 1 to 48 characters of printable ASCII (other bytes show as `?`); `size`
is its length in bytes as a decimal string, 0 to 1,048,576. Read it with `sf.file_read`.

**Event `file_pick_cancel(reason, "")`:** `reason` is `""` when the player closed the list,
`"too_big"` when the file is over 1 MiB, `"unreadable"` when it could not be read.

The list shows up to 64 matching files.

### `sf.file_read(offset, count)`

**Side:** client · **Capability:** `file.pick` · **Counts as a host call:** yes; the read is
also charged to the instruction budget (one unit, plus one per 64 bytes returned)

Reads bytes from the copy of the last picked file. Any event.

| Argument | Type | Rules |
|---|---|---|
| `offset` | whole number | 0 or more: the byte to start at (0 is the first byte) |
| `count` | whole number | 1 to 65,536 |

**Returns:** a string of up to `count` bytes, any bytes at all; `""` at or past the end of the
file; `nil` when the plugin holds no file.

**Errors:** *Capability not declared*, *Invalid file offset*, *Invalid file count*.

```lua
file_pick = function(name, size)
    local data, at = {}, 0
    while at < tonumber(size) do
        local part = sf.file_read(at, 65536)
        if not part or part == "" then break end
        data[#data + 1] = part
        at = at + #part
    end
    sf.file_close()
    load_song(table.concat(data))
end,
```

A whole 1 MiB file takes 16 reads of 64 KiB: half the client's host calls for one event. If the
same event does much else, read a large file over several events (from `timer`, for example).

### `sf.file_close()`

**Side:** client · **Capability:** `file.pick` · **Counts as a host call:** yes

Lets go of the picked file's copy. A plugin holds at most one: it is let go when a new
`sf.file_pick` list opens, and when the client half stops.

**Returns:** `true`; `false, "unavailable"` if the game cannot do it.

**Errors:** *Capability not declared*.

### `sf.capture()`

**Side:** client · **Capability:** `capture.clean` · **Counts as a host call:** yes

Takes a clean screenshot through photo mode. The plugin's window steps aside while it is taken:
a scene that can be minimised is minimised; any other window of the plugin closes, with no
`close` event.

**Returns:** a ticket: a short string, made of the date, the time and a random part, that names
the picture. It is saved with the player's screenshots under that name, and the `capture` event
hands the same ticket back. `nil` when it cannot start: another capture is
running, the game has no picture yet, the player is not logged in to StoryForce or is using photo
mode (in those two cases the player is told why), or the screenshot could not be started.

**Errors:** *Capability not declared*; *Capture requires a menu action* outside `action`.

**Event `capture(ticket, result)`:** `result` is `"saved"` when a complete picture was written,
`"failed"` otherwise (including when nothing came within 10 seconds).

## Saving data

`storage.local` (client), `storage.player` and `storage.server` (server). Average Heighterizer,
Holo Table, Instruments, Miraluka Vision, Pazaak and Classic Sabacc, Text Alerts and Tracker save
with `get` and `put`; My Room numbers its rooms with `sf.data.next_id`. The guide's *Saving data*
explains the ideas; this is the exact grammar.

| Scope | Half | Capability | Belongs to | Keys | Bytes |
|---|---|---|---|---|---|
| `"profile"` | client | `storage.local` | This player, on this computer, for every server and map | 256 | 1 MiB |
| `"map"` | client | `storage.local` | This player, on this computer, for the loaded map only | 64 a map | 256 KiB a map |
| `"account"` | server | `storage.player` | The logged-in account of the player `opts.who` | 64 a player | 256 KiB a player |
| `"character"` | server | `storage.player` | The character the player `opts.who` is playing | 64 a character | 256 KiB a character |
| `"server"` | server | `storage.server` | Everyone who uses the plugin on this server | 400,000 | 256 MiB |

A scope the half cannot use (`"server"` on the client, `"profile"` on the server) stops the
plugin with *Invalid data scope for this VM*; a scope whose capability is not declared with
*Capability not declared*; any other scope word with *Invalid data scope*.

**Keys.** 1 to 48 characters of `a-z`, `0-9`, `_`, `.` and `-`, not starting with `.`. The part
before the first `.` may not be `con`, `prn`, `aux`, `nul`, or `com` or `lpt` followed by one
digit (so `con` and `con.1` are refused, `config` is fine). Anything else stops the plugin with
*Invalid data key*.

**Values.** Saved as JSON, at most 16,384 bytes once encoded. Anything else stops the plugin with
*Invalid data value (reason)*, the reason in brackets being the word shown here:

| Lua value | Saved as | Refused |
|---|---|---|
| `true`, `false` | themselves | |
| integer | itself | Beyond plus or minus 9,007,199,254,740,991 (`integer_range`) |
| float | itself; a float with a whole value is saved as an integer (`3.0` reads back as `3`) | NaN and infinities (`number`) |
| string | the same bytes | Anything that is not valid UTF-8, or holds a NUL byte (`utf8`) |
| table with keys exactly 1 to n | a list | Keys that are integers but not 1 to n (`sparse_array`) |
| table with string keys only | an object | More than 256 keys (`json`); string and integer keys together (`mixed_keys`); any other kind of key (`key_type`) |
| empty table | an empty list; reads back as an empty table | |
| `sf.null` | JSON null; reads back as `sf.null` | |
| `sf.empty_object` | an empty object; reads back as an empty table | |
| `nil`, functions, other userdata | | always (`nil`, `type`) |

Also refused: nesting deeper than 8 tables (`depth`), more than 2,048 values in one value,
counting every table and every item (`values`), a table that contains itself (`cycle`), and over
16,384 bytes (`too_large`). Strings read back byte for byte, newlines and tabs included.

**Tags** are four extra fields on each key that `sf.data.find` can match: `a` and `b`, 0 to 64
characters of `A-Z`, `a-z`, `0-9`, `_`, `.`, `:` and `-`; `n` and `m`, whole numbers from
-2,147,483,648 to 2,147,483,647. A `put` always writes all four: the ones you leave out become
`""` and `0`.

**Versions.** Every key has a version: 1 when first written, one more on every later `put`.
`opts.version = n` makes a `put` or `del` happen only if the saved version is exactly `n`, and
`opts.version = 0` only if the key does not exist; otherwise the call answers `"stale"` and
changes nothing. Read, change, then write with the version you read, and two players' changes
cannot overwrite each other.

**`opts`** is always the last argument, either `nil` or a table. A key the call does not take
stops the plugin with *Invalid data options*.

| Option | Calls | |
|---|---|---|
| `who` | every call, scopes `"account"` and `"character"` | The peer whose account or character it is. **Required** there (*Data scope needs opts.who*) and refused anywhere else (*opts.who is only for the account and character scopes*). Malformed: *Invalid data who* |
| `account` | every call that takes `who` | Owner guard: a whole number, 0 to 2,147,483,647, the `account` `sf.player_info` reported. If the player's account is no longer that, the call answers `"stale"` and does nothing. `"account"` and `"character"` scopes only (*opts.account is only for the account and character scopes*). Malformed: *Invalid data account* |
| `character` | every call that takes `who`, scope `"character"` only | Owner guard for the `character` number, as above. Elsewhere: *opts.character is only for the character scope*. Malformed: *Invalid data character* |
| `version` | `put`, `del` | Whole number, 0 to 2,147,483,647, as under *Versions*. Malformed: *Invalid data version* |
| `tags` | `put` | `{ a =, b =, n =, m = }`, each optional, the tag rules above; anything else stops the plugin with *Invalid data tags* |
| `prefix` | `list` | 0 to 48 characters of `a-z`, `0-9`, `_`, `.` and `-`: only keys that start with it (it need not be a key itself). Malformed: *Invalid data prefix* |
| `page` | `list`, `find` | Whole number from 1; default 1. A page past the end is empty. Malformed: *Invalid data page* |
| `per` | `list`, `find` | Entries per page: `list` 1 to 256, default 256; `find` 1 to 32, default 32. Malformed: *Invalid data per* |
| `order` | `find` | `"key"` (the default: keys in byte order) or `"-key"` (reverse). Malformed: *Invalid data order* |

The owner guards exist because the game tells a plugin about a login or character change a moment
after it happens: with a guard, the call checks the player's identity just before it runs.

**Budgets.** Each event may make 48 reads (`get`, `list`, `find`, `usage`) and 8 writes (`put`,
`del`, `batch`, `next_id`); the 49th read stops the plugin with *Data read budget exceeded*, the
9th write with *Data write budget exceeded*. A call is counted once its arguments are accepted.
`sf.data` calls are not host calls. Each plugin may also write 40 keys a second, with bursts of
80 (a `batch` counts each of its operations); past that, writes answer `"rate"`. The time the game
spends answering data calls is not counted against the event's time limit, up to 200 ms an
event.

**Reasons** (the second value after `nil`):

| Reason | Meaning | Answered by |
|---|---|---|
| `"none"` | No such key | `get` |
| `"login"` | The player `who` is not logged in, or (for `"character"`) has no saved character of their own; the player is told once, in their console, what to do | `account` and `character` scopes |
| `"stale"` | A `version` did not match, or an owner guard did | `put`, `del`, `batch`; any call with a guard |
| `"full"` | Past the scope's key or byte limit, a key whose version has reached 2,147,483,647, or `next_id` has run out | `put`, `batch`, `next_id` |
| `"rate"` | Past the write rate | `put`, `del`, `batch`, `next_id` |
| `"corrupt"` | The key exists but its saved value cannot be read: write over it or delete it | `get` |
| `"unavailable"` | The store cannot answer now: no database, a `who` that is not a live connection of this plugin, or any other failure | every call |

**Never write over a key you could not read because it was `"unavailable"`**: the data is still
there.

**Event `migrate(from, to)`:** both halves. When the manifest's `data_version` differs from the
one recorded for the plugin, `migrate` runs once, right after the top level and before any other
event, with the old and new numbers as decimal strings (a plugin that never saved anything has
the old number `"1"`). The new number is recorded only if the event finishes without an error.
A client half gets it only with `storage.local`.

### `sf.data.get(scope, key [, opts])`

**Side:** both · **Capability:** the scope's (`storage.local`, `storage.player` or
`storage.server`) · **Counts as a host call:** no; one read

Reads one key.

| Argument | Type | Rules |
|---|---|---|
| `scope` | string | A scope this half may use |
| `key` | string | A key |
| `opts` | table or nil | `who`, `account`, `character` |

**Returns:** three values: the value, its version (an integer, 1 or more) and its tags
`{ a =, b =, n =, m = }` (every field present). Or `nil, reason`.

**Refusals:** `"none"`, `"login"`, `"corrupt"`, `"stale"` (a guard), `"unavailable"`.

**Errors:** the scope, key and option errors above; *Data read budget exceeded*.

### `sf.data.put(scope, key, value [, opts])`

**Side:** both · **Capability:** the scope's · **Counts as a host call:** no; one write

Writes one key, creating it or replacing its value and tags.

| Argument | Type | Rules |
|---|---|---|
| `scope` | string | A scope this half may use |
| `key` | string | A key |
| `value` | any but `nil` | The value rules above |
| `opts` | table or nil | `who`, `account`, `character`, `version`, `tags` |

**Returns:** the key's new version (1 for a new key), or `nil, reason`.

**Refusals:** `"login"`, `"stale"`, `"full"`, `"rate"`, `"unavailable"`. Replacing a key never
fails on the key count, and a value no larger than the one it replaces always fits.

**Errors:** *Invalid data value (nil)* and the other value reasons; the scope, key and option
errors; *Data write budget exceeded*.

```lua
-- add one to a shared counter without losing a concurrent change
local n, v = sf.data.get("server", "waves")          -- v is the version, or the reason
if n == nil and v ~= "none" then return end           -- "unavailable": leave it alone
local ok, why = sf.data.put("server", "waves", (n or 0) + 1, { version = n and v or 0 })
-- why == "stale": someone else wrote first; read again and retry in a later event
```

### `sf.data.del(scope, key [, opts])`

**Side:** both · **Capability:** the scope's · **Counts as a host call:** no; one write

Deletes one key.

| Argument | Type | Rules |
|---|---|---|
| `scope` | string | A scope this half may use |
| `key` | string | A key |
| `opts` | table or nil | `who`, `account`, `character`, `version` |

**Returns:** `true`, also when there was no such key (without `version`). Or `nil, reason`.

**Refusals:** `"login"`, `"stale"`, `"rate"`, `"unavailable"`.

**Errors:** the scope, key and option errors; *Data write budget exceeded*.

### `sf.data.list(scope [, opts])`

**Side:** both · **Capability:** the scope's · **Counts as a host call:** no; one read

Lists keys, a page at a time, in byte order.

| Argument | Type | Rules |
|---|---|---|
| `scope` | string | A scope this half may use |
| `opts` | table or nil | `who`, `account`, `character`, `prefix`, `page`, `per` |

**Returns:** two values: a list of key strings (empty past the last page) and `total`, the number
of keys that match `prefix` across all pages. Or `nil, reason`.

**Refusals:** `"login"`, `"stale"` (a guard), `"unavailable"`.

**Errors:** the scope and option errors; *Data read budget exceeded*.

```lua
local keys, total = sf.data.list("profile", { prefix = "deck.", per = 20, page = 2 })
```

### `sf.data.find(scope [, where [, opts]])`

**Side:** both · **Capability:** the scope's · **Counts as a host call:** no; one read

Finds keys by prefix and tags, with their values, a page at a time.

| Argument | Type | Rules |
|---|---|---|
| `scope` | string | A scope this half may use |
| `where` | table or nil | Any of `prefix` (as the `prefix` option), `a`, `b` (tag text), `n`, `m` (tag numbers). Every one given must match exactly. `nil` or `{}` matches every key. Any other key stops the plugin with *Invalid data query* |
| `opts` | table or nil | `who`, `account`, `character`, `page`, `per`, `order` |

**Returns:** two values: a list of entries and `total`, the number of matching keys across all
pages. Each entry is `{ key =, value =, version =, tags = { a =, b =, n =, m = } }`. An entry
whose saved value cannot be read has no `value` and `corrupt = true` (its `version` may be 0).
Or `nil, reason`.

**Refusals:** `"login"`, `"stale"` (a guard), `"unavailable"`.

**Errors:** *Invalid data query*, the scope and option errors; *Data read budget exceeded*.

```lua
-- this owner's rooms, ten to a page
local rows, total = sf.data.find("server", { prefix = "room.", n = owner }, { per = 10, page = 1 })
```

### `sf.data.batch(ops)`

**Side:** server · **Capability:** the scope of each operation · **Counts as a host call:** no;
one write however many operations

Up to 8 puts and deletes, applied in order, all or none.

| Argument | Type | Rules |
|---|---|---|
| `ops` | table | A list of 1 to 8 operations and no other keys. Each is a list: `{ "put", scope, key, value [, opts] }` or `{ "del", scope, key [, opts] }`, with the rules and options of `sf.data.put` and `sf.data.del` |

**Returns:** a list with one version per operation, in order (`0` for each `del`). Or
`nil, reason [, index]`, where `index` is the 1-based operation that was refused, when the game
knows which; nothing at all was written.

**Refusals:** `"login"`, `"stale"`, `"full"`, `"rate"` (the whole batch is tested against the
write rate before anything is written), `"unavailable"`.

**Errors:** *sf.data.batch is server only*; *Invalid data batch* (a malformed list or
operation); every error `put` and `del` can raise; *Data write budget exceeded*.

```lua
local versions, why, at = sf.data.batch({
    { "put", "server", "room.12", room, { version = 3, tags = { a = "room", n = owner } } },
    { "del", "server", "invite.12" },
})
```

### `sf.data.next_id(name)`

**Side:** server · **Capability:** `storage.server` · **Counts as a host call:** no; one write

The next number of a counter the plugin names: 1, 2, 3 and so on, never handed out twice, for
ids such as room numbers.

| Argument | Type | Rules |
|---|---|---|
| `name` | string | 1 to 16 characters of `a-z`, `0-9` and `_` |

**Returns:** an integer from 1 to 2,147,483,646, or `nil, reason`.

**Refusals:** `"full"` when the counter has reached 2,147,483,646; `"rate"`; `"unavailable"`.

**Errors:** *Capability not declared*, *Invalid data id name*, *Data write budget exceeded*.

```lua
local id = sf.data.next_id("room")
if id then sf.data.put("server", "room." .. id, room, { version = 0 }) end
```

### `sf.data.usage(scope [, opts])`

**Side:** both · **Capability:** the scope's · **Counts as a host call:** no; one read

How much of its allowance an owner uses.

| Argument | Type | Rules |
|---|---|---|
| `scope` | string | A scope this half may use |
| `opts` | table or nil | `who`, `account`, `character` |

**Returns:** `{ keys =, bytes =, max_keys =, max_bytes = }`, all integers: the keys and saved
bytes this owner holds now, and the scope's limits from the table above. Or `nil, reason`.

**Refusals:** `"login"`, `"stale"` (a guard), `"unavailable"`.

**Errors:** the scope and option errors; *Data read budget exceeded*.

## The player

`self.state` and `players.nearby` (client); `player.identity`, `player.origin` and `player.near`
(server). `sf.self`: Text Alerts. `sf.player_info`: Holo Table, Instruments, Pazaak and Classic
Sabacc, Tracker. `sf.player_origin`: Holo Table. `sf.near`: Instruments. `players.nearby`: none
yet.

`sf.target` and `sf.nearby` give only what the player would see on screen: a disguised player's
disguise, never anyone hidden from them.

### `sf.self()`

**Side:** client · **Capability:** `self.state` · **Counts as a host call:** yes

What the player's own HUD and character screen show of them.

**Returns:** a table, or `nil` before the game has its first picture of the player.

| Field | Type | |
|---|---|---|
| `name` | string | The player's name, colour codes removed: 1 to 60 bytes, no control bytes (it may be UTF-8) |
| `character` | string | `""` when not playing a character, else 1 to 32 characters of `A-Z`, `a-z`, `0-9`, `_`, `*` and `-` (a disposable extra is `"extra"`) |
| `logged_in` | boolean | Logged in to a StoryForce account |
| `health` | integer | 0 to 9,999 |
| `force` | integer | Force points, 0 to 9,999 |
| `weapon` | string | One of `none`, `stun_baton`, `melee`, `saber`, `bryar_pistol`, `blaster`, `disruptor`, `bowcaster`, `repeater`, `demp2`, `flechette`, `rocket_launcher`, `thermal`, `trip_mine`, `det_pack`, `concussion`, `bryar_old`, `emplaced_gun`, `turret`, `other` |
| `spectator` | boolean | Spectating or following someone. Then `health` and `force` are 0, `weapon` is `"none"` and `dead` is false |
| `dead` | boolean | |

`nil, "refused"` if the game's answer breaks these rules, `nil, "unavailable"` if it has none.

**Errors:** *Capability not declared*.

**Events** (with `self.state`):

| Event | When |
|---|---|
| `self_spawn("", "")` | The player respawned, or joined the game from spectating |
| `self_death("", "")` | The player died |
| `self_character(character, name)` | The character or name changed (after holding still for 250 ms), with the new `character` and `name` as in the table. Also once when each run of the client half starts, so it learns them without asking |

`self_spawn` and `self_death` are never raised when the client half starts, only for changes
while it runs.

### `sf.target()`

**Side:** client · **Capability:** `players.nearby` · **Counts as a host call:** yes

Who the player's crosshair is on: the name the game shows under the crosshair right now, under
exactly its rules.

**Returns:** `{ name =, kind =, distance =, key = }`, or `nil, reason`.

| Field | Type | |
|---|---|---|
| `name` | string | The name shown, 1 to 60 bytes (a disguised player's disguise) |
| `kind` | string | `"player"` or `"npc"` |
| `distance` | integer | Whole world units from the player, 0 to 65,536 |
| `key` | string | A speaker key: `k` and up to 11 digits. The same key a chat line from the same shown person carries; it stays the same until the map or the video mode changes |

A piloted vehicle gives its pilot. NPCs count only when they have a name.

**Refusals:** `"none"` when the crosshair names nobody: no one there, a cloaked or hidden one, or
crosshair names turned off. `"refused"` for an answer that breaks the rules above.

**Errors:** *Capability not declared*.

### `sf.nearby([range])`

**Side:** client · **Capability:** `players.nearby` · **Counts as a host call:** yes

The players and named NPCs within the distance the player's character would hear speech, nearest
first. Names and distances only, never positions.

| Argument | Type | Rules |
|---|---|---|
| `range` | string or nil | `"whisper"`, `"say"` (the default) or `"shout"`: how far a whisper, normal speech or a shout carries for this character |

**Returns:** a list of up to 16 entries shaped like `sf.target()`'s table, nearest first; `{}`
when nobody is in range. `{}, "unavailable"` (two values) when the game cannot tell yet.

Left out: the player themselves and any body they control, anyone not drawn or cloaked, a player
using Mind Trick on this player, spectators, and NPCs without a name. A piloted vehicle lists its
pilot once.

**Errors:** *Capability not declared*, *Invalid range*.

## Shown names

`players.names`, client. **New in 0.9.1**; no official plugin uses it yet.

A client half can list who is connected and replace **the name its own player is shown** for
another player's character. Nothing is sent to the server and nobody else sees the change: it is
how this one player's game presents the others, for example a stranger shown as their species
until the two characters have met.

**Where a shown name appears.** Wherever the game draws or prints that player's name on this
client: under the crosshair and over the head, the scoreboard, the radar, the team and spectator
overlays, the HUD, Force Sense, the kill line, what `sf.target` and `sf.nearby` return, and the
speaker of every chat line in both the chat box and the console.

- Lines already in the chat box are corrected when a shown name is set, changed or cleared, for
  lines whose speaker the game knows. Comlink broadcast lines are left as they were, and so is
  what the console has already printed.
- A Mind Trick disguise still wins in the chat box and over the head; the shown name replaces the
  real name underneath.
- **Not covered:** the menus' own player lists, NPC names, and lines the server prints that are
  not chat (such as the answers to commands that list players). It is a presentation on the
  player's own computer, not a secret: a player without the plugin sees real names.
- The local player's own name is never replaced.

**How long it lasts.** A shown name follows the character: across reconnects, a change of slot
and a rename, and it can be set before that character joins. Shown names end when the plugin
stops or is turned off, and with the game session (a map change, a video restart). To keep them,
save what you know with [`sf.data`](#saving-data) and set them again on `players`.

**Event**

| Event | When |
|---|---|
| `players("", "")` | The list changed: someone joined or left, switched character, was renamed or changed species. At most once a frame. It carries nothing: call `sf.players()` |

### `sf.players()`

**Side:** client · **Capability:** `players.names` · **Counts as a host call:** yes

Every **other** connected player, in the server's slot order: at most 32.

**Returns:** a list of tables; `{}` when nobody else is connected. `{}, "unavailable"` (two
values) when the game has no list.

| Field | Type | |
|---|---|---|
| `character` | integer | The character's stable number, the same one `sf.actor_key(actor).character` gives a server half, so the two halves can name a character to each other. `0` for a player with no character loaded, who cannot be given a shown name |
| `account` | integer | The account's number, as `sf.actor_key` gives it. `0` exactly when `character` is `0` |
| `name` | string | The real name **with its colour codes**, 1 to 63 bytes |
| `plain` | string | The same without colour codes; may be `""` |
| `species` | string | The character's species as its player wrote it; `""` when unset |
| `shown` | string | What this player is shown for them now: the real name, or the shown name a plugin set |
| `key` | string | The speaker key `sf.target`, `sf.nearby` and a chat line's details give for this player, so a crosshair target or a chat line can be matched to a character |

**Errors:** *Capability not declared*.

### `sf.player_name_set(character, text)`

**Side:** client · **Capability:** `players.names` · **Counts as a host call:** yes

From now on this game shows `text` wherever it would show that character's name.

| Argument | Type | Rules |
|---|---|---|
| `character` | integer | A character number from `sf.players()`, 1 to 2,147,483,647. The character need not be connected |
| `text` | string | 1 to 63 bytes of printable ASCII (32 to 126) without `"`. Colour codes are allowed, so a mask can keep the real name's colours |

**Returns:** `true`, or `false, reason`. Setting the text a character already has is `true` and
changes nothing.

**Refusals:** `"full"` when 64 shown names are set on this client, all plugins together; `"busy"`
when another plugin named that character first; `"unavailable"` on a game without shown names.

**Errors:** *Capability not declared*, *Invalid character*, *Invalid player name*.

### `sf.player_name_clear([character])`

**Side:** client · **Capability:** `players.names` · **Counts as a host call:** yes

Drops the shown name this plugin set for one character, or, with no argument (or `nil`), every
one it set. The real names come back.

**Returns:** how many were dropped, an integer; `0` when there was none.

**Errors:** *Capability not declared*, *Expected at most a character*, *Invalid character*.

```lua
-- client.lua: strangers are shown as their species until met
local met = {}

local function mask(row)
    local species = row.species ~= "" and row.species or "Stranger"
    return species .. " - ????"
end

return {
    players = function()
        for _, row in ipairs(sf.players()) do
            if row.character > 0 and not met[row.character] then
                sf.player_name_set(row.character, mask(row))
            end
        end
    end,
    command = function(text)                    -- "/met", defined with sf.command_define
        if text ~= "met" then return end
        local seen = sf.target()                -- needs players.nearby
        if not seen then return end
        for _, row in ipairs(sf.players()) do
            if row.key == seen.key and row.character > 0 then
                met[row.character] = true
                sf.player_name_clear(row.character)
            end
        end
    end,
}
```

### `sf.player_info(peer)`

**Side:** server · **Capability:** `player.identity` · **Counts as a host call:** no; its own
budget of 64 calls per event

Who a player using the plugin is, as the server knows them.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer |

**Returns:** a table, or `nil` when `peer` is not a live connection of this plugin or the server
cannot read the player's character right now.

| Field | Type | |
|---|---|---|
| `name` | string | The display name: 1 to 60 printable ASCII characters without `^`, `"`, `\`, `;`, `%` or `\|`, single spaces, none at either end |
| `account` | integer | Their StoryForce account's number, the same every time they log in; 0 when not logged in |
| `character` | integer | A number for the character they are playing, the same every time; 0 when none. Never set without an account |
| `admin` | integer | Their account's admin level, 0 to 255; 0 when not logged in |
| `member` | integer | Their account's member status, 0 to 255; 0 when not logged in |
| `director` | boolean | Director mode is on for them right now |
| `logged_in` | boolean | `account` is not 0 |

**Errors:** *Capability not declared*; *Expected bounded plain text*, *Invalid connection
handle*; *Player info budget exceeded* on the 65th call in one event.

**Event `identity(peer, "")`:** something `sf.player_info` reports changed for that player
(login, logout, character switch, rename, director or rank change). Read it again.

```lua
-- in message(peer, payload): keep scores per character, not per connection
local who = sf.player_info(peer)
if not who or who.character == 0 then return end
```

### `sf.player_origin(peer)`

**Side:** server · **Capability:** `player.origin` · **Counts as a host call:** yes

Where a player using the plugin is standing.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer |

**Returns:** five values `x, y, z, map, instance`: whole world units, each within plus or minus
131,072; the map's short name (lower case, without `maps/` or `.bsp`, as `sf.chart_here` gives
it); and the room the position is in: `0` for the map itself, or the number of a private copy
of an area (see [`world.instance`](world.md#instances)). Compare positions only within the same `instance`. Or `nil`
when the player is not in the world (spectating, following, dead, between rounds), is hidden
from anyone (cloaked, not drawn, or using Mind Trick on someone), or `peer` is not a live
connection of this plugin.

**Errors:** *Capability not declared*, *Expected bounded plain text*, *Invalid connection
handle*.

### `sf.near(peer, radius)`

**Side:** server · **Capability:** `player.near` · **Counts as a host call:** yes

Which other players using the plugin are near one of them. Distances only, never positions.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer |
| `radius` | whole number | 1 to 4,096 world units |

**Returns:** a list of up to 16 entries `{ peer =, distance = }`, nearest first (`distance` in
whole world units, 0 to `radius`); `{}` when nobody is that close. Only other players of this
plugin who are in the world, in the same room as `peer`'s player (the same `instance` as
`sf.player_origin` gives), and whom that player could see now (a cloaked or otherwise hidden
player is never listed). `nil, "unavailable"` when `peer`'s own player is not in the world
(spectating, following, dead) or is not a live connection of this plugin.

**Errors:** *Capability not declared*, *Expected bounded plain text*, *Invalid connection
handle*, *Invalid near radius*.

## The map

All client except where noted. `map.info`, `map.layout`, `map.catalog` and `self.position`:
Holo Table. `self.view` and `map.file`: none yet. Map coordinates are world units; a map's
**short name** is its path in lower case without `maps/` and `.bsp`, 1 to 48 characters of
`a-z`, `0-9`, `_`, `/` and `-`, such as `mp/ffa3`.

### `sf.map()`

**Side:** client · **Capability:** any of `map.info`, `self.view` · **Counts as a host call:**
yes

The loaded map and the camera. Each field is there only with the capability that owns it.

**Returns:** a table, or `nil` before the game knows the map or when there is nothing to give.

| Field | Capability | Type | |
|---|---|---|---|
| `path` | `map.info` | string | The map's path as the game loads it, `maps/<name>.bsp` (up to 127 characters, case as the server gave it) |
| `origin` | `self.view` | list | `{ x, y, z }`: where the camera is this frame |
| `angles` | `self.view` | list | `{ pitch, yaw, roll }` in degrees: where the camera looks |
| `fov` | `self.view` | number | The horizontal field of view in degrees |

A plugin that also holds `net.service` gets the `self.view` fields only while its own scene is
shown or minimised.

**Errors:** *Capability not declared* (neither capability).

### `sf.chart_here()`

**Side:** client · **Capability:** any of `map.layout`, `self.position` · **Counts as a host
call:** yes

The loaded map's extent and where the player stands, for placing them on a chart. Each field is
there only with the capability that owns it.

**Returns:** a table, or `nil` when the game does not know the map or its extent yet, or when the
player is not in the world and the plugin has neither `map.info` nor `map.layout`.

| Field | Capability | Type | |
|---|---|---|---|
| `map` | `map.info` | string | The short name |
| `x`, `y`, `z` | `self.position` | integers | The player's position, rounded to whole units, within plus or minus 131,072. Absent while spectating, following someone or dead |
| `x1`, `y1`, `x2`, `y2` | `map.layout` | integers | The map's extent on the ground: `x1 < x2`, `y1 < y2`, within plus or minus 131,072 |

A plugin that also holds `net.service` gets `x`, `y` and `z` only while its own scene is shown or
minimised.

**Errors:** *Capability not declared* (neither capability).

### `sf.chart_map(map)`

**Side:** client · **Capability:** `map.layout` · **Counts as a host call:** yes

The extent and spawn points of a map, including one the player is not on, for charting it. Any
event.

| Argument | Type | Rules |
|---|---|---|
| `map` | string | A short name |

Only three maps may be asked about, so a plugin cannot find out which maps a player has
installed: the loaded map; the map this run of the client half last received in a `map_pick`
event; and the map of the chart on this plugin's [board](world.md#boards). The third, when it is neither of the
others, may change at most once every 10 seconds per plugin.

**Returns:** `{ map =, x1 =, y1 =, z1 =, x2 =, y2 =, z2 =, spawns = }`, or `nil, reason`. `map`
is the name asked; `x1 < x2`, `y1 < y2` and `z1 <= z2`, all integers within plus or minus
131,072; `spawns` a list of up to 16 player spawn points `{ x =, y =, z = }` in the map's order
(it may be empty).

**Refusals:**

| Reason | |
|---|---|
| `"loading"` | The game opens the map on a later frame; the `chart_map` event follows |
| `"missing"` | The map is not installed here |
| `"invalid"` | The map fails the game's checks |
| `"denied"` | Not one of the three maps above |
| `"rate"` | A map allowed only by the third rule that differs from the last such map, within 10 seconds of it; or too many maps already waiting to load |
| `"unsupported"` | This game cannot open other maps |

**Errors:** *Capability not declared*, *Invalid map name*.

**Event `chart_map(map, state)`:** after `"loading"`, once the game knows: `state` is `"ready"`
(ask again and it answers at once), `"missing"` or `"invalid"`. Sent to the run of the client
half that asked.

### `sf.chart_floors()`

**Side:** client · **Capability:** `map.layout` · **Counts as a host call:** yes

The floor heights of the area the chart on this plugin's board shows, for a height slider. Any
event.

**Returns:** `{ z1 =, z2 =, floors = }`: `z1` and `z2` the lowest and highest standing surface in
the area, and `floors` a list of up to 32 distinct floor heights, lowest first, each between
`z1` and `z2`. A chart cut at height `z` shows the first floor below `z` within 1,024 units, so
set the slider a little above a floor. `nil` while the area has not been scanned yet (the board
is hidden, shows another chart, or is still scanning) or the board has no chart.

**Errors:** *Capability not declared*.

**Event `chart_ready(map, "")`:** the area of the chart on this plugin's board has been scanned,
so `sf.chart_floors()` now answers. Raised when the scan of a new area finishes; changing only
the height raises nothing.

### `sf.map_pick(id [, current])`

**Side:** client · **Capability:** `map.catalog` · **Counts as a host call:** yes

Opens the game's list of the maps installed on this computer so the player can choose one. The
plugin learns only the map chosen, never the list. **Only from `open` or `action`.**

| Argument | Type | Rules |
|---|---|---|
| `id` | string | An id. The events hand it back |
| `current` | string or nil | A short name to select when the list opens |

The player can type to filter the list, move with the arrow keys and press Enter to choose;
Backspace with nothing typed closes it.

**Returns:** `true` when the list opened, or `false, reason`.

**Refusals:** `"refused"` when another dialog or picker is open or the plugin cannot take the
screen; `"unavailable"`.

**Errors:** *Capability not declared*; *sf.map_pick requires open or a menu action*; *Invalid map
pick id*, *Invalid map name*.

**Event `map_pick(id, map)`:** the player chose `map`, a short name. From then on it is this run's
picked map for `sf.chart_map`. **Event `map_pick_cancel(id, "")`:** the list closed without a
choice.

### `sf.map_identity([op])`

**Side:** client · **Capability:** `map.file` · **Counts as a host call:** yes

Which file the loaded map came from. Any event, but not the script's top level.

| Argument | Type | Rules |
|---|---|---|
| `op` | string or nil | `nil` to read; `"recheck"` (only from `action`) to check the file again |

**Returns** for a read: a table, or `nil` when the game cannot say.

| Field | Type | |
|---|---|---|
| `state` | string | `"none"`, `"refused"`, `"hashing"` or `"ready"` |
| `reason` | string | `""` unless `state` is `"refused"`; then one of the words below |
| `archive` | string | The package file the map came from: a file name only, never a folder, up to 128 characters; may be `""` |
| `size` | integer | That file's size in bytes; 0 for a stock game package |
| `sha256` | string | The file's fingerprint, 64 hex digits, only for a plugin that also holds `net.service`; `""` for every other plugin |
| `bsp` | string | The map's path inside it, lower case, `maps/...` without `.bsp`, up to 63 characters; may be `""` |
| `bsps` | integer | How many maps the package holds |
| `kind` | string | `"pak"` (a package of its own), `"base"` (one of the game's stock packages) or `""` |
| `progress` | integer | 0 to 100 while `"hashing"`; 100 when `"ready"`; 0 otherwise |

For a plugin without `net.service`, a map in a package of its own never reads `"hashing"` or
`"ready"` (it reads `state = "none"` with its name and size); `"ready"` comes only for a stock
package; the file is never fingerprinted for it. For a plugin with `net.service`, the file is
fingerprinted only while its own scene is shown or minimised, and a change of `state` or
fingerprint raises its `service("identity", state)` event (see
[Online services](service.md#the-service-event)).

`reason` words: `"not_found"` (the file cannot be found), `"loose"` (the map is a loose file,
not in a package), `"sealed"` (a package the game does not identify), `"storyforce"` (StoryForce's
own package), `"not_pk3"` (the archive is not a `.pk3`), `"stock_name"` (named like a stock
package but is not one), `"bad_name"` (a file or map name that cannot be used), `"too_small"`,
`"too_large"` (the file's size is outside what can be identified), `"hash"` (the fingerprint
failed).

**Returns** for `"recheck"`: `true` when the game accepted it, else `false`. It only matters with
`net.service`, where it fingerprints the file again: without it the name and size are always
current.

**Errors:** *Capability not declared*; *Service calls need an event* at the top level; *Service
call needs a menu action* for `"recheck"` outside `action`; *Map identity op must be recheck*.

## Unique ids

`net.service`, client. No official plugin uses it yet. `net.service` itself is on
[Online services](service.md); `sf.uuid` is here because it is a general helper.

### `sf.uuid()`

**Side:** client · **Capability:** `net.service` · **Counts as a host call:** yes

A new random id, for naming something a website will keep. Any event, but not the script's top
level.

**Returns:** a version 4 UUID from the operating system's secure generator, in lower case,
`xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx` (36 characters); `nil` if the generator fails.

**Errors:** *Capability not declared*; *Service calls need an event* at the top level.

# Chat, sound, voices and media

How a plugin reads, colours and changes the chat the player sees, speaks in chat for a player,
plays sounds and scheduled voices, and plays media through a media provider, in StoryForce 0.9.

- [Reading this page](#reading-this-page)
- [Reading chat (`chat.read`)](#reading-chat-chatread)
- [Colouring chat (`chat.mark`)](#colouring-chat-chatmark)
- [Changing and hiding chat (`chat.edit`)](#changing-and-hiding-chat-chatedit)
- [Filling the chat box (`chat.compose`)](#filling-the-chat-box-chatcompose)
- [Centred notices (`chat.notices`)](#centred-notices-chatnotices)
- [Action lines (`chat.act`)](#action-lines-chatact)
- [Invitations (`net.invite`)](#invitations-netinvite)
- [Sounds (`ui.sound`)](#sounds-uisound)
- [Voices (`audio.voices`)](#voices-audiovoices)
- [Emote and model pickers (`ui.input`)](#emote-and-model-pickers-uiinput)
- [Media playback (`media.playback`)](#media-playback-mediaplayback)
- [Media sessions (`media.session`)](#media-sessions-mediasession)
- [Board images (`media.images`, `media.authorize`)](#board-images-mediaimages-mediaauthorize)

## Reading this page

- **Errors stop the plugin.** A wrong argument (wrong type, out of range, a bad character) is a
  script error: that half of the plugin stops, as described under *Limits* in the
  [guide](../../README.md). Each entry lists the error messages, as the game words them.
- **Refusals do not.** When the game says no for now, the call returns `false` (or `nil`) and a
  reason word. A refusal changes nothing in the game; the entries say where one still counts
  against an allowance.
- **Host calls.** Every function on this page counts as one of the event's calls to the game:
  32 on the client, 64 on the server ([Limits](../limits.md#calls-to-the-game)). Past that the plugin stops with *Too many host calls in one
  event*. Calling a function whose capability the manifest does not declare stops it with
  *Capability not declared*.
- **`"unavailable"`** means the game cannot do this here (no support, no sound device, no
  provider). Do less; never retry in a loop.
- **A whole number** means a Lua number with an exact integer value. Where an entry says
  *strict*, a numeric string such as `"5"` is an error too.
- **Event handlers** always get two strings, `(value, detail)`; a part the event does not use is
  `""`.

## Reading chat (`chat.read`)

`chat.read` (client) lets a plugin read each chat line the player is shown, as it arrives, and
the lines the player clicks in chat pick mode. Used by **Text Alerts**.

### Event `chat(text, detail)`

Raised once for each chat line, just before it enters the player's chat box, in every running
plugin that holds `chat.read`.

| Argument | Type | Meaning |
|---|---|---|
| `text` | string | The line as it will be shown, speaker part included (`Kyle: hello`): colour codes removed, control characters turned into spaces, 0 to 383 bytes. UTF-8 characters pass through, so count bytes, not letters. |
| `detail` | string | Four fields joined by single spaces, in this order (below). Split it with `sf.split(detail, " ")` ([`sf.split`](core.md#sfsplittext-sep--max)). |

The fields of `detail`:

| # | Field | Type | Meaning |
|---|---|---|---|
| 1 | `id` | whole number as text | The line's id, 1 to 2147483647, no leading zero. Not reused before the next map change, reconnect or video restart. Pass it to `sf.chat_line`, `sf.chat_mark`, `sf.chat_replace`, `sf.chat_hide`. |
| 2 | `channel` | word | Where the line came from: `say` (speech), `me` (an action line, including `sf.act` lines), `tell` (a private message), `team`, `ooc` (out of character), `com` (a comlink line), `whisper`, `shout`, `npc` (an NPC speaking), `dn` (Director Notes), `roll` (a dice roll) or `other` (anything else, such as system lines). |
| 3 | `own` | `"0"` or `"1"` | `"1"` when the speaker is the player themself, also when they speak through an NPC or a persona they control. |
| 4 | `body` | whole number as text | The 1-based byte in `text` where the message starts, after the speaker part; `"0"` when the game does not know. It is never past the end of `text`. |

How lines are offered:

- Plugins see a line one after another, sorted by plugin id. Each sees the text as the plugins
  before it left it (a replaced line arrives replaced). A plugin that hides the line ends the
  chain: plugins after it never see it.
- Each `chat` event has a **20 ms** time limit, not the client's usual 250 ms
  ([Time limits](../events.md#time-limits)). An event that takes
  10 ms or more is a strike; five strikes with no more than 10 seconds between them stop the
  plugin (*its timer, key, chat or message events kept running too long*).
- When chat is busy, some lines go into the chat box without being offered to any plugin. A
  plugin that marks, changes or hides lines is a convenience for the player: never rely on it to
  silence or moderate another player.
- A line the player will not see in the chat box is not offered, and the console copy of a line
  is never offered, changed or hidden.
- A line that arrives while a plugin event is already running (for example one a plugin's own
  call printed) goes into the box without being offered.
- On the server half, an event also called `chat` comes from `game.events`. It is a different
  event with [its own details](../events.md#chatpeer-detail).

Only during a line's own `chat` event may a plugin mark, replace or hide that line.

```lua
chat = function(text, detail)
    local d = sf.split(detail, " ")
    if d[3] == "1" then return end                 -- the player's own line
    local body = tonumber(d[4])
    -- look for words from `body` (or 1 when it is 0) with sf.find_words, then mark them
end,
```

### Event `chat_click(text, detail)`

The player clicked a line in **chat pick mode**. `text` and `detail` have exactly the shapes of
the `chat` event, for the clicked line as the box holds it now.

- The player enters pick mode with the console command `plugin chatpick` (they can bind it:
  `bind <key> plugin chatpick`) while some running plugin holds `chat.read` and nothing else has
  the screen. A left click on a line picks it; Esc, the right mouse button or the command again
  leaves pick mode.
- Every running plugin holding `chat.read` gets the click, sorted by plugin id, under the same
  20 ms limit and strike rule as `chat`.
- Like `action`, `chat_click` may open a window
  ([Events that may open a window](../events.md#events-that-may-open-a-window)) and may call
  `sf.chat_compose`. Unlike `action`,
  the calls that need `action` (`sf.input`, `sf.sound_pick`, `sf.emote_pick`, `sf.model_pick`,
  `sf.media_pick` and the like) stop the plugin with *Dialog requires a menu action*.
- The line is already in the box: `sf.chat_mark`, `sf.chat_replace` and `sf.chat_hide` answer
  `false, "none"`.

### `sf.chat_line(id)`

**Side:** client · **Capability:** `chat.read` · **Counts as a host call:** yes

Reads one chat line by its id, from any event: the line being offered now, or one still shown in
the chat box. Use it to learn who spoke, which the `chat` event's detail never says.

| Argument | Type | Rules |
|---|---|---|
| `id` | whole number, strict | 1 to 2147483647: an id from a `chat` or `chat_click` detail. |

**Returns:** a table, or `nil, reason`. The table's fields:

| Field | Type | Meaning |
|---|---|---|
| `text` | string | The line's current text, as in the `chat` event (after any replacement). |
| `channel` | string | As in the `chat` event. |
| `own` | boolean | `true` when the player is the speaker. |
| `body` | integer | As in the `chat` event: 0, or the 1-based byte where the message starts. |
| `speaker` | string | The speaker's name as the line shows it, colour codes removed, 1 to 60 bytes (UTF-8 allowed); `""` when `kind` is `"none"`. A disguised player's line names the disguise. |
| `kind` | string | `"player"`, `"npc"` or `"none"` (no speaker: a system line). A dice roll's speaker is the player who rolled. |
| `key` | string or absent | Present exactly when `kind` is not `"none"`: `k` followed by 1 to 11 digits, the first not `0`. The same key for the same shown identity until the next map change, reconnect or video restart, so you can count or mute a speaker. A disguised player's key is not their real one. [`sf.nearby`](core.md#sfnearbyrange) and [`sf.target`](core.md#sftarget) (`players.nearby`) give the same key for the same shown identity. |
| `language` | string or absent | A language key, 1 to 32 characters of `a-z`, `0-9` and `_`: present only when the character understood the line or the shown line names its language. |
| `understood` | boolean or absent | `true` when the shown words are the real words, `false` when they are not (garbled, or only "sounds like ..."); absent when the line did not go through the language system (`/me`, OOC, system lines, rolls, Director Notes). |

**Refusals** (returned; the plugin keeps running): `nil, "none"` when the line is neither being
offered now nor shown in the chat box (it scrolled or faded away, or was hidden); `nil, "refused"`
when the game's answer broke these rules (treat it as `"none"`); `nil, "unavailable"` when this
game cannot read chat lines.

**Errors** (stop the plugin): *Invalid chat line* when `id` is not a whole number from 1 to
2147483647.

## Colouring chat (`chat.mark`)

`chat.mark` (client, and the manifest must also declare `chat.read`, or the package is refused)
colours parts of a chat line without changing its words. Used by **Text Alerts**.

### `sf.chat_mark(id, from, to, colour)`

**Side:** client · **Capability:** `chat.mark` · **Counts as a host call:** yes; at most **16
marks per line, shared by all plugins**

Colours bytes `from` to `to` of the line being offered, inside that line's own `chat` event.

| Argument | Type | Rules |
|---|---|---|
| `id` | whole number, strict | 1 to 2147483647: the id from this `chat` event's detail. |
| `from`, `to` | whole numbers, strict | 1-based, inclusive byte offsets into the line's **current** text, with `1 <= from <= to`. |
| `colour` | string | One character `0`-`9`, `a`-`z` or `A`-`Z` (a colour code, as in `^1`), or `#` and six hex digits (`"#FFAA00"`). |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` outside this line's own `chat` event (another id, any other event,
`chat_click` included, or after this plugin hid the line); `"refused"` when `to` is past 383 or
past the end of the current text, or the range overlaps a mark already on the line (any
plugin's); `"full"` when the line already carries 16 marks; `"unavailable"` when this game cannot
mark lines.

**Errors:** *Invalid chat line*; *Invalid chat range* when `from` or `to` is not a whole number,
`from` is below 1 or `to` is below `from`; *Invalid colour*.

How the shared limit works:

- The 16 marks belong to the line, not to a plugin. Plugins mark in plugin id order, so a plugin
  later in the order may find the line `"full"`, or a word already marked (`"refused"`).
- Offsets count the line's current text. If an earlier plugin replaced the text, your `text`
  argument is already the new text; if you replace it yourself, read it again with
  `sf.chat_line(id)` before marking.
- A replacement by any plugin removes every mark made on the line so far.
- After a mark, the colour that was in force before it is restored, so the rest of the line keeps
  its colour.
- The marks are put into the line once every plugin has seen it. If the colour codes would make
  the line longer than a chat line may be, the marks made last are left out.

```lua
local ok, why = sf.chat_mark(id, s, e, "3")
if not ok and why ~= "refused" then return end   -- "full", "none": no later mark will fit
```

## Changing and hiding chat (`chat.edit`)

`chat.edit` (client, and the manifest must also declare `chat.read`) changes or hides a line
before the player sees it. No official plugin uses it yet.

### `sf.chat_replace(id, text)`

**Side:** client · **Capability:** `chat.edit` · **Counts as a host call:** yes; once per line per
plugin

Replaces what the line being offered says, inside that line's own `chat` event.

| Argument | Type | Rules |
|---|---|---|
| `id` | whole number, strict | 1 to 2147483647: the id from this `chat` event's detail. |
| `text` | string | 1 to 300 bytes; no control characters, no DEL, no `^` and no `"`. UTF-8 characters are allowed. |

When the line's `body` is above 0, only the message (from `body` to the end) is replaced and the
speaker part stays as the game wrote it. When `body` is 0, the whole line is replaced. The player
sees a grey `*` before a replaced line; it is not part of the text and not counted in offsets.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` outside this line's own `chat` event, or after the line was hidden;
`"refused"` for a second replacement of the same line by this plugin, or when the new text would
not read as the speaker part followed by your text; `"full"` when the speaker part and your text
together would not fit one chat line (377 bytes, the speaker part's colour codes included);
`"unavailable"` when this game cannot change lines.

**Errors:** *Invalid chat line*; *Invalid chat text* when `text` is not a string, is empty or
longer than 300 bytes, or has a byte the rules above forbid.

A replacement removes every mark on the line, from every plugin. Plugins later in the order see
the new text and may replace it again.

### `sf.chat_hide(id)`

**Side:** client · **Capability:** `chat.edit` · **Counts as a host call:** yes

Keeps the line being offered out of the chat box, inside that line's own `chat` event. The
console copy is not affected.

| Argument | Type | Rules |
|---|---|---|
| `id` | whole number, strict | 1 to 2147483647: the id from this `chat` event's detail. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` outside this line's own `chat` event, or when this plugin already hid it;
`"unavailable"` when this game cannot hide lines.

**Errors:** *Invalid chat line*.

After a hide, plugins later in the order never see the line, and every `sf.chat_mark`,
`sf.chat_replace` and `sf.chat_hide` for it in this event answers `false, "none"`.

## Filling the chat box (`chat.compose`)

`chat.compose` (client) opens the player's chat box with text in it, which only the player can
send. No official plugin uses it yet.

### `sf.chat_compose(text [, mode])`

**Side:** client · **Capability:** `chat.compose` · **Counts as a host call:** yes; at most once a
second

Opens the game's chat entry box with `text` filled in. It never sends: the player edits it and
presses Enter, or closes it.

| Argument | Type | Rules |
|---|---|---|
| `text` | string | 0 to 200 bytes; no control characters, no DEL, no `"`; UTF-8 characters allowed. Its first character that is not a space may not be `/` or `\`: a plugin cannot stage a command. |
| `mode` | string, optional | `"say"` (the default) or `"team"`. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` when called outside an `action`, `command` or `chat_click` event (the
script's first run included); `"rate"` more than once a second; `"refused"` while one of the
game's plugin dialogs or pickers (an `sf.input` box, for example) is open over the plugin's
window, or when the game would not open the box (it is already open); `"unavailable"` when this
game cannot open the chat box for a plugin.

**Errors:** *Invalid chat text*; *Invalid chat mode*.

```lua
action = function(id)
    if id == "reply" then sf.chat_compose("Agreed, ") end
end,
```

## Centred notices (`chat.notices`)

`chat.notices` (client) has no function: it delivers one event. No official plugin uses it yet.

### Event `notice(text, detail)`

Raised when the player's screen shows a centred notice: a director's announcement, a hint, a
reveal or a system message.

| Argument | Type | Meaning |
|---|---|---|
| `text` | string | The notice as shown, on one line: colour codes removed, line breaks turned into spaces, `"` turned into `'`, backslashes and control characters dropped; 1 to 255 bytes. UTF-8 characters pass through. |
| `detail` | string | Two fields joined by a single space, in this order: `kind` then `priority`. |

| # | Field | Meaning |
|---|---|---|
| 1 | `kind` | `announce`, `hint`, `reveal` or `system`. |
| 2 | `priority` | One digit, the notice's rank: the higher number outranks the lower (0 is the least urgent). In 0.9, `3` for an announcement, `2` system, `1` a reveal, `0` a hint. |

At most 4 `notice` events a second reach a plugin; past that the newest waits and replaces any
older one still waiting. A notice the player replays for themself raises nothing.

## Action lines (`chat.act`)

`chat.act` (server) posts an action line in chat as a player's own character. No official plugin
uses it yet.

### `sf.act(peer, text)`

**Side:** server · **Capability:** `chat.act` · **Counts as a host call:** yes; per player, one
line every 3 seconds and 10 a minute (all plugins together)

Posts `text` as an action line of that player's character, exactly as a `/me` from them would
go out, followed by a grey tag `(plugin: <your plugin's name>)` that names your plugin (its
manifest name, up to 32 characters). Only for the player whose `message` you are handling now.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The connection handle of the player whose `message` event is running. |
| `text` | string | 1 to 120 characters of printable ASCII without `^`, `"`, `\`, `;` or `%`, and no space at either end. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` when `peer` is not the player whose `message` this event is handling
(every other event, and every other player), or that player cannot speak in character right
now: spectating or following someone, dead, controlling an NPC, during the end-of-map
intermission, or not logged in on a server that requires it for chat; `"rate"` when that player
already had a plugin action line in the last 3 seconds, or 10 in the last minute; `"refused"`
when `text` starts with `/`, or `peer` is not a player using this plugin; `"unavailable"` when the
server cannot post action lines.

**Errors:** *Expected bounded plain text* or *Invalid connection handle* for a malformed `peer`;
*Invalid act text*.

The line is not raised as a `chat` event in any plugin's server half.

```lua
message = function(peer, payload)
    if payload == "draw" then
        local ok, why = sf.act(peer, "draws a card")
        if not ok then sf.send_to(peer, "noact\n" .. why) end
    end
end,
```

## Invitations (`net.invite`)

`net.invite` (server) lets a player invite the player they are facing to try the plugin. No
official plugin uses it yet.

### `sf.invite(peer)`

**Side:** server · **Capability:** `net.invite` · **Counts as a host call:** yes; one invitation
per inviting player every 30 seconds (all plugins), one per invited player per plugin every 10
minutes, 20 a minute on the whole server

Sends an invitation from `peer` to the player `peer` is looking at: the nearest player their
view meets within 256 units, before any wall. Only for the player whose `message` you are
handling now.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The connection handle of the player whose `message` event is running. |

**Returns:** `true` when the invitation was sent, or `false, reason`.

**Refusals:** `"denied"` when `peer` is not the player whose `message` this event is handling;
`"rate"` when that player sent an invitation, through any plugin, in the last 30 seconds;
`"refused"` for everything else: nobody suitable in view, the player faced already uses this
plugin, this plugin invited them in the last 10 minutes, the server-wide limit, or an unknown
`peer`. The script is never told which, so it cannot learn whether anyone was there.

**Errors:** *Expected bounded plain text* or *Invalid connection handle* for a malformed `peer`.

The invited player sees a notice in their own game, at most once per plugin per map, that a
player invites them to try it and to type `/plugins` to turn it on; or, by the plugin's id, that
their copy is a different version, was refused, or is not installed. The notice never names the
inviter, opens nothing and turns nothing on. A player who sets `sf_pluginInvites 0` sees no
invitations.

## Sounds (`ui.sound`)

`ui.sound` (client) plays short sounds to the player alone, and opens the game's sound browser.
Used by **Text Alerts** and **Tracker**.

Which sounds a plugin may play:

| Kind | Where it is | Played with | Format |
|---|---|---|---|
| **Package cue** | `sounds/<name>.wav` at the root of your `.pk3`. `<name>` is 1 to 24 characters of `a-z`, `0-9` and `_`. Up to 32 of them. | `sf.sound(name)`; also as voices (`audio.voices`) | 16-bit PCM WAV, mono or stereo, 22050, 44100 or 48000 Hz, at most 2 MiB and 60 seconds. `sf.sound` plays only those of **6 seconds or less**; longer ones are for voices. |
| **Package sound art** | `sound/plugins/<your id>/...<name>.wav` in your `.pk3` (lower case, subfolders allowed, the whole entry name at most 63 characters). The game serves it while the plugin is turned on. | `sf.game_sound("sound/plugins/<your id>/...")` | The same WAV rules: 16-bit PCM, mono or stereo, 22050, 44100 or 48000 Hz, at most 2 MiB and 60 seconds. Only `.wav`. |
| **Game sounds** | Any sound of the base game or of the installed game content, under `sound/`. | `sf.game_sound(path)` | `.wav` or `.mp3`, as the game has it. |

A package with anything else under `sounds/` (a subfolder, another extension, `.WAV`, a bad name,
a 33rd sound, an unreadable WAV) or a bad file under `sound/` is refused when installed, with the
reason (the full file rules: [Package sounds](../packages.md#package-sounds) and
[Game sounds](../packages.md#game-sounds)). A path under another plugin's `sound/plugins/<id>/` is
refused by `sf.game_sound`.

`sf.sound` and `sf.game_sound` share one allowance: **4 sounds started a second** per plugin.

### `sf.sound(name [, volume])`

**Side:** client · **Capability:** `ui.sound` · **Counts as a host call:** yes; shares 4 starts a
second with `sf.game_sound`

Plays one of your package's own cues from `sounds/<name>.wav`.

| Argument | Type | Rules |
|---|---|---|
| `name` | string | 1 to 24 characters of `a-z`, `0-9` and `_`: the file name without `sounds/` and `.wav`. |
| `volume` | whole number, strict, optional | 0 to 100; `nil` or absent means 100. |

There is **one cue channel for every plugin**: a new cue from any plugin stops the one playing.
A cue is heard at `volume` scaled by the player's **Media Volume** setting, and it needs the
game's own sound mixer.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` when the package has no `sounds/<name>.wav`; `"unavailable"` when there is
no cue channel (the player's sound runs through OpenAL instead of the game's mixer, there is no
sound device, or the game's engine lacks the channel); `"rate"` past 4 starts a second (with
`sf.game_sound`); `"refused"` when `volume` is 0 (nothing plays; the current cue plays on), the
sound is longer than 6 seconds, or the game could not decode it or find room for it.

**Errors:** *Invalid sound name*; *Invalid sound volume*.

### `sf.game_sound(path [, volume])`

**Side:** client · **Capability:** `ui.sound` · **Counts as a host call:** yes; shares 4 starts a
second with `sf.sound`; at most 32 different paths per plugin

Plays a game sound, or your package's sound art, to this player only (not placed in the world),
on their **Effects** volume. A started sound cannot be stopped: it plays out, even if the plugin
stops.

| Argument | Type | Rules |
|---|---|---|
| `path` | string | `sound/` then lower-case letters, digits, `_`, `/`, `.` and `-`, ending `.wav` or `.mp3`; 11 to 64 bytes; no `//`, and no part of the path may start with `.` (so no `..`). |
| `volume` | whole number, strict, optional | 0 to 100, scaling the Effects volume; `nil` or absent means 100. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"rate"` past 4 starts a second (with `sf.sound`); `"full"` when this plugin has
already used 32 different paths; `"none"` when there is no such sound (that path still uses one of
the 32); `"refused"` when `volume` is 0 (nothing plays) or the path is in another plugin's
`sound/plugins/<id>/` folder.

**Errors:** *Invalid game sound path*; *Invalid sound volume*.

The 32 paths are counted per plugin for the rest of the map. Turning the plugin off and on, or
reloading it, does not reset the count; a new map, a reconnect or a video restart does. Playing
the same path again does not use another.

```lua
local ok, why = sf.game_sound("sound/interface/update.mp3", 60)
```

### `sf.item_game_sound(path, volume, item)`

**Side:** client · **Capability:** `ui.sound` · **Counts as a host call:** yes; the same
allowances as `sf.game_sound`

`sf.game_sound`, but only while `item` is the player's active item: one of this plugin's
inventory items (defined by its server half with
[`inventory.items`](items-animation.md#inventory-items-inventoryitems) or
[`inventory.field`](items-animation.md#field-items-inventoryfield)) that
the player has selected and is using. Tracker's scanner chirps this way.

| Argument | Type | Rules |
|---|---|---|
| `path` | string | As for `sf.game_sound`. |
| `volume` | whole number, strict, or `nil` | 0 to 100; `nil` means 100. The argument must be there. |
| `item` | string | The item's id: 1 to 24 characters of `a-z`, `0-9` and `_`. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"stale"` when `item` is not the player's active item right now (another item, the
item put away, the player dead, spectating or in the end-of-map intermission, or no live session
with the plugin's server half); otherwise as `sf.game_sound`.

**Errors:** *Expected game sound, volume and item* when there are not exactly three arguments;
*Invalid inventory item id*; *Invalid game sound path*; *Invalid sound volume*.

```lua
local ok, why = sf.item_game_sound("sound/plugins/tracker/chirp1.wav", 100, "scanner")
```

### `sf.sound_pick(id [, current])`

**Side:** client · **Capability:** `ui.sound` · **Counts as a host call:** yes; only in `action`

Opens the game's **PICK SOUND** browser (folders, Favourites, Find, click to hear, USE or
Cancel), for the player to choose a game sound. Hearing sounds there does not use any of the
plugin's 32 paths.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | 1 to 32 characters of `a-z`, `0-9` and `_`: your name for this pick, handed back in the event. |
| `current` | string, optional | A game sound path, by `sf.game_sound`'s rules: the browser opens in its folder with it selected. Leave it out (or `nil`) for none; `""` is an error. |

**Returns:** `true` when the browser opened, or `false, reason`.

**Refusals:** `"refused"` when another plugin dialog or picker is open, the plugin's window cannot
take the screen now, or `current` is in another plugin's `sound/plugins/<id>/` folder;
`"unavailable"` when this game has no sound browser for plugins.

**Errors:** *Dialog requires a menu action* outside an `action` event (`command` and `chat_click`
included); *Invalid sound pick id*; *Invalid game sound path*.

**Events it causes:**

| Event | `value` | `detail` |
|---|---|---|
| `sound_pick(id, path)` | your `id` | The chosen path, by `sf.game_sound`'s rules. |
| `sound_pick_cancel(id, "")` | your `id` | `""`: closed without a choice (Cancel, Esc, the window closed, no answer). |

```lua
action = function(id)
    if id == "change" then sf.sound_pick("alert", chosen) end
end,
sound_pick = function(id, path) chosen = path end,
```

## Voices (`audio.voices`)

`audio.voices` (client) schedules many of the package's own sounds at once, each at a chosen
time, pitch and level. Used by **Instruments**, whose source is the reference for scheduling
notes.

The sounds are the package's `sounds/<name>.wav` files (the rules are under *Sounds* above), up to
60 seconds each. Each plugin has **4 groups** (1 to 4), each with its own level, to stop or fade
together. All plugins share one mixer and one **voice clock**, counted in milliseconds of audio
rendered; it moves forward while the channel is ready.

The player hears voices at their **Instruments Volume** setting (Settings, Sound; the slider
shows while a running plugin holds `audio.voices`). Voices need the game's own sound mixer: with
OpenAL, or without a sound device, the channel is unavailable. The game keeps audio queued ahead
of what the player hears, about 150 to 400 ms, so a voice placed at clock time `t` is heard that
long after `sf.voice_clock()` reads `t`. Schedule against the voice clock, never `sf.now()`.

Limits:

| What | Limit |
|---|---|
| Entries submitted per call | the first 32 (every entry is still checked) |
| `sf.voices` calls | 20 a second per plugin |
| Voices sounding at once | 32 per plugin, 64 for all plugins together |
| Voices waiting to start | 256 per plugin |
| How far ahead | `at` at most 2000 ms after the voice clock; at most 100 ms behind it |

### `sf.voices(group, list)`

**Side:** client · **Capability:** `audio.voices` · **Counts as a host call:** yes; 20 calls a
second; each entry also costs 12 of the event's 100,000 instructions

Schedules a batch of voices in one group.

| Argument | Type | Rules |
|---|---|---|
| `group` | whole number, strict | 1 to 4. |
| `list` | table | An array of entries `list[1]`, `list[2]` ... with no other keys, at most 100,000 entries. Only the first 32 are submitted. |

Each entry is a table with these keys and no others:

| Key | Type | Required | Rules and meaning |
|---|---|---|---|
| `sound` | string | yes | 1 to 24 characters of `a-z`, `0-9` and `_`: a file `sounds/<sound>.wav` in your package. |
| `at` | whole number, strict | yes | 0 or more: the voice clock time to start, in milliseconds. A time up to 100 ms in the past starts at once. |
| `ms` | whole number, strict | yes | 10 to 20000: how long the voice holds, in milliseconds. The release follows it. |
| `cents` | whole number, strict | no | -3600 to 3600, default 0: pitch, in hundredths of a semitone (1200 is one octave up). It changes speed with pitch. |
| `gain` | whole number, strict | no | 0 to 100, default 100: this voice's level. |
| `attack` | whole number, strict | no | 0 to 500, default 0: fade-in, in milliseconds, inside the hold. |
| `release` | whole number, strict | no | 0 to 2000, default 50: fade-out after the hold, in milliseconds. The voice lasts `ms + release`. |
| `loop` | boolean | no | Default `false`. `true` repeats the region (from `loop_frame` to `end_frame`) for as long as the voice lasts. |
| `first_frame` | whole number, strict | no | 0 to 2,880,000, default 0: where in the file to start. |
| `end_frame` | whole number, strict | no | 0 to 2,880,000, default 0 (the end of the file): where the region ends, not included. |
| `loop_frame` | whole number, strict | no | 0 to 2,880,000, default 0 (meaning `first_frame`): where a loop starts again. |

The three frame offsets are always counted in **48,000ths of a second**, whatever the file's own
rate; the game maps them onto the file. Without `loop`, a region that runs out before
`ms + release` ends with a short fade (at most 5 ms) onto its last frame.

**Returns:** the number of entries accepted, 0 to 32; or `false, reason`.

An entry that is not accepted is simply left out of the count: its `at` is more than 100 ms in
the past or more than 2000 ms ahead; its region is wrong (`first_frame` not before `end_frame`,
`end_frame` past the end of the file, or `loop_frame` before `first_frame` or not before
`end_frame`);
the plugin already has 256 voices waiting; or it would make more than 32 of this plugin's voices,
or 64 of all plugins' voices, sound at once at any moment of its life.

**Refusals:** `"rate"` past 20 calls a second (nothing is scheduled); `"none"` when an entry names
a sound the package does not have (nothing is scheduled, and the call still counts as one of the
20); `"unavailable"` when the voice channel cannot play (see `sf.voice_status`) or a sound cannot
be read.

**Errors:** *Invalid voice group*; *Invalid voice list* when `list` is not a table, has keys other
than 1 to n, or holds more than 100,000 entries; *Invalid voice entry* when an entry is not a
table; *Invalid voice field* for an unknown key; *Incomplete voice entry* when `sound`, `at` or
`ms` is missing; *Invalid sound name*, *Invalid voice time*, *Invalid voice length*, *Invalid
voice pitch*, *Invalid voice gain*, *Invalid voice attack*, *Invalid voice release*, *Invalid
voice loop*, *Invalid first frame*, *Invalid end frame*, *Invalid loop frame* for a field outside
its rules. A long list can also run out the event's instructions (*Plugin instruction budget
exceeded*).

```lua
local t = sf.voice_clock()
if t then
    local n, why = sf.voices(1, {
        { sound = "piano", at = t + 50,  ms = 400, release = 160 },
        { sound = "piano", at = t + 550, ms = 400, release = 160, cents = 400 },
    })
end
```

### `sf.voice_status()`

**Side:** client · **Capability:** `audio.voices` · **Counts as a host call:** yes

Says whether the voice channel can play, and how many of this plugin's voices are sounding and
waiting.

**Returns:** a table, always:

| Field | Type | Meaning |
|---|---|---|
| `state` | string | `"ready"` or `"unavailable"`. |
| `why` | string or absent | Only when unavailable and the game knows why: `"engine"` (this game's engine has no voice channel), `"openal"` (the player uses OpenAL; voices need the game's own mixer: `s_UseOpenAL 0`, then `snd_restart`) or `"device"` (no sound device is running). |
| `sounding` | integer | This plugin's voices playing now, 0 to 32; 0 when unavailable. |
| `scheduled` | integer | This plugin's voices waiting to start, 0 to 256; 0 when unavailable. |
| `regions` | boolean | Always `true` in 0.9: the frame offsets of `sf.voices` are supported. |

**Errors:** none of its own.

### `sf.voice_clock()`

**Side:** client · **Capability:** `audio.voices` · **Counts as a host call:** yes

**Returns:** the voice clock in milliseconds (a whole number), or `nil, "unavailable"` when the
voice channel cannot play.

**Errors:** none of its own.

### `sf.voice_gain(group, gain)`

**Side:** client · **Capability:** `audio.voices` · **Counts as a host call:** yes

Sets a group's level. The change ramps over 200 ms, and applies to voices sounding and to come.

| Argument | Type | Rules |
|---|---|---|
| `group` | whole number, strict | 1 to 4. |
| `gain` | whole number, strict | 0 to 100. |

**Returns:** `true`, or `false, "unavailable"` when the voice channel cannot play.

**Errors:** *Invalid voice group*; *Invalid voice gain*.

### `sf.voice_stop(group)`

**Side:** client · **Capability:** `audio.voices` · **Counts as a host call:** yes

Drops every voice of this plugin waiting to start in that group, and fades out the ones sounding
over 50 ms. Other plugins' voices are untouched.

| Argument | Type | Rules |
|---|---|---|
| `group` | whole number, strict | 1 to 4. |

**Returns:** `true`, or `false, "unavailable"` when the voice channel cannot play.

**Errors:** *Invalid voice group*.

When the plugin stops or is turned off, its voices end with it.

## Emote and model pickers (`ui.input`)

`ui.input` (client) also opens the game's shared emote and player model pickers. **Instruments**
uses `sf.emote_pick` and **Average Heighterizer** `sf.model_pick`.

Only one plugin dialog or picker is open at a time, across all plugins: these two, `sf.input`'s
text box, `sf.sound_pick` and the other pickers share that one place. `sf.input` answers with
`text(id, text)` (what the player typed, up to the limit you gave) or `text_cancel(id, "")`; see
[its own entry](core.md#sfinputid-title-initial-limit).

### `sf.emote_pick(id [, current])`

**Side:** client · **Capability:** `ui.input` · **Counts as a host call:** yes; only in `action`

Opens the game's emote picker (folders, Favourites, a preview on the player's own model, APPLY or
CLOSE) for the player to choose an emote.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | 1 to 32 characters of `a-z`, `0-9` and `_`: your name for this pick. |
| `current` | string, optional | `""` or an emote name to preview first: a letter, then letters, digits or `_`, 1 to 48 characters in all. |

**Returns:** `true` when the picker opened, or `false, reason`.

**Refusals:** `"busy"` while another plugin dialog or picker, the prop editor, placing or the HUD
editor is open, or when the plugin's window cannot take the screen now; `"refused"` when the
game turns the request down for another reason; `"unavailable"` when this game has no emote
picker for plugins. If this plugin's own emote pick is still open, a new call replaces it and the
first `id` hears `emote_pick_cancel`.

**Errors:** *Dialog requires a menu action* outside an `action` event (`command` and `chat_click`
included); *Invalid emote pick id*; *Invalid emote name*.

**Events it causes:**

| Event | `value` | `detail` |
|---|---|---|
| `emote_pick(id, name)` | your `id` | A name from the game's emote list, by the `current` rules. |
| `emote_pick_cancel(id, "")` | your `id` | `""`: closed without a choice, replaced by a newer pick, or the window closed. |

### `sf.model_pick(id [, current])`

**Side:** client · **Capability:** `ui.input` · **Counts as a host call:** yes; only in `action`

Opens the game's player model picker (models and their skins, Find, Favourites, a turning
preview, APPLY or CLOSE).

| Argument | Type | Rules |
|---|---|---|
| `id` | string | 1 to 32 characters of `a-z`, `0-9` and `_`: your name for this pick. |
| `current` | string, optional | `""` or `model` or `model/skin` to open on: 1 to 63 characters of letters, digits, `_`, `-` and `.`, at most one `/`, which may not be first or last; no part may start with `.`, and no `..`. |

**Returns:** `true` when the picker opened, or `false, reason`.

**Refusals:** as `sf.emote_pick`: `"busy"`, `"refused"`, `"unavailable"`. A new call while this
plugin's own model pick is open replaces it, and the first `id` hears `model_pick_cancel`.

**Errors:** *Dialog requires a menu action* outside an `action` event; *Invalid model pick id*;
*Invalid model name*.

**Events it causes:**

| Event | `value` | `detail` |
|---|---|---|
| `model_pick(id, model)` | your `id` | `"<model>"` for its default skin, or `"<model>/<skin>"`, in lower case, by the `current` rules. |
| `model_pick_cancel(id, "")` | your `id` | `""`: closed without a choice, replaced by a newer pick, or the window closed. |

```lua
action = function(id)
    if id == "add" then sf.model_pick("add", "") end
end,
model_pick = function(id, model) add_model(model) end,
```

## Media playback (`media.playback`)

`media.playback` (client) plays sound and video through a **media provider**: a native package
the player installs and turns on, such as **FFmpeg Media**. No official Lua plugin uses it yet.
A plugin with `net.service` cannot also declare `media.playback`.

A plugin never sees a file path or a web address. It gets a **source token** for media the player
picked or the server offered, opens a **session** on it and steers the session by its
**handle**.

- **Sources.** The player picks a file from the `plugin-media` folder in their StoryForce folder
  (`sf.media_pick`), or the server half offers one of the operator's approved assets
  (`sf.media_grant`, then `sf.media_shared`). A server-offered file plays only if the player has
  approved the site it comes from; nothing a server or a plugin says can add to that list.
- **Tokens** are short opaque words (such as `m12`). A token works only for the run of the plugin
  that received it, and the game keeps only the 8 newest tokens across all plugins, so open a
  token soon after you get it.
- **Sessions.** At most 2 open per plugin and 4 across all plugins; at most 8 sessions started in
  any minute, all plugins together. A session opens paused. The picture is at most 640 by 360 pixels. The player hears
  a session at its own volume scaled by their **Media Volume** setting (Settings, Sound; the
  slider shows while a provider is installed). The sound needs the game's own mixer, not OpenAL.
- **Without a provider** (none installed, not turned on, still starting, or failed): the picker
  and `sf.media_shared` still hand out tokens, but `sf.media_open` answers `nil`, every control
  call answers `false`, `sf.media_status()` reports `state = "none"`, and
  `sf.media_status(handle)` answers `nil`.
- When the plugin stops, its sessions close and its tokens and picture go with it. Offers from the
  server end with the plugin's server session.

**Events:**

| Event | `value` | `detail` |
|---|---|---|
| `media_pick(token, name)` | a source token for `sf.media_open` | The file's name as listed, up to 63 characters; a character outside plain printable ASCII, or `^`, `"`, `%`, `;` or `\`, shows as `?`. |
| `media_cancel("", "")` | `""` | `""`: the picker closed without a choice. |
| `media(handle, state)` | the session's handle, as a decimal | `"ready"` (enough is buffered to play), `"ended"` (it played to the end) or `"failed"` (see `sf.media_status(handle).error`). |

### `sf.media_pick()`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes; only in
`action`

Opens the game's file picker over the player's `plugin-media` folder, listing files ending `.wav`,
`.mp3`, `.flac`, `.ogg`, `.opus`, `.mp4`, `.m4a`, `.mov`, `.mkv` or `.webm` (any case).

**Returns:** `true` when the picker opened; `false` (no reason) when another plugin dialog or
picker is open or the plugin's window cannot take the screen now.

**Errors:** *Dialog requires a menu action* outside an `action` event.

The answer comes as `media_pick(token, name)` or `media_cancel`.

### `sf.media_shared(asset)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Gets a source token for an asset the server half offered this player with `sf.media_grant`.
Each successful call issues a new token.

| Argument | Type | Rules |
|---|---|---|
| `asset` | string | The asset's id: 1 to 32 characters of `a-z`, `0-9` and `_`. |

**Returns:** a token (string), or `nil` when there is no live session with the server half, no
offer of that asset has reached this player in this session, or the player has not approved the
site it comes from. There is no reason word.

**Errors:** *Expected bounded plain text* or *Invalid connection handle* when `asset` is not an
id (the message names a connection handle); *Invalid media source* if the game answered with a
malformed token (a 0.9 game never does).

### `sf.media_open(source [, video])`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Opens a session on a source token. The session starts paused, in state `"opening"`; a `media`
event says `"ready"` when it can play.

| Argument | Type | Rules |
|---|---|---|
| `source` | string | A token this run of the plugin was given: 1 to 32 characters of `a-z`, `0-9` and `_`. |
| `video` | any, optional | A true value decodes the picture as well; leave it out for sound only. |

**Returns:** a handle (a whole number above 0), or `nil` when no provider is running, the token
is unknown, from an earlier run or no longer kept, the source cannot be opened, the plugin already
has 2 sessions, all 4 sessions are in use, or 8 sessions (all plugins together) were started in
the last minute.

**Errors:** *Expected bounded plain text* or *Invalid connection handle* when `source` is not a
token-shaped word.

```lua
media_pick = function(token, name)
    h = sf.media_open(token, true)
    if h then sf.media_play(h) end   -- plays as soon as it is ready
end,
```

### `sf.media_play(handle)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Plays the session, or makes it play as soon as it is ready if it is still opening.

| Argument | Type | Rules |
|---|---|---|
| `handle` | whole number | 1 to 2147483647: a handle from `sf.media_open`. |

**Returns:** `true`, or `false` (no reason) when no provider is running, the handle is not one of
this plugin's open sessions, the session failed, or it has ended (seek first).

**Errors:** Lua's own argument error when `handle` is not a whole number; *Integer out of bounds*
outside 1 to 2147483647. The same holds for every `handle` below.

### `sf.media_pause(handle)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Pauses the session (or keeps it paused once it is ready).

**Returns:** `true`, or `false` when no provider is running, the handle is not this plugin's, or
the session failed.

**Errors:** as `sf.media_play`.

### `sf.media_seek(handle, position)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Moves the session to `position`. A position past the end goes to the end. Seeking an ended session
makes it playable again.

| Argument | Type | Rules |
|---|---|---|
| `handle` | whole number | A session handle. |
| `position` | whole number | 0 to 86,400,000: milliseconds from the start. |

**Returns:** `true`, or `false` when no provider is running, the handle is not this plugin's, the
session failed, is still opening, or cannot seek (`seekable` is `false`).

**Errors:** as `sf.media_play`, also for `position`.

### `sf.media_volume(handle, volume)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Sets the session's own volume, which the player's Media Volume setting then scales.

| Argument | Type | Rules |
|---|---|---|
| `handle` | whole number | A session handle. |
| `volume` | whole number | 0 to 100. |

**Returns:** `true`, or `false` when no provider is running or the handle is not this plugin's.

**Errors:** as `sf.media_play`, also for `volume`.

### `sf.media_mute(handle, muted)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Mutes the session (`muted` a true value) or unmutes it (`false` or `nil`), keeping its volume.

**Returns:** `true`, or `false` when no provider is running or the handle is not this plugin's.

**Errors:** as `sf.media_play`.

### `sf.media_close(handle)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Ends the session and frees its place. If its picture was bound, the binding goes too.

**Returns:** `true`, or `false` when no provider is running or the handle is not this plugin's.

**Errors:** as `sf.media_play`.

### `sf.media_bind(handle)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Shows the session's picture in the plugin's own window (`ui.scene`) wherever the scene document
draws a sprite named `video` ([Sprites and art](../windows.md#sprites-and-art)). The picture keeps its shape, with black bars to fill the sprite.
Until a session is bound, a sprite called `video` in your package's art shows instead, so you can
ship a placeholder. One picture per plugin: binding another session replaces it.

**Returns:** `true`, or `false` when no provider is running, the handle is not this plugin's, or
every picture place is taken.

**Errors:** as `sf.media_play`.

### `sf.media_sync(handle, playing, position, server_time)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Keeps the session on a shared timeline: at the server's map clock `server_time`, the media was at
`position` and playing (or paused). The game works out how long ago that was and keeps following:
a small drift is corrected gradually, a large one (about three quarters of a second) by seeking.
The server half reads its clock with `sf.media_time()` and sends it to the players.

| Argument | Type | Rules |
|---|---|---|
| `handle` | whole number | A session handle. |
| `playing` | any | A true value: playing from that moment; `false` or `nil`: paused there. |
| `position` | whole number | 0 to 86,400,000: milliseconds into the media at `server_time`. |
| `server_time` | whole number | 0 to 2147483647: a value from the server half's `sf.media_time()`. |

**Returns:** `true`, or `false` when no provider is running, the handle is not this plugin's, the
session failed, or `server_time` is more than 30 seconds ahead of or 10 minutes behind this
player's clock.

**Errors:** as `sf.media_play`, also for `position` and `server_time`.

### `sf.media_unsync(handle)`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Stops following the shared timeline; the session plays on by itself.

**Returns:** `true`, or `false` when no provider is running, the handle is not this plugin's, or
the session failed.

**Errors:** as `sf.media_play`.

### `sf.media_status([handle])`

**Side:** client · **Capability:** `media.playback` · **Counts as a host call:** yes

Without an argument, describes the media service on this computer. With a handle, describes that
session.

| Argument | Type | Rules |
|---|---|---|
| `handle` | whole number, optional | 1 to 2147483647. Leave it out for the service; passing `nil` is an error. |

**Returns:** a table, or `nil` for a handle when no provider is running or the handle is not one
of this plugin's sessions. The table always has every field:

| Field | Type | Without a handle | With a handle |
|---|---|---|---|
| `state` | string | `"ready"` when a provider is running, else `"none"` | `"opening"`, `"paused"`, `"playing"`, `"ended"`, `"failed"` (or `"none"`) |
| `provider` | string | `"<id> <version>"` of the running provider, or `""` | the same |
| `error` | string | `""` | plain text saying why, when `state` is `"failed"`; else `""` |
| `audible` | boolean | the game's mixer can play media sound here | the session has sound and it reaches a sound device |
| `network` | boolean | the game can fetch server-offered media | the session's source is a server-offered file |
| `buffering` | boolean | `false` | waiting for data |
| `audio`, `video` | boolean | `false` | the session has sound; has a picture (only when opened with `video`) |
| `seekable` | boolean | `false` | `sf.media_seek` can work |
| `muted` | boolean | `false` | muted with `sf.media_mute` |
| `verified` | integer | 0 | for a server-offered file: 1 once it was checked to be the file the server offered, -1 if it was not, 0 before; always 1 for a picked file |
| `width`, `height` | integer | 0 | the picture's size, 0 without a picture |
| `volume` | integer | 0 | the session's volume, 0 to 100 |
| `position` | integer | 0 | milliseconds played |
| `duration` | integer | 0 | the length in milliseconds, -1 when unknown |
| `buffered_kb`, `size_kb` | integer | 0 | how much of the source is fetched, and its size, in KiB |
| `drift` | integer | 0 | milliseconds away from the shared timeline while synced |

**Errors:** as `sf.media_play` for a handle; *Invalid media status* if the game's answer was
malformed (a 0.9 game never sends one).

```lua
local s = sf.media_status()
if s.state ~= "ready" then sf.notice("Install and turn on a media provider to play media.") end
```

## Media sessions (`media.session`)

`media.session` (server) offers the server operator's approved media to players and gives their
playback a shared clock. No official Lua plugin uses it yet; the players' client halves need
`media.playback` and a provider such as **FFmpeg Media**.

The flow: the server half lists the approved assets with `sf.media_assets`, offers one to each
player with `sf.media_grant`, then tells their client halves with a message. Each client half
calls `sf.media_shared(asset)` for a token (it answers `nil` until the offer has arrived), opens
it, and follows the server's clock with `sf.media_sync`.

### `sf.media_assets()`

**Side:** server · **Capability:** `media.session` · **Counts as a host call:** yes

Lists the media the server operator approved, up to 16. The operator sets the list up on the
server; until they do, it is empty.

**Returns:** an array (empty when there are none) of tables:

| Field | Type | Meaning |
|---|---|---|
| `id` | string | 1 to 32 characters of `a-z`, `0-9` and `_`: the id for `sf.media_grant` and `sf.media_shared`. |
| `name` | string | A display name, 1 to 60 printable ASCII characters. |
| `size_kb` | integer | The file's size in KiB, rounded up. |

**Errors:** *Invalid media asset list* or *Invalid media asset* if the game's answer was malformed
(a 0.9 server never sends one).

### `sf.media_grant(peer, asset)`

**Side:** server · **Capability:** `media.session` · **Counts as a host call:** yes; at most 2 a
second per player

Offers one approved asset to one player's client half. The plugin never sees where the file is.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A connection handle. |
| `asset` | string | An id from `sf.media_assets`: 1 to 32 characters of `a-z`, `0-9` and `_`. |

**Returns:** `true` when the offer was sent; `false` (no reason) when the player has no live
session with this plugin, the asset is not on the approved list, or past 2 offers a second to that
player.

**Errors:** *Expected bounded plain text* or *Invalid connection handle* when `peer` or `asset`
is malformed.

The offer lasts until that player's session with the plugin ends. It reaches only a client half
that holds `media.playback`.

### `sf.media_time()`

**Side:** server · **Capability:** `media.session` · **Counts as a host call:** yes

**Returns:** the server's map clock in milliseconds (a whole number, 0 or more): the
`server_time` that clients pass to `sf.media_sync`.

**Errors:** *Media clock unavailable* if the server has no media clock (a 0.9 server always has
one).

```lua
-- server: start "intro" for everyone, now (players: the peers kept from `connect`)
for _, peer in ipairs(players) do sf.media_grant(peer, "intro") end
sf.send_all("play\nintro\n" .. sf.media_time())

-- client
message = function(payload)
    local f = sf.split(payload, "\n")
    if f[1] ~= "play" then return end
    local token = sf.media_shared(f[2])
    local h = token and sf.media_open(token, true)
    if h then sf.media_sync(h, true, 0, tonumber(f[3])) end
end,
```

## Board images (`media.images`, `media.authorize`)

`media.images` (client) and `media.authorize` (server) are meant for image upload to boards. They
**do nothing in 0.9**: every call below answers "nothing" as described, and the events `image_progress` and `image_result` are never
raised. A plugin with `net.service` cannot also declare `media.images`. No official plugin uses
them.

### `sf.image_upload(board_id)`

**Side:** client · **Capability:** `media.images` · **Counts as a host call:** yes; only in
`action`

Meant to open an image upload for a board.

| Argument | Type | Rules |
|---|---|---|
| `board_id` | whole number | 1 to 1,000,000,000. |

**Returns:** in 0.9, always `nil`.

**Errors:** *Dialog requires a menu action* outside an `action` event; Lua's own argument error
when `board_id` is not a whole number; *Integer out of bounds* outside its range.

### `sf.image_cancel(ticket)`

**Side:** client · **Capability:** `media.images` · **Counts as a host call:** yes

Meant to cancel an upload. In 0.9 it does nothing.

| Argument | Type | Rules |
|---|---|---|
| `ticket` | string | 1 to 32 characters of `a-z`, `0-9` and `_`. |

**Returns:** nothing.

**Errors:** *Expected bounded plain text* or *Invalid connection handle* when `ticket` is
malformed.

### `sf.image_library()`

**Side:** client · **Capability:** `media.images` · **Counts as a host call:** yes

Meant to list the player's uploaded images.

**Returns:** in 0.9, always `nil`.

**Errors:** none of its own.

### `sf.image_access(peer, image_id)`

**Side:** server · **Capability:** `media.authorize` · **Counts as a host call:** yes

Meant to check whether a player may use an uploaded image.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A connection handle. |
| `image_id` | string | Exactly 64 characters of `0`-`9` and `a`-`f`. |

**Returns:** in 0.9, always `false`.

**Errors:** *Expected bounded plain text* or *Invalid connection handle* for a malformed `peer`;
*Expected bounded plain text* or *Invalid image ID* for a malformed `image_id`.

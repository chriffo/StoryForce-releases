# Limits and budgets

Every limit a plugin can meet in StoryForce 0.9, gathered in one place: what each event may spend,
which calls count against what, how often a call may run, how long each kind of text may be, how
many of each thing a plugin may hold, and the limits on saved data and packages.

In the **Past it** column, **Stops** means the half of the plugin that made the call stops with the
error shown (it starts again on the next map load; see *Limits* in the [guide](../README.md));
a word in quotes is a **refusal** the call returns as its reason (`false, "rate"` or
`nil, "rate"`) while the plugin keeps running; **dropped** and **waits** mean the game quietly
leaves something out or holds it back, with no error.

**Contents**

- [Each event](#each-event)
- [Calls to the game](#calls-to-the-game)
- [Budgets of single calls in one event](#budgets-of-single-calls-in-one-event)
- [Rates over time](#rates-over-time)
- [Messages between the halves](#messages-between-the-halves)
- [How much runs in one frame](#how-much-runs-in-one-frame)
- [Text](#text)
- [Counts](#counts)
- [Windows](#windows)
- [Saving data](#saving-data)
- [Packages](#packages)

## Each event

Every event, and the script's first run, starts with fresh budgets. Nothing carries over from one
event to the next.

| What | Limit | Side | Past it |
|---|---|---|---|
| Lua instructions | 100,000 per event | both | Stops: *Plugin instruction budget exceeded* |
| Work inside `string.rep`, `table.concat`, `table.insert`, `table.remove`, `sf.split`, `sf.clean`, and the larger calls `sf.voices`, `sf.file_read`, `sf.hud_layout`, `sf.hud_edit`, `sf.hud_schema` and `sf.hud_values` | charged to the same 100,000: one per table element joined or moved, one per 64 bytes built or scanned; `sf.voices` 12 per entry, `sf.hud_layout` 4 and `sf.hud_schema` 2 per 64 bytes, `sf.hud_values` 2 per reading it looks at | both | Stops: *Plugin instruction budget exceeded* |
| Wall-clock time, server events (all of them, `tick` included, and the first run) | 50 ms | server | Stops: *Plugin time budget exceeded* |
| Wall-clock time, client `message` events | 50 ms | client | Stops: *Plugin time budget exceeded* |
| Wall-clock time, client `timer`, `key`, `chat` and `chat_click` events | 20 ms | client | Stops: *Plugin time budget exceeded* |
| Wall-clock time, every other client event and the first run | 250 ms | client | Stops: *Plugin time budget exceeded* |
| Time spent waiting for `sf.data` calls and `sf.player_info` | not counted against the event's time, up to 200 ms per event | both | counted again past 200 ms |
| Slow events on the client: a `timer`, `key`, `chat`, `chat_click` or `message` event that runs for at least **half** its time limit is a strike (at most one a frame) | 5 strikes with no gap of more than 10 seconds between them | client | Stops: *its timer, key, chat or message events kept running too long*. Ten quiet seconds forget the strikes. |
| Memory | 4 MiB for each half | both | Stops (Lua's *not enough memory*) |

## Calls to the game

Each event may make a limited number of calls to the game:

| What | Limit | Side | Past it |
|---|---|---|---|
| Calls to the game | 32 per event | client | Stops: *Too many host calls in one event* |
| Calls to the game | 64 per event | server | Stops: *Too many host calls in one event* |

**What counts.** One call to the game is counted **every time** you call:

- any `sf.` function that needs a capability, whether it succeeds, is refused or returns nothing,
  except the ones listed under *What does not count* below;
- `sf.find_words` and `sf.open_key`, which need no capability;
- on the server, `sf.board_parse`, `sf.board_row`, `sf.board_rechart`, `sf.board_ink` and
  `sf.board_frame`, which need no capability there (on the client they need `ui.board` and count
  like any other call).

**`sf.send`, `sf.send_to` and `sf.send_all` count too, but never stop the plugin.** Once the event
has used all its calls they return `false, "budget"` (`sf.send_all` returns `0, "budget"`)
without sending.

**What does not count.** These have budgets of their own, or none:

| Calls | Their own budget per event | Past it |
|---|---|---|
| `sf.random` | 256 | Stops: *Random budget exceeded* |
| `sf.player_info` | 64 | Stops: *Player info budget exceeded* |
| `sf.data.get`, `sf.data.list`, `sf.data.find`, `sf.data.usage` | 48 reads | Stops: *Data read budget exceeded* |
| `sf.data.put`, `sf.data.del`, `sf.data.batch`, `sf.data.next_id` | 8 writes (a whole batch is one) | Stops: *Data write budget exceeded* |
| `sf.split`, `sf.clean`, `math.*`, `table.*`, `string.*`, `tostring`, `tonumber` and the other basics | none, but see the instruction charge above | |

A call that fails its own argument checks has usually already been counted.

## Budgets of single calls in one event

These calls also count as calls to the game, and each has a smaller budget of its own in every
event.

| What | Limit per event | Side | Past it |
|---|---|---|---|
| `sf.scene_put` | 1 | server | Stops: *Scene data budget exceeded* |
| `sf.field_layout` | 1 | server | Stops: *Field layout budget exceeded* |
| `sf.fx_attach` and `sf.fx_update` together | 8 | server | Stops: *Effect budget exceeded* |
| `sf.fx_burst` | 4 | server | Stops: *Burst budget exceeded* |
| `sf.chip` (setting or clearing) | 8 | server | Stops: *Chip budget exceeded* |
| Console lines: `sf.tell` and `sf.tell_lines` together | 8 | server | Stops: *Tell budget exceeded* |
| Labels over heads: `sf.tag_put` | 40 | server | Stops: *Tag budget exceeded* |
| Notices and HUD lists: `sf.announce` and `sf.list_show` together (`sf.list_hide` is not counted here) | 48 | server | Stops: *Notify budget exceeded* |
| Director tools and NPC direction together: `sf.show_centersay`, `sf.show_fade`, `sf.show_slate`, `sf.show_clock`, `sf.show_roll`, `sf.npc_say`, `sf.npc_emote`, `sf.npc_face`, `sf.npc_walk`, `sf.npc_place` | 8 | server | Stops: *Director budget exceeded* |
| NPC styling: `sf.npc_scale`, `sf.npc_model`, `sf.npc_name`, `sf.npc_fyi`, `sf.npc_look`, `sf.npc_walkstyle`, `sf.npc_run`, `sf.npc_language`, `sf.npc_attention` | 16 | server | Stops: *NPC style budget exceeded* |
| Calming: `sf.npc_calm` and `sf.npc_calm_end` together (`sf.npc_calm_end` in `shutdown` is not counted) | 16 | server | `"rate"` |
| Combat: `sf.actor_heal`, `sf.actor_hurt`, `sf.actor_knockdown`, `sf.actor_push` together | 16 | server | `"rate"` |
| `sf.find_words` work: bytes of text searched times the number of words | 262,144 | both | `nil, "rate"` |
| `sf.service_note` writes (reading is not counted here) | 1 | client | Stops: *Note write budget exceeded* |

`sf.ability_define`, `sf.ability_motion`, `sf.command_define`, `sf.field_define` and
`sf.item_define` work only while the script's top level runs, never in an event; anywhere else they
stop the plugin.

## Rates over time

Rates are counted over a rolling window (the last second, or the period given). Almost all of them
are spent only when a call succeeds, so a refused call costs nothing; `sf.voices` counts every
call it does not refuse for its rate.

### Client

| What | Limit | Past it |
|---|---|---|
| `sf.hud` line changes | 2 a second per plugin; clearing is never limited | `"rate"` |
| `sf.sound` and `sf.game_sound` starts together | 4 a second per plugin | `"rate"` |
| `sf.callout` | 2 a second per plugin | `"rate"` |
| `sf.chat_compose` | 1 a second per plugin | `"rate"` |
| `sf.attention` | once every 5 seconds per plugin | `"rate"` |
| `sf.hud_layout` | 2 a second per plugin | `"rate"` |
| `sf.item_instrument_pulse` | one every 200 ms per plugin | `"rate"` |
| `sf.voices` | 20 calls a second per plugin | `"rate"` |
| `sf.data` writes | 40 keys a second per plugin, in bursts of up to 80 | `"rate"` |
| Requests and sign-in operations of `net.service` | see [Online services](api/service.md) | |

### Server

| What | Limit | Past it |
|---|---|---|
| Centred notices: `sf.announce` to the same player | one every 1.5 seconds per plugin | `"rate"` |
| `sf.list_show` to the same player | 2 a second per plugin; an identical repeat is free | `"rate"` |
| `sf.ask` to the same player | 2 a second, all plugins together (a follow-up asked while handling that player's own answer is not counted); and nothing from your plugin for 2 seconds after the player dismissed its question, unless the player acts first | `"rate"` |
| Console lines (`sf.tell`, `sf.tell_lines`) to the same player | 4 a second per plugin, and 12 a second from all plugins together | `"rate"` |
| `sf.fx_burst` | 8 a second per plugin | `"rate"` |
| Calming and combat: each event that calls them is one unit | 4 units a second per plugin for each player or NPC the event comes from (the event's actor, or the player who sent the message or typed the command; in events with neither, such as `tick`, the plugin itself), 64 units a second per plugin in all, and units from at most 32 different sources a second per plugin; calming and combat are counted apart; a unit is spent by the event's first call that succeeds | `"rate"` |
| `sf.act` | one line per player every 3 seconds, and at most 10 a minute, all plugins together | `"rate"` |
| `sf.story_write` and `sf.trigger_fire` together | 2 a second per plugin | `"rate"` |
| `sf.marker_put` | 1 a second per plugin for each player | `"rate"` |
| `sf.item_give` | 2 a second per plugin | `"rate"` |
| `sf.award_sponsor` | a change of sponsor at most every 5 seconds per plugin (naming the current sponsor again is free) | `"rate"` |
| `sf.xp_award` | 10 seconds between two awards to the same player, and 12 a minute per plugin | `"rate"` |
| `sf.instance_create` | 4 a second per plugin | `"rate"` |
| `sf.display_ping` | 2 a second per display | `"rate"` |
| `sf.invite` | one invitation per inviting player every 30 seconds, all plugins together | `"rate"` |
| `sf.invite`, further | one per invited player per plugin every 10 minutes, and 20 a minute on the whole server | `"refused"` |
| `sf.media_grant` | 2 a second per plugin for each player | `false` |
| `sf.anim_play` | 2 starts a second per player, all plugins together | `false` |
| `sf.anim_freeze` | 4 changes a second per player, all plugins together | `false` |
| `sf.pose_apply` | 2 a second per player | `false` |
| `sf.pose_apply_seq` | one sequence per player every 2 seconds | `false` |
| `anim.world` changes | see [World actors](api/items-animation.md#world-actors-animworld) | |
| `sf.data` writes | 40 keys a second per plugin, in bursts of up to 80 | `"rate"` |

## Messages between the halves

| What | Limit | Side | Past it |
|---|---|---|---|
| One payload | 1 to 2048 bytes; no control bytes except newline, no DEL | both | Stops: *Invalid message length* or *Invalid message bytes* |
| `sf.send` to the server half | 10 messages a second (bursts of 20) and 8 KiB a second (bursts of 16 KiB) | client | `"rate"` |
| `sf.send_to` and `sf.send_all`, to each player | 64 messages a second and 32 KiB a second | server | `sf.send_to`: `"rate"`. `sf.send_all` leaves that player out of the count it returns. |
| Messages waiting to go out on one connection | a small queue, which large messages fill sooner: send less, or wait and send again | both | `"full"` (`sf.send_all`: left out of the count) |
| Sends in one event | they count as calls to the game | both | `"budget"` |

## How much runs in one frame

The game spreads plugin work over frames. Nothing here stops a plugin: what does not fit waits for
a later frame, in order.

| What | Limit | Side | Past it |
|---|---|---|---|
| `timer` and `key` events, all plugins together | 8 ms a frame (the first always runs) | client | waits |
| `timer` events | 8 a frame, all plugins together | client | waits |
| `key` events | 16 a frame | client | waits |
| `message` events, all plugins together | 8 ms a frame (the first always runs) | client | waits |
| `chat` events | a few lines a frame, all plugins together | client | when chat is busy, some lines reach the chat box without passing through any plugin |
| Queued server events (such as `chat`, `spawn`, `death`, `downed` and `identity`), all plugins together | 32 deliveries and 8 ms a frame (the first always runs) | server | waits |

## Text

The character rules used below:

| Rule | Characters allowed |
|---|---|
| **Plain** | printable ASCII (space to `~`) except `^` |
| **HUD** | Plain, also without `\|`, and no space at either end |
| **Ability** | printable ASCII except `^` `"` `\` |
| **Director** | printable ASCII except `^` `"` `\` `;` `%` `\|`, and no space at either end |
| **Act** | printable ASCII except `^` `"` `\` `;` `%` |
| **Scene** | printable ASCII except `\|` and `^`, and no space at either end |
| **Word** | `a-z`, `0-9`, `_` |

Text that breaks its rule or length always **stops the plugin** with the call's own error (such as
*Expected bounded plain text*, *Invalid HUD text* or *Invalid tag text*); nothing is trimmed for
you. Use `sf.clean(text, max)` to make any text into safe Scene text first.

### Client

| Text | Length | Rule |
|---|---|---|
| `sf.notice` | 1 to 160 | Plain |
| `sf.menu` and `sf.panel` title | 1 to 60 | Plain |
| `sf.panel` line | 1 to 96 (use `" "` for a blank line) | Plain |
| Button label | 1 to 60 | Plain |
| Button and input id | 1 to 32 | Word |
| `sf.input` title | 1 to 60 | Plain |
| `sf.input` limit and starting text | limit 1 to 128; the starting text 0 to the limit | Plain |
| `sf.hud` line | 1 to 40 | HUD |
| `sf.field_labels` label | 1 to 40, at most 16 labels | printable ASCII |
| `sf.instrument_face` readout | 0 to 10 | printable ASCII except `^` `\|` `"` `;` |
| `sf.chat_replace` text | 1 to 300 | no byte below 32, no DEL, no `^` or `"`; bytes from 128 up pass |
| `sf.chat_compose` text | 0 to 200 | no byte below 32, no DEL, no `"`; may not start (after spaces) with `/` or `\` |
| `sf.callout` text | 1 to 40 | no byte below 32, no DEL, no `^` or `\|`; bytes from 128 up pass |
| `sf.sound` name | 1 to 24 | Word |
| `sf.game_sound` path | up to 64: `sound/...` ending `.wav` or `.mp3` | `a-z`, `0-9`, `_`, `/`, `.`, `-` |
| `sf.timer` id | 1 to 32 | Word |
| `sf.pose_studio` hint | 0 to 96 | Printable ASCII without `^` |
| Preset file (`sf.export_preset`) | data 1 to 1850 bytes of printable ASCII (`^` allowed); name 1 to 32 of `A-Z`, `a-z`, `0-9`, space, `_`, `-`, no space at either end; kind 1 to 8 of `a-z`, `0-9` | |
| `sf.find_words` | text up to 1024 bytes; 1 to 64 words of 1 to 64 bytes | any bytes |

### Server

| Text | Length | Rule |
|---|---|---|
| Labels over heads: `sf.tag_put` text | 0 to 8 (0 only with an icon or art) | Director |
| Centred notice: `sf.announce` text | 1 to 80 | Director |
| HUD list: `sf.list_show` title | 1 to 24 | Director |
| HUD list row | 1 to 32, 1 to 12 rows | Director |
| Console line: `sf.tell` | 1 to 200 | Ability |
| `sf.tell_lines` | 1 to 16 lines, each 1 to 200 | Ability |
| Chip label: `sf.chip` | 1 to 24, no space at either end; `{force}` at most once, counted as written | Ability |
| `sf.ask` | id 1 to 16 (Word); title 1 to 32; 1 to 8 rows of 1 to 40 | Director |
| `sf.marker_put` label | 1 to 32 | Director |
| `sf.marker_put` id | 1 to 16 | Word |
| `sf.act` line | 1 to 120, no space at either end | Act |
| `sf.xp_award` reason | 1 to 60, no space at either end; amount 1 to 10000 | Act |
| Story variable name | 1 to 24 | `A-Z`, `a-z`, `0-9`, `_`, `-` |
| Story variable value | 0 to 32 | Act |
| Scene note (`sf.scene_put`) | 0 to 2048 bytes | as a payload |
| `sf.show_centersay` | 1 to 200; `secs` 1 to 30 | Director |
| `sf.show_roll` label | 1 to 32; sides 2 to 1000; count 1 to 10 | Director |
| `sf.npc_say` | 1 to 200 | Director |
| `sf.npc_name` | 1 to 32 | Director |
| `sf.npc_fyi` | 1 to 128 | Director |
| Ability name | 1 to 32, no space at either end | Ability |
| Ability description | 0 to 120 | Ability |
| Ability id, inventory item id | 1 to 24 | Word |
| Inventory item name | 1 to 32 | Director |
| Command verb | 3 to 16 of `a-z` | |
| Command usage / help | 0 to 60 / 1 to 80 | Ability |
| Operator setting (`sf.config`) | key 1 to 32 (Word); value 1 to 256 printable ASCII | |
| `command` event arguments | 0 to 200 | |

### Both

| Text | Limit |
|---|---|
| `sf.clean` result | 96 by default; a larger `max` is held to 480 |
| `sf.split` | at most 256 pieces; the last holds the rest |
| `string.rep` result | 65,536 bytes (larger stops: *string.rep result too large*) |
| Option strings | 256 bytes (effect, burst and ability options), 128 (tag and announcement options), 96 (actor query options): see [Option strings and named values](options.md) |

## Counts

| What | Limit | Side | Past it |
|---|---|---|---|
| Buttons in `sf.menu` or `sf.panel` | 1 to 8 | client | Stops: *Menus need 1 to 8 items* / *Panel limits exceeded* |
| Lines in `sf.panel` | 0 to 12 | client | Stops: *Panel limits exceeded* |
| Pending timers | 8 per plugin | client | `"full"` |
| Timer delay | 100 ms to 10 minutes | client | Stops: *Invalid timer delay* |
| Plugins' HUD lines shown at once | 3 (up to 5 if the player's HUD layout allows more), all plugins together | client | dropped: the others are not drawn |
| Different `sf.game_sound` paths | 32 per plugin (a path that does not exist still takes its place) | client | `"full"` |
| `sf.sound` length | a package sound longer than 6 seconds does not play with `sf.sound` (use `audio.voices`) | client | `"refused"` |
| Sounds playing from `sf.sound` | one at a time for all plugins: a new one replaces the last | client | |
| Voices in one `sf.voices` call | the first 32 entries | client | dropped |
| Voices sounding / waiting to start | 32 sounding per plugin and 64 for all plugins; 256 waiting per plugin | client | dropped: left out of the count `sf.voices` returns |
| Chat highlights (`sf.chat_mark`) on one line | 16, **shared by every plugin**: the first marks made take the room | client | `"full"`; marks that would make the line too long to show are dropped from the last one back |
| Callouts in flight | 4, all plugins together | client | `"full"` |
| Players in `sf.nearby` | 16 | client | dropped |
| HUD lists held for one player (`sf.list_show`) | 4, all plugins together; the player's screen shows 2 (up to 4 if the player's HUD layout allows more) | server | `"full"` |
| Rows in a HUD list | 1 to 12 | server | Stops: *Invalid list rows* |
| Chips (`sf.chip`) | slots 1 to 4 per plugin per player; 6 shown per player, all plugins together | server | slot out of range stops: *Invalid chip slot*; a seventh chip on a player: `"full"` |
| Chip time | 0 to 3600 seconds | server | Stops: *Invalid chip seconds* |
| Labels over heads (`sf.tag_put`) | 32 per plugin, 64 on the server in all; one per target per plugin | server | `"full"` |
| Spots (`sf.spot_pin`) | 16 per plugin | server | `"full"` |
| Markers (`sf.marker_put`) | 8 per plugin; each to at most 32 named players; each player's screen draws the nearest 16, all plugins together | server | `"full"`; extra markers are not drawn |
| Marker time | 1 to 3600 seconds (default 300) | server | Stops: *Invalid marker seconds* |
| Beacons (`sf.beacon_set`) | 16 per plugin, 16 on the server | server | `"full"` |
| Use points (`sf.use_point_set`) | 16 per plugin, 32 on the server; radius 32 to 256 (default 96) | server | `"full"` |
| Use presses at an `"all"` point | 2 a second per player | server | dropped |
| Stamps (`sf.stamp_drop`, `sf.stamp_place`) | 32 per plugin, 64 on the server; a saved prop of up to 32 pieces; an `"aim"` drop reaches 512 units | server | `"full"` |
| Attached models (`sf.actor_attach`) | one per actor per plugin; 12 attachments on one body and 128 on the server, the game's own included | server | `"full"` |
| Game rules (`sf.rule_list`) | 512 rows; a rule name is 1 to 40 characters; values within ±1,000,000 | server | dropped |
| Shown names (`sf.player_name_set`) | 64 on one client, all plugins together; 1 to 63 bytes each | client | `"full"` |
| Players in `sf.players` | 32 | client | dropped |
| Attached effects (`sf.fx_attach`) | 64 on the server, 32 per plugin, 4 per actor per plugin; a moving effect is one, whatever its orb count | server | `"full"` |
| Abilities (`sf.ability_define`) | 8 per plugin, 32 on the server; 1 to 5 levels each | server | `"full"` |
| Commands (`sf.command_define`) | 4 verbs per plugin, in each half | both | `"full"` |
| Inventory items (`sf.item_define`, `sf.field_define`) | 8 per plugin, 32 on the server | server | `"full"` |
| Combat watches (`sf.combat_watch`) | 32 actors per plugin | server | `"full"` |
| Operator settings | 32 keys per plugin | server | set by the operator, who is told |
| `sf.near` | 16 players; radius up to 4096 | server | dropped |
| `sf.actors_near` | 16 actors; radius 64 to 2048 | server | dropped |
| `sf.roster` | 64 rows a page; a second value `true` says there are more | server | next page |
| `sf.items` | 64 words | server | dropped |
| Calm time (`sf.npc_calm`) | 0 (until hurt) or 1 to 3600 seconds | server | Stops: *Invalid calm seconds* |
| Effect, tag and burst sizes, times and ranges | see [Option strings and named values](options.md) | server | |
| Scene note total | 32,768 bytes for all plugins' notes in one scene, and notes from at most 128 plugins | server | `"full"` |
| Random numbers (`sf.random(n)`) | `n` 1 to 1,000,000 | server | Stops: *Random unavailable or invalid bound* |

## Windows

Limits of a `ui.scene` document (`sf.scene`; see [Windows](windows.md)). Any document past them
stops the plugin with *Invalid scene document*.

| What | Limit |
|---|---|
| Whole document | 1 to 16,384 bytes |
| Panel size (tenths of a 640 × 480 unit) | width 1200 to 6000, height 400 to 4400; console style width up to 6400, height up to 4800 |
| Coordinates | 0 to 6400 tenths |
| Sprite, text, bar, icon and rule elements together | 256 |
| Flow lines | 32 |
| Segments, across all lines | 192 |
| Paragraphs | 8, each up to 480 bytes |
| `mini` lines (what the minimised bar shows) | 6 |
| Lists | 4; rows 256 across all lists |
| Sliders | 8, each with up to 8 ticks |
| Model previews | 2; model path up to 63 bytes |
| Title | 1 to 40 bytes |
| Sub, status, text element, text segment | 1 to 96 bytes |
| List row text | 0 to 96 bytes |
| List row right-hand text, icon hint | 0 to 48 bytes |
| Button, toggle and row button label; minimise text | up to 24 bytes |
| Key / action / sprite name | 16 / 32 / 24 |

The atlas that holds a package's art:

| What | Limit |
|---|---|
| `atlas.txt` | 1 to 12,288 bytes, 1 to 192 sprites |
| `atlas.png` | up to 1 MiB; width and height each a power of two from 16 to 1024 (the size is checked when the game first decodes the image) |
| A sprite name | 1 to 24 of `a-z`, `0-9`, `_`, never `white` |

## Saving data

See [Saving data](api/core.md#saving-data) for the calls.

| What | Limit | Side | Past it |
|---|---|---|---|
| `"profile"` scope | 256 keys, 1 MiB | client | `"full"` |
| `"map"` scope | 64 keys, 256 KiB for each map | client | `"full"` |
| `"account"` scope | 64 keys, 256 KiB for each player | server | `"full"` |
| `"character"` scope | 64 keys, 256 KiB for each character | server | `"full"` |
| `"server"` scope | 400,000 keys, 256 MiB | server | `"full"` |
| Key | 1 to 48 of `a-z`, `0-9`, `_`, `.`, `-`, not starting with `.`; the part before the first `.` may not be `con`, `prn`, `aux`, `nul`, `com0` to `com9` or `lpt0` to `lpt9` | both | Stops: *Invalid data key* |
| Value | at most 16 KiB once saved as JSON; tables nested at most 8 deep; at most 2048 values in all; no table with more than 256 named fields; text must be valid UTF-8 with no zero byte | both | Stops: *Invalid data value (...)* with the cause |
| Tags `a`, `b` / `n`, `m` | 0 to 64 characters / whole numbers -2147483648 to 2147483647 | both | Stops: *Invalid data tags* |
| `sf.data.list` page | up to 256 keys (`per`) | both | Stops: *Invalid data per* |
| `sf.data.find` page | up to 32 entries (`per`) | both | Stops: *Invalid data per* |
| `sf.data.batch` | 1 to 8 puts and deletes, all or none | server | Stops: *Invalid data batch* |
| `sf.data.next_id` name | 1 to 16 of `a-z`, `0-9`, `_`; ids run from 1 to 2,147,483,646 | server | Stops: *Invalid data id name* |
| `data_version` in the manifest | 1 to 1,000,000 | both | the package is refused |
| Reads / writes in one event | 48 / 8 | both | Stops (see [Calls to the game](#calls-to-the-game)) |
| Writes over time | 40 keys a second per plugin, in bursts of up to 80 | both | `"rate"` |

## Packages

A package that breaks one of these is refused, with the reason in the manager. See
[Packages](packages.md) for the layout.

| What | Limit |
|---|---|
| The `.pk3` file | at most 16 MiB |
| Entries in it, folder entries included | at most 64 |
| One file, uncompressed | at most 2 MiB |
| All files, uncompressed | at most 24 MiB |
| Compression | no file over 4 KiB compressed more than 100 to 1 |
| File names | 1 to 128 bytes of printable ASCII; `/` between folders, never `\` or `:`; no empty, `.` or `..` part; no two names differing only in case |
| The package's own file name | ends `.pk3`; up to 63 bytes of `A-Z`, `a-z`, `0-9`, `.`, `_`, `(`, `)`, `+`, space, `-`; not starting with `.` |
| `.pk3` files the game looks at in each `plugins` folder | 32 |
| `plugin.manifest` | at most 4 KiB |
| `client.lua` | 1 byte to 256 KiB of text (no control characters except tab, newline and carriage return), never compiled Lua |
| `server.lua` | 1 byte to 64 KiB of text, the same rule |
| `id` / `name` / `description` / `version` | 1 to 32 of `a-z`, `0-9`, `_` / 1 to 60 / 1 to 96 / 1 to 20 characters |
| Package sounds `sounds/<name>.wav` | at most 32; each at most 2 MiB and 60 seconds; 16-bit PCM WAV, mono or stereo, 22050, 44100 or 48000 Hz; name 1 to 24 of `a-z`, `0-9`, `_` |
| Game sounds `sound/plugins/<id>/...<name>.wav` | lower case (`a-z`, `0-9`, `_`, `-`, `.`, `/`), each path at most 63 bytes; each file the same kind of WAV as a package sound, at most 2 MiB and 60 seconds |
| `atlas.png` and `atlas.txt` | both or neither (limits under [Windows](#windows)) |
| Model art `models/plugins/<id>/...` (`.md3`, `.jpg`, `.png`, `.tga`) | lower case, each path at most 63 bytes |
| `shaders/plugin_<id>.shader` | at most one, 1 byte to 64 KiB of plain ASCII; every shader in it named under `models/plugins/<id>/` |
| `clips.cfg` | at most 16 KiB, shipped together with the package's own animation library, and only with a server half that declares `anim.self` |

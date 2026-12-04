# NPCs: mood, possession, direction and dressing

Server calls and events for the NPCs in the world: calm them, let a player drive one, make one
speak or move for a director, hear when NPCs are placed or go, and change how one looks.

**Contents**

- [Rules for every call on this page](#rules-for-every-call-on-this-page)
- [The acting player: who may direct and dress an NPC](#the-acting-player-who-may-direct-and-dress-an-npc)
- [Reading an NPC](#reading-an-npc)
- [Calm: `npc.mood`](#calm-npcmood)
- [Possession: `npc.possess`](#possession-npcpossess)
- [Placed and gone: `npc.events`](#placed-and-gone-npcevents)
- [Direction: `npc.direct`](#direction-npcdirect)
- [Dressing: `npc.style`](#dressing-npcstyle)
- [Error messages](#error-messages)

## Rules for every call on this page

- **Server half only.** All five capabilities go in `server_capabilities`. The functions exist in
  the client half too, but calling one there stops it with *Capability not declared*.
- **NPCs and players are actor handles**: the strings that `sf.actor_of`, `sf.actor_aim`,
  `sf.actors_near`, `sf.roster` and the events on this page hand you.
  [Actors and abilities](actors-abilities.md) explains them. A value that is not a string shaped
  like a handle stops the plugin with *Invalid actor handle*. A well-formed handle whose actor has
  gone is a refusal, `"none"`.
- **A wrong argument stops the plugin; a refusal does not.** A malformed argument (the wrong type,
  out of range, a word not in the list) raises an error and stops the server half. A refusal
  returns `false` (or `nil`) and a reason word, and changes nothing. Whole numbers must be Lua
  numbers with no fraction: `"10"` as a string is an error. Flags must be `true` or `false`, not
  `nil` or `1`.
- **Every call counts as a call to the game**, refused or not: 64 per server event, then
  *Too many host calls in one event*. Some calls also have a budget of their own, given below.
- **One NPC per call.** No call takes or returns a position in the world.
- **`"unavailable"`** is the answer on a game that does not offer a call. A 0.9 server offers every
  call here, so you meet it only where an entry says so. **`"refused"`** is the general word for a
  refusal with no more specific reason; it also covers a game answer that fails the sandbox's own
  checks.
- **Events arrive later.** The events on this page are queued and delivered after the call or
  event that caused them has returned, never inside it. By then things may have changed again, so
  check that an event still matches what you keep.

| Budget | Limit | Past it |
|---|---|---|
| Calls to the game, per server event | 64 | error *Too many host calls in one event* |
| `npc.mood` calls, per event | 16 | `false, "rate"` |
| `npc.mood` units ([the rate](#the-npcmood-rate)) | 4 a second per source, 64 a second per plugin, 32 sources a second (shared with `combat.act`) | `false, "rate"` |
| `npc.direct` and [`director.show`](world.md#the-directors-show) calls together, per event | 8 | error *Director budget exceeded* |
| `npc.style` setter calls, per event | 16 | error *NPC style budget exceeded* |

`npc.direct` and `npc.style` have no per-second limit beyond these.

## The acting player: who may direct and dress an NPC

`npc.direct` and the nine `npc.style` setters act for a director, never on their own. In each
event there is at most one **acting player** (the *acting actor* of
[Actors and abilities](actors-abilities.md#actor-handles)):

| Event | Acting player |
|---|---|
| `message(peer, payload)` | The player whose client half sent it. |
| `command(actor, text)` (`command.server`) | The player who typed the command. |
| `answer(actor, detail)` (`ui.ask`) | The player who chose. |
| `npc_spawned(npc, detail)` with source `typed`, `panel` or `cast` | The player who placed the NPC, for the `npc.style` setters on **that NPC only**. |
| Every other event, such as `tick`, `connect`, `ability_use`, `cue`, `npc_gone` or `possess_end`, and the script's first run | Nobody. |

- The acting player must be fully connected. `command`, `answer` and `npc_spawned` are queued, so
  the game checks again when it delivers them that the same player is still there; if not, nobody
  acts.
- When someone acts, the game checks, silently, that **this player may use the NPC tools
  (`/npc`) right now**: the same check it makes when they type `/npc`. A plugin can never do more
  than the director driving it could type.
- With nobody acting, or without that right, the call answers `"denied"`.
- Inside `npc_spawned` the acting is limited to the new NPC. The `npc.style` setters on it are
  honoured; every other call that needs an acting player (all of `npc.direct`, the setters on any
  other NPC, and such calls of other capabilities) answers `"denied"`. `sf.acting()` still names
  the player who placed it.
- `sf.acting()` names the acting player, and `sf.actor_can(actor, "npc")` checks the NPC right
  ahead of time. Both need `actor.roster`: see [Actors and abilities](actors-abilities.md).
- Every accepted `npc.direct` call and `npc.style` setter call is logged on the server, naming the
  player and the plugin.

`npc.mood`, `npc.possess`, `sf.npc_scale_auto` and `sf.scale_range` need no acting player and
work from any event. `npc.mood` and `npc.possess` ask for no director right at all;
`sf.npc_scale_auto` asks only that the player it offers the stop to may use the NPC tools. Your
plugin decides who may calm or possess what: Animal Influence and Force Light ties both to a Force
power players buy with XP.

## Reading an NPC

`sf.actor_info(npc)` (capability `actor.info`, on [Actors and abilities](actors-abilities.md))
reads an NPC as it is now. Besides the fields every actor has (`calm`, `possessed` and the rest),
an NPC's table has these, unless its type does not fit the `type` rule below (then all twelve are
left out):

| Field | Type | |
|---|---|---|
| `type` | string | Its NPC type, lower case: 1 to 32 of `a-z`, `0-9`, `_` and `-`. |
| `model` | string | The model it wears, `model` or `model/skin`, lower case; `""` when the game has none on record. |
| `scale` | integer | 25 to 400; 100 is normal size. |
| `id` | integer | Its `/npc` number, 1 to 9999; 0 while it has none (a map's own NPC may have none). |
| `display` | string | Its display name; `""` when it has none. |
| `look` | string | `"solid"`, `"holo"` or `"cloak"`. |
| `walk` | string | Its walk style word, such as `"normal"`, `"drunk"` or `"crouch"`. |
| `run` | boolean | It runs its route rather than walking it. |
| `language` | string | `""` for Basic, else 1 to 30 lower-case letters. |
| `attention` | boolean | It turns to face a close player who looks at it. |
| `owner` | string | `"director"` (placed through the game's NPC tools, a scene or a prop), `"trigger"` (a trigger box owns it) or `"map"` (the map's own). |
| `vehicle` | boolean | It is a vehicle. |

## Calm: `npc.mood`

Capability `npc.mood`, server half. In use in
[Animal Influence and Force Light](../../../plugins/animalinfluence-light/), whose Animal
Influence power calms creatures.

A calm NPC stops fighting: it drops its enemy, does not look for a new one, and its attacks do no
damage while the calm lasts. A rancor lets go of anyone it holds. Calm belongs to the NPC, not to
your plugin: it stays if your plugin stops, and any plugin with `npc.mood` may end it.

### `sf.npc_calm(npc, seconds)`

**Side:** server · **Capability:** `npc.mood` · **Counts as a host call:** yes, and as one of the
16 `npc.mood` calls an event may make

Calms an NPC for a time, or until something hurts it.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | An NPC. |
| `seconds` | integer | 0 to 3600. 0 calms it until a player or another NPC hurts it. |

**Returns:** `true, calm` on success, where `calm` is a whole number from 1 to 9,999,999 that names
this calm (after the last number they start again at 1). Calming an NPC that is already calm sets
its timer again from the new `seconds` (0 makes it last until hurt) and returns the **same**
number. A calm begun after the last one ended gets a new number. Otherwise `false, reason`.

**Refusals** (returned; the plugin keeps running):

- `"none"`: the handle is not an NPC (a player, or an actor that has gone).
- `"denied"`: the NPC is dead, is a vehicle, or is being driven by a player (a possession or a
  director's control).
- `"rate"`: past the [`npc.mood` rate](#the-npcmood-rate).

**Errors** (stop the plugin): *Invalid calm seconds* for anything but a whole number from 0 to
3600; *Invalid actor handle*; and the [common ones](#error-messages).

When the calm ends, every plugin holding `npc.mood` gets an [`npc_calm` event](#the-npc_calm-event).
After an end by `time` or `clear`, the NPC turns back on the enemy it had when the calm began, if
that one is still alive.

```lua
local mine = {}                                   -- npc handle -> calm number
local ok, calm = sf.npc_calm(npc, 30)
if ok then mine[npc] = calm end                   -- calm is the reason word when ok is false
```

### `sf.npc_calm_end(npc)`

**Side:** server · **Capability:** `npc.mood` · **Counts as a host call:** yes, and as one of the
16 `npc.mood` calls an event may make (except in your own `shutdown` event)

Ends an NPC's calm now, whichever plugin began it.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | An NPC. |

**Returns:** `true`, also when the NPC was not calm (then nothing happens and no rate is spent), or
`false, reason`.

**Refusals:** `"none"` when the handle is not an NPC; `"rate"` past the
[`npc.mood` rate](#the-npcmood-rate).

**Errors:** *Invalid actor handle*, and the common ones.

The end raises `npc_calm` with reason `clear` for every plugin holding `npc.mood`, and the NPC turns
back on its earlier enemy. During your own `shutdown` event this call is neither counted against
the 16 nor rated, so a plugin can end the until-hurt calms it leaves behind; the 64 calls to the
game still apply.

### The `npc.mood` rate

- One event may make at most 16 `npc.mood` calls (`sf.npc_calm` and `sf.npc_calm_end` together).
  The 17th answers `false, "rate"` without trying.
- All the `npc.mood` calls of one event are one **unit**, spent by the event's first call that
  succeeds; a refused call spends nothing. A plugin may spend 4 units a second for each source, 64
  a second in all, and spend from at most 32 different sources in one second; a source your
  [`combat.act`](actors-abilities.md#combatact-heal-hurt-knock-down-push) calls spent from in that
  second counts towards the 32 too. Past any of these a call answers `"rate"`.
- The **source** is the event's first argument when that is an actor handle (the player of
  `ability_use`, the NPC of `npc_calm`, the player of `possess_end`), otherwise the acting player
  (the sender of a `message`, the typist of a `command`), otherwise the plugin itself (`tick`,
  `connect` and the like).
- Calls made outside any event, while the script first runs, are each a unit of their own.

### The `npc_calm` event

`npc_calm(npc, detail)`. Every running plugin holding `npc.mood` hears it when any calm ends,
whichever plugin began it. `npc` is the NPC's handle. `detail` is three words: `"end <reason>
<calm>"`, the word `end`, a reason, and the number `sf.npc_calm` returned for that calm.

| Reason | The calm ended because |
|---|---|
| `time` | Its seconds ran out. |
| `hurt` | A player or another NPC hurt it (the world, a fall or the NPC itself do not count). |
| `clear` | A plugin ended it with `sf.npc_calm_end`. |
| `gone` | The NPC died or was removed. |
| `possess` | A player began to drive it. It does not turn back on its old enemy: the driver has it now. |

Compare the number with the one you kept: an end whose number you no longer hold belongs to an
earlier calm, or to another plugin's.

```lua
npc_calm = function(npc, detail)
    local w = sf.split(detail, " ")               -- "end", reason, number
    if mine[npc] and mine[npc] == tonumber(w[3]) then mine[npc] = nil end
end,
```

## Possession: `npc.possess`

Capability `npc.possess`, server half. In use in
[Animal Influence and Force Light](../../../plugins/animalinfluence-light/), whose rank 3 Animal
Influence shares a creature's mind.

A possession lets a player drive an NPC as if it were their own character, while their own body
stays where it stands:

- Their body stays behind and can still be hurt; any damage to it ends the possession.
- A humanoid NPC keeps every control except the Force keys. A creature can walk, run, turn and use,
  and its attack keys drive its own attacks.
- A fresh press of any Force power key ends the possession, with reason `release`.
- While `drain` is above 0, the player's own Force pool loses that many points a second and does
  not regenerate. When it runs out, the possession ends with reason `force`.
- The game asks for no director right: your plugin decides who may possess what.
- `sf.actor_info` shows `possessing` (the NPC's handle) on the player and `possessed = true` on the
  NPC.
- If your plugin stops, every possession it began ends at once, and no event is sent.

### `sf.npc_possess(actor, npc, range, drain [, cost])`

**Side:** server · **Capability:** `npc.possess` · **Counts as a host call:** yes

Starts a possession: `actor` drives `npc`.

| Argument | Type | Rules |
|---|---|---|
| `actor` | actor handle | The player who will drive. |
| `npc` | actor handle | The NPC to drive. |
| `range` | integer | 128 to 4096 world units: how far the NPC may be from the player's body, at the start and for as long as it lasts. |
| `drain` | integer | 0 to 50: Force points a second taken from the player's own pool while it lasts. 0 takes none. |
| `cost` | integer or nil | 0 to 100, default 0: Force points taken once, when and only when the possession starts. |

**Returns:** `true`, or `false, reason`. A `"denied"` comes with a third value that says why:
`false, "denied", detail`.

**Refusals:**

- `"none"`: `actor` is not a player who is connected, logged in, alive and in the world; or `npc`
  is not an NPC, has gone, or is hidden (cloaked or not drawn).
- `"taken"`: someone else already drives that NPC.
- `"unavailable"`: the game could not start the possession.
- `"denied"`, with one of these details:

| Detail | Why |
|---|---|
| `self` | `npc` is the player themselves, or the NPC they already drive. |
| `dead` | The NPC is dead. |
| `force` | The player's Force is below `cost`, or `drain` is above 0 and they have no Force at all. |
| `busy` | The player already drives an NPC, rides a vehicle, is in a duel or is downed; or the NPC rides a vehicle or is in a duel. |
| `range` | The NPC is farther than `range` from the player. |
| `instance` | The player or the NPC is inside an instance. |
| `scripted` | The NPC is running a map script or a scripted move. |
| `unsupported` | This kind of NPC cannot be driven (its class or its skeleton). |

**Errors:** *Invalid possess range*, *Invalid possess drain* and *Invalid possess cost* for a value
outside its range; *Invalid actor handle* for either handle; and the common ones.

When the possession ends, your plugin gets a [`possess_end` event](#the-possess_end-event).

```lua
local ok, why, detail = sf.npc_possess(actor, npc, 2048, 2, 10)
if not ok then
    -- why is "none", "taken", "unavailable" or "denied"; detail says which "denied"
    return
end
```

### `sf.npc_release(actor)`

**Side:** server · **Capability:** `npc.possess` · **Counts as a host call:** yes

Ends a possession that **this plugin** began for that player, in its current run.

| Argument | Type | Rules |
|---|---|---|
| `actor` | actor handle | The player who drives. |

**Returns:** `true`, or `false, "none"`.

**Refusals:** `"none"` when `actor` is not a player, or has no possession that this run of your
plugin began. A possession begun by another plugin, a director or a trigger box is never yours to
end.

**Errors:** *Invalid actor handle*, and the common ones.

`possess_end(actor, "release")` follows.

### `sf.npc_possessing(actor)`

**Side:** server · **Capability:** `npc.possess` · **Counts as a host call:** yes

Which NPC a player drives now, however they came to drive it: your plugin, another plugin, or a
director's own control.

| Argument | Type | Rules |
|---|---|---|
| `actor` | actor handle | A player. |

**Returns:** the NPC's handle (a string), or `nil, reason`.

**Refusals:** `"none"` when `actor` is not a player or drives no NPC.

**Errors:** *Invalid actor handle*, and the common ones.

### The `possess_end` event

`possess_end(actor, reason)`. Only the plugin that began the possession hears it, and only if that
same run of the plugin is still going. `actor` is the player's handle; `reason` is one word:

| Reason | The possession ended because |
|---|---|
| `release` | `sf.npc_release` ended it, or the player let go, for example with a fresh Force key press. |
| `hurt` | The player's own body was hurt, downed or killed. |
| `force` | The drain emptied the player's Force. |
| `range` | The player's body and the NPC moved farther apart than `range`. |
| `dead` | The NPC was killed. |
| `gone` | The NPC was removed. |
| `other` | Anything else, such as either of them entering an instance, the player mounting a vehicle or starting a duel, the NPC being hidden, or the player logging out or switching character. |

```lua
possess_end = function(actor, reason)
    links[actor] = nil                            -- your own record of who drives what
end,
```

## Placed and gone: `npc.events`

Capability `npc.events`, server half. In use in
[Average Heighterizer](../../../plugins/average-heighterizer/), which gives the NPCs a director
places a random height.

`npc.events` has no functions. It lets your plugin hear `npc_spawned` and `npc_gone`, and a plugin
needs it for [`sf.npc_scale_auto`](#sfnpc_scale_autoactor--label).

### The `npc_spawned` event

`npc_spawned(npc, detail)`. An NPC placed through the game's NPC tools has come into the world:
typed, from the spawn panel, from a saved cast entry, by a trigger box, a scene, a prop or any
other way. It is raised once the NPC has begun, just after it appears, with its health and
weapons set; never for an NPC removed before then, and never for the map's own NPCs. Every running
plugin holding `npc.events` hears it.

`npc` is the new NPC's handle. `detail` is five words separated by single spaces:
`"<source> <scale> <type> <model> <spawner>"`.

| Word | Values |
|---|---|
| `source` | `typed`: a typed `/npc` spawn command, vehicles included. `panel`: the **SPAWN NPC** panel and its in-world placing. `cast`: an entry from the director's saved cast. `trigger`: a trigger box. `scene`: a scene being loaded. `prop`: part of a saved prop being stamped. `other`: any other way. |
| `scale` | A number from 25 to 400: the scale asked for. `default`: none was asked for, so it stands at its type's own size; a spawn-panel placement at the dial's resting 100% also reads `default`. `-`: a vehicle. `auto`: an automatic height was asked for at a plugin's dial stop (see [`sf.npc_scale_auto`](#sfnpc_scale_autoactor--label)). |
| `type` | Its NPC type, lower case: 1 to 32 of `a-z`, `0-9`, `_` and `-`. An NPC whose type does not fit this is not reported. |
| `model` | `-` when it wears its type's own model (always for a vehicle), else the `model` or `model/skin` asked for, lower case. |
| `spawner` | The handle of the player who placed it, for `typed`, `panel`, `cast`, `prop` and `other`; `-` for `trigger` and `scene`, when no player placed it, and for a player who left before the NPC began. |

**Who acts.** For `typed`, `panel` and `cast`, the player who placed the NPC is the
[acting player](#the-acting-player-who-may-direct-and-dress-an-npc) in this event, for the
`npc.style` setters on this NPC only. This is the moment to dress an NPC as it is placed. For
`trigger`, `scene`, `prop` and `other` nobody acts, so nothing can restyle the NPC from this event.

**`auto`.** When the director placed the NPC at a plugin's automatic stop, only that plugin hears
`auto`, with the player acting. Every other plugin hears `default` with nobody acting, so two
plugins never both dress one NPC. If the director typed `auto` while no plugin offered a stop,
every plugin hears `default`, as if no scale had been given.

**It can be missed.** A very large burst of events can fill the server's event queue, and then some
`npc_spawned` events are dropped. `npc_gone` is kept ahead of such floods. Do not rely on seeing
every placement.

```lua
npc_spawned = function(npc, detail)
    local w = sf.split(detail, " ")
    local source, scale, spawner = w[1], w[2], w[5]
    if scale == "-" or spawner == "-" then return end          -- a vehicle, or nobody
    if source == "typed" or source == "panel" or source == "cast" then
        local ok, why = sf.npc_fyi(npc, "Placed for this scene")  -- needs npc.style
    end
end,
```

### The `npc_gone` event

`npc_gone(npc, reason)`. Raised for any NPC, the map's own included. Every running plugin holding
`npc.events` hears it.

| Reason | |
|---|---|
| `killed` | It died. The handle still names its body: `sf.actor_info` reports `alive = false`. When the body is removed later, `body_cleared` follows. |
| `body_cleared` | A dead NPC's body was removed. |
| `removed` | A living NPC was removed, however that happened. |

After `removed` and `body_cleared` the handle is stale: calls with it answer `"none"`. Drop
anything you keep for it.

## Direction: `npc.direct`

Capability `npc.direct`, server half. No official plugin uses it yet.

These five calls make an NPC speak, emote, turn, walk and move for the
[acting player](#the-acting-player-who-may-direct-and-dress-an-npc), as that player could with
`/npc`. For all five:

- `"denied"` when nobody acts, inside `npc_spawned`, or when the acting player may not use the NPC
  tools now;
- `"none"` when `npc` is not a living NPC: a player, an NPC that has gone, or a dead one;
- each call is one of the 8 that `npc.direct` and `director.show` may make together in one event,
  counted once its arguments pass, refused or not. The 9th stops the plugin with *Director budget
  exceeded*.

```lua
-- server half with command.server, actor.info and npc.direct: the typist acts
command = function(actor, text)
    local npc = sf.actor_aim(actor, 1024, "kind=npc")
    if not npc then return end
    local ok, why = sf.npc_say(npc, "Papers, please.")
    if not ok then sf.tell(actor, "The NPC cannot speak: " .. why) end
end,
```

### `sf.npc_say(npc, text)`

**Side:** server · **Capability:** `npc.direct` · **Counts as a host call:** yes, and as one of
the 8 `npc.direct` and `director.show` calls an event may make

The NPC says a line in character, as `/npc say` does. Players hear it in the NPC's language
([`sf.npc_language`](#sfnpc_languagenpc--lang)).

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC. |
| `text` | string | 1 to 200 characters of printable ASCII, without `^`, `"`, `\`, `;`, `%` or `\|`, and no space at either end. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` as above; `"none"` as above, and also when the NPC has no display name.
An NPC without one cannot speak: give it one with [`sf.npc_name`](#sfnpc_namenpc--text) or `/npc`
first.

**Errors:** *Invalid NPC line*, *Invalid actor handle*, *Director budget exceeded*, and the common
ones.

### `sf.npc_emote(npc, name)`

**Side:** server · **Capability:** `npc.direct` · **Counts as a host call:** yes, and as one of
the 8 `npc.direct` and `director.show` calls an event may make

Plays an emote on the NPC, as `/npc emote` does. If it already holds an emote, that one's stop
animation plays first, then the new one starts.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC. |
| `name` | string | 1 to 32 of `a-z`, `0-9` and `_`. |

`name` may be:

- an emote name, as players type it after `/emote`
  ([Play an emote](https://storyforce.fyi/docs/emotes/play-an-emote/));
- a raw animation name, in lower case, such as `both_guard_lookaround1`;
- an animation frame number that falls inside one of the NPC model's animations
  ([Play a raw animation](https://storyforce.fyi/docs/emotes/raw-animations-and-frames/));
- `none` or `stop`, which end the current emote through its stop animation (a sitter stands up), or
  `cancel`, which cuts it at once.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` and `"none"` as above; `"unknown"` when the name is no emote, animation or
frame the game knows; `"refused"` when the NPC's model has no frames for that animation.

**Errors:** *Invalid emote name*, *Invalid actor handle*, *Director budget exceeded*, and the
common ones.

### `sf.npc_face(npc, actor)`

**Side:** server · **Capability:** `npc.direct` · **Counts as a host call:** yes, and as one of
the 8 `npc.direct` and `director.show` calls an event may make

Turns the NPC in place to face a player or another NPC, and keeps that as its resting heading. It
ends any walk the NPC was sent on.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC. |
| `actor` | actor handle | The player or NPC to face. |

**Returns:** `true`, or `false, reason`.

**Refusals:**

- `"denied"` and `"none"` as above; `"none"` also when `actor` has gone.
- `"refused"` when `actor` is the NPC itself; when the NPC cannot perceive `actor` (it is dead or
  not in the world, is a bot, is hidden from view by a cloak or not being drawn, or is in a
  different instance); or when the NPC cannot be turned now: it is a vehicle or rides one, a
  player drives it, a creature holds it, it is in a fight a director ordered, or it is following
  someone or walking a route.

**Errors:** *Invalid actor handle* for either handle, *Director budget exceeded*, and the common
ones.

### `sf.npc_walk(npc, actor [, pace])`

**Side:** server · **Capability:** `npc.direct` · **Counts as a host call:** yes, and as one of
the 8 `npc.direct` and `director.show` calls an event may make

Sends the NPC to where `actor` stands now. It stops there: it does not follow. The order replaces
any follow, route or formation the NPC had, and ends a held emote so its legs are free.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC. |
| `actor` | actor handle | The player or NPC to walk to. |
| `pace` | string or nil | `"walk"` (the default) or `"run"`. |

**Returns:** `true`, or `false, reason`.

**Refusals:**

- `"denied"` and `"none"` as above; `"none"` also when `actor` has gone.
- `"refused"` when `actor` is the NPC itself; when the NPC cannot perceive `actor` (as for
  `sf.npc_face`); when `actor` is more than 2048 units away; or when the NPC cannot be steered now:
  it is a vehicle or rides one, a player drives it, a creature holds it, or it is in a fight a
  director ordered.

**Errors:** *Invalid pace*, *Invalid actor handle*, *Director budget exceeded*, and the common
ones.

### `sf.npc_place(npc, where)`

**Side:** server · **Capability:** `npc.direct` · **Counts as a host call:** yes, and as one of
the 8 `npc.direct` and `director.show` calls an event may make

Moves the NPC to the acting player, turned to face them.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC. |
| `where` | string | `"here"`: in front of the acting player, else to either side of them, else behind. `"aim"`: where their crosshair meets the world, up to 4096 units away. |

The aim passes through players and through anything nobody can see. When the NPC would not fit
against the surface aimed at, the spot steps back toward the player. The spot needs room for the
NPC and floor close below it, never another body and never a pit. A director who is hidden
(cloaked or not drawn) may still place.

**Returns:** `true`, or `false, reason`.

**Refusals:**

- `"denied"` as above.
- `"none"` as above, or with `"aim"` when the crosshair meets nothing: the sky, or nothing within
  4096 units.
- `"unavailable"` when the acting player is not in the world (spectating, dead, following someone,
  or the intermission), or uses `"aim"` while driving an NPC.
- `"refused"` when the NPC is in a different instance from the acting player, when it is seated on
  a vehicle, or when no spot fits.

**Errors:** *Invalid place*, *Invalid actor handle*, *Director budget exceeded*, and the common
ones.

## Dressing: `npc.style`

Capability `npc.style`, server half. In use in
[Average Heighterizer](../../../plugins/average-heighterizer/), which uses `sf.npc_scale`,
`sf.npc_scale_auto` and `sf.scale_range`.

The nine setters change how an NPC looks and moves, as the
[acting player](#the-acting-player-who-may-direct-and-dress-an-npc) could with `/npc edit`,
`/npc hologram` and `/npc cloak`. For all nine (`sf.npc_scale`, `sf.npc_model`, `sf.npc_name`,
`sf.npc_fyi`, `sf.npc_look`, `sf.npc_walkstyle`, `sf.npc_run`, `sf.npc_language` and
`sf.npc_attention`):

- `"denied"` when nobody acts, when the acting player may not use the NPC tools now, or inside
  `npc_spawned` for any NPC but the new one;
- `"denied"` for a vehicle from `sf.npc_scale`, `sf.npc_model`, `sf.npc_look`, `sf.npc_walkstyle`
  and `sf.npc_run`, as `/npc edit` refuses those;
- `"none"` when `npc` is not a living NPC: a player, an NPC that has gone, or a dead one;
- each call is one of the 16 setter calls an event may make, counted once its arguments pass,
  refused or not. The 17th stops the plugin with *NPC style budget exceeded*.

The change is the NPC's own state: a scene the director saves keeps it, exactly as if they had
typed it. `sf.npc_look`, `sf.npc_walkstyle`, `sf.npc_run` and `sf.npc_attention` work as the typed
commands do: if the NPC is in a group with **Sync NPCs** on, the group's other NPCs follow. The
other setters change only the NPC you name.

`sf.npc_scale_auto` and `sf.scale_range` are not setters: they need no acting player and have no
budget of their own.

### `sf.npc_scale(npc, percent)`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes, and as one of the
16 `npc.style` setter calls an event may make

Sets the NPC's size.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC, not a vehicle. |
| `percent` | integer | 25 to 400; 100 is normal size. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` (also for a vehicle) and `"none"`, as above.

**Errors:** *Invalid NPC scale*, *Invalid actor handle*, *NPC style budget exceeded*, and the
common ones.

```lua
npc_spawned = function(npc, detail)
    if sf.split(detail, " ")[2] ~= "auto" then return end    -- only placements at our stop
    local lo, hi = sf.scale_range()
    sf.npc_scale(npc, lo + sf.random(hi - lo + 1) - 1)        -- sf.random needs random.secure
end,
```

### `sf.npc_model(npc, model)`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes, and as one of the
16 `npc.style` setter calls an event may make

Changes the model the NPC wears.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC, not a vehicle. |
| `model` | string | `model` or `model/skin`: 1 to 63 characters of letters (either case), digits, `_`, `.` and `-`, with at most one `/`, which is neither first nor last. No `..`, and neither part may start with `.`. |

A well-formed name is accepted whether or not the model is installed: a player whose game lacks it
sees a fallback model.

**Returns:** `true`, also when the NPC already wears that model (compared ignoring case; then
nothing changes), or `false, reason`.

**Refusals:** `"denied"` (also for a vehicle) and `"none"`, as above; `"full"` when the map has no
room for another model, or the name is too long once the game makes it into a model path.

**Errors:** *Invalid NPC model*, *Invalid actor handle*, *NPC style budget exceeded*, and the
common ones.

### `sf.npc_name(npc [, text])`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes, and as one of the
16 `npc.style` setter calls an event may make

Sets the display name shown above the NPC. `nil`, or no second argument, clears it. An NPC with no
display name cannot speak, so clearing it also silences [`sf.npc_say`](#sfnpc_saynpc-text).

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC. |
| `text` | string or nil | 1 to 32 characters of printable ASCII, without `^`, `"`, `\`, `;`, `%` or `\|`, and no space at either end. |

**Returns:** `true`, also when the name is unchanged, or `false, reason`.

**Refusals:** `"denied"` and `"none"`, as above.

**Errors:** *Invalid NPC name*, *Invalid actor handle*, *NPC style budget exceeded*, and the
common ones.

### `sf.npc_fyi(npc [, text])`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes, and as one of the
16 `npc.style` setter calls an event may make

Sets the NPC's FYI: the short public note players can read on it. `nil`, or no second argument,
clears it.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC. |
| `text` | string or nil | 1 to 128 characters of printable ASCII, without `^`, `"`, `\`, `;`, `%` or `\|`, and no space at either end. |

**Returns:** `true`, also when the note is unchanged, or `false, reason`.

**Refusals:** `"denied"` and `"none"`, as above.

**Errors:** *Invalid NPC FYI*, *Invalid actor handle*, *NPC style budget exceeded*, and the common
ones.

### `sf.npc_look(npc, look [, distort])`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes, and as one of the
16 `npc.style` setter calls an event may make

Shows the NPC solid, as a hologram, or cloaked. A hologram and a cloak replace each other;
`"solid"` ends both.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC, not a vehicle. |
| `look` | string | `"solid"`, `"holo"` or `"cloak"`. |
| `distort` | integer or nil | Only with `"holo"`: 1 to 5, a flickering, breaking-up hologram of that strength (the **Strength** slider of the NPC **Hologram** picker). Leave it out for a steady hologram. |

A cloaked NPC counts as hidden: `sf.npc_possess` answers `"none"` for it, and `sf.npc_face` and
`sf.npc_walk` refuse it as the actor to face or walk to.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` (also for a vehicle) and `"none"`, as above.

**Errors:** *Invalid NPC look* for any other word; *Invalid NPC distort* for a `distort` outside 1
to 5, or given with `"solid"` or `"cloak"`; *Invalid actor handle*; *NPC style budget exceeded*;
and the common ones.

### `sf.npc_walkstyle(npc, style)`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes, and as one of the
16 `npc.style` setter calls an event may make

Sets how the NPC walks.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC, not a vehicle. |
| `style` | string | 1 to 24 lower-case letters `a-z`. |

The words the game knows ([Set your walk style](https://storyforce.fyi/docs/characters/walk-style/)
shows the player's side of the same list):

| `style` | Walk |
|---|---|
| `normal` or `none` | Normal |
| `drunk` | Drunk |
| `injured` | Injured |
| `happy` | Happy |
| `strut` | Strut |
| `lumber` | Heavy |
| `sad` | Dejected |
| `trample` | Stomp |
| `crouch` | Crouched |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` (also for a vehicle) and `"none"`, as above; `"unknown"` for a word not in
the table.

**Errors:** *Invalid walk style* for anything but 1 to 24 lower-case letters (`"Drunk"` is an
error); *Invalid actor handle*; *NPC style budget exceeded*; and the common ones.

### `sf.npc_run(npc, on)`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes, and as one of the
16 `npc.style` setter calls an event may make

Makes the NPC run its route (`true`) or walk it (`false`).

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC, not a vehicle. |
| `on` | boolean | `true` to run, `false` to walk. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` (also for a vehicle) and `"none"`, as above.

**Errors:** *Invalid run flag* for anything but a boolean, *Invalid actor handle*, *NPC style
budget exceeded*, and the common ones.

### `sf.npc_language(npc [, lang])`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes, and as one of the
16 `npc.style` setter calls an event may make

Sets the language every line the NPC speaks is heard in. `nil`, no second argument, `"none"` or
`"basic"` set Basic.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC. |
| `lang` | string or nil | 1 to 30 letters, either case; the game lower-cases it. |

A word that matches a language's shown name once its spaces and punctuation are taken out is kept
as that language's own key: `sriluurian` becomes `weequay`. Any other word is kept as it is, so a
server's own languages work too.
[Look up a language](https://storyforce.fyi/docs/chat-and-languages/language-reference/) lists the
71 that StoryForce ships.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` and `"none"`, as above.

**Errors:** *Invalid NPC language* for an empty string, more than 30 characters, or anything but
letters; *Invalid actor handle*; *NPC style budget exceeded*; and the common ones.

### `sf.npc_attention(npc, on)`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes, and as one of the
16 `npc.style` setter calls an event may make

With `true`, the NPC turns to face a close player who looks at it, and a route walker pauses while
it is watched: the spawn form's **Turn to face players**. `false` turns it off.

| Argument | Type | Rules |
|---|---|---|
| `npc` | actor handle | A living NPC. |
| `on` | boolean | `true` or `false`. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` and `"none"`, as above.

**Errors:** *Invalid attention flag* for anything but a boolean, *Invalid actor handle*, *NPC style
budget exceeded*, and the common ones.

### `sf.npc_scale_auto(actor [, label])`

**Side:** server · **Capability:** `npc.style` (and the plugin must also declare `npc.events`) ·
**Counts as a host call:** yes; not one of the 16 setter calls

Offers a director an automatic stop on their in-world NPC **Scale** dial, so the NPCs they place
there come to your plugin to be sized.

| Argument | Type | Rules |
|---|---|---|
| `actor` | actor handle | A connected player, not a bot. |
| `label` | string or nil | 1 to 6 of `A-Z` and `0-9`: the stop's label on the dial. `nil`, or no second argument, withdraws your offer. |

- The stop sits between 100% and 102% on the dial, under your label, and the dial starts on it
  while it is offered.
- A placement at the stop, or `auto` typed as the scale of `/npc spawn` while it is offered, asks
  for an automatic height. [`npc_spawned`](#the-npc_spawned-event) then says `auto`, with the
  player acting, to your plugin only; every other plugin hears `default` with nobody acting. The
  NPC stands at its type's own size until you set one.
- Each plugin holds at most one offer per player. When several plugins offer one, the newest shows,
  and withdrawing it shows the next newest. Offering the same label again changes nothing and keeps
  its place.
- The offer goes when your plugin stops, when the player leaves or turns your plugin off, and when
  the map ends. After the player's `vid_restart` the stop is shown again if they may still use the
  NPC tools; if they may not, every plugin's offer to them is dropped.
- It needs no acting player: call it from `connect` or any other event.

**Returns:** `true`, or `false, reason`.

**Refusals:**

- `"none"`: `actor` is not a connected player, or is a bot; or `label` is `nil` and your plugin
  had no offer for that player.
- `"unavailable"`: your plugin does not declare `npc.events`. Only a plugin that hears
  `npc_spawned` can answer the stop.
- `"denied"`: the player may not use the NPC tools now. This also withdraws any earlier offer of
  yours to them, the one refusal on this page that changes something.

**Errors:** *Invalid scale label*, *Invalid actor handle*, and the common ones.

```lua
connect = function(peer, name)
    local actor = sf.actor_of(peer)               -- needs actor.info
    if actor then sf.npc_scale_auto(actor, "RND") end   -- "denied" for a player without the NPC tools
end,
```

### `sf.scale_range()`

**Side:** server · **Capability:** `npc.style` · **Counts as a host call:** yes; not one of the 16
setter calls

The range of sizes this server lets players give their own characters, as the server's idea of a
sensible body size: useful bounds for NPC heights.

**Returns:** `min, max`: two whole numbers, in order, kept within 25 to 400. With the game's
default settings they are 60 and 150; a server operator changes them with `sf_minselfsetscale` and
`sf_maxselfsetscale`. A range wholly outside 25 to 400 answers the nearest end twice: an operator
range of 10 to 20 gives `25, 25`.

**Refusals:** none on a 0.9 server (`nil, "unavailable"` on a game without it).

**Errors:** only the common ones.

## Error messages

These stop the server half. It starts again on the next map load, or when the operator runs
`sf_plugin enable <id>` or `sf_plugin reload`.

| Message | Cause |
|---|---|
| *Capability not declared* | The call's capability is not in `server_capabilities`, or the call was made in the client half. |
| *Too many host calls in one event* | More than 64 calls to the game in one server event. |
| *Invalid actor handle* | A handle argument that is not a string shaped like an actor handle. |
| *Invalid calm seconds* | `sf.npc_calm`'s `seconds` is not a whole number from 0 to 3600. |
| *Invalid possess range*, *Invalid possess drain*, *Invalid possess cost* | `sf.npc_possess`'s `range` (128 to 4096), `drain` (0 to 50) or `cost` (0 to 100). |
| *Invalid NPC line* | `sf.npc_say`'s `text`. |
| *Invalid emote name* | `sf.npc_emote`'s `name`. |
| *Invalid pace* | `sf.npc_walk`'s `pace` is not `"walk"`, `"run"` or `nil`. |
| *Invalid place* | `sf.npc_place`'s `where` is not `"here"` or `"aim"`. |
| *Director budget exceeded* | More than 8 `npc.direct` and `director.show` calls in one event. |
| *Invalid NPC scale* | `sf.npc_scale`'s `percent` is not a whole number from 25 to 400. |
| *Invalid NPC model* | `sf.npc_model`'s `model`. |
| *Invalid NPC name*, *Invalid NPC FYI* | `sf.npc_name`'s or `sf.npc_fyi`'s `text`. |
| *Invalid NPC look*, *Invalid NPC distort* | `sf.npc_look`'s `look` or `distort`. |
| *Invalid walk style* | `sf.npc_walkstyle`'s `style`. |
| *Invalid run flag*, *Invalid attention flag* | `sf.npc_run`'s or `sf.npc_attention`'s `on` is not a boolean. |
| *Invalid NPC language* | `sf.npc_language`'s `lang`. |
| *Invalid scale label* | `sf.npc_scale_auto`'s `label`. |
| *NPC style budget exceeded* | More than 16 `npc.style` setter calls in one event. |

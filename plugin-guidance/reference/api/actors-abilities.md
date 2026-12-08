# Actors, abilities, effects and combat

The server calls that name players and NPCs by **actor handle**, add Force powers and skills that
players buy with XP, hang effects and poses on bodies, watch and change combat, and award XP.
Every call on this page runs on the **server half** only.

**Contents**

- [Actor handles](#actor-handles)
- [Rules that apply to every call here](#rules-that-apply-to-every-call-here)
- [`actor.info`: reading players and NPCs](#actorinfo-reading-players-and-npcs)
- [`actor.skills`: skill levels](#actorskills-skill-levels)
- [`actor.roster`: the acting actor and the director's roster](#actorroster-the-acting-actor-and-the-directors-roster)
- [`actor.identity`: accounts, characters and holds](#actoridentity-accounts-characters-and-holds)
- [`ability.define`: Force powers and skills](#abilitydefine-force-powers-and-skills)
- [`fx.attach`: effects on bodies](#fxattach-effects-on-bodies)
- [`actor.attach`: a model on a body](#actorattach-a-model-on-a-body)
- [`anim.cast`: casting poses](#animcast-casting-poses)
- [`combat.events`: watching combat](#combatevents-watching-combat)
- [`combat.act`: heal, hurt, knock down, push](#combatact-heal-hurt-knock-down-push)
- [`progress.award`: XP awards](#progressaward-xp-awards)

## Actor handles

A **peer** (such as `c0_1`) names a player who runs your plugin and has a session with it. An
**actor handle** names any player or NPC on the server, whether or not they installed your
plugin. Every call on this page that acts on a body takes an actor handle.

**What one looks like.** `a`, a number of 1 to 4 digits with no leading zero, `_`, then 1 to 16
characters of `a-z` and `0-9`; at most 24 characters in all, for example `a3_2774019265`.
Treat a handle as an opaque string: compare it, use it as a table key and pass it back. Never
build one yourself and never read meaning into its parts. A string that does not have this shape
stops the plugin with *Invalid actor handle*; a handle the game gave you always has it.

**Where handles come from.** `sf.actor_of(peer)`, `sf.acting()`, `sf.roster`, `sf.actors_near`,
`sf.actor_aim`, `sf.actor_by_character`, the `possessing` field of `sf.actor_info`, and the first
argument of the events that carry an actor (`ability_use`, `hurt`, `slain`, `dealt`, `attack`,
`actor_identity`, `actor_gone`, a server `command`, and [events on other pages](../events.md)).

**How long one stays valid.**

| Actor | Valid from | Until |
|---|---|---|
| Player | they connect | they disconnect. Every connection gets a new handle, and so does every map change (players connect again at each map load). |
| NPC | it is spawned | it is removed from the world. Death alone does not end it: a body keeps its handle until the body is cleared. |

A handle that is no longer valid is **stale**: every call on it answers `false, "none"` (or
`nil, "none"` for a read), never an error. A player's handle is **not** an identity to save:
use `sf.actor_key(actor).character` (with `actor.identity`) or the `account` and `character`
numbers of [`sf.player_info`](core.md#sfplayer_infopeer) (with `player.identity`) for anything
you keep.

**Peers and actors.** `sf.actor_of(peer)` gives the actor handle of a player with a session;
`sf.actor_peer(actor)` gives the peer back, or `nil, "none"` when that player has no session
with your plugin (or the actor is an NPC). Use the peer to send messages, the actor handle for
everything on this page.

**The acting actor.** Some events are caused by one player's own action. While your plugin
handles one of these, that player is the **acting actor**, and `sf.acting()` returns their handle:

| Event | Acting actor |
|---|---|
| `message(peer, payload)` | the player who sent it |
| server [`command(actor, text)`](../events.md#commandactor-detail) (`command.server`) | the player who typed the command |
| [`answer(actor, ...)`](../events.md#answeractor-detail) ([`ui.ask`](ui.md#choice-lists)) | the player who chose |
| [`npc_spawned`](../events.md#npc_spawnednpc-detail) (`npc.events`) whose source is typed, panel or cast | the director who spawned it; only [`npc.style`](npcs.md#dressing-npcstyle) calls on that one NPC honour it, every other acting-only call answers `"denied"` |

For `command`, `answer` and `npc_spawned`, which wait in a queue, the game checks at delivery
that the same player is still connected; if not, there is no acting actor. Every other event
(`tick`, `connect`, `cue`, `trigger`, `ability_use`, timers, the script's first run, ...) has
none, and `sf.acting()` returns `nil`. A call marked **acting-only** works only while there is an
acting actor, and only within what that player may do themselves; otherwise it answers `"denied"`.
`sf.roster` is the acting-only call on this page.

## Rules that apply to every call here

- **Side:** server. Declare the capability in `server_capabilities`.
- **Host calls.** Every call here counts against the server event's 64 calls to the game, even
  one that then stops the plugin for a bad argument. Some have a smaller budget of their own,
  stated with them.
- **Errors stop the plugin**: a missing capability (*Capability not declared*), more than 64
  calls in one event (*Too many host calls in one event*), and any malformed argument (each
  entry gives the message). Text arguments other than peers must be real Lua strings: a number
  in their place is an error. A peer must be 1 to 32 characters of `a-z`, `0-9` and `_`; other
  text stops the plugin with *Expected bounded plain text* or *Invalid connection handle*.
  Whole-number arguments must be Lua numbers with a whole value (`3` or `3.0`, except where an
  entry says otherwise); a numeric string such as `"3"` is an error.
- **Refusals are returned** and change nothing: `false, reason` from a call that does something,
  `nil, reason` from a read. Each entry lists the reasons the server gives. Any call may also
  answer `"unavailable"` on a server that does not provide it, and `"refused"` when the server's
  answer did not make sense.
- **Events** reach your handler as two strings, `(value, detail)`, for example
  `ability_use = function(actor, detail)`. Numbers inside `detail` are text: use `tonumber`.
  The events here are **queued**: they arrive in a later server frame, never during the call
  that caused them, so check that what they describe is still what you track. If a plugin falls
  behind, repeatable events (`ability_use`, `hurt`, `slain`, `dealt`, `attack`) can be
  dropped. `ability_end` and `ability_level` have room kept for them that repeatable events
  cannot fill, and are dropped only in the worst case. `actor_identity` and `actor_gone` are never
  dropped.
- **No coordinates.** No call on this page gives or takes a world position: distances, angles
  and handles only.

## `actor.info`: reading players and NPCs

Capability `actor.info`, server. Used by Animal Influence and Force Light, Average Heighterizer,
Instruments, My Room, Tracker and Turn Tracker.

### `sf.actor_of(peer)`

**Side:** server · **Capability:** `actor.info` · **Counts as a host call:** yes

The actor handle of a player who has a session with your plugin.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | a peer handle: 1 to 32 characters of `a-z`, `0-9`, `_` |

**Returns:** the actor handle (string), or `nil, reason`.

**Refusals:** `"none"` when the peer is not a live session of this plugin.
**Errors:** a malformed peer (*Expected bounded plain text*, *Invalid connection handle*).

```lua
message = function(peer, payload)
    local actor = sf.actor_of(peer)
    if not actor then return end
    local info = sf.actor_info(actor)
end
```

### `sf.actor_peer(actor)`

**Side:** server · **Capability:** `actor.info` · **Counts as a host call:** yes

The peer of a player, so you can message them.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |

**Returns:** the peer (string), or `nil, reason`.

**Refusals:** `"none"` when the actor is an NPC, a stale handle, or a player with no live session
with your plugin.
**Errors:** *Invalid actor handle*.

### `sf.actor_info(actor)`

**Side:** server · **Capability:** `actor.info` · **Counts as a host call:** yes

What a player or NPC is right now: name, health, Force and state.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |

**Returns:** a table, or `nil, reason`. Every actor's table has:

| Field | Type | |
|---|---|---|
| `kind` | string | `"player"` or `"npc"` |
| `name` | string | 1 to 60 characters, printable ASCII without `^ " \ ; % \|`, no space at either end. A player: the character's name when logged in to one, else the player's name. An NPC: its display name, else its type. Colour codes are removed. |
| `class` | string | 0 to 32 characters of `A-Z a-z 0-9 _ -`. `"player"` for a player; an NPC's class in lower case (`"rancor"`, `"wampa"`, ...) |
| `tags` | string | `""`, or words of `a-z 0-9 _` (each 1 to 24) joined by single spaces, at most 96 characters. An NPC's tags from the map; `animal` is included for the classes `rancor`, `wampa`, `howler`, `minemonster`, `glider`, `fish`, `lizard`, `swamp`, `claw` and `flier2`. Always `""` for a player. |
| `health`, `health_max` | integer | 0 to 100000 |
| `force`, `force_max` | integer | 0 to 100000 |
| `hostile` | boolean | an NPC on the enemy side, or one whose current enemy is a player; always `false` for a player |
| `alive` | boolean | a player in the world and alive (not dead, not spectating); an NPC that is not dead |
| `calm` | boolean | an NPC calmed through `npc.mood`; `false` for a player |
| `downed` | boolean | a player in the downed state; an NPC that is knocked down |
| `moving` | boolean | moving horizontally faster than 20 units a second |
| `casting` | string | the `anim.cast` pose holding a player's body: `""`, `"push"`, `"pull"`, `"hold"`, `"heal"`, `"raise"`, `"trance"`, `"reach"` or `"emote:<name>"`. Always `""` for an NPC. |
| `possessing` | string or nil | present only while this player drives an NPC: that NPC's handle |
| `possessed` | boolean | an NPC being driven by a player |

An NPC's table also has these, when the game can name its type:

| Field | Type | |
|---|---|---|
| `type` | string | its NPC type, 1 to 32 characters of `a-z 0-9 _ -` |
| `model` | string | the `model` or `model/skin` it wears, lower case; `""` when the game has none on record |
| `scale` | integer | 25 to 400 (100 = normal size) |
| `id` | integer | its `/npc` id, 1 to 9999; 0 while it has none yet (the game gives an NPC its id the first time it lists it, as `sf.roster` does) |
| `display` | string | its display name, `""` when it has none (same rules as `name`) |
| `look` | string | `"solid"`, `"holo"` or `"cloak"` |
| `walk` | string | its walk style word, lower case (`"normal"` when unset) |
| `run` | boolean | it runs its route rather than walking it |
| `language` | string | `""` (Basic) or 1 to 30 lower-case letters |
| `attention` | boolean | it turns to face a close player who looks at it |
| `owner` | string | `"director"` (placed by a director, a scene or a prop stamp), `"trigger"` (a trigger box owns it) or `"map"` (the map's own) |
| `vehicle` | boolean | it is a vehicle |

**Refusals:** `"none"` for a stale handle; `"refused"` when any field is out of shape.
**Errors:** *Invalid actor handle*.

`sf.actor_info` reads any live actor, wherever it is. To decide what a player can see, use
`sf.actors_near`, `sf.actor_aim` and `sf.actor_dist`, which apply the visibility rules.

### `sf.actor_aim(actor, range [, opts])`

**Side:** server · **Capability:** `actor.info` · **Counts as a host call:** yes

The player or NPC that `actor` is looking at: the first body along its line of sight, before
any wall.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle (the one looking) |
| `range` | integer | 64 to 2048 world units |
| `opts` | string or nil | `nil`, `""` or space-separated `key=value` words, each key at most once, at most 96 characters: `kind=actor\|player\|npc` (`actor` = either) and `tag=WORD`, where WORD is 1 to 24 characters of `a-z 0-9 _` matching an NPC tag or the `class` word (`player`, `wampa`, ...) |

Without `opts` it returns the first body along the line. With `kind=` or `tag=`, a body that does
not match is passed over and the line goes on, at most 4 bodies, then `nil, "none"`. Only bodies
`actor` can perceive count: alive, in the same place (not in another private instance), and not
hidden (cloaked, not drawn, or Mind-Tricked from it).

**Returns:** the handle of the body aimed at (never `actor` itself), or `nil, reason`.

**Refusals:** `"none"` when nothing is aimed at, `actor` is stale or not alive, or the game is at
intermission.
**Errors:** *Invalid actor handle*, *Invalid actor range* (not a whole number 64 to 2048),
*Invalid actor options* (unknown key, repeated key, bad value, over 96 characters).

### `sf.actors_near(actor, radius, kind [, opts])`

**Side:** server · **Capability:** `actor.info` · **Counts as a host call:** yes

Who is near an actor, nearest first.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle (the centre) |
| `radius` | integer | 64 to 2048 world units |
| `kind` | string | `"any"`, `"player"` or `"npc"` |
| `opts` | string or nil | `nil`, `""` or space-separated `key=value` words, each key at most once, at most 96 characters (below) |

| Option | Values | |
|---|---|---|
| `cone=` | 1 to 360 | only bodies within this many degrees of the actor's view, centred on where it faces (360 = all round) |
| `los=` | `0` or `1` | `1`: only bodies with a clear line through the world from the actor's eye |
| `tag=` | 1 to 24 of `a-z 0-9 _` | an NPC tag, or the `class` word (`player`, `wampa`, ...) |
| `mark=` | `ally` or `enemy` | only bodies the actor has marked as its ally or its enemy |
| `dead=` | `0` or `1` | `1`: bodies of the dead too (default: the living only) |

Numbers are written without sign or leading zero. The list leaves out `actor` itself, bodies in
another private instance, and hidden bodies (cloaked, not drawn, or Mind-Tricked from `actor`).

**Returns:** a list of up to 16 rows `{ actor = handle, dist = integer }`, nearest first (equal
distances keep a fixed order), `dist` 0 to `radius` in world units; `{}` when nobody is there or
`actor` is not alive. Or `nil, reason`.

**Refusals:** `"none"` for a stale handle.
**Errors:** *Invalid actor handle*, *Invalid actor radius* (not a whole number 64 to 2048),
*Invalid actor kind*, *Invalid actor options*.

```lua
local near = sf.actors_near(actor, 512, "npc", "tag=animal los=1")
for _, row in ipairs(near or {}) do
    -- row.actor, row.dist
end
```

Note the different words: `sf.actors_near` and `sf.roster` take `"any"`, while the `kind=` option
of `sf.actor_aim` and the `target=` option of `sf.ability_define` take `actor`.

### `sf.actor_dist(a, b)`

**Side:** server · **Capability:** `actor.info` · **Counts as a host call:** yes

The distance between two actors in whole world units (rounded).

| Argument | Type | Rules |
|---|---|---|
| `a`, `b` | string | actor handles |

**Returns:** an integer 0 or more (`0` when `a` and `b` are the same live actor), or `nil, reason`.

**Refusals:** `"none"` when either handle is stale, or `a` cannot perceive `b`: either is not
alive, they are in different private instances, or `b` is hidden from `a`.
**Errors:** *Invalid actor handle*.

### `sf.actor_relation(a, b)`

**Side:** server · **Capability:** `actor.info` · **Counts as a host call:** yes

How `a` has marked `b`: its own ally and enemy marks.

| Argument | Type | Rules |
|---|---|---|
| `a`, `b` | string | actor handles |

**Returns:** `"ally"`, `"enemy"` or `"none"` (not marked), or `nil, reason`.

**Refusals:** `"none"` when either handle is stale or `a` cannot perceive `b` (as `sf.actor_dist`).
**Errors:** *Invalid actor handle*.

### `sf.actor_bearing(a, b)`

**Side:** server · **Capability:** `actor.info` · **Counts as a host call:** yes

Where `b` is from `a`'s point of view, as a horizontal angle.

| Argument | Type | Rules |
|---|---|---|
| `a`, `b` | string | actor handles |

**Returns:** an integer from -180 to 180 degrees: 0 straight ahead of where `a` faces, positive
to its **left**, negative to its right, 180 or -180 behind. Or `nil, reason`.

**Refusals:** `"none"` when either handle is stale or `a` cannot perceive `b` (as `sf.actor_dist`).
**Errors:** *Invalid actor handle*.

## `actor.skills`: skill levels

Capability `actor.skills`, server. No official plugin uses it yet.

### `sf.actor_skills(actor)`

**Side:** server · **Capability:** `actor.skills` · **Counts as a host call:** yes

Every skill the game defines, with the level the player's current character has bought. Make
your own rules from it, such as a tool that needs Tech 2.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |

**Returns:** a table of `[name] = level`, or `nil, reason`. Each level is an integer from 0 (not
bought) up to the skill's top level. The names, as the game writes them:

| Name | Skill | | Name | Skill |
|---|---|---|---|---|
| `attunement` | Force Attunement | | `blasters` | Blasters |
| `conditioning` | Conditioning | | `specialweapons` | Speciality Weapons |
| `handtohand` | Hand to Hand | | `demolitions` | Demolitions |
| `teraskasi` | Teras Kasi | | `diplomacy` | Diplomacy |
| `wrrushi` | Wrrushi | | `artisan` | Artisan |
| `echani` | Echani | | `tech` | Tech |
| `dualsabers` | Dual Sabers | | `firstaid` | First Aid |
| `staff` | Staff | | `academia` | Academia |
| `wallgrab` | Wallgrab | | `scout` | Scout |
| `ledgegrab` | Ledgegrab | | `vehicles` | Vehicles |

Read the one you need with a default, `(t.tech or 0)`, so a later skill or a missing one never
breaks your script. Levels change with purchases and character switches: read it when you need
it rather than keeping it.

**Refusals:** `"none"` for an NPC, a stale handle, or a player who is not logged in to a
character; `"refused"` when the answer was out of shape.
**Errors:** *Invalid actor handle*.

## `actor.roster`: the acting actor and the director's roster

Capability `actor.roster`, server. Used by Average Heighterizer, Tracker and Turn Tracker.

### `sf.acting()`

**Side:** server · **Capability:** `actor.roster` · **Counts as a host call:** yes

The acting actor of the event being handled (see [the acting actor](#actor-handles)).

**Returns:** the acting actor's handle, or `nil` alone when there is none.

**Errors:** none of its own.

```lua
command = function(actor, text)
    local who = sf.acting()          -- the typer: the same player as `actor`
end
```

### `sf.actor_can(actor, what)`

**Side:** server · **Capability:** `actor.roster` · **Counts as a host call:** yes

Whether a player may use one of the director's tools right now: the same permission the game
checks when that player types the command. A read: it needs no acting actor.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `what` | string | one of the words below |

| `what` | The player may use |
|---|---|
| `"scene"` | the scene tools: `/scene`, `/slate`, `/clock` |
| `"npc"` | `/npc` |
| `"fade"` | `/fade` |
| `"centersay"` | `/centersay` |
| `"trigger"` | `/trigger` |
| `"rules"` | **New in 0.9.1.** Retune [game rules](world.md#game-rules). A permission of rank alone, held by leadership admins unless the server's operator moved it; director mode plays no part. On 0.9 this word stops the plugin |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"refused"` when the player may not use that tool now; `"none"` for an NPC or a
stale handle.
**Errors:** *Invalid actor handle*, *Invalid director tool* (any other word).

```lua
local actor = sf.actor_of(peer)
if not actor or not sf.actor_can(actor, "scene") then return end
```

### `sf.roster(kind [, from])`

**Side:** server · **Capability:** `actor.roster` · **Counts as a host call:** yes, one per page
· **Acting-only**

Every player and NPC on the server, for a director. Unlike `sf.actors_near` it crosses rooms and
private instances and includes hidden players, so the acting actor must be allowed the scene
tools (`sf.actor_can(actor, "scene")`).

| Argument | Type | Rules |
|---|---|---|
| `kind` | string | `"any"`, `"player"` or `"npc"` |
| `from` | integer or nil | the place of the first match to return, 1 to 16384; default 1. It must be a Lua integer: `2.0` is an error. |

The order is every connected player by client slot, then every living NPC by its `/npc` id (the
roster gives an id to an NPC that has none yet).

**Returns:** a list of up to 64 rows, then `true` as a second value when more actors matched:

| Field | Type | |
|---|---|---|
| `actor` | string | the handle |
| `kind` | string | `"player"` or `"npc"` |
| `name` | string | as `sf.actor_info`'s `name` |
| `id` | integer | a player's client slot, or an NPC's `/npc` id (1 to 9999) |

Or `nil, reason`. A row the game sends out of shape is left out but still takes its place, so
read the next page with `from + 64`, not `from + #list`. Pages read in one event agree; between
events players and NPCs come and go.

**Refusals:** `"denied"` when there is no acting actor or they may not use the scene tools.
**Errors:** *Invalid roster kind*, *Invalid roster start* (`from` not an integer from 1 to 16384).

```lua
local all, from = {}, 1
repeat
    local page, more = sf.roster("any", from)
    if not page then break end
    for _, row in ipairs(page) do all[#all + 1] = row end
    from = from + 64
until not more
```

## `actor.identity`: accounts, characters and holds

Capability `actor.identity`, server. Players only; it reaches players who never installed the
plugin. Used by My Room.

A **character number** is a positive whole number that names one character for good: the same
number as `character` in `sf.player_info` (`player.identity`). Key anything you save about a
character on it, never on a handle.

### `sf.actor_key(actor)`

**Side:** server · **Capability:** `actor.identity` · **Counts as a host call:** yes

Who a player is right now.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |

**Returns:** a table, or `nil, reason`:

| Field | Type | |
|---|---|---|
| `account` | integer | the player's account number, 1 or more |
| `character` | integer | the character number, 1 or more |
| `name` | string | the character's name (rules of `sf.actor_info`'s `name`; `"Character <n>"` when it has none that fits) |
| `epoch` | integer | 1 to 2147483647. It changes on every connection, login, logout and character switch of that player, and on nothing else. The same character with a new `epoch` logged out in between; a new `name` with the same `epoch` is only a rename. |

**Refusals:** `"none"` unless the player is logged in, playing a character their account owns, and
the account is in good standing (also for an NPC or a stale handle); `"refused"` when the answer
was out of shape.
**Errors:** *Invalid actor handle*.

### `sf.actor_by_character(character)`

**Side:** server · **Capability:** `actor.identity` · **Counts as a host call:** yes

The connected player now playing a character: the one for whom `sf.actor_key` would answer that
character number.

| Argument | Type | Rules |
|---|---|---|
| `character` | integer | 1 to 2147483647 |

**Returns:** the player's handle, or `nil` alone when nobody is playing it.
**Errors:** *Invalid character*.

### `sf.character_name(character)`

**Side:** server · **Capability:** `actor.identity` · **Counts as a host call:** yes

The stored name of any character, online or not.

| Argument | Type | Rules |
|---|---|---|
| `character` | integer | 1 to 2147483647 |

**Returns:** the name (rules of `sf.actor_info`'s `name`; `"Character <n>"` when it has none that
fits), or `nil` alone when there is no such character or the server cannot look it up now, or
`nil, "refused"` when the answer was out of shape.
**Errors:** *Invalid character*.

### `sf.character_hold(character, text)`

**Side:** server · **Capability:** `actor.identity` · **Counts as a host call:** yes

Keeps a character your plugin relies on from being deleted. While held, the game refuses to
delete it and shows the player `text`. Pass `nil` to lift your hold.

| Argument | Type | Rules |
|---|---|---|
| `character` | integer | 1 to 2147483647 |
| `text` | string or nil | 1 to 80 characters of printable ASCII without `^ " \ ; % \|`, no space at either end; `nil` lifts |

One hold per character per plugin; holding again replaces the text. A hold is stored on the
server: it outlives your plugin's run, the map and a restart. Lifting works for a character that
no longer exists, and is `true` when there was no hold. The server operator can lift a plugin's
holds with `sf_plugin unhold <id> [character]`.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (setting a hold on a character that does not exist), `"full"` (your plugin
already holds 100,000 characters), `"unavailable"` (the server's database cannot do it now).
**Errors:** *Invalid character*, *Invalid hold text*.

### `sf.holds([page])`

**Side:** server · **Capability:** `actor.identity` · **Counts as a host call:** yes

The characters your plugin holds, in ascending order, 32 a page. For finding holds your plugin
lost track of.

| Argument | Type | Rules |
|---|---|---|
| `page` | integer or nil | 1 or more; default 1 |

**Returns:** `list, total`: a list of up to 32 character numbers and the total number of holds.
A page past the end is an empty list. Or `nil, reason`, never an empty list in its place.

**Refusals:** `"unavailable"` (the database cannot answer now), `"refused"` (the answer was out of
shape).
**Errors:** *Invalid page*.

```lua
local list, total = sf.holds(1)
if list then
    for _, ch in ipairs(list) do
        if not still_needed(ch) then sf.character_hold(ch, nil) end
    end
end
```

### Events of `actor.identity`

| Event | When |
|---|---|
| `actor_identity(actor, "")` | Something `sf.actor_key` reports changed for that player: a login, a logout, a character switch, a rename, or a change in standing that makes it start or stop answering. Raised after the change, while the player is still connected. When your plugin starts, it gets one for every player already logged in, a few a frame. Never dropped: one waits per player, however often it changes. |
| `actor_gone(actor, "")` | That player disconnected; the handle is now stale. Raised for every player who leaves, after anything else about them still waiting for your plugin. Never dropped. |
| `character_deleted("", "<character>")` | That character was deleted from the game (it had no hold). There is no actor; the character number is text in `detail`. Up to 16 can wait per plugin. |

## `ability.define`: Force powers and skills

Capability `ability.define`, server. Used by Animal Influence and Force Light (two Force powers)
and Instruments (a skill).

Your plugin defines abilities when it loads. **Every** player on the server, with or without your
plugin installed, then sees them in **ESC > Force > MORE POWERS**, buys levels with their
character's XP, picks a power in the Force selection and fires it with the use-Force key. A
player can also bind `sfability use <plugin id> <ability id>` to a key. The game does the buying,
the selecting and the checks; your script decides what happens when an ability is used.

- A **`force`** ability is a Force power: buying and using it need a Force-sensitive character.
  A player may lower the level they use and raise it again, free, up to what they bought.
- A **`skill`** is passive: it is bought, never used, and never lowered. Read its level with
  `sf.ability_level`.
- Only a player logged in to a character of their own can buy: community characters and extras
  cannot.
- Levels belong to the character and are stored on the server by your plugin's id and the
  ability's id. While your plugin is not running they wait unused, and come back when it
  defines the same ids again. A player can refund one only while its plugin is gone; the
  operator can refund with `sf_plugin refund <id> [ability]`. **Never change an ability id
  once players have bought it.**
- A **sustained** ability is one your script turned on with `sf.ability_on`. While any plugin
  ability is on for a player, their Force does not regenerate, and the game takes the drain you
  set each second. It ends the ability itself when the Force runs out, and on death, logout and
  any level change (see `ability_end` below).

### `sf.ability_define(id, kind, name, costs [, opts [, desc]])`

**Side:** server · **Capability:** `ability.define` · **Counts as a host call:** yes
· **Only while loading**

Defines one ability. Call it at the top level of `server.lua`; from any event it stops the plugin.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | 1 to 24 characters of `a-z`, `0-9`, `_`; your plugin's own name for it |
| `kind` | string | `"force"` or `"skill"` |
| `name` | string | shown to players: 1 to 32 characters of printable ASCII without `^ " \`, no space at either end |
| `costs` | string | the XP price of each level, comma-separated, no spaces: `"5,10,20"`. 1 to 5 entries, each a whole number 0 to 100000 written without sign or leading zero. The number of entries is the top level; the first is the price of level 1. |
| `opts` | string or nil | `nil`, `""` or space-separated `key=value` words, each key at most once, at most 256 characters (below) |
| `desc` | string or nil | shown under the name: 0 to 120 characters of printable ASCII without `^ " \` |

| Option | Values | |
|---|---|---|
| `side=` | `neutral` (default), `light`, `dark` | the colour of its entry and icon in the Force menu and selection |
| `use=` | `press` (default for `force`), `toggle`, `passive` (always, for `skill`) | `press`: each press is a use. `toggle`: a press while it is on (see `sf.ability_on`) still raises `ability_use`, past the cooldown, `need=` and `target=` checks, so your script can turn it off; the game does not turn it off itself. `passive`: never used. A `skill` with `use=press` or `use=toggle` is an error. |
| `icon=` | `generic`, `light`, `heal`, `mend`, `mind`, `beast`, `shield`, `sense`, `push`, `pull`, `speed`, `jump`, `saber`, `grip`, `lightning`, `rage`, `drain` | the icon everyone sees; `generic` when left out |
| `art=` | 1 to 24 of `a-z 0-9 _` | a sprite named in your package's [`atlas.txt`](../packages.md#the-atlas-sprites-and-icons), drawn as the icon for players who have your package installed and turned on; everyone else sees `icon=` |
| `sound=` | `cast_soft`, `cast_hard`, `scream`, `chime_once` | played at the caster, heard nearby, on every use the game accepts |
| `need=` | `n` or `n,n,...` | the Force the player's pool must hold to use each level, 0 to 100 each, one value per level at most; with fewer values than levels the last one repeats. A use below it is refused before `ability_use`, except a toggle that is on. Nothing is spent: your script spends with `sf.force_spend`. |
| `target=` | `npc`, `player`, `actor` (either) | the game finds the body the player aims at (as `sf.actor_aim` with `kind=`) before raising `ability_use`, and passes its handle. With nothing there the use is refused: no event, no sound. A press on a toggle that is on raises `ability_use` without a target. |
| `range=` | `n` or `n,n,...` | with `target=`: how far the aim reaches at each level, 64 to 4096 units each, one value per level at most, the last repeating |
| `tag=` | 1 to 24 of `a-z 0-9 _` | with `target=`: only a body with this NPC tag or `class` word |

`target=` and `range=` go together; `tag=` needs `target=`; a `skill` takes none of `sound=`,
`need=` or `target=`. Breaking any of these is an error.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"taken"` (your plugin already defined this id), `"full"` (your plugin already has
8 abilities, or the server has 32 from all plugins), `"unknown"` (an `icon=` or `sound=` not in
the lists above, or an `art=` your package's atlas does not have).
**Errors:** *sf.ability_define is allowed only while loading*, *Invalid ability id*,
*Invalid ability kind*, *Invalid ability name*, *Invalid ability costs*,
*Invalid ability options*, *Invalid ability description*.

```lua
local ok, why = sf.ability_define("glow", "force", "Glow", "5,10,20",
    "side=light use=toggle icon=light sound=chime_once need=5,10,15",
    "A soft light in your hand. Drains Force while lit.")
```

### `sf.ability_motion(id, ms, ease, layer0 [, layer1 [, layer2]])`

**Side:** server · **Capability:** `ability.define` · **Counts as a host call:** yes
· **Only while loading**

The short animation the ability's icon plays in the centre of the Force selection when a player
switches to it. Calling it again for the same id replaces it.

| Argument | Type | Rules |
|---|---|---|
| `id` | string | an ability your plugin defined |
| `ms` | integer | the length, 100 to 800 milliseconds |
| `ease` | string | `"linear"`, `"out"`, `"inout"`, `"out3"` or `"step"` |
| `layer0` | string | the icon itself |
| `layer1`, `layer2` | string or nil | extra copies of the icon drawn with it, such as an echo |

A layer is 2 to 8 keys joined by `;`, at most 512 characters, no spaces. A key is seven numbers
joined by `,`: `t,x,y,sx,sy,rot,a`.

| Number | Means | Range | Written as |
|---|---|---|---|
| `t` | time through the motion | 0 to 1 | an optional `-`, up to 4 digits, then optionally `.` and 1 or 2 digits, at least one digit in all: `0`, `.5`, `1`, `0.25` |
| `x`, `y` | offset, in icon sizes | -6 to 6 | as `t` |
| `sx`, `sy` | scale | 0 to 3 | as `t` |
| `rot` | turn, in degrees | -720 to 720 | an optional `-` and 1 to 4 digits, no decimals |
| `a` | opacity | 0 to 1 | as `t` |

The first key's `t` is 0, the last key's is 1, and each `t` is larger than the one before.
`layer0` must end at rest: its last key is exactly `1,0,0,1,1,0,1`. `layer1` and `layer2` must end
invisible: `a` is 0 in their last key.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (your plugin did not define `id`), `"invalid"` (a number is outside its range
or a rule about the keys above is broken).
**Errors:** *sf.ability_motion is allowed only while loading*, *Invalid ability id*,
*Invalid ability motion time*, *Invalid ability motion ease*, *Invalid ability motion layer*
(text that does not follow the format, a missing `layer0`, or `nil` before a later layer).

```lua
sf.ability_motion("glow", 520, "out",
    "0,0,0,.8,.8,0,.1;.6,0,0,1.07,1.07,0,1;1,0,0,1,1,0,1",
    "0,0,0,1,1,0,0;.4,0,0,1.06,1.06,0,.55;1,0,0,1.9,1.9,0,0")
```

### `sf.ability_level(actor, id)`

**Side:** server · **Capability:** `ability.define` · **Counts as a host call:** yes

The level of one of your abilities that a player's current character uses.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `id` | string | 1 to 24 characters of `a-z 0-9 _` |

**Returns:** an integer 0 (not owned) to 5, or `nil, reason`.

**Refusals:** `"none"` when your plugin did not define `id`, or the actor is an NPC, a stale
handle, or a player not logged in to a character.
**Errors:** *Invalid actor handle*, *Invalid ability id*.

### `sf.ability_on(actor, id, drain)`

**Side:** server · **Capability:** `ability.define` · **Counts as a host call:** yes

Marks one of your abilities as sustained (on) for a player, usually in answer to `ability_use`.
While it is on, the player's Force does not regenerate and the game takes `drain` points a second
from it. Calling it again while it is on changes the drain.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `id` | string | 1 to 24 characters of `a-z 0-9 _` |
| `drain` | integer | Force points a second, 0 to 50 |

The game ends it with `ability_end`: `"force"` when the pool cannot pay the drain (or, for a
`force` ability, the player is silenced from using the Force or their spirit leaves their body),
`"death"`, `"logout"`, `"level"` on any level change. Turn it off yourself with `sf.ability_off`.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (your plugin did not define `id`; an NPC or stale handle; a player not
logged in to a character, or not alive), `"denied"` (the character does not own a level of it,
or, for a `force` ability, the player is silenced from using the Force or their spirit is out of
their body).
**Errors:** *Invalid actor handle*, *Invalid ability id*, *Invalid ability drain*.

### `sf.ability_off(actor, id [, notify])`

**Side:** server · **Capability:** `ability.define` · **Counts as a host call:** yes

Turns one of your sustained abilities off for a player.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `id` | string | 1 to 24 characters of `a-z 0-9 _` |
| `notify` | boolean or nil | `true`: if it was on, `ability_end(actor, "<id> off")` follows. Default: no event. |

**Returns:** `true` (also when it was not on), or `false, reason`.

**Refusals:** `"none"` (your plugin did not define `id`; an NPC or stale handle).
**Errors:** *Invalid actor handle*, *Invalid ability id*, *Invalid ability notify flag* (anything
but a boolean or `nil`).

### `sf.ability_state(actor, id)`

**Side:** server · **Capability:** `ability.define` · **Counts as a host call:** yes

The state of one of your abilities for a player, in one call.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `id` | string | 1 to 24 characters of `a-z 0-9 _` |

**Returns:** three values, `level, active, cooldown_ms`: the level in use (0 to 5), whether it is
on (boolean), and the milliseconds of cooldown left (0 to 600000). Or `nil, reason`.

**Refusals:** `"none"` (your plugin did not define `id`; an NPC or stale handle; a player not
logged in to a character).
**Errors:** *Invalid actor handle*, *Invalid ability id*.

```lua
local level, active = sf.ability_state(actor, "glow")
if active then turn_off(actor) else turn_on(actor, level) end
```

### `sf.ability_cooldown(actor, id, ms)`

**Side:** server · **Capability:** `ability.define` · **Counts as a host call:** yes

Starts a cooldown: the game refuses uses of the ability for `ms` milliseconds from now (the
player's Force selection shows it). `0` clears it. The cooldown belongs to the character for the
rest of the map: it survives choosing the character again, a logout and a reconnect.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `id` | string | 1 to 24 characters of `a-z 0-9 _` |
| `ms` | integer | 0 to 600000 |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (your plugin did not define `id`; an NPC or stale handle).
**Errors:** *Invalid actor handle*, *Invalid ability id*, *Invalid ability cooldown*.

### `sf.force_spend(actor, n)`

**Side:** server · **Capability:** `ability.define` · **Counts as a host call:** yes

Takes `n` points of Force from a player, only if their pool has that many.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `n` | integer | 1 to 100 |

**Returns:** `true` when the pool had `n` (they are taken), or `false, reason` (nothing taken).

**Refusals:** `"refused"` (the pool holds fewer than `n`, or the player is not alive), `"none"`
(an NPC or stale handle).
**Errors:** *Invalid actor handle*, *Invalid Force amount*.

`need=` only checks the pool at the press, and `ability_use` arrives a little later: check the
pool again (`sf.actor_info(actor).force`) or simply rely on `sf.force_spend`'s answer before you
do the thing that costs Force.

### Events of `ability.define`

All three go only to the plugin that defined the ability. `actor` is the player's handle.

| Event | When |
|---|---|
| `ability_use(actor, "<id> <level>")` or `ability_use(actor, "<id> <level> <target>")` | The player used one of your `press` or `toggle` abilities and the game accepted it. `level` is the level in use, 1 to 5. `<target>` is the aimed body's handle, only for a `target=` ability and never when a toggle that is on is pressed off. |
| `ability_end(actor, "<id> <reason>")` | A sustained ability ended. `reason`: `force` (the pool could not pay the drain, or, for a `force` ability, the player was silenced from using the Force or their spirit left their body), `death`, `logout` (logged out or disconnected), `level` (any level change, a character switch included), `off` (your own `sf.ability_off(actor, id, true)` of one that was on). A plain `sf.ability_off` raises nothing. |
| `ability_level(actor, "<id> <level>")` | The level in use changed: `level` 0 to 5, after a purchase, a lowering or raising in the Force menu, an operator refund, a login, a logout (0) or a character switch. Also once for each player already logged in when your plugin defines the ability (owned levels of 1 or more only), a few a frame. A change first ends a sustained ability with `ability_end` `level`: start it again at the new level when the player next uses it. |

Before raising `ability_use`, the game has checked that the player has a character that owns a
level, is alive, is not driving an NPC, is Force-sensitive (for a `force` ability), and for a use
that starts something (anything but a toggle being pressed off): the cooldown has run out, they
are not downed, they may use the Force now, `need=` is met, and `target=` found a body. A player
raises at most 4 `ability_use` events a second across all abilities.

```lua
ability_use = function(actor, detail)
    local f = sf.split(detail, " ")
    local id, level, target = f[1], tonumber(f[2]), f[3]
    if id ~= "glow" or not level then return end
    local _, active = sf.ability_state(actor, "glow")
    if active then sf.ability_off(actor, "glow") else sf.ability_on(actor, "glow", level) end
end,
```

With `ability.define` your plugin may also use `sf.tell(actor, text)` to explain itself to a
player in the console; it is documented with
[the chips and console lines](ui.md#sftellactor-text).

## `fx.attach`: effects on bodies

Capability `fx.attach`, server. Used by Animal Influence and Force Light and Instruments.

An **effect** is a glow, light, aura, particle effect or hum that follows a player or NPC until
it ends. Everyone who can see that body sees it (or, with `to=`, one player). A **burst** is a
one-off flash and sound.

**A spec** is a string of space-separated `key=value` words, each key at most once, at most 256
characters. Numbers are written without sign or leading zero (only `speed=` may start with `-`,
and `-0` is not allowed). Names are 1 to 24 characters of `a-z 0-9 _`; for `sprite=`, `aura=`,
`efx=` and `sound=` the name `none` turns that part off. An unknown key, a repeated key or a bad
value stops the plugin with *Invalid effect spec*.

| Key | Values | |
|---|---|---|
| `at=` | `chest` (default), `hand_r`, `hand_l`, `head`, `feet` | where on the body it sits (with a motion: the centre the orbs move about) |
| `sprite=` | `orb`, `mote`, `spark`, `ring` | a glowing sprite |
| `size=` | 1 to 64 (default 8) | the sprite's size |
| `light=` | 0 to 600 (default 0) | the radius of the light it casts; 0 casts none |
| `color=` | `rrggbb`, hex, either case (default `ffffff`) | tints the sprite, aura and light |
| `aura=` | `calm`, `heal`, `sense`, `energy` | a coloured glow around the whole body |
| `efx=` | `hand_haze`, `calm_motes`, `heal_rise`, `sparkle`, `notes` | a particle effect |
| `sound=` | `hum_soft`, `hum_deep`, `chime` | a looping sound heard near the body |
| `pulse=` | 0 to 100 (default 0) | how strongly it pulses; 0 is steady |
| `secs=` | 0 to 3600 (default 0) | it ends by itself after this many seconds; 0 lasts until cleared |
| `art=` | a sprite name | a sprite named in your package's `atlas.txt`, drawn instead of the sprite for players who have your package installed and turned on; everyone else sees `sprite=` (an orb when none is named) |
| `to=` | an actor handle | `sf.fx_attach` only: a private effect only that player sees and hears |
| `orbit=` | 8 to 256 units | the sprite becomes orbs circling the body in a ring of this radius |
| `roam=` | 64 to 1200 units | the sprite becomes orbs that fly off to the open space around the body, within this distance, and follow it |
| `count=` | 1 to 6 (default 1) | how many orbs, with `orbit=` or `roam=` |
| `speed=` | orbit: -720 to 720 degrees a second (default 90; negative is clockwise seen from above); roam: 16 to 400 units a second (default 120) | with `orbit=` or `roam=` |
| `tilt=` | 0 to 75 degrees (default 0) | with `orbit=`: leans the ring, so each orb rises and falls once a lap |
| `wander=` | 0 to 100 percent (default 0) | with `orbit=`: loosens the ring, so each orb's speed, place, radius, lean and height drift on their own |

**Moving orbs.** Give at most one of `orbit=` and `roam=`. With one, `sprite=`, `art=`, `size=`,
`color=`, `pulse=` and `light=` apply to each orb (`light=` is each orb's own light), and `aura=`,
`efx=` and `sound=` are not allowed. `count=` and `speed=` need `orbit=` or `roam=`, `tilt=` and
`wander=` need `orbit=`. However many orbs it has, a moving effect is one effect for every limit.

**An effect must show something:** at least one of `sprite=`, `art=`, `light=` above 0, `aura=`,
`efx=` or `sound=`. A spec with none of them is refused `"none"`.

**Limits.** 64 effects live on the server, 32 per plugin, 4 per plugin on one body; past any of
them, `"full"`. Each event may make **8** `sf.fx_attach` and `sf.fx_update` calls together; the
9th stops the plugin with *Effect budget exceeded*. `sf.fx_burst` has its own budget below.

**How an effect ends:** its `secs=` run out, `sf.fx_clear`, the body's player disconnects or the
NPC is removed, the `to=` player leaves, your plugin stops, or the map changes. Death does not end
it. While the body is hidden (cloaked, not drawn, spectating) nobody sees it, and it shows again
when the body does.

### `sf.fx_attach(actor, spec)`

**Side:** server · **Capability:** `fx.attach` · **Counts as a host call:** yes, and 1 of the 8
effect calls of the event

Hangs an effect on a player or NPC.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `spec` | string | a spec, above |

**Returns:** the effect's handle, a whole number 1 or more, or `false, reason`.

**Refusals:** `"none"` (a stale handle; a `to=` that is not a connected player in the same place
as the body; a spec that shows nothing), `"unknown"` (a sprite, aura, efx or sound name not in
the lists, or an `art=` your package's atlas does not have), `"full"` (a limit above, or the
server has no room for more), `"unavailable"` (the server is running too many plugins to give
yours effects).
**Errors:** *Invalid actor handle*, *Invalid effect spec* (also for the motion rules above),
*Effect budget exceeded*.

```lua
local h, why = sf.fx_attach(actor, "at=hand_r sprite=orb size=6 light=380 color=dce9ff efx=hand_haze")
local ring = sf.fx_attach(actor, "orbit=40 count=3 speed=100 tilt=40 sprite=orb size=3 light=200")
```

### `sf.fx_update(handle, spec)`

**Side:** server · **Capability:** `fx.attach` · **Counts as a host call:** yes, and 1 of the 8
effect calls of the event

Changes a live effect: only the keys you name change.

| Argument | Type | Rules |
|---|---|---|
| `handle` | integer | 1 to 2147483647, from `sf.fx_attach` |
| `spec` | string | a spec, above, without `to=` |

A new `secs=` value restarts the timer from now; the same value as before leaves it running, so
to renew an effect for another `n` seconds, alternate between two values. The motion is fixed by
`sf.fx_attach`: an update may change the radius (naming the same `orbit=` or `roam=`), `count=`,
`speed=`, and an orbit's `tilt=` and `wander=`, and may name these without naming the motion
again. Naming the other motion, adding a
motion to a still effect, `count=`, `speed=`, `tilt=` or `wander=` on an effect that cannot take
it, a speed outside the live motion's range, or `aura=`, `efx=` or `sound=` on a moving effect
stops the plugin with *Invalid effect spec*, and nothing changes.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (the effect has ended, is another plugin's, or would show nothing after the
change), `"unknown"` (a name not in the lists, or an `art=` your atlas does not have),
`"unavailable"`.
**Errors:** *Invalid effect handle*, *Invalid effect spec* (also for `to=`), *Effect budget exceeded*.

### `sf.fx_clear(handle)`

**Side:** server · **Capability:** `fx.attach` · **Counts as a host call:** yes (not an effect call)

Ends one of your effects.

| Argument | Type | Rules |
|---|---|---|
| `handle` | integer | 1 to 2147483647 |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (it has already ended, or is another plugin's), `"unavailable"`.
**Errors:** *Invalid effect handle*.

### `sf.fx_burst(actor, spec)`

**Side:** server · **Capability:** `fx.attach` · **Counts as a host call:** yes · **Own budget:**
4 per event, 8 a second per plugin (not part of the 8 effect calls)

A one-off flash and sound on a body. It holds no effect slot.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `spec` | string | space-separated `key=value` words, each key at most once, at most 256 characters (below) |

| Key | Values | |
|---|---|---|
| `at=` | `chest` (default), `hand_r`, `hand_l`, `head`, `feet` | where |
| `efx=` | `shock`, `ring_out`, `flash`, `sparkle_burst` | the flash |
| `sound=` | `cast_soft`, `cast_hard`, `scream`, `chime_once` | the sound |
| `color=` | `rrggbb` hex (default `ffffff`) | its colour |
| `size=` | 1 to 64 (default 8) | its size |
| `to=` | an actor handle | only that player sees and hears it |

At least one of `efx=` and `sound=` is required. On a body drawn for nobody (cloaked, not drawn)
nothing is sent and the answer is `true`, unless `to=` names that hidden player.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (a stale handle, or a `to=` that is not a connected player in the same
place), `"unknown"` (a name not in the lists; `none` is not one of them here), `"rate"` (more
than 8 bursts in the last second from your plugin), `"full"` (the server has no room now).
**Errors:** *Invalid actor handle*, *Invalid burst spec*, *Burst budget exceeded* (a 5th burst in
one event).

```lua
sf.fx_burst(npc, "efx=ring_out color=a8e6b0 size=16")
```

## `actor.attach`: a model on a body

Capability `actor.attach`, server. **New in 0.9.1**; no official plugin uses it yet.

Puts one model on a player's or NPC's body, where every player sees it, with or without the
plugin: a carried crate, a lantern in a hand. Each plugin has one attachment per actor; attaching
again replaces it.

It is the plugin's own attachment, not part of the character: it is not in the player's saved
gear, cannot be edited or removed with the game's attach commands, and is not written when a
director saves the scene. It goes when the plugin detaches it, when the plugin stops, and when
the actor leaves.

To show a body *carrying* something, pair it with a pose: `sf.actor_cast(actor, "emote:hold2",
600000)` ([`anim.cast`](#animcast-casting-poses)) holds an emote for up to ten minutes. A pose
ends on a jump, a knockdown, another emote or death, so treat the pose as dressing and the
attachment as the truth.

### `sf.actor_attach(actor, model, placement)`

**Side:** server · **Capability:** `actor.attach` · **Counts as a host call:** yes

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle: a player or an NPC |
| `model` | string | 1 to 63 characters of `A-Z a-z 0-9 _ - / .`, with no `..`. Either a full path such as `models/map_objects/factory/f_crate1.md3`, or the short form a character's gear uses: the path under `models/map_objects/` without the extension, such as `StoryForce/glowrod` |
| `placement` | string | 1 to 95 characters: `<bone>,<x>,<y>,<z>,<pitch>,<yaw>,<roll>`, optionally followed by `,<scale>`, in the form [Props on a character](world.md#props-on-a-character) describes. Bone names such as `rhand`, `lhand`, `chest` and `head` work |

The model must be one **every** player's game has: the base game's, StoryForce's own, or one in a
pack the server makes clients load. Art inside your plugin's package is not there for players
without the plugin.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` for a stale handle; `"invalid"` when the game does not take that model or
placement; `"full"` when that body already carries 12 attachments or the server holds 128;
`"unavailable"` on a game without it.

**Errors:** *Capability not declared*, *Invalid actor handle*, *Invalid attachment model*,
*Invalid attachment placement*.

```lua
sf.actor_attach(actor, "StoryForce/glowrod", "rhand,0,0,0,0,0,0")
```

### `sf.actor_detach(actor)`

**Side:** server · **Capability:** `actor.attach` · **Counts as a host call:** yes

Takes this plugin's attachment off that body.

**Returns:** `true` when one was removed; `false` (alone, with no reason) when there was none or
the handle is stale.

**Errors:** *Capability not declared*, *Invalid actor handle*.

## `anim.cast`: casting poses

Capability `anim.cast`, server. Players only; it reaches players who never installed the
plugin. Used by Animal Influence and Force Light.

### `sf.actor_cast(actor, name, ms)`

**Side:** server · **Capability:** `anim.cast` · **Counts as a host call:** yes

Holds a player in a Force-casting pose, or clears it with `sf.actor_cast(actor)`.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `name` | string or nil | a pose below, or `"emote:<emote>"`; `nil` or left out clears your pose |
| `ms` | integer | 100 to 600000 milliseconds (not needed to clear) |

| Pose | |
|---|---|
| `push` | the Force push hand |
| `pull` | the Force pull hand |
| `hold` | a grip hold |
| `heal` | the quick heal gesture |
| `raise` | the right forearm raised, open palm forward |
| `trance` | kneeling meditation; the player cannot move or jump while it lasts |
| `reach` | Mind Trick's open hand held out; played once, so a longer `ms` is cut to the gesture |
| `emote:<emote>` | one of the game's standing emotes, below. One that plays once is cut to its own length. |

A pose holds the whole body while standing and the upper body while walking, and the player
cannot fire. It ends when `ms` runs out, when you clear it, when anything else takes the body (a
knockdown, a Force power, an emote, death), or when your plugin stops. `sf.actor_info(actor).casting`
shows the pose that holds the body now.

The emotes `emote:` accepts, the ones that hold a standing body (an emote that loops, sits or lies
down is refused `"denied"`, any other name `"unknown"`): accuse, aggressive, ah, aim, allclear,
armhurt, attention, backpain, balance, balanceedge, bartend, bashed, beg, beg2, behindback,
biglift, bigshrug, bow, bowfire, bowidle, button, carried, carrying, cheer, choke, chrono, code,
comehere, comlink, console, consolecom, consolethink, cover, coverwall, coverwall2, cower,
cowerfloor, cpr, crossarms, crouchconsole, cuffs, dance1, dance2, dance3, dance4, datapad,
datapaduse, dead, dead2, dead3, dead4, deathsticks, defiant, detained, examine, excited,
exercise, forcechannel, forceexert, forceexplode, forcefeel, forcegoku, forceheave, forcehold,
forcelift, forcepossessed, forcepull, forcepush, forceraise, forcetelepathy, forcetwohands,
forcewave, gaming, gardening, gunclear, guncrouch, gunrest, gunwave, handfolded, handin,
handonhead, handonhip, handup, handupbig, headhands, headroll, headshot, hello, hips, hold,
hold2, hurt, hurtcrouch, injured, kneel, kneel2, kneelpoint, knockdown, knockdown2, laugh,
leanback, leanforward, leanleft, leanright, leghurt, legup, lookaround, me, meditate,
musiclisten, nod, opencrate, perch, perch2, pet, petcrouch, piano, pickfruit, place, pray,
punchbag, push, pushups, putdown, reachdown, rummage, saberfloor, saberwall, sabpose1 to
sabpose12, salute, sass, scared, shot, shrug, shy, sitback, sitfloor, slamitem, slideitem,
sneakhere, sniper, sonic, sorry, squat, startle, strong, surrender, talkbig, talkbig2, think,
throw, torch, torchdown, torchup, tosscatch, violin, whatisthis, whisper, wind, wookiee.

**Returns:** `true`, or `false, reason`. Clearing is `true` also when there was no pose; clearing
while another plugin's pose holds the body is `"denied"`.

**Refusals:** `"none"` (an NPC or a stale handle), `"denied"` (the body is busy: dead, downed,
riding, on a mounted gun, in an emote or another pose; another plugin's pose holds it; or the
emote cannot be held standing or the player's model lacks it), `"unknown"` (no such emote).
**Errors:** *Invalid actor handle*, *Invalid cast* (a name not in the list, or `emote:` without
1 to 24 characters of `a-z 0-9 _` after it), *Invalid cast time*.

```lua
sf.actor_cast(actor, "reach", 700)
sf.actor_cast(actor, "emote:hold2", 600000)
sf.actor_cast(actor)                 -- stand up
```

## `combat.events`: watching combat

Capability `combat.events`, server. Observation only: your plugin cannot stop or change a hit.
No official plugin uses it yet.

### `sf.combat_watch(actor, on [, what])`

**Side:** server · **Capability:** `combat.events` · **Counts as a host call:** yes

Starts or stops watching a player or NPC.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `on` | boolean | `true` to watch, `false` to stop |
| `what` | string or nil | `"hurt"` (default): `hurt` and `slain` events when the actor takes damage or dies. `"dealt"`: `dealt` and `attack` events when the actor deals damage or attacks. |

One actor watched for both kinds counts once. Stopping removes only the kind named. A watch ends
by itself when the player disconnects or the NPC is removed, when your plugin stops, and at a map
change; death does not end it.

**Returns:** `true` (also when stopping a watch that did not exist), or `false, reason`.

**Refusals:** `"none"` (a stale handle), `"full"` (your plugin already watches 32 actors),
`"unavailable"` (the server is running too many plugins to give yours watches).
**Errors:** *Invalid actor handle*, *Invalid watch flag* (`on` not a boolean), *Invalid watch kind*.

### Events of `combat.events`

Only for actors your plugin watches. In each, `actor` is the watched actor's handle.

| Event | When | Detail |
|---|---|---|
| `hurt(actor, detail)` | watched `"hurt"`: it took damage | `"<amount> <cause> <attacker>"` |
| `slain(actor, detail)` | watched `"hurt"`: it died | `"<cause> <attacker>"` |
| `dealt(actor, detail)` | watched `"dealt"`: it damaged another player or NPC | `"<amount> <kind> <target>"` |
| `attack(actor, detail)` | watched `"dealt"`: it fired a weapon or started a saber swing | `"<weapon>"` |

- `amount`: the damage, 1 to 999999.
- `cause`: `player`, `npc`, `world` (no being did it) or `self`.
- `attacker`: the attacker's handle, or `-` when there is none (`world`, `self`).
- `kind`: the target's kind, `player` or `npc`; `target`: its handle.
- `weapon`: `none`, `stun_baton`, `melee`, `saber`, `pistol`, `blaster`, `disruptor`,
  `bowcaster`, `repeater`, `demp2`, `flechette`, `rocket`, `thermal`, `trip_mine`, `det_pack`,
  `concussion`, `bryar`, `emplaced`, `turret` or `other`.

`dealt` and `attack` come at most once each per watched actor in any quarter second (250 ms); the
rest in that time are dropped.

```lua
connect = function(peer)
    local actor = sf.actor_of(peer)
    if actor then sf.combat_watch(actor, true) end
end,
hurt = function(actor, detail)
    local f = sf.split(detail, " ")
    local amount, cause, attacker = tonumber(f[1]), f[2], f[3]
end,
```

To hear the deaths of your own players without a watch, `game.events` gives a
[`death`](../events.md#deathpeer-detail) event that names them by peer.

## `combat.act`: heal, hurt, knock down, push

Capability `combat.act`, server. It reaches players who never installed the plugin. No official
plugin uses it yet.

**Rates.** All `combat.act` calls made while handling one event count as one **unit** (while
loading, each call is a unit of its own), and at most 16 of them may be made in one event; the 17th answers `false, "rate"` without trying. A unit
is spent by the event's first call that succeeds. Units are limited per **source**: the actor the
event is about (its first argument, when that is an actor handle, a watched NPC included), else
the acting player (as for a `message`), else your plugin itself (`tick`, timers, loading): 4
units a second for each source, 64 a second for your plugin in all, and at most 32 sources in one
second (those 32 are shared with `npc.mood`'s calming). Past any of these, `"rate"`.

**Private duels** are kept as the game keeps them: nothing reaches a player in a duel from outside
it, and a duelling player reaches nothing but their partner.

### `sf.actor_heal(actor, n)`

**Side:** server · **Capability:** `combat.act` · **Counts as a host call:** yes, and 1 of the 16
`combat.act` calls of the event

Restores up to `n` health, never above the actor's maximum.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `n` | integer | 1 to 500 |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (a stale handle), `"refused"` (not alive, a downed player, in a duel, or
already at full health), `"rate"`.
**Errors:** *Invalid actor handle*, *Invalid heal amount*.

### `sf.actor_hurt(actor, n [, attacker])`

**Side:** server · **Capability:** `combat.act` · **Counts as a host call:** yes, and 1 of the 16
`combat.act` calls of the event

Deals `n` damage through the game's own damage rules: armour and shields take their share, and a
hit may down a player rather than kill them.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `n` | integer | 1 to 500 |
| `attacker` | string or nil | an actor handle credited with the hit (and the kill); `nil` for none |

**Returns:** `true` when the hit landed, or `false, reason`.

**Refusals:** `"none"` (a stale handle, or a stale `attacker`), `"refused"` (the hit did not land:
not alive, the attacker is in another private instance or not in the world, the duel rule, or
the game's own protection took it all), `"rate"`.
**Errors:** *Invalid actor handle*, *Invalid hurt amount*.

### `sf.actor_knockdown(actor, ms)`

**Side:** server · **Capability:** `combat.act` · **Counts as a host call:** yes, and 1 of the 16
`combat.act` calls of the event

Knocks a player or NPC to the ground for `ms` milliseconds.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle |
| `ms` | integer | 500 to 10000 |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (a stale handle), `"refused"` (not alive, a downed player, in a duel, cannot
be knocked down now, a vehicle, or a body that has no knockdown animation, such as a rancor or a
droid), `"rate"`.
**Errors:** *Invalid actor handle*, *Invalid knockdown time*.

### `sf.actor_push(actor, from, strength)`

**Side:** server · **Capability:** `combat.act` · **Counts as a host call:** yes, and 1 of the 16
`combat.act` calls of the event

Throws an actor away from another, along the ground with a little lift. A strength of `n`
launches it at about `n` units a second; if the two stand in the same spot, the push goes the way
`from` faces.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | an actor handle (the one pushed) |
| `from` | string | an actor handle (pushed away from) |
| `strength` | integer | 1 to 1000 |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (either handle is stale), `"refused"` (`from` is `actor`, they are in
different private instances, `actor` is not alive, cannot be knocked back, is riding or is a
vehicle, or the duel rule), `"rate"`.
**Errors:** *Invalid actor handle*, *Invalid push strength*.

## `progress.award`: XP awards

Capability `progress.award`, server. No official plugin uses it yet.

A plugin can pay XP only on a **sponsor's** authority: a player whom the server allows to set up
XP payouts (the same permission the game requires of a director who sets up an XP trigger box).
The sponsor backs the plugin from inside their own `message` to it, and the game tells them once
in the console what they now back. A plugin has at most one sponsor. The sponsorship ends when
your plugin stops or reloads, on `sf.award_sponsor_end()`, when the sponsor disconnects, and at
the next award if they are no longer logged in to the same account or no longer have that
permission.

Once someone sponsors, **any** event of your script can spend their authority. Your script must
decide who may cause an award, for example only the sponsor, or a player for whom
`sf.award_can` is true.

`progress.award` also has `sf.item_give` and `sf.items`, documented with
[the inventory calls](items-animation.md#built-in-items-progressaward).

### `sf.award_can(peer)`

**Side:** server · **Capability:** `progress.award` · **Counts as a host call:** yes

Whether this player could sponsor right now.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | a peer handle |

**Returns:** `true` or `false`, nothing else. It is `false` outside that player's own `message`
event, and for a player who is not logged in or lacks the permission.
**Errors:** a malformed peer (*Expected bounded plain text*, *Invalid connection handle*).

### `sf.award_sponsor(peer)`

**Side:** server · **Capability:** `progress.award` · **Counts as a host call:** yes
· **Only in that player's own `message`**

Makes this player your plugin's sponsor, replacing any other. Naming the current sponsor again is
`true` and does nothing.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | a peer handle |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` (not inside this player's own `message`, or they may not sponsor),
`"rate"` (the sponsor changed less than 5 seconds ago), `"refused"` (the peer is not a live
session of your plugin).
**Errors:** a malformed peer (*Expected bounded plain text*, *Invalid connection handle*).

```lua
message = function(peer, payload)
    if payload == "sponsor" and sf.award_can(peer) then
        local ok, why = sf.award_sponsor(peer)
    end
end,
```

### `sf.award_sponsor_end()`

**Side:** server · **Capability:** `progress.award` · **Counts as a host call:** yes

Ends the sponsorship. Any event.

**Returns:** `true`, also when there was no sponsor.

### `sf.xp_award(target, amount, reason)`

**Side:** server · **Capability:** `progress.award` · **Counts as a host call:** yes

Pays XP to a player's current character on the sponsor's authority. Any event. Every rule of the
game's own payouts applies, including the server's limit on one grant and its rank rules; the XP
history records the reason as `plugin <your id>: <reason>`.

| Argument | Type | Rules |
|---|---|---|
| `target` | string | the peer of a player with a session with your plugin |
| `amount` | integer | 1 to 10000 |
| `reason` | string | 1 to 60 characters of printable ASCII without `^ " \ ; %`, no space at either end |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` (no sponsor, the sponsor is no longer present or allowed, or the target is
not a live session of your plugin), `"rate"` (an award from your plugin to this target less than
10 seconds ago, or 12 awards from your plugin already in the last minute), `"denied"` (the game's
payout rules refuse it, for example the target cannot receive it or the amount is over the
server's limit).
**Errors:** a malformed peer (*Expected bounded plain text*, *Invalid connection handle*), *Invalid XP amount*,
*Invalid XP reason*.

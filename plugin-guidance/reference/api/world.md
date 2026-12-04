# The world: story variables, triggers, areas, instances, show tools, boards, props and points

The calls on this page let a plugin act on the shared world: the scene's story variables and
trigger boxes, a director's show tools, private copies of an area, tactical boards, small props on
a character, and points on the map. Everything here is for **StoryForce 0.9**.

**Contents**

- [How to read this page](#how-to-read-this-page)
- [Story variables and trigger boxes](#story-variables-and-trigger-boxes) (`story.vars`)
- [Trigger cues](#trigger-cues) (`trigger.cues`)
- [The director's show](#the-directors-show) (`director.show`)
- [Areas](#areas) (`world.areas`)
- [Instances](#instances) (`world.instance`)
- [Boards](#boards) (`ui.board`, and the board text calls)
- [Board text formats](#board-text-formats)
- [Props on a character](#props-on-a-character) (`prop.adjust`, `prop.show`)
- [Points on the map](#points-on-the-map) (`world.points`, `world.attachments`, `world.observation`)
- [The placement editor](#the-placement-editor) (`ui.scene`)
- [Every event on this page](#every-event-on-this-page)

## How to read this page

- **Errors stop the plugin.** A wrong argument (wrong type, out of range, malformed text), a call
  without its capability (*Capability not declared*), or going past a budget raises an error, and
  that half of the plugin stops, as the [guide](../../README.md) describes.
- **Refusals do not.** When the game says no, the call returns `false` or `nil` and a reason word
  you can show or act on. A refusal has no side effect. The words are: `"rate"` (too soon),
  `"denied"` (this player may not, or not in this event), `"none"` (no such thing), `"full"` (a
  limit is reached), `"unavailable"` (the service is not there or not ready), `"taken"`,
  `"unknown"`, `"busy"`, `"blocked"`, `"old"`, `"recovering"`, and `"refused"` for anything else.
- **Host calls.** Every function on this page counts as one call to the game against the event's
  allowance: 32 per event on the client, 64 on the server. Some have a second budget of their own,
  given in their entry.
- **Peers and actors.** A *peer* (such as `c0_1`) is a connection handle: a player who runs your
  plugin. An *actor* (such as `a3_k9x2`) is a handle for any player or NPC, whether or not they
  installed anything; get one with `sf.actor_of(peer)` and the other calls on the
  [actors page](actors-abilities.md). A malformed peer raises *Expected bounded plain text* or
  *Invalid connection handle*; a malformed actor raises *Invalid actor handle*.
- **The sender's own message.** Some server calls act in a player's name. They work only for the
  peer whose `message` event is being handled right now. In any other event, or for any other
  peer, they refuse with `"denied"` (or return `nil`). Each entry says when this applies.
- **The acting player.** The `director.show` calls need an *acting player*: the sender of the
  `message` being handled, the player who typed a server `command`, or the player whose `answer`
  is being handled. `tick`, `cue`, `trigger`, `connect` and every other event have none, and the
  calls answer `"denied"` there. The game then checks that player's own permission for the
  matching slash command, so a plugin can never do more than the director driving it could type.
- **Director text** means printable ASCII (32 to 126) without `^`, `"`, `\`, `;`, `%` or `|`, and
  with no space at either end.

## Story variables and trigger boxes

Capability `story.vars`, **server**. No official plugin uses it yet.

A scene can define up to **32 story variables**. Each has a name, a scope (`"scene"`: one shared
value; `"personal"`: one value per player) and a fixed list of up to **8 values** it may hold. A
server has up to **32 trigger boxes**, numbered 1 to 32. Writing a variable and firing a box share
one rate: **2 a second per plugin**.

Names and values follow the story rule: 1 to 24 of `A-Z`, `a-z`, `0-9`, `_` and `-`. The game
matches names and values without regard to case.

### `sf.story_read(peer, scope, name)`

**Side:** server · **Capability:** `story.vars` · **Counts as a host call:** yes

Reads a story variable's current value. Any player's peer may be named, in any event.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer of this plugin. |
| `scope` | string | `"scene"` or `"personal"`. A personal read gives that player's own value, or the variable's default when they have none. |
| `name` | string | The story rule: 1 to 24 of `A-Za-z0-9_-`. |

**Returns:** the value as a string (one of the variable's values: 1 to 24 characters by the story
rule, spelled as the scene defines it), or `nil, reason`.

**Refusals:** `"none"` when the scene has no variable of that name in that scope; `"refused"` when
the peer has no live session or the value could not be read; `"unavailable"` when the service is
missing.
**Errors:** a bad peer; *Invalid story scope*; *Invalid story variable*.

```lua
local v, why = sf.story_read(peer, "scene", "alarm")
if v == "on" then sf.send_to(peer, "The alarm is sounding.") end
```

### `sf.story_write(peer, scope, name, value)`

**Side:** server · **Capability:** `story.vars` · **Counts as a host call:** yes; shares the rate of
2 a second per plugin with `sf.trigger_fire`

Sets a story variable to one of its values, as a director would. Only inside `peer`'s own
`message`, and only when that player is a director allowed to use the trigger tools.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The sender of the message being handled. |
| `scope` | string | `"scene"` or `"personal"`. A personal write sets the director's own personal value. |
| `name` | string | The story rule, 1 to 24 characters. |
| `value` | string | One of the variable's values: up to 32 printable ASCII characters without `^`, `"`, `\`, `;` or `%`. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` outside the sender's own message, when the player may not use the trigger
tools, or, for a personal value, when the player has no story identity yet or the scene has no room
for another player's values; `"none"` when there is no such variable or `value` is not one of its
values; `"rate"` past 2 writes and fires a second; `"refused"` for an empty value or a peer with no
live session; `"unavailable"` when the service is missing.
**Errors:** a bad peer; *Invalid story scope*; *Invalid story variable*; *Invalid story value*
(not a string, longer than 32, or a forbidden character).

A changed scene value raises the `story` event for every plugin with `story.vars`.

### `sf.story_can_write(peer)`

**Side:** server · **Capability:** `story.vars` · **Counts as a host call:** yes

Whether `sf.story_write` and a director's `sf.trigger_fire` would pass the director check for this
peer right now.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer of this plugin. |

**Returns:** `true` or `false`. Always `false` outside that peer's own `message`.

**Errors:** a bad peer.

### `sf.story_list()`

**Side:** server · **Capability:** `story.vars` · **Counts as a host call:** yes

Lists every story variable the current scene defines.

**Returns:** a list (possibly empty, at most 32 entries) of tables:

| Field | Type | |
|---|---|---|
| `name` | string | The variable's name. |
| `scope` | string | `"scene"` or `"personal"`. |
| `values` | list of strings | The values it may hold, in order, at most 8. |

**Errors:** none of its own.

### `sf.trigger_find(name)`

**Side:** server · **Capability:** `story.vars` · **Counts as a host call:** yes

Finds a trigger box by the name a director gave it.

| Argument | Type | Rules |
|---|---|---|
| `name` | string | 1 to 47 printable ASCII characters without `"`, `\`, `;` or `\|` (spaces and `^` are allowed). Matched without regard to case. |

**Returns:** the box number (1 to 32), or `nil, reason`.

**Refusals:** `"none"` when no box has that name; `"unavailable"` when the service is missing.
**Errors:** *Invalid trigger name*.

### `sf.trigger_list()`

**Side:** server · **Capability:** `story.vars` · **Counts as a host call:** yes

Lists every drawn trigger box, in box order. Home Map events are left out.

**Returns:** a list of tables:

| Field | Type | |
|---|---|---|
| `box` | integer | 1 to 32. |
| `name` | string | The box's name, `""` when it has none (up to 47 characters). |
| `allowed` | boolean | `true` when the box lets this plugin fire it for any player (`sf.trigger_allow`). |

**Errors:** *Expected no arguments* when given any argument.

### `sf.trigger_fire(peer, box)`

**Side:** server · **Capability:** `story.vars` · **Counts as a host call:** yes; shares the rate of
2 a second per plugin with `sf.story_write`

Fires a trigger box. Only inside `peer`'s own `message`. It works in two cases:

- `peer` is a director allowed to use the trigger tools: the box fires as the trigger cue
  `trigger fire <box>` would fire it.
- the box lets this plugin fire it (a director granted it with `sf.trigger_allow` or the box's
  plugin list): the box fires for `peer` as if they had walked into it, so every rule of the box
  applies to them except where they stand (disarmed, already spent, cooling down, rank or skill
  requirements, spectating, inside an instance), and it counts as their fire.

Either way the game refuses a Home Map event, a box that awards XP, a box that offers a choice, a
box that is already running or waiting on a choice, and a box attached to something that is gone.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The sender of the message being handled. |
| `box` | integer | 1 to 32. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` outside the sender's own message, when the player is not a trigger
director and the box does not allow this plugin, or when the box or its rules refuse the fire;
`"none"` when there is no such box; `"rate"` past 2 writes and fires a second; `"refused"` for a
peer with no live session; `"unavailable"` when the service is missing.
**Errors:** a bad peer; *Invalid trigger box* (not a whole number from 1 to 32).

Every accepted fire raises the `trigger` event.

```lua
-- server: the player pressed "Open the gate" in our window
local box = sf.trigger_find("Gate")
if box then
    local ok, why = sf.trigger_fire(peer, box)
    if not ok then sf.send_to(peer, "The gate did not open (" .. why .. ").") end
end
```

### `sf.trigger_allow(peer, box, on)`

**Side:** server · **Capability:** `story.vars` · **Counts as a host call:** yes

A director's grant: lets this plugin fire `box` for any player with `sf.trigger_fire`, or takes
the grant back. Only inside `peer`'s own `message`, and `peer` must be a director allowed to use
the trigger tools. The grant is saved with the box. When it changes, the director sees a chat
line saying which plugin may now fire which box. A box can grant at most **4 plugins**.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The sender of the message being handled. |
| `box` | integer | 1 to 32. |
| `on` | boolean | `true` grants, `false` withdraws. Granting twice, or withdrawing what was not granted, succeeds and changes nothing. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` outside the sender's own message or when the player is not a trigger
director; `"none"` when there is no such box; `"full"` when the box already allows 4 plugins;
`"refused"` for a peer with no live session; `"unavailable"` when the service is missing.
**Errors:** a bad peer; *Invalid trigger box*; *Expected true or false* when `on` is not a boolean.

### Events from `story.vars`

| Event | Arguments | When |
|---|---|---|
| `story(name, "")` | `name`: the variable's name | A **scene** variable changed value, appeared or disappeared. Changes are merged: a variable that moved several times before you heard is reported once, so read it again with `sf.story_read`. Personal values never raise it. |
| `trigger(actor, box)` | `actor`: the actor handle of the player whose fire it was, or `""` when there was none (an event box, or a fire with no player); `box`: the box number as text, `"1"` to `"32"` | A trigger box fired. Rehearsals and camera moments never raise it. |

There is no acting player in either event, so `director.show` calls there answer `"denied"`. When
the server is very busy, `trigger` events can be dropped: a plugin may have at most 16 of the same
event from the same source waiting, and 128 in all.

## Trigger cues

Capability `trigger.cues`, **server**. Used by **Tracker** and **Turn Tracker**.

This capability has no function. It lets a director's trigger box call your plugin: a box action
line `plugin <your plugin id> <word>` raises your `cue` event when the box runs.

| Event | Arguments | When |
|---|---|---|
| `cue(actor, word)` | `actor`: the actor handle of the player who set the box off, or `""` (nobody, or that player has gone); `word`: 1 to 24 of `a-z`, `0-9` and `_` | A box ran the cue line naming this plugin. |

- There is **no acting player** in a `cue` event, so `director.show` calls there answer
  `"denied"`.
- A rehearsal never raises it.
- A cue is dropped while a scene is loading, and a cue still waiting when the scene changes is
  dropped too, so it never reaches the next scene. Like `trigger`, cues can be dropped when the
  server is very busy.
- A cue naming a plugin that is not running does nothing and is not an error in the box.

```lua
cue = function(actor, word)
    if word == "next_round" then advance() end
end,
```

## The director's show

Capability `director.show`, **server**. No official plugin uses it yet.

These calls run the director's own show tools for everyone. Each one needs an **acting player**
(see [How to read this page](#how-to-read-this-page)) and checks that player's permission for the
matching command: `/centersay` for `show_centersay`, `/fade` for `show_fade`, and the scene tools
for `show_slate`, `show_clock` and `show_roll`. Every accepted call is recorded in the server's
roleplay log with the director's name and your plugin's id.

**Budget:** at most **8** `director.show` and [`npc.direct`](npcs.md#direction-npcdirect) calls together in one event, counted
once the arguments pass; the ninth raises *Director budget exceeded*. Most of them reach every
player at once, which is why the budget is small.

### `sf.show_centersay(target, text [, secs])`

**Side:** server · **Capability:** `director.show` · **Counts as a host call:** yes, and against the
director budget of 8 per event

Shows a centred announcement, as `/centersay` does.

| Argument | Type | Rules |
|---|---|---|
| `target` | string or nil | `nil` for everyone, or the actor handle of one player. |
| `text` | string | Director text, 1 to 200 characters. |
| `secs` | integer, optional | 1 to 30 seconds on screen. Left out, the game picks a time from the text's length. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` with no acting player or without `/centersay` permission; `"none"` when
`target` is not a connected player (an NPC's handle included); `"refused"` otherwise;
`"unavailable"` when the service is missing.
**Errors:** *Invalid actor handle*; *Invalid centersay text*; *Invalid centersay seconds*;
*Director budget exceeded*.

### `sf.show_fade(dir [, style])`

**Side:** server · **Capability:** `director.show` · **Counts as a host call:** yes, and against the
director budget of 8 per event

Fades every screen to black or back, as `/fade` does. Directors see the fade dimmed, so they can
keep working.

| Argument | Type | Rules |
|---|---|---|
| `dir` | string | `"out"` (to black) or `"in"` (back). |
| `style` | string, optional | 1 to 16 lowercase letters. The game accepts: `wipe`, `right`, `left`, `up`, `down`, `split`, `band`, `clock`, `iris`, `hyperspace`, `hyper`, `dissolve`, `longdissolve`, `smash`. |

Left out, a fade-out uses `wipe` and a fade-in uses the style its fade-out used. Asking for `"out"`
while already faded out, or `"in"` while not faded, succeeds and sends nothing.

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` with no acting player or without `/fade` permission; `"unknown"` for a
style the game does not have; `"refused"` otherwise; `"unavailable"` when the service is missing.
**Errors:** *Invalid fade direction*; *Invalid fade style* (not 1 to 16 of `a-z`); *Director budget
exceeded*.

### `sf.show_slate([colour])`

**Side:** server · **Capability:** `director.show` · **Counts as a host call:** yes, and against the
director budget of 8 per event

Plays the scene's title card (its name and subtitle) for everyone. The acting player must be logged
in and hold the scene tools.

| Argument | Type | Rules |
|---|---|---|
| `colour` | string or nil | `nil` for the default accent, or six hex digits `rrggbb` (either case). |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` with no acting player, a player who is not logged in, or no scene
permission; `"none"` when the scene has no title card; `"refused"` otherwise; `"unavailable"` when
the service is missing.
**Errors:** *Invalid slate colour*; *Director budget exceeded*.

### `sf.show_clock(verb [, amount])`

**Side:** server · **Capability:** `director.show` · **Counts as a host call:** yes, and against the
director budget of 8 per event

Moves the scene's progress clock. A clock has up to 8 segments and is running, frozen, complete or
cancelled.

| Argument | Type | Rules |
|---|---|---|
| `verb` | string | One of the verbs below. |
| `amount` | integer, optional | 1 to 8, default 1. Checked for every verb, used only by `advance` and `reduce`. |

| Verb | Does | Refused when |
|---|---|---|
| `"advance"` | Fills `amount` segments; filling the last completes the clock. | The clock is not running. |
| `"reduce"` | Empties `amount` segments (not below 0); a complete clock runs again. | The clock is frozen or cancelled, or already empty. |
| `"freeze"` | Pauses the clock. | The clock is not running. |
| `"resume"` | Runs a frozen clock again. | The clock is not frozen. |
| `"reset"` | Empties it and sets it running. | Never, beyond the general cases. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"denied"` with no acting player or no scene permission; `"none"` when the scene has
no clock; `"refused"` when the clock's state refuses the verb (table above) or a scene is loading;
`"unavailable"` when the service is missing.
**Errors:** *Invalid clock verb*; *Invalid clock amount*; *Director budget exceeded*.

### `sf.show_roll(label, sides [, count])`

**Side:** server · **Capability:** `director.show` · **Counts as a host call:** yes, and against the
director budget of 8 per event

The game rolls dice and announces the result in chat, as a `/dice` roll is heard: to the players
near the acting player. The line reads `<label> rolls <total> on <count>d<sides> - a plugin roll by
<player>.`

| Argument | Type | Rules |
|---|---|---|
| `label` | string | Director text, 1 to 32 characters. |
| `sides` | integer | 2 to 1000. |
| `count` | integer, optional | 1 to 10 dice, default 1. |

**Returns:** the total (from `count` to `sides * count`), or `nil, reason`.

**Refusals:** `"denied"` with no acting player or no scene permission; `"refused"` otherwise;
`"unavailable"` when the service is missing.
**Errors:** *Invalid roll label*; *Invalid roll sides*; *Invalid roll count*; *Director budget
exceeded*.

```lua
-- server: a director pressed "Roll for the storm" in our window
message = function(peer, payload)
    if payload == "storm" then
        local total, why = sf.show_roll("Storm", 6, 2)
        if not total then sf.send_to(peer, "No roll: " .. why) end
    end
end,
```

## Areas

Capability `world.areas`, **server**. Used by **My Room**.

An **area** is a volume of the map that a director marks with the Home Map's area tool. It has up to
**3 links**; a link is a pair of places, one outside (in the public world) and one inside the
volume. A map has at most **one area**. Areas are identified by a positive whole number that is
never reused. An area does nothing until a plugin claims it; then players standing at one of its
links (within **96 units**, in sight, with room to stand) see a Use prompt with the plugin's words,
whether or not they installed the plugin. A plugin never gives or receives a coordinate here.

### `sf.areas()`

**Side:** server · **Capability:** `world.areas` · **Counts as a host call:** yes

Lists the map's areas.

**Returns:** a list of tables, `{}` when there is none:

| Field | Type | |
|---|---|---|
| `id` | integer | 1 to 2,147,483,646. |
| `name` | string | 1 to 60 characters; `"Area <id>"` when the director gave none. |
| `ready` | boolean | It has a volume and at least one complete link. |
| `links` | integer | Complete links, 0 to 3. |
| `mine` | boolean | This plugin holds the claim. |

When the service is missing it returns `{}` and `"unavailable"` as a second value.
**Errors:** none of its own.

### `sf.area_claim(id [, enter [, leave]])`

**Side:** server · **Capability:** `world.areas` · **Counts as a host call:** yes

Claims an area for this plugin and sets the words of its Use prompt. Claiming an area you already
hold just replaces the words. A claim ends when your server half stops, when you release it, and
when the area is removed; every player inside one of your instances of it is then returned to the
public world (`instance_left` with `"claim"`). A lost claim is not made again for you: claim again
after the `areas` event.

| Argument | Type | Rules |
|---|---|---|
| `id` | integer | 1 to 2,147,483,646. |
| `enter` | string, optional | Director text, 1 to 24 characters, shown outside a link. Default `"Enter"`. |
| `leave` | string, optional | Director text, 1 to 24 characters, shown inside. Default `"Leave"`. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` when there is no such area; `"taken"` when another plugin holds it;
`"unavailable"` when the service is missing.
**Errors:** *Invalid area*; *Invalid area prompt*.

```lua
for _, a in ipairs(sf.areas()) do
    if not a.mine then sf.area_claim(a.id, "Enter Room", "Exit Room") end
end
```

### `sf.area_release(id)`

**Side:** server · **Capability:** `world.areas` · **Counts as a host call:** yes

Gives up this plugin's claim on an area.

| Argument | Type | Rules |
|---|---|---|
| `id` | integer | 1 to 2,147,483,646. |

**Returns:** `true`, also when this plugin did not hold it (`false, "unavailable"` when the service
is missing).
**Errors:** *Invalid area*.

### `sf.area_link(actor)`

**Side:** server · **Capability:** `world.areas` · **Counts as a host call:** yes

The link of an area this plugin claims that a player could use right now: within 96 units of its
outside place while in the public world, or of its inside place while inside one of this plugin's
instances, in sight, with room to stand, and able to travel (see `sf.instance_enter`'s `"busy"`).

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | An actor handle. |

**Returns:** three values `id, slot, side`: the area id, the link's slot (1 to 3) and `"out"` (the
player is outside) or `"in"` (inside an instance). Otherwise `nil, reason`.

**Refusals:** `"none"` when no such link is in reach, or the actor is not a connected player (NPCs
included); `"refused"` for an answer out of range; `"unavailable"` when the service is missing.
**Errors:** *Invalid actor handle*.

### Events from `world.areas`

| Event | Arguments | When |
|---|---|---|
| `areas("", "")` | none | The map's areas changed: a director created, edited, renamed or removed one, or a scene loaded. Also once when your server half starts on a map that has an area. Read `sf.areas()` again and claim again if you lost the claim. At most one waits at a time. |
| `link_use(actor, detail)` | `actor`: the player; `detail`: `"<id> <slot> <side>"`, the area id, the link slot 1 to 3, and `out` or `in` | That player pressed Use at a link of an area this plugin claims. The game does nothing else: your plugin decides, typically with `sf.instance_enter` or `sf.instance_leave`. There is no acting player. |

## Instances

Capability `world.instance`, **server**, and it needs `world.areas` in the same manifest (a
package without it is refused). Used by **My Room**.

An **instance** is a private copy of a claimed area: a number from 1 to 2,147,483,646 that the game
issues and never reuses, owned by the plugin that made it. It has a saved **layout**: the things
placed in it. Players in different instances, and in the public world, cannot see, hear, touch or
hurt each other. The layout loads when the first player enters, is saved as it changes, and unloads
when the last one leaves. Your plugin decides who may go in: these calls work in any event, and a
plugin can only name its own instances.

**Limits:** **100,000** instances per plugin; **4** `sf.instance_create` calls a second per plugin.

### `sf.instance_create(area)`

**Side:** server · **Capability:** `world.instance` · **Counts as a host call:** yes, and at most 4
creations a second

Makes a new instance of an area this plugin claims. Its layout starts as a copy of whatever stands
in the area's volume in the public world right now: the director's starting furnishings.

| Argument | Type | Rules |
|---|---|---|
| `area` | integer | 1 to 2,147,483,646. |

**Returns:** the new instance number, or `nil, reason`.

**Refusals:** `"denied"` when the area does not exist or this plugin does not claim it;
`"unavailable"` when the area is not ready (no volume or no complete link), the Home Map is not
active, or the instance store cannot be reached; `"full"` past 100,000 instances; `"rate"` past 4
creations a second; `"refused"` otherwise.
**Errors:** *Invalid area*.

### `sf.instance_delete(instance)`

**Side:** server · **Capability:** `world.instance` · **Counts as a host call:** yes

Deletes an instance for good, with its layout.

| Argument | Type | Rules |
|---|---|---|
| `instance` | integer | 1 to 2,147,483,646. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` when it is not one of this plugin's instances; `"denied"` when this plugin
no longer claims its area; `"busy"` while anyone is inside; `"unavailable"` when the instance store
cannot be reached.
**Errors:** *Invalid instance*.

### `sf.instance_reset(instance)`

**Side:** server · **Capability:** `world.instance` · **Counts as a host call:** yes

Replaces an instance's layout with a fresh copy of the area's starting furnishings.

| Argument | Type | Rules |
|---|---|---|
| `instance` | integer | 1 to 2,147,483,646. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"`, `"denied"` and `"unavailable"` as for `sf.instance_delete`; `"busy"` while
anyone is inside; `"recovering"` while its layout is being recovered.
**Errors:** *Invalid instance*.

### `sf.instance_enter(actor, instance)`

**Side:** server · **Capability:** `world.instance` · **Counts as a host call:** yes

Moves a player into an instance. They land at the inside place of the link nearest to them that
they could use (else the nearest complete link), and the game remembers where they stood. A player
already inside another instance of this plugin moves across, and the first remembered place is
kept. Entering the instance they are already in succeeds and does nothing.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | An actor handle of a player. |
| `instance` | integer | 1 to 2,147,483,646. |

**Returns:** `true`, or `false, reason`.

**Refusals:**

| Reason | When |
|---|---|
| `"none"` | The actor is not a connected player (NPCs included), the instance is not this plugin's, or its area has no volume or no complete link. |
| `"denied"` | This plugin no longer claims the area. |
| `"busy"` | The player is spectating, dead, downed, in a vehicle, has their saber thrown, is out of their body or controlling an NPC, or is inside another plugin's instance. |
| `"blocked"` | No free place to land. |
| `"old"` | That player's game, or the server, cannot do instances. |
| `"recovering"` | The layout is being recovered. |
| `"unavailable"` | The Home Map is not active, the instance store cannot be reached, or the layout cannot be loaded. |

**Errors:** *Invalid actor handle*; *Invalid instance*.

### `sf.instance_leave(actor)`

**Side:** server · **Capability:** `world.instance` · **Counts as a host call:** yes

Returns a player to the public world: to the outside place of the link nearest them, else where
they stood before entering, else another complete link, else a spawn point.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | An actor handle. |

**Returns:** `true` (also when the player was not in one of this plugin's instances), or `false,
reason`.

**Refusals:** `"none"` when the actor is not a connected player; `"blocked"` when no landing place
is free (the player stays inside).
**Errors:** *Invalid actor handle*.

### `sf.instance_of(actor)`

**Side:** server · **Capability:** `world.instance` · **Counts as a host call:** yes

Which of this plugin's instances a player is in.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | An actor handle. |

**Returns:** the instance number, or `nil` alone when they are in none of this plugin's (also for an
NPC or a handle that is no longer valid). `nil, "refused"` for an answer out of range, and `nil,
"unavailable"` when the service is missing.
**Errors:** *Invalid actor handle*.

### `sf.instance_actors(instance)`

**Side:** server · **Capability:** `world.instance` · **Counts as a host call:** yes

Who is inside one of this plugin's instances.

| Argument | Type | Rules |
|---|---|---|
| `instance` | integer | 1 to 2,147,483,646. |

**Returns:** a list of up to **32** actor handles, `{}` when it is empty or not this plugin's. When
the service is missing, `{}` and `"unavailable"`.
**Errors:** *Invalid instance*.

### `sf.instance_build(actor, on)`

**Side:** server · **Capability:** `world.instance` · **Counts as a host call:** yes

Lets a player place, edit and remove things in the instance of this plugin they are in now, with
the game's own building tools, kept inside the area's volume. The grant ends when they leave that
instance, however they leave.

| Argument | Type | Rules |
|---|---|---|
| `actor` | string | An actor handle of a player. |
| `on` | boolean | `true` grants, `false` withdraws. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"none"` when the actor is not a connected player or is in none of this plugin's
instances.
**Errors:** *Invalid actor handle*; *Invalid build flag* when `on` is not a boolean.

### `sf.instances([page])`

**Side:** server · **Capability:** `world.instance` · **Counts as a host call:** yes

Pages through every instance this plugin owns, for finding ones it lost track of.

| Argument | Type | Rules |
|---|---|---|
| `page` | integer, optional | 1 or more, default 1. |

**Returns:** two values: a list of up to **32** tables `{id =, area =}` in ascending `id`, and the
total number of instances. A page past the end is `{}` and the total. `nil, reason` when the game
cannot answer: never read that as "none".

**Refusals:** `"unavailable"` when the instance store cannot be reached; `"refused"` for an
inconsistent answer.
**Errors:** *Invalid page*.

### Event from `world.instance`

| Event | Arguments | When |
|---|---|---|
| `instance_left(actor, detail)` | `actor`: the player; `detail`: `"<instance> <why>"` | That player is no longer in that instance and your plugin did not ask for it. Not raised for your own `sf.instance_leave` or a move by `sf.instance_enter`. |

`why` is one of:

| Word | Meaning |
|---|---|
| `respawn` | The player respawned. |
| `bounds` | They left the area's volume. |
| `state` | They became a spectator, their game can no longer do instances, or the Home Map stopped. |
| `restore` | The world was replaced. |
| `claim` | Your claim on the area ended, or the instance could not be loaded. |
| `gone` | They disconnected. For a disconnect this comes before `actor_gone`. |
| `recover` | The layout is being recovered. |

```lua
link_use = function(actor, detail)
    local f = sf.split(detail, " ")
    if f[3] == "in" then sf.instance_leave(actor); return end
    local room = rooms_by_actor[actor] or sf.instance_create(tonumber(f[1]))
    if room then sf.instance_enter(actor, room) end
end,
```

## Boards

Capability `ui.board`, **client**, for the canvas calls; the board text calls also run on **every
server half without a capability**. Used by **Holo Table**.

A **board** is a square tactical canvas: tokens, arrows, labels and freehand strokes over an
optional chart of the map. Your plugin shows a board document with `sf.board_view`; the player's
clicks and drags come back as `canvas` events; your plugin decides what changes, usually by sending
the gesture to its server half, which keeps the shared document and sends it back to everyone. The
canvas is local: sharing a board needs `net.server`. A scene with a `board` row (see
[windows.md](../windows.md#board-room-for-your-board)) draws the canvas inside that row; otherwise
it docks at the right of the screen beside your panel. While your scene is up the canvas shows only
in its `board` row: a scene without one closes it. The text formats are in [Board text formats](#board-text-formats),
and Holo Table's [FORMAT.md](../../../plugins/holo-table/FORMAT.md) is a complete worked example.

One canvas is open at a time on a player's screen.

### `sf.board_view(id, revision, document, editable [, tool [, colour [, labels]]])`

**Side:** client · **Capability:** `ui.board` · **Counts as a host call:** yes

Opens this plugin's canvas or updates it. Called with no arguments, `sf.board_view()` closes it.
The window rule of the guide applies: it can only take the screen during `open`, `action`,
`command`, `chat_click` or `use`; from another event it opens or updates the canvas only while
your plugin already has a window up, or, hidden, in the `board` row of its minimised scene.

| Argument | Type | Rules |
|---|---|---|
| `id` | integer | 1 to 1,000,000,000. Your number for which board this is. A new `id` resets the canvas's local state (pings, marks, selection). |
| `revision` | integer | 1 to 1,000,000,000. Your number for this version of it. Gestures report the `id` and `revision` shown when they began. |
| `document` | string | A board document: HBD2, or the older HBD1 (see [Board text formats](#board-text-formats)). Not an HBW1 ink: frame it first with `sf.board_frame`. |
| `editable` | boolean | Whether this player may draw, drag and pan. |
| `tool` | string, optional | `nil` or `""` (select and move), `"draw"`, `"line"`, `"point"`, `"pan"` or `"relief"`. Exact, case-sensitive. |
| `colour` | integer, optional | 1 to 5, default 1: the colour a `draw` or `line` drag is drawn in while it is made (the gesture does not report it). |
| `labels` | string, optional | `nil`, `""` or `"-"` for the canvas's own font; `"aurebesh"` draws every object's text (labels, marker and arrow text) in Aurebesh. The canvas's own words stay plain. |

The tools:

| Tool | A press does | Needs `editable` |
|---|---|---|
| none | Click: `point`; click an object: `select`; drag a token, arrow or label: `move`. Strokes never move. | Moving needs it |
| `draw` | Drag: a freehand stroke, simplified to 2 to 32 points, reported as `stroke`. A click: `point`. | Yes, else as none |
| `line` | Drag: a straight `line` from press to release. A click: `point`. | Yes, else as none |
| `point` | Press and release anywhere: `point`. Never selects or moves. | No |
| `pan` | Drag: the whole content follows the pointer; release reports `pan`. A click: `point`. The view stays shifted until your next `board_view` with another chart, or 1.5 seconds. | Yes, else as none |
| `relief` | Shows the chart as a 3D relief: drag turns it, the wheel zooms. Reports nothing, except a click reports `point` while the relief cannot draw. | No |

On an editable board, the mouse wheel reports `zoom` in every tool but `relief`. The keyboard
works too: arrows move a cursor or the selection by 10 board units, Enter is a point or a move,
Tab cycles through the objects (a `select` each time), and Backspace cancels a keyboard move or
clears the selection. In `relief` the keys do nothing; in `point` Tab does nothing and the arrows
move only the cursor. The arrows move the selection only on an editable board, and never a stroke.

**Returns:** `true` when the canvas is shown (also when it is kept hidden in your minimised
scene), `false` when it is not (another plugin's canvas is open, something else holds the screen,
or the window rule above). `sf.board_view()` returns `true`.

**Errors:** *Integer out of bounds* (or a type error) for `id`, `revision` or `colour`; a
non-boolean `editable`; a non-string `document`; *Invalid board tool*; *Invalid board labels*; *Invalid board document*
when `document` does not parse.

The five colours are 1 orange (`FFA85C`), 2 blue (`6BA3E6`), 3 green (`A8FA40`), 4 red (`EB6675`)
and 5 violet (`BD57F5`).

### `sf.board_ping(x, y [, label])`

**Side:** client · **Capability:** `ui.board` · **Counts as a host call:** yes

Shows a short-lived ping on this plugin's open canvas, for about **2 seconds**. At most **6** show
at once; a seventh replaces the oldest. Ignored when this plugin has no canvas open.

| Argument | Type | Rules |
|---|---|---|
| `x`, `y` | integer | 0 to 1000 each. |
| `label` | string, optional | 1 to 20 of the title characters (`A-Z a-z 0-9`, space, `_ . -`) with at least one that is not a space. |

**Returns:** nothing.
**Errors:** *Integer out of bounds*; *Invalid ping label*.

### `sf.board_marks(list)`

**Side:** client · **Capability:** `ui.board` · **Counts as a host call:** yes

Replaces all of this plugin's marks on its open canvas. Marks are never saved: they show for **3
seconds** from the call, so send them again to keep them (Holo Table uses them for where each
member stands). Ignored when this plugin has no canvas open.

| Argument | Type | Rules |
|---|---|---|
| `list` | string | `""` clears; otherwise 1 to **8** marks in the [marks format](#marks). |

**Returns:** nothing.
**Errors:** *Invalid board marks*.

```lua
sf.board_marks("120,640,2,Kara;800,300,4,Scout")
```

### `sf.board_parse(document)`

**Side:** both · **Capability:** `ui.board` on the client; none on the server · **Counts as a host
call:** yes

Checks a board document and splits it into its parts, each in its one canonical spelling.

| Argument | Type | Rules |
|---|---|---|
| `document` | any | An HBD2 or HBD1 document. Anything else gives `nil`. |

**Returns:** a table, or `nil` when the input is not a valid document:

| Field | Type | |
|---|---|---|
| `title` | string | The title. |
| `chart` | string | The chart field, `"-"` for none (always `"-"` for HBD1). |
| `rows` | list of strings | Each object row, in order. |

**Errors:** only a missing capability on the client, or the event's host-call allowance.

### `sf.board_row(row)`

**Side:** both · **Capability:** `ui.board` on the client; none on the server · **Counts as a host
call:** yes

Checks one object row (any of token, arrow, label or stroke).

| Argument | Type | Rules |
|---|---|---|
| `row` | any | One HBD2 row. |

**Returns:** the row in canonical form (a valid row is already canonical, so it comes back
unchanged), or `nil` when it is not a valid row.
**Errors:** only a missing capability on the client, or the host-call allowance.

```lua
-- server: validate a token a player wants to add, with our own id in front
local row = sf.board_row(next_id .. ",t," .. x .. "," .. y .. "," .. x .. "," .. y .. ",2,Guard")
if not row then return end
```

### `sf.board_rechart(document, chart)`

**Side:** both · **Capability:** `ui.board` on the client; none on the server · **Counts as a host
call:** yes

Gives a board a new chart while keeping every object on the same place in the world.

| Argument | Type | Rules |
|---|---|---|
| `document` | any | An HBD2 or HBD1 document. |
| `chart` | any | A chart field in canonical form, `"-"` allowed. |

**Returns:** two values, the new HBD2 document and the number of objects dropped; or `nil` when
either input is invalid. The rules:

- When the document has no chart, the new chart is `"-"`, the two charts name different maps, or
  only `z` differs, only the chart field changes and nothing is dropped.
- Otherwise every coordinate is moved from the old board to the world to the new board, exactly,
  with whole-number arithmetic (rounded half away from zero), so every computer gets the same
  bytes. A token or label whose point leaves 0 to 1000 is dropped. An arrow wholly on the new board
  moves as it is; otherwise it is cut to the board edge, and dropped when nothing (or only a point)
  is left. A stroke keeps its longest run of consecutive points on the board, with repeated points
  merged, and is dropped below 2 points; a stroke whose points all land on one spot on the board is
  kept as that spot.
- Ids, colours, labels and row order are kept. An HBD1 input comes out as HBD2.

**Errors:** only a missing capability on the client, or the host-call allowance.

### `sf.board_ink(ink)`

**Side:** both · **Capability:** `ui.board` on the client; none on the server · **Counts as a host
call:** yes

Checks an [HBW1 ink](#ink-hbw1) document and splits it. An HBD2 or HBD1 board is read as ink too:
every object homed on its chart (`"-"` for HBD1), labels `"-"`.

| Argument | Type | Rules |
|---|---|---|
| `ink` | any | HBW1 up to 12,800 bytes, or an HBD2 or HBD1 board. |

**Returns:** a table, or `nil` when the input is invalid:

| Field | Type | |
|---|---|---|
| `ink` | string | The canonical HBW1 text (a board input comes back converted). |
| `title` | string | The title. |
| `chart` | string | The view's chart field. |
| `labels` | string | `"-"` or `"aurebesh"`; pass it straight to `sf.board_view`. |
| `entries` | list of strings | Each entry, `"<home>~<row>"`, in order. |
| `rows` | list of strings | Each entry's row alone, in the same order. |
| `ids` | list of integers | Each entry's object id, in the same order. |

**Errors:** only a missing capability on the client, or the host-call allowance.

### `sf.board_frame(ink)`

**Side:** both · **Capability:** `ui.board` on the client; none on the server · **Counts as a host
call:** yes

Turns an ink into the HBD2 document of what its view shows, ready for `sf.board_view`. The ink
itself never changes.

| Argument | Type | Rules |
|---|---|---|
| `ink` | any | HBW1, or an HBD2 or HBD1 board. |

**Returns:** two values, the HBD2 document and the number of entries it leaves out; or `nil` when
the input is invalid. An entry is shown:

| The entry's home | On the view |
|---|---|
| `-` (no place in the world) | As it is, on any view. |
| The view's map, the same centre and span (the height never matters) | As it is. |
| The view's map, elsewhere | Moved exactly as `sf.board_rechart` moves an object; hidden where `sf.board_rechart` would drop it (a stroke with fewer than 2 points in view is hidden), and whole again once back in view. |
| Another map than the view's, or the view is `-` | Hidden. |

**Errors:** only a missing capability on the client, or the host-call allowance.

### The `canvas` event

The canvas reports each finished gesture once, on release, to the plugin that owns it, as
`canvas(kind, detail)`. `detail` always starts with the board `id` and `revision` that were shown
when the gesture **began**, so your plugin can tell a gesture made on an older version. All
coordinates are 0 to 1000.

| `kind` | `detail` | |
|---|---|---|
| `point` | `id,revision,x,y` | A click on the board. |
| `select` | `id,revision,object` | A click on an object (or Tab to it). |
| `move` | `id,revision,object,x,y` | A token, arrow or label dragged: its new `x,y`. An arrow moves whole: move its end by the same amount (it is already kept inside the board). Editable boards only. |
| `stroke` | `id,revision,points` | A freehand stroke: 2 to 32 points in the stroke row's spelling. Editable boards only. |
| `line` | `id,revision,x,y,x2,y2` | A straight line. Editable boards only. |
| `pan` | `id,revision,dx,dy` | The content dragged by `dx,dy` board units (-1000 to 1000; right and down are positive). Editable boards only. |
| `zoom` | `id,revision,dir,x,y` | One wheel notch: `dir` 1 in, -1 out, at board point `x,y`. Editable boards only. |

A gesture in progress is cancelled (no event) when the board `id` changes, `editable` drops, the
tool changes, the canvas closes or is hidden, input is lost (a menu or Esc), or the object being
moved is gone. A new `revision` alone does not cancel it. At most **8** gestures wait; past that
the oldest is dropped, and a `zoom` still waiting is replaced by the next wheel notch rather than
queued again. While a drag is in
progress only a local ghost moves: the document changes when you next call `sf.board_view`.

## Board text formats

Every board text is plain ASCII, all-or-nothing (one bad part refuses the whole), with no NUL and no
trailing newline. **Numbers are canonical**: digits only, no `+`, no leading zero (`0` itself is
fine), and `-` only before a number that is not zero. So each board has exactly one spelling, and
parsing and writing it back gives the same bytes. The **title characters** are `A-Z`, `a-z`, `0-9`,
space, `_`, `.` and `-`.

#### Document (HBD2)

```
HBD2|<title>|<chart>|<objects>
```

- **title**: 1 to 32 title characters, at least one not a space.
- **chart**: see [Chart](#chart).
- **objects**: 0 to **48** rows joined by `;` (no empty row, none before the first or after the
  last), every `id` different.
- The whole document is at most **8,192 bytes**.

#### Rows

| Object | Row | Rules |
|---|---|---|
| token | `id,t,x,y,x,y,colour,label` | `x2,y2` must equal `x,y`. Label 0 to 24 title characters (if not empty, at least one not a space). |
| arrow | `id,a,x,y,x2,y2,colour,label` | From `x,y` to `x2,y2`. Label as a token's. |
| label | `id,l,x,y,x,y,colour,label` | `x2,y2` must equal `x,y`. Label 1 to 24 title characters, at least one not a space. |
| stroke | `id,s,colour,points` | 2 to 32 points. |

- `id` 1 to 1,000,000; `x`, `y`, `x2`, `y2` 0 to 1000; `colour` 1 to 5.
- A row is at most **160 bytes**.
- **Stroke points**: 4 characters each, `x` then `y`, each written as two base-32 digits (`0-9`
  then `a-v`, lowercase), most significant first, value 0 to 1000. So 500 is `fk` (15 × 32 + 20)
  and 1000 is `v8`; the point (500, 1000) is `fkv8`.

```
HBD2|Docking bay|mp/ffa3,0,512,64,2048|1,t,500,500,500,500,1,Leader;2,a,100,900,400,600,4,;3,l,700,120,700,120,3,Exit;4,s,2,0a0afkfk
```

#### Chart

`-` for no chart, or `map,cx,cy,z,span`:

- **map**: 1 to 48 of `a-z`, `0-9`, `_`, `/` and `-`: the map's file path in lower case, without
  `maps/` and `.bsp` (so `maps/mp/ffa3.bsp` is `mp/ffa3`). This is the same map name the point
  calls return.
- **cx, cy**: the centre of the charted square, in world units, -131,072 to 131,072.
- **z**: the height the chart is sliced at, -131,072 to 131,072.
- **span**: the side of the square, 256 to 65,536 world units.
- At most 96 bytes.

Board coordinates run 0 to 1000 on both axes, origin top left; world +Y is up on the board:

```
board x = (wx - (cx - span/2)) * 1000 / span
board y = ((cy + span/2) - wy) * 1000 / span
```

With a chart, the canvas draws that square of the map under the grid when this computer can chart
it. A chart of a map other than the loaded one (or the one the player picked) counts against the
same once-every-10-seconds allowance as [`sf.chart_map`](core.md#sfchart_mapmap), so it may draw a
little later; a canvas hidden in a minimised scene is not charted until it is shown. When the chart is of the map the player is on and they stand inside the square, the canvas
also shows their own position as a "YOU" chevron. That position is drawn locally and never sent
anywhere.

#### Ink (HBW1)

An ink keeps every object on the chart it was drawn on (its **home**), so moving or zooming the
view never loses anything; only what shows changes. `sf.board_frame` turns it into a document.

```
HBW1|<title>|<chart>|<labels>|<entries>
```

- **title** and **chart** (the view) as in HBD2.
- **labels**: `-` or `aurebesh`, a setting kept with the ink.
- **entries**: empty, or 1 to 48 of `<home>~<row>` joined by `;`, where `home` is a chart field
  (`-` allowed) and `row` an HBD2 row in that home's board coordinates. Every `id` different across
  all entries.
- At most **12,800 bytes**.

```
HBW1|Docking bay|mp/ffa3,0,512,64,2048|-|mp/ffa3,0,512,64,2048~1,t,500,500,500,500,1,Leader;-~2,l,100,100,100,100,3,Note
```

#### Marks

`""`, or 1 to **8** marks joined by `;`, each `x,y,colour,label`: `x` and `y` 0 to 1000, `colour`
1 to 5, `label` 1 to 20 title characters with at least one that is not a space.

#### HBD1

`HBD1|<title>|<image>|<objects>`, an older and smaller form that is still read: at most 1,400
bytes, `image` either `-` or 64 lowercase hex digits (checked, then ignored), no chart, and up to 12
token, arrow or label rows whose labels are 1 to 24 title characters (no strokes). Every call that writes
a board writes HBD2.

## Props on a character

Capabilities `prop.adjust` (**client**) and `prop.show` (**server**). Used by **Instruments**
(both) and **Tracker** (`prop.show`).

A **prop** is a model held on a player's body, such as an instrument in their hands. The player
places it with the game's in-world prop editor on the client (`prop.adjust`); the server half then
shows it to everyone (`prop.show`). A placement is text:

```
<bone>,<x>,<y>,<z>,<pitch>,<yaw>,<roll>,<scale>
```

| Part | Rules |
|---|---|
| `bone` | One of `head`, `neck`, `chest`, `waist`, `pelvis`, `rshoulder`, `lshoulder`, `rarm`, `larm`, `rhand`, `lhand`, `rhip`, `lhip`, `rfoot`, `lfoot`; the skeleton's own names (such as `*l_hand` or `l_hand`, `cranium`, `thoracic`) are accepted too. |
| `x`, `y`, `z` | Decimal numbers from -64 to 64 (digits, `.`, `+`, `-`). |
| `pitch`, `yaw`, `roll` | Decimal numbers from -360 to 360. |
| `scale` | A whole number from 1 to 400 (percent). |

The whole placement is at most 95 characters. The default is `*l_hand,0,0,0,0,0,0,100`. A **model**
is a path from 12 to 63 characters that starts with `models/`, ends in `.md3` or `.glm`, uses only
`A-Z a-z 0-9 _ - / .`, and has no `..`, `/.` or `//`.

### `sf.prop_pick(key [, placement])`

**Side:** client · **Capability:** `prop.adjust` · **Counts as a host call:** yes

Opens the game's model browser. When the player picks a model, the in-world prop editor opens on
their own character with that model at `placement`. Only during `action`.

| Argument | Type | Rules |
|---|---|---|
| `key` | string | 1 to 32 of `a-z`, `0-9` and `_`: your name for this edit, given back in its events. |
| `placement` | string, optional | A placement. `nil` or `""` uses the default. |

**Returns:** `true` when the browser opened, or `false, reason`.

**Refusals:** `"unknown"` for a malformed placement; `"busy"` while another picker, editor or
dialog is open; `"unavailable"` when the player has no character in play or is watching someone
else.
**Errors:** *Dialog requires a menu action* outside `action`; *Invalid prop key*; *Invalid prop
placement* when `placement` is not a string.

### `sf.prop_adjust(key, model [, placement])`

**Side:** client · **Capability:** `prop.adjust` · **Counts as a host call:** yes

Opens the in-world prop editor straight away on a model you name. Only during `action`.

| Argument | Type | Rules |
|---|---|---|
| `key` | string | 1 to 32 of `a-z`, `0-9` and `_`. |
| `model` | string | A model path, as above. |
| `placement` | string, optional | A placement. `nil` or `""` uses the default. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"unknown"` for a malformed model or placement; `"busy"` while another picker,
editor or dialog is open; `"unavailable"` when the player has no character in play, is watching
someone else, or the editor cannot open.
**Errors:** *Dialog requires a menu action* outside `action`; *Invalid prop key*; *Invalid prop
model* or *Invalid prop placement* when those are not strings.

#### Events from `prop.adjust`

| Event | Arguments | When |
|---|---|---|
| `prop_adjust(key, value)` | `key` as given; `value`: `"<model>\|<placement>"` | The player saved a placement that differs from the last one sent. It can come several times in one edit. |
| `prop_adjust_end(key, "")` | `key` as given | The edit is over: the editor closed, or the browser closed without opening the editor. Sent once per `sf.prop_pick` or `sf.prop_adjust` that returned `true`. |

### `sf.prop_valid(model, placement)`

**Side:** server · **Capability:** `prop.show` · **Counts as a host call:** yes

Whether a model and placement are well formed and the server has the model (on the server, or in
your own package's art).

| Argument | Type | Rules |
|---|---|---|
| `model` | any | A model path. |
| `placement` | any | A placement. |

**Returns:** `true` or `false`. Anything that is not a pair of valid strings is `false`.
**Errors:** none of its own.

### `sf.prop_show(peer, model, placement)`

**Side:** server · **Capability:** `prop.show` · **Counts as a host call:** yes

Shows a prop on a player, to them and everyone who can see them. Only inside `peer`'s own
`message`. A player carries **one** plugin prop at a time, across all plugins. The prop belongs to
the character and the room the player is in: when that changes the game takes it down and tells
you with `prop_dropped`. Showing the same model and placement again succeeds and changes nothing.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The sender of the message being handled. |
| `model` | string | A model path. |
| `placement` | string | A placement. |

**Returns:** `true`, or `false, reason`.

**Refusals:** `"unknown"` for a malformed model or placement, or a model the server does not have;
`"denied"` outside that peer's own message; `"taken"` while another plugin's prop is on that
player; `"unavailable"` when the peer has no live session, or the player is not alive in the
world with a character of their own (a temporary character does not count), is out of their
body, or during an intermission.
**Errors:** a bad peer; *Invalid prop model* or *Invalid prop placement* when those are not
strings.

### `sf.prop_hide(peer)`

**Side:** server · **Capability:** `prop.show` · **Counts as a host call:** yes

Takes this plugin's prop off a player. Another plugin's prop is left alone. Works in any event.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer of this plugin. |

**Returns:** `true` (also when nothing was shown), or `false, "unavailable"` when the peer has no
live session.
**Errors:** a bad peer.

#### Event from `prop.show`

| Event | Arguments | When |
|---|---|---|
| `prop_dropped(peer, reason)` | `peer`: the player; `reason`: 1 to 16 of `a-z` and `_` | The game took your prop down. Words used: `death`, `spectator`, `character` (logged out, changed character or took a temporary one), `instance` (changed room), `intermission`, `gone` (disconnected); treat any other word as "taken down" too. Never sent after your own `sf.prop_hide`, when the player's session with your plugin ends, or when your plugin stops. |

## Points on the map

Capabilities `world.points`, `world.attachments` and `world.observation`, **server**. Used by
**Tracker** (all three).

These calls give your **server half** exact positions on the map, so a plugin can hide things in
the world, track them and measure towards them, without the players ever seeing a coordinate.

**Private map coordinates.** The coordinates are whole world units from -131,072 to 131,072 with
the map's name (the same name a board chart uses). They exist only in your server half: no client
receives them unless your script sends them. Send each player only what they should learn (Tracker
sends a scanner's coarse readings, never the position). Every point is on the **public map**: never
inside a private instance or a linked map space. A player who is cloaked or otherwise hidden is not
sampled, except a director placing their own points in their own message.

**Points that move.** A point can be **fixed** (plain world coordinates) or **attached** to
something a director placed in the scene: an NPC, a vehicle or a model. An attached point is a
**point handle**: its `kind` (`"npc"`, `"vehicle"` or `"prop"`), the parent's `key` (1 to
2,147,483,646, kept in the scene file, so it survives saving and loading the scene) and three
offsets in the parent's own frame (-4,096 to 4,096 each, measured at the model's 100% scale).
`sf.point_resolve` turns a handle into today's world position, following the parent as it moves,
turns and scales.

**Scene generations.** The server numbers each loaded scene: a positive whole number, the
**generation**. It changes every time a scene finishes loading (reloading the same file too), when
the server's plugins are reloaded, and, for one plugin, when the operator clears that plugin's scene
data. It only ever grows while the server runs, and there is none while a scene is loading.
`sf.point_attach` and `sf.point_place` return the generation they were made in, and
`sf.point_resolve` needs the current one: a handle checked against an old generation answers `nil`.
So keep handles in your scene block (`scene.data`, under [Scene notes](ui.md#scene-notes)) and, whenever
the scene loads (the `scene_load` event) or [`sf.scene_epoch()`](ui.md#sfscene_epoch) differs from the number you hold,
read your block again and use the new generation. Never save the generation in the scene.

A handle itself does not go stale when the scene is saved and loaded again: the parent's key is
kept in the scene file. What goes stale is the generation you pair it with, and the handle stops
resolving for good only when its parent is removed (or a scene without it is loaded). A fixed
point needs no resolving: it is plain coordinates on its map.

| Event | Arguments | When |
|---|---|---|
| `scene_load(text, "")` | `text`: this plugin's scene block, 0 to 2,048 bytes, `""` when it has none | A scene finished loading; also when your server half starts on a map where a scene already loaded, and (with `""`) after the operator clears your scene data. Needs `scene.data`. |

### `sf.point_origin(peer)`

**Side:** server · **Capability:** `world.points` · **Counts as a host call:** yes

Where a player is standing. Any event.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer of this plugin. |

**Returns:** four values `x, y, z, map` (integers and the map's name), or `nil`.

**Refusals:** `nil` alone when the peer has no live session, a scene is loading, it is an
intermission, or the player is not alive in the world as themselves (spectating, following someone,
dead, controlling an NPC), is inside an instance or a linked map space, or is hidden (a director's own
position is still given in their own message).
**Errors:** a bad peer.

### `sf.point_capture(peer, where)`

**Side:** server · **Capability:** `world.points` · **Counts as a host call:** yes

A director captures a fixed point: where they stand or where they aim. Only inside `peer`'s own
`message`, and only for a logged-in director with scene permission, standing on the public map.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The sender of the message being handled. |
| `where` | string | `"here"`: the floor under their feet; `"aim"`: where their crosshair meets the world, within 4,096 units, passing through players. |

**Returns:** seven values `x, y, z, map, pitch, yaw, roll`, or `nil`. The angles (whole degrees,
-180 to 180) stand a model upright (`"here"`) or out of the aimed surface (`"aim"`), facing along
the director's view.

**Refusals:** `nil` alone outside the sender's own message, when they are not such a director, when
a scene is loading or they cannot be sampled (as for `sf.point_origin`), when nothing is aimed at,
or when the point is off the public map.
**Errors:** a bad peer; *Invalid place* when `where` is not `"here"` or `"aim"`.

### `sf.point_attach(peer)`

**Side:** server · **Capability:** `world.attachments` · **Counts as a host call:** yes

A director captures a point on the thing they aim at, within 4,096 units: an NPC, a vehicle or a
model placed in the scene. Only inside `peer`'s own `message`, and only for a logged-in director
with scene permission on the public map. Players, NPCs a player is controlling, dead or hidden NPCs and
anything inside an instance cannot carry a point.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The sender of the message being handled. Exactly one argument. |

**Returns:** ten values `kind, key, x, y, z, map, generation, pitch, yaw, roll`, or `nil`. `x, y, z`
are the offsets in the parent's frame (-4,096 to 4,096); the angles are whole degrees in the
parent's frame, -180 to 180.

**Refusals:** `nil` alone outside the sender's own message, when they are not such a director, a
scene is loading, they are in a vehicle, controlling an NPC or cannot be sampled (as for
`sf.point_origin`), or nothing eligible is aimed at.
**Errors:** *Expected one attachment peer*; a bad peer; *Invalid attachment peer* when it is not a
connection handle.

### `sf.point_resolve(kind, key, x, y, z, generation)`

**Side:** server · **Capability:** `world.attachments` · **Counts as a host call:** yes

Where an attached point is now. Any event. Any plugin with `world.attachments` may resolve any
parent in the current scene.

| Argument | Type | Rules |
|---|---|---|
| `kind` | string | `"npc"`, `"vehicle"` or `"prop"`. |
| `key` | integer | 1 to 2,147,483,646. |
| `x`, `y`, `z` | integer | The offsets, -4,096 to 4,096 each. |
| `generation` | integer | 1 or more: the scene generation the handle belongs to. |

**Returns:** four values `x, y, z, map` (world position), or `nil`.

**Refusals:** `nil` alone when `generation` is not the current one, the parent is gone, hidden,
dead, controlled by a player, inside an instance or of another kind, or the point falls off the
public map.
**Errors:** *Expected attachment kind, key, three offsets and scene epoch* (not exactly six
arguments, or `kind` not a string); *Invalid attachment kind*; *Expected attachment integers*;
*Invalid attachment key*; *Invalid attachment offset*; *Invalid attachment scene epoch* (not an
integer of 1 or more, `nil` included).

```lua
local gen = sf.scene_epoch()   -- nil while a scene loads; needs scene.data
if gen and row.kind ~= "fixed" then
    local x, y, z, map = sf.point_resolve(row.kind, row.key, row.x, row.y, row.z, gen)
    if x then ping_near(x, y, z) end
end
```

### `sf.point_place(peer, x, y, z, pitch, yaw, roll, target)`

**Side:** server · **Capability:** `world.points`; `world.attachments` as well to attach to a
target · **Counts as a host call:** yes

The server half of [the placement editor](#the-placement-editor): checks a placement a director's
client reported and turns it into a fixed point or a point handle. Only inside `peer`'s own
`message`, for a logged-in director with scene permission on the public map, not in a vehicle and
not controlling an NPC. The game accepts the point only when it is plausible for that director now: on
the public map, within 4,096 units of their eye, with a clear line to it. An attached point must sit on or
beside its parent.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | The sender of the message being handled. Exactly eight arguments. |
| `x`, `y`, `z` | integer | -131,072 to 131,072: the world point from the `place` event. |
| `pitch`, `yaw`, `roll` | integer | -360 to 360: the world angles from the `place` event. |
| `target` | integer | -1 to 1023: the target from the `place` event. A target that is not a placed scene NPC, vehicle or model (the world, a door, a player), or any target without `world.attachments`, is ignored and the point is fixed. |

**Returns:** ten values `kind, key, x, y, z, map, generation, pitch, yaw, roll`, or `nil`. For a
fixed point `kind` is `"fixed"`, `key` is 0, and `x, y, z` and the angles are in the world; for an
attached point they are the offsets and angles in the parent's frame, as `sf.point_attach` gives
them. Angles come back as whole degrees from -180 to 180.

**Refusals:** `nil` alone outside the sender's own message, when they are not such a director, a
scene is loading, or the point fails the checks above.
**Errors:** *Expected peer, x, y, z, pitch, yaw, roll and target*; a bad peer; *Invalid place
point*; *Invalid place angle*; *Invalid place target*.

### `sf.point_observe(peer, item, map, x, y, z, radius, mode)`

**Side:** server · **Capability:** `world.observation`, with an item this plugin defined through
`inventory.items` · **Counts as a host call:** yes

Measures from a player towards a point, through their active item (such as Tracker's scanner).
The player must own the item, have it selected and active, and be on the public map of `map`.

| Argument | Type | Rules |
|---|---|---|
| `peer` | string | A peer of this plugin. Exactly eight arguments. |
| `item` | string | 1 to 24 of `a-z`, `0-9` and `_`: an item this plugin defined with `sf.item_define` (see the [items page](items-animation.md)). |
| `map` | string | The map's name in canonical form. |
| `x`, `y`, `z` | integer | -131,072 to 131,072. |
| `radius` | integer | 1 to 65,536 units. |
| `mode` | string | `"range"`, `"radar"`, `"facing"` or `"both"` (radar and facing). |

**Returns:** five values, `distance2, sector, ring, elevation, facing`, or `nil`:

| Value | Given for | Meaning |
|---|---|---|
| `distance2` | every mode | The squared straight-line distance in whole units, at most `radius` squared. |
| `sector` | `radar`, `both` | 0 to 15, sixteen 22.5° sectors of the world: 0 is centred on +X, numbers rise towards +Y. -1 when the point is less than 24 units away across the ground. |
| `ring` | `radar`, `both` | 1 to 4: which quarter of `radius` the ground distance falls in; a distance exactly on a boundary counts in the inner ring. 0 when `sector` is -1. |
| `elevation` | `radar`, `both` | 1 when the point is more than 96 units above, -1 more than 96 below, else 0. |
| `facing` | `facing`, `both` | `true` when the player's view heading (pitch ignored) is within 30° of the point across the ground; `false` within 24 units. |

A value the mode does not ask for is `nil`. Turning towards a new point is limited: a facing reading
towards a different point than the last, within **500 ms**, gives `facing` as `nil` and still gives
the other values. Range and radar readings are not limited.

**Refusals:** `nil` alone when the item is not one this plugin defined with `inventory.items`, the
player's item is not active, the player cannot be sampled (as for `sf.point_origin`, except that a
hidden director is never sampled here), `map` is not
the current map, the point is off the public map, or it is beyond `radius`.
**Errors:** *Expected peer, item, map, three coordinates, radius and mode*; a bad peer; *Invalid
field item peer*; *Invalid inventory item id*; *Invalid observation map*; *Expected field item
integer* or *Invalid field item integer* for a coordinate or radius; *Invalid observation mode*.

## The placement editor

Capability `ui.scene`, **client**. Used by **Tracker**.

The placement editor lets a director put something exactly where they want it in the world, with
the game's own placement controls. The flow:

1. In `action`, your client half calls `sf.place_model` (a ghost of one of your package's models)
   or `sf.place_point` (a marker effect, for a point with no model). Your window hides while the
   editor is up.
2. The ghost follows the crosshair, standing on the aimed surface. **Tab** (Shift+Tab back) picks a
   dial, the **mouse wheel** turns it, **Mouse 1** places, **Mouse 2** or **Esc** cancels. Mouse 1
   only places when the point is in reach (4,096 units) with a clear line, the rule
   `sf.point_place` applies; the HUD says why when it cannot.
3. Your client half gets `place(key, detail)` or `place_cancel(key, "")`, and your window comes
   back.
4. Your client sends `detail` to your server half, which converts its numbers with `tonumber` (a
   string argument is an error) and calls `sf.point_place` in that message to check it and get the fixed point or point handle to keep (see Tracker's `director.lua` and
   `server.lua`).

The `place` event's `detail` is space-separated whole numbers, at most 160 characters:

```
x y z pitch yaw roll scale target v1 ... vN
```

| Part | |
|---|---|
| `x y z` | The final world point, nudges included, -131,072 to 131,072. |
| `pitch yaw roll` | The final world angles in whole degrees, -180 to 180. |
| `scale` | The model's scale in percent, 25 to 400 (100 for a point). |
| `target` | The entity aimed at when it could carry an attached point (an NPC, a vehicle or a placed model), else -1. Pass it to `sf.point_place`. |
| `v1 ... vN` | Each of your choice fields' chosen option, 1-based, in the order you gave them. |

`place_cancel` comes when the director cancels, and also when anything takes the editor away: they
die, spectate, start watching through a camera or another player, another tool opens, or your
plugin's window session or server session ends.

### `sf.place_model(key, model [, spec])`

**Side:** client · **Capability:** `ui.scene` · **Counts as a host call:** yes

Opens the editor with a ghost of one of your own package's models. Only during `action`.

| Argument | Type | Rules |
|---|---|---|
| `key` | string | 1 to 32 of `a-z`, `0-9` and `_`: given back in `place` or `place_cancel`. |
| `model` | string | A `.md3` model in your own package: a lower-case path under `models/plugins/<your plugin id>/`, at most 63 characters. |
| `spec` | table, optional | Only the keys below; each is optional. |

| `spec` key | Type | Rules |
|---|---|---|
| `scale` | integer | 25 to 400, default 100: the starting scale dial. |
| `pitch`, `yaw`, `roll` | integer | -360 to 360, default 0: turns on top of the surface's own angle. |
| `x`, `y`, `z` | integer | -32 to 32, default 0: a nudge in the model's own frame. |
| `fields` | list | Up to **6** choice fields of your own, each a table: `id` 1 to 24 of `a-z`, `0-9`, `_` (no two alike); `label` 1 to 16 printable characters without `^`, `\|`, `"` or `;`; `options` a list of 2 to **6** such strings; `value` the starting option, 1 to the number of options, default 1. |

The dials are scale, pitch, yaw, roll, x, y, z, then your fields.

**Returns:** `true` when the editor opened, or `false, reason`.

**Refusals:** `"busy"` while another placement, the prop editor, a picker, a dialog or another
building tool is open; `"unknown"` when the model is not art in your package or cannot be used;
`"unavailable"` when your package's art is not loaded, or the player is not alive in the world as
themselves (spectating, following someone, controlling an NPC, looking through a camera).
**Errors:** *sf.place_model requires a menu action* outside `action`; *Expected key, model and
optional spec*; *Invalid place key*; *Invalid place model*; *Invalid place spec* (not a table, or
an unknown key); *Invalid place scale*, *Invalid place pitch* and so on for a value that is not an
integer in range (`100.0` is refused too); *Invalid place fields* (a `fields` that is not a table
raises a type error instead), *Invalid place field*, *Invalid place field id*, *Duplicate place field id*,
*Invalid place field label*, *Invalid place field options*, *Invalid place field option*, *Invalid
place value*.

```lua
action = function(id)
    if id == "place_beacon" then
        local ok, why = sf.place_model("new", "models/plugins/my_plugin/beacon.md3", {
            fields = {{id = "look", label = "Look", options = {"Hidden", "Shown"}, value = 2}},
        })
        if not ok then sf.notice("Cannot place now: " .. why) end   -- sf.notice needs ui.menu
    end
end,
place = function(key, detail) sf.send("place\n" .. key .. "\n" .. detail) end,
```

### `sf.place_point(key [, spec])`

**Side:** client · **Capability:** `ui.scene` · **Counts as a host call:** yes

Opens the same editor for a point with no model. A marker effect plays where the point will be,
exactly as a [`world.beacons`](ui.md#beacons) marker of that kind would look, so the director sees where it sits.
Needs no art in your package. Only during `action`.

| Argument | Type | Rules |
|---|---|---|
| `key` | string | 1 to 32 of `a-z`, `0-9` and `_`. |
| `spec` | table, optional | Only the keys below; each is optional. |

| `spec` key | Type | Rules |
|---|---|---|
| `beacon` | string | `"sense"` or `"gold"`, default `"gold"`: which marker effect to preview. |
| `label` | string | 1 to 16 printable characters without `^`, `\|`, `"` or `;`: what the HUD calls the thing being placed. Default `"point"`. |
| `z` | integer | -32 to 32, default 0: a lift off the surface. |
| `fields` | list | As for `sf.place_model`. |

The dials are `z`, then your fields. The `place` event reports scale 100 and the surface's own
angles.

**Returns:** `true` when the editor opened, or `false, reason`.

**Refusals:** `"busy"` while another placement, editor, picker or dialog is open; `"unavailable"`
when the player is not alive in the world as themselves, or the marker effect cannot load.
**Errors:** *sf.place_point requires a menu action* outside `action`; *Expected key and optional
spec*; *Invalid place key*; *Invalid place spec*; *Invalid place beacon*; *Invalid place label*;
*Invalid place z*; the field errors of `sf.place_model`.

## Every event on this page

| Event | Side | Capability | Arguments |
|---|---|---|---|
| `story` | server | `story.vars` | `(name, "")` |
| `trigger` | server | `story.vars` | `(actor or "", box)` |
| `cue` | server | `trigger.cues` | `(actor or "", word)` |
| `areas` | server | `world.areas` | `("", "")` |
| `link_use` | server | `world.areas` | `(actor, "<id> <slot> <out\|in>")` |
| `instance_left` | server | `world.instance` | `(actor, "<instance> <why>")` |
| `canvas` | client | `ui.board` | `(kind, "id,revision,...")` |
| `prop_adjust` | client | `prop.adjust` | `(key, "<model>\|<placement>")` |
| `prop_adjust_end` | client | `prop.adjust` | `(key, "")` |
| `prop_dropped` | server | `prop.show` | `(peer, reason)` |
| `scene_load` | server | `scene.data` | `(text, "")` |
| `place` | client | `ui.scene` | `(key, "x y z pitch yaw roll scale target v1 ... vN")` |
| `place_cancel` | client | `ui.scene` | `(key, "")` |

Every handler receives two strings; an argument with nothing to say is `""`. A plugin without the
capability never receives the event.

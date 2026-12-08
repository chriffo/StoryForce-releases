# Option strings and named values

Many calls take their settings as a `key=value` string, such as `"tone=accent icon=arrow size=small"`,
or as a table of named options, and many take a single word from a fixed list. This page lists
every one of them in StoryForce 0.9: the grammar, every key, and every value each key accepts.

A wrong key or value is almost always an **error that stops that half of the plugin**, not a
refusal you can handle. Where a well-formed value can still be turned down (a name the game does
not have, for example), the call returns `false` or `nil` and a reason instead, and this page says
so.

**Contents**

- [How option strings work](#how-option-strings-work)
- [Effect spec: `sf.fx_attach`, `sf.fx_update`](#effect-spec-sffx_attach-sffx_update)
- [Burst spec: `sf.fx_burst`](#burst-spec-sffx_burst)
- [Tag options: `sf.tag_put`](#tag-options-sftag_put)
- [Announcement options: `sf.announce`](#announcement-options-sfannounce)
- [Ability options: `sf.ability_define`](#ability-options-sfability_define)
- [Actor query options: `sf.actors_near`, `sf.actor_aim`](#actor-query-options-sfactors_near-sfactor_aim)
- [Option tables](#option-tables)
- [Named values: single-word arguments](#named-values-single-word-arguments)
- [Shared vocabularies](#shared-vocabularies)
- [Index: key to calls](#index-key-to-calls)

## How option strings work

Eight calls take an option string, in six kinds. They all read it the same way:

| Rule | |
|---|---|
| Separators | Words are separated by one or more **spaces**. Spaces at either end are ignored. Only the space character separates: a tab or newline becomes part of a word and makes it invalid. |
| Words | Every word is `key=value`. The key is everything before the first `=`, the value everything after it. A word without `=`, or with nothing after it (`size=`), is invalid. |
| Quoting | None. There are no quotes and no escapes, so a value can never hold a space. |
| Order | Any order. |
| Repeats | Each key **at most once**. A repeated key is invalid, even with the same value. |
| Unknown keys | Invalid. There are no ignored or future keys. |
| Case | Keys and word values are lower case and matched exactly. Only the hex digits of a colour may be either case. |
| Whole numbers | Plain decimal digits: no sign, no `+`, no leading zero (`0` itself is fine), at most 7 digits, then the key's own range. The one signed key is `speed` in an effect spec. |
| Names | Catalogue and art names are 1 to 24 characters of `a-z`, `0-9` and `_`, unless the key says otherwise. |
| Leaving it out | `nil`, a missing argument and `""` all mean "no options" where the string is optional. |
| Length | Each string has a byte limit, given with it below. |

Anything invalid **stops the plugin** with that call's error, such as *Invalid tag options*. The
sandbox checks only the shape of a name; whether the game actually has a sprite, sound, icon or
art cell of that name is decided when the call runs, and an unknown one returns `false, "unknown"`
(the plugin keeps running).

```lua
sf.tag_put(actor, "NOW", "tone=accent size=large")     -- fine
sf.tag_put(actor, "NOW", "tone=accent  size=large ")   -- fine: extra spaces are ignored
sf.tag_put(actor, "NOW", "tone=Accent")                -- stops the plugin: values are lower case
sf.tag_put(actor, "NOW", "tone=accent tone=good")      -- stops the plugin: tone given twice
```

## Effect spec: `sf.fx_attach`, `sf.fx_update`

**Side:** server · **Capability:** `fx.attach` · Used by Animal Influence Light and Instruments.

`sf.fx_attach(actor, spec)` hangs a glow, light, aura, particle effect or hum on a player or NPC;
`sf.fx_update(handle, spec)` changes a live one, and only the keys it names change. The spec is
**required** and at most **256 bytes**. Errors: *Invalid effect spec*.

| Key | Values | Default | Meaning |
|---|---|---|---|
| `at` | `chest`, `hand_r`, `hand_l`, `head`, `feet` | `chest` | Where it hangs. With `orbit` or `roam`, the centre the orbs move about. |
| `sprite` | `orb`, `mote`, `spark`, `ring`, or `none` | none | A glowing sprite. |
| `size` | 1 to 64 | 8 | The sprite's size. |
| `light` | 0 to 600 | 0 | Radius of a dynamic light; 0 is no light. |
| `color` | six hex digits `rrggbb`, either case | `ffffff` | The effect's colour. |
| `aura` | `calm`, `heal`, `sense`, `energy`, or `none` | none | A glow over the whole body. |
| `efx` | `hand_haze`, `calm_motes`, `heal_rise`, `sparkle`, `notes`, or `none` | none | A particle effect. |
| `sound` | `hum_soft`, `hum_deep`, `chime`, or `none` | none | A sound that goes with the effect. |
| `pulse` | 0 to 100 | 0 | How strongly it pulses. |
| `secs` | 0 to 3600 | 0 | Seconds until it ends by itself; 0 lasts until cleared. |
| `art` | a sprite name from **your own package's** `atlas.txt` | none | Drawn in place of the sprite, but only for players who have your plugin installed and turned on; everyone else sees the `sprite` (the orb when none is named). |
| `to` | an actor handle of a player | everyone | A private effect only that player sees. **`sf.fx_attach` only**: in `sf.fx_update` it is an error. |
| `orbit` | 8 to 256 | | Turns the effect into orbs circling the anchor at this radius. |
| `roam` | 64 to 1200 | | Turns it into orbs that roam the open space around the actor, within this radius. |
| `count` | 1 to 6 | 1 | Number of orbs. Needs `orbit` or `roam`. |
| `speed` | orbit: -720 to 720 (degrees a second, negative is clockwise seen from above); roam: 16 to 400 (units a second) | orbit 90, roam 120 | Needs `orbit` or `roam`. The only key that takes a minus sign; `-0` is invalid. |
| `tilt` | 0 to 75 | 0 | Degrees an orbit's ring leans, so each orb rises and falls once a lap. Orbit only. |
| `wander` | 0 to 100 | 0 | Percent of looseness in an orbit: each orb drifts on its own. Orbit only. |

`none` for `sprite`, `aura`, `efx` or `sound` removes that part, which is how `sf.fx_update` turns
one off.

**Motion rules.** These stop the plugin with *Invalid effect spec*:

- `orbit` and `roam` together;
- `aura`, `efx` or `sound` together with `orbit` or `roam`;
- in `sf.fx_attach`: `count` or `speed` without `orbit` or `roam`; `tilt` or `wander` without `orbit`;
- `tilt` or `wander` beside `roam`;
- a `speed` outside 16 to 400 beside `roam`.

`sf.fx_update` may name `count`, `speed`, `tilt` or `wander` on their own, and may name the same
motion kind again to change its radius. What the live effect cannot take also stops the plugin with
*Invalid effect spec*, and changes nothing: naming the other motion kind, naming a motion on a
still effect, `count` or `speed` on a still effect, a `speed` outside the live kind's range, `tilt`
or `wander` on anything but an orbit, or `aura`, `efx` or `sound` on a moving effect. With a
motion, `sprite`, `art`, `size`, `color`, `pulse` and `light` apply to each orb.

**Refusals** (returned; the plugin keeps running): `"unknown"` for a `sprite`, `aura`, `efx` or
`sound` name the game does not have, or an `art` name your package's atlas does not hold (or no
atlas); `"none"` when the actor is gone, the spec draws nothing (no sprite, light, aura, effect,
sound or art), or the `to` player is not in the same place as the actor; `"full"` past the effect
limits (see [Limits and budgets](limits.md)); `"unavailable"`.

```lua
local h = sf.fx_attach(actor, "at=hand_r sprite=orb size=6 light=200 color=a0e8ff pulse=12")
sf.fx_attach(actor, "at=chest orbit=40 count=3 speed=-120 tilt=30 sprite=mote size=3")
sf.fx_update(h, "light=0 secs=5")      -- dim it and let it end in five seconds
```

## Burst spec: `sf.fx_burst`

**Side:** server · **Capability:** `fx.attach` · Used by Animal Influence Light.

`sf.fx_burst(actor, spec)` plays a one-shot effect or sound that holds no effect slot. The spec is
**required**, at most **256 bytes**, and must name `efx`, `sound` or both. Errors: *Invalid burst
spec*.

| Key | Values | Default |
|---|---|---|
| `at` | `chest`, `hand_r`, `hand_l`, `head`, `feet` | `chest` |
| `efx` | `shock`, `ring_out`, `flash`, `sparkle_burst` | none |
| `sound` | `cast_soft`, `cast_hard`, `scream`, `chime_once` | none |
| `color` | six hex digits `rrggbb`, either case | `ffffff` |
| `size` | 1 to 64 | 8 |
| `to` | an actor handle of a player: only that player sees and hears it | everyone |

The burst names are a different list from the effect spec's. `none` is not accepted here: it
returns `"unknown"`.

**Refusals:** `"unknown"` for a name not in the lists above; `"none"` when the actor is gone or the
`to` player is not in the same place; `"rate"` past the burst rate (see
[Limits and budgets](limits.md)); `"full"`. A burst on a body nobody can see (cloaked, not drawn)
returns `true` and shows nothing.

```lua
sf.fx_burst(npc, "efx=ring_out color=88ccff size=16")
```

## Tag options: `sf.tag_put`

**Side:** server · **Capability:** `actor.tag` · Used by Instruments and Turn Tracker.

`sf.tag_put(target, text [, opts])` floats a small tag over a player, an NPC or a spot. `opts` is
optional and at most **128 bytes**. Errors: *Invalid tag options*.

| Key | Values | Default |
|---|---|---|
| `tone` | `plain`, `accent`, `good`, `bad`, `muted` | `plain` |
| `icon` | a [tag icon](#tag-icons) | none |
| `art` | a sprite name from **your own package's** `atlas.txt`; drawn in place of the icon only for players who have your plugin installed and turned on | none |
| `size` | `small`, `normal`, `large` | `normal` |
| `secs` | 0 to 3600; 0 lasts until cleared | 0 |

`text` may be `""` only when `icon` or `art` is given; a tag with no text, icon or art stops the
plugin with *Invalid tag text*. `none` is not an icon name.

**Refusals:** `"unknown"` for an icon the game does not have, or an `art` name your atlas does not
hold; `"none"` for a target that is gone; `"full"`.

```lua
sf.tag_put(actor, "", "tone=accent icon=arrow art=turn_now")   -- icon for everyone, art for players with the plugin
sf.tag_put(actor, "NEXT", "tone=muted size=small")
```

## Announcement options: `sf.announce`

**Side:** server · **Capability:** `ui.notify` · Used by My Room and Turn Tracker.

`sf.announce(actor, text [, opts])` shows one centred line on that player's screen. `opts` is
optional and at most **128 bytes**. Errors: *Invalid announce options*.

| Key | Values | Default |
|---|---|---|
| `tone` | `plain`, `accent`, `good`, `bad`, `muted` | `plain` |
| `secs` | 1 to 10 | 3 |
| `sound` | an [announcement sound](#announcement-sounds): `chime`, `turn`, `alert`, `soft`, `console` | none |

**Refusals:** `"unknown"` for any other sound name; `"rate"` for a second announcement to the same
player from your plugin within 1.5 seconds; `"none"` when the actor is not a connected human player.

```lua
sf.announce(actor, "Your turn", "tone=accent secs=4 sound=turn")
```

## Ability options: `sf.ability_define`

**Side:** server · **Capability:** `ability.define` · Used by Animal Influence Light and Instruments.

`sf.ability_define(id, kind, name, costs [, opts [, desc]])` defines a Force power (`kind`
`"force"`) or a skill (`"skill"`), only while the script's top level runs. `opts` is optional and at
most **256 bytes**. Errors: *Invalid ability options*.

| Key | Values | Default | Meaning |
|---|---|---|---|
| `side` | `neutral`, `light`, `dark` | `neutral` | |
| `use` | `press`, `toggle`, `passive` | `press` for a power, `passive` for a skill | A skill must be `passive`. |
| `icon` | an [ability icon](#ability-icons) | `generic` | |
| `art` | a sprite name from **your own package's** `atlas.txt` | none | Drawn as the icon for players who have your plugin; `icon` is what everyone else sees. |
| `sound` | `cast_soft`, `cast_hard`, `scream`, `chime_once` (the burst sounds) | none | Played at the caster on every accepted use. |
| `need` | a comma list of 1 to as many values as `costs` has, each 0 to 100 | none | Force the pool must hold to use each level; when fewer values than levels, the last repeats. |
| `target` | `npc`, `player`, `actor` | none | The game finds what the player aims at before the use. Needs `range`. |
| `range` | a comma list of 1 to as many values as `costs` has, each 64 to 4096 | | Aim range per level; the last repeats. Needs `target`. |
| `tag` | 1 to 24 of `a-z`, `0-9`, `_` | any | Only bodies with this NPC tag or class word count as a target. Needs `target`. |

Comma lists (`costs`, `need`, `range`) are whole numbers joined by single commas, with no spaces
and no trailing comma: `"0,20,30"`. `costs` is 1 to 5 entries of 0 to 100000; its length is the
ability's number of levels.

These also stop the plugin with *Invalid ability options*: a skill with `use=press` or `use=toggle`;
a skill with `sound`, `need` or `target`; `target` without `range` or `range` without `target`;
`tag` without `target`; more `need` or `range` values than levels.

**Refusals:** `"unknown"` for an icon, sound or art name the game or your atlas does not have;
`"taken"` for an id already defined; `"full"` past the ability limits (see
[Limits and budgets](limits.md)).

```lua
sf.ability_define("calm", "force", "Animal Calm", "0,25,40",
    "side=light use=press icon=beast target=npc range=512,768,1024 need=10,15,20 sound=cast_soft")
sf.ability_define("performing", "skill", "Instruments", "10,20,30", "use=passive art=performing")
```

## Actor query options: `sf.actors_near`, `sf.actor_aim`

**Side:** server · **Capability:** `actor.info` · Turn Tracker calls both, Animal Influence Light
calls `sf.actors_near` and My Room `sf.actor_aim`, all without options.

Optional and at most **96 bytes**. Errors: *Invalid actor options*. The two calls accept different
keys.

`sf.actors_near(actor, radius, kind [, opts])`:

| Key | Values | Default | Meaning |
|---|---|---|---|
| `cone` | 1 to 360 | everything | Degrees of the actor's view, centred on where it looks. |
| `los` | `0` or `1` | 0 | 1: only bodies with a clear line from the actor's eyes. |
| `tag` | 1 to 24 of `a-z`, `0-9`, `_` | any | An NPC tag, or the class word `sf.actor_info` reports (such as `player` or `wampa`). |
| `mark` | `ally`, `enemy` | any | The actor's own Force marks on the body. |
| `dead` | `0` or `1` | 0 | 1: bodies count too. |

`sf.actor_aim(actor, range [, opts])`:

| Key | Values | Default | Meaning |
|---|---|---|---|
| `kind` | `actor`, `player`, `npc` | `actor` (either) | A body that does not match is passed through and the aim goes on. |
| `tag` | 1 to 24 of `a-z`, `0-9`, `_` | any | As above. |

The aim passes through at most 4 bodies that do not match, then returns `nil, "none"`.

```lua
local seen = sf.actors_near(actor, 1024, "npc", "cone=90 los=1 mark=enemy")
local target = sf.actor_aim(actor, 2048, "kind=npc tag=wampa")
```

## Option tables

These calls take a Lua table of named options. In each, a key that is not listed, a key that is not
a string, or a value of the wrong type **stops the plugin** with the error shown. Whole numbers must
be Lua integers (`3`, not `3.5` or `"3"`).

### `sf.marker_put(peer, id, spec)`

**Side:** server · **Capability:** `world.markers` · Used by: none of the official plugins.
Errors: *Invalid marker spec* for an unknown key, then the key's own error.

| Key | Type | Rule | Default | Error |
|---|---|---|---|---|
| `label` | string | **required**; 1 to 32 printable characters, without `\|` `^` `"` `\` `;` `%`, no space at either end | | *Invalid marker label* |
| `where` | string | `here` (where the player stands) or `aim` (where they aim) | `here` | *Invalid marker place* |
| `tone` | string | `plain`, `accent`, `good`, `bad`, `muted` | `plain` | *Invalid marker tone* |
| `seconds` | integer | 1 to 3600 | 300 | *Invalid marker seconds* |
| `to` | list | 1 to 32 peer handles, keys exactly 1 to n, no repeats | every player using the plugin | *Invalid marker viewers* |

`id` is 1 to 16 of `a-z`, `0-9`, `_` (*Invalid marker id*). Players listed in `to` see the marker
only if they use the plugin and are in the same place as the player who put it; when none of them
is, the call returns `false, "none"`.

### `sf.view(settings)`

**Side:** client · **Capability:** `view.effects` · Used by Miraluka Vision.

Every section and every key is optional: a section left out is that layer off, a key left out takes
its default. Errors: *Invalid view settings* when `settings` is not a table; *Unknown view
setting* followed by the table that holds a key that does not exist (such as `grade`, or nothing
for the top level); *Invalid view setting &lt;name&gt;* for a wrong type or a value out of range
(such as `grade.strength`); *Missing view setting &lt;table&gt;shader* for a required shader left
out (such as `motes.shader`). Numbers are integers; `edges.pulse` and `beings.machines` are Lua
booleans.

A **shader** is a name under your own package: `models/plugins/<your id>/...`, at most 63 bytes,
using only `a-z`, `0-9`, `_`, `.`, `/` and `-`, with no empty, `.` or `..` part.

Top level:

| Key | Range | Default | Meaning |
|---|---|---|---|
| `motion` | 0 to 100 | 100 | Speed of the shared clock every animated part runs on; 0 is still. |
| `ease_in` | 0 to 5000 | 1000 | Milliseconds to fade in. |
| `ease_out` | 0 to 5000 | 700 | Milliseconds to fade out. |
| `stagger` | 0 to 50 | 0 | Percent of `ease_in` by which the world layers lead and the being layers lag. |
| `grade`, `edges`, `overlays`, `beings`, `motes`, `wave` | table | absent | The layers below. |

`grade`:

| Key | Range | Default |
|---|---|---|
| `strength` | 0 to 100 | 100 |
| `exposure` | -200 to 200 (hundredths of a stop) | 0 |
| `saturation` | 0 to 200 | 100 |
| `contrast` | 50 to 150 | 100 |
| `shadows`, `highlights`, `warmth`, `tint`, `sharpness` | -100 to 100 | 0 |
| `keep` | `off`, `red`, `yellow`, `green`, `cyan`, `blue`, `magenta`: a hue kept saturated | `off` |
| `breathe` | 0 to 100 | 0 |

`edges`:

| Key | Range | Default |
|---|---|---|
| `level` | 0 to 100 | 100 |
| `r`, `g`, `b` | 0 to 255 | 255 |
| `world` | 0 to 100 (how much of the scene stays under the lines) | 100 |
| `detail` | 0 to 100 | 50 |
| `keep` | 0 to 100 (how readily bright pixels escape the dimming) | 0 |
| `shimmer` | 0 to 100 | 0 |
| `pulse` | boolean: the wave brightens the lines | `false` |

`overlays`: a list of up to 4 tables (keys exactly 1 to n), drawn in order. Each:

| Key | Range | Default |
|---|---|---|
| `shader` | **required**, see above | |
| `r`, `g`, `b`, `a` | 0 to 255 | 255 |
| `level` | 0 to 10000 (hundredths of a percent) | 10000 |
| `breathe` | 0 to 100 | 0 |

`beings`:

| Key | Range | Default |
|---|---|---|
| `r`, `g`, `b` | 0 to 255 | 255 |
| `strength` | 0 to 100 | 100 |
| `machines` | boolean: droids and vehicles count as beings | `false` |
| `move`, `flare`, `pulse`, `wave` | 0 to 100 | 0 |
| `shells` | a list of up to 3 tables, keys exactly 1 to n | none |

Each of `beings.shells`:

| Key | Range | Default |
|---|---|---|
| `shader` | **required**, see above | |
| `level` | 0 to 100 | 100 |
| `through` | 0 to 512 (units it shows through walls; 0 is an ordinary shell) | 0 |
| `grow` | 0 to 20 (percent larger while moving) | 0 |

`motes`:

| Key | Range | Default |
|---|---|---|
| `shader` | **required**, see above | |
| `every` | 200 to 20000 ms | 1300 |
| `life` | 500 to 10000 ms | 2800 |
| `rise` | 0 to 100 | 14 |
| `size` | 1 to 100 | 19 |
| `level` | 0 to 100 | 55 |
| `range` | 100 to 3000 | 1000 |

`wave`:

| Key | Range | Default |
|---|---|---|
| `every` | 1000 to 60000 ms | 6000 |
| `first` | 0 to 60000 ms | the value of `every` |
| `speed` | 50 to 5000 | 450 |
| `reach` | 100 to 8000 | 1400 |
| `width` | 10 to 2000 | 260 |
| `ring` | table, below | none |

`wave.ring`:

| Key | Range | Default |
|---|---|---|
| `shader` | **required**, see above | |
| `r`, `g`, `b` | 0 to 255 | 255 |
| `level` | 0 to 100 | 30 |
| `radius` | 50 to 4000 | 700 |
| `time` | 200 to 10000 ms | 2200 |

`sf.view_supports(name)` answers whether this game draws a section (`"grade"`, `"edges"`,
`"overlays"`, `"beings"`, `"motes"`, `"wave"`) or knows a key (`"grade.keep"`,
`"beings.shells.grow"`, `"wave.ring.time"`). Any other name returns `false`, never an error; only a
`name` that is not a string stops the plugin, with *Invalid view section*.

### `sf.find_words(text, words [, opts])`

**Side:** both · **Capability:** none.

`words` is a list of 1 to 64 entries (keys exactly 1 to n). Each is a string of 1 to 64 bytes, or a
table `{ "word", inside = true }` whose only keys are `[1]` and `inside` (a boolean: match inside
other words too). `text` is at most 1024 bytes. Errors: *Invalid find text*, *Invalid find words*,
*Invalid find options*.

| Key | Type | Rule | Default |
|---|---|---|---|
| `from` | integer | 1 to 1025: the byte to start at | 1 |
| `max` | integer | 1 to 64 matches | 16 |
| `nocase` | boolean | ignore the case of `A-Z` | `true` |

### `sf.data` options

**Side:** both · **Capability:** the scope's own (`storage.local`, `storage.player`, `storage.server`).
See [Saving data](api/core.md#saving-data).

The last argument of `sf.data.get`, `put`, `del`, `list`, `find` and `usage`, and the last entry
of each `sf.data.batch` op (`sf.data.next_id` and `sf.data.batch` itself take none). Each call
accepts only some keys; any other key stops the plugin with *Invalid data options*.

| Key | Type | Rule | Accepted by |
|---|---|---|---|
| `who` | string | a peer handle; **required** for the `"account"` and `"character"` scopes, an error anywhere else | `get`, `put`, `del`, `list`, `find`, `usage`, and each `batch` op |
| `account` | integer | 0 or more; the call answers `nil, "stale"` unless `who` is logged in to this account (`nil, "unavailable"` when the game cannot tell) | wherever `who` is; `"account"` and `"character"` scopes only |
| `character` | integer | 0 or more; the same check for the character | wherever `who` is; `"character"` scope only |
| `version` | integer | 0 or more: act only if the saved version is exactly this (0: only if nothing is saved) | `put`, `del`, and `batch` ops |
| `tags` | table | `a`, `b`: 0 to 64 of `A-Z`, `a-z`, `0-9`, `_`, `.`, `:`, `-`; `n`, `m`: whole numbers -2147483648 to 2147483647. Any other key is *Invalid data tags*. | `put`, and `batch` `put` ops |
| `prefix` | string | 0 to 48 of `a-z`, `0-9`, `_`, `.`, `-` | `list` |
| `page` | integer | 1 or more | `list`, `find` |
| `per` | integer | `list`: 1 to 256 (default 256); `find`: 1 to 32 (default 32) | `list`, `find` |
| `order` | string | `key` or `-key` (descending) | `find` |

`sf.data.find`'s `where` table takes `prefix` (as above) and `a`, `b`, `n`, `m` (as `tags`), all of
which must match; anything else is *Invalid data query*.

A **scope** is `"profile"`, `"map"` (client), `"account"`, `"character"`, `"server"` (server). A
**key** is 1 to 48 of `a-z`, `0-9`, `_`, `.`, `-`, not starting with `.`; the part before the first
`.` may not be `con`, `prn`, `aux`, `nul`, `com0` to `com9` or `lpt0` to `lpt9`. A
`sf.data.next_id` name is 1 to 16 of `a-z`, `0-9`, `_`.

`sf.data.batch(ops)` takes a list of 1 to 8 ops, each a list: `{"put", scope, key, value [, opts]}`
or `{"del", scope, key [, opts]}`. Anything else is *Invalid data batch*.

### `sf.field_define(id, name [, options])`

**Side:** server · **Capability:** `inventory.field` · Used by Tracker. Only while the script's top
level runs.

| Key | Type | Rule | Default |
|---|---|---|---|
| `model` | string | a model in your own package: `models/plugins/<your id>/...name.md3`, lower case, at most 63 bytes | none |
| `near` | integer | 32 to 2048: how close a player must be to see an item laid out with the `near` look | 256 |
| `give` | boolean | list the item in the game's Give catalogue | `false` |

The table must name `model`, or `give = true`. Errors: *Invalid field options* (unknown key, wrong
type, or neither `model` nor `give`), *Invalid field model*, *Invalid field near radius*.
`sf.item_define(id, name)` takes no options table.

### `sf.place_model(key, model [, spec])` and `sf.place_point(key [, spec])`

**Side:** client · **Capability:** `ui.scene` · Tracker uses `sf.place_model`. Only in an
`action` event.

`sf.place_model` spec. Unknown keys: *Invalid place spec*; a bad value: *Invalid place &lt;key&gt;*.

| Key | Type | Rule | Default |
|---|---|---|---|
| `scale` | integer | 25 to 400 percent | 100 |
| `pitch`, `yaw`, `roll` | integer | -360 to 360 | 0 |
| `x`, `y`, `z` | integer | -32 to 32 | 0 |
| `fields` | list | see below | none |

`sf.place_point` spec:

| Key | Type | Rule | Default |
|---|---|---|---|
| `beacon` | string | `sense` or `gold` (*Invalid place beacon*) | `gold` |
| `label` | string | 1 to 16 printable characters without `^` `\|` `"` `;` (*Invalid place label*) | none |
| `z` | integer | -32 to 32 | 0 |
| `fields` | list | see below | none |

`fields` is a list of 0 to 6 choices (*Invalid place fields*). Each is a table:

| Key | Rule | Error |
|---|---|---|
| `id` | 1 to 24 of `a-z`, `0-9`, `_`, unique in the list | *Invalid place field id*, *Duplicate place field id* |
| `label` | 1 to 16 printable characters without `^` `\|` `"` `;` | *Invalid place field label* |
| `options` | a list of 2 to 6 strings, each like `label` | *Invalid place field options*, *Invalid place field option* |
| `value` | integer, 1 to the number of options | *Invalid place value* (default 1) |

`model` is a model in your own package as for `sf.field_define` (*Invalid place model*); `key` is 1
to 32 of `a-z`, `0-9`, `_` (*Invalid place key*).

### `sf.voices(group, list)`

**Side:** client · **Capability:** `audio.voices` · Used by Instruments.

`group` is 1 to 4. `list` is a list of entries (keys exactly 1 to n); only the first 32 are played.
Each entry:

| Key | Type | Rule | Default | Error |
|---|---|---|---|---|
| `sound` | string | **required**: a package sound name, 1 to 24 of `a-z`, `0-9`, `_` | | *Invalid sound name* |
| `at` | integer | **required**: 0 or more, on the `sf.voice_clock()` clock (milliseconds) | | *Invalid voice time* |
| `ms` | integer | **required**: 10 to 20000 | | *Invalid voice length* |
| `cents` | integer | -3600 to 3600 | 0 | *Invalid voice pitch* |
| `gain` | integer | 0 to 100 | 100 | *Invalid voice gain* |
| `attack` | integer | 0 to 500 ms | 0 | *Invalid voice attack* |
| `release` | integer | 0 to 2000 ms | 50 | *Invalid voice release* |
| `loop` | boolean | | `false` | *Invalid voice loop* |
| `first_frame`, `end_frame`, `loop_frame` | integer | 0 to 2880000, in 48 kHz frames; `end_frame` 0 is the end of the sound, `loop_frame` 0 is `first_frame` | 0 | *Invalid first frame*, *Invalid end frame*, *Invalid loop frame* |

Any other key is *Invalid voice field*; an entry missing `sound`, `at` or `ms` is *Incomplete voice
entry*. Entries timed more than 100 ms in the past or more than 2000 ms ahead, or whose frame range
does not fit the sound, are dropped without an error.

### Buttons and lists

| Call | Shape |
|---|---|
| `sf.menu(title, buttons)`, `sf.panel(title, lines, buttons)` | 1 to 8 buttons, each `{ id = ..., label = ... }`: `id` 1 to 32 of `a-z`, `0-9`, `_`, unique (*Invalid action id*, *Duplicate action id*); `label` 1 to 60 printable characters without `^`. |
| `sf.list_show(actor, title, rows [, mark])` | `rows`: a list of 1 to 12 strings, keys exactly 1 to n, each 1 to 32 characters (*Invalid list rows*); `mark` 0 to the number of rows (*Invalid list mark*). |
| `sf.ask(actor, id, title, rows)` | `rows`: a list of 1 to 8 strings, each 1 to 40 characters (*Invalid ask rows*). |
| `sf.tell_lines(actor, lines)` | `lines`: a list of 1 to 16 strings, each 1 to 200 characters without `^` `"` `\` (*Invalid tell lines*). |

The text rules for these are in [Limits and budgets](limits.md).

## Named values: single-word arguments

Arguments that take one word from a fixed list. A word not in the list **stops the plugin** with
the error shown, except where the table says it is a refusal.

### Client

| Call | Argument | Words | Default | Error |
|---|---|---|---|---|
| `sf.hud(text [, tone])` | `tone` | `plain`, `accent`, `good`, `bad`, `muted` | `plain` | *Invalid HUD tone* |
| `sf.nearby([range])` | `range` | `whisper`, `say`, `shout` | `say` | *Invalid range* |
| `sf.chat_compose(text [, mode])` | `mode` | `say`, `team` | `say` | *Invalid chat mode* |
| `sf.chat_mark(id, from, to, colour)` | `colour` | a [chat colour](#chat-colours) | | *Invalid colour* |
| `sf.callout(text, colour, anchor [, a, b])` | `colour` | a [chat colour](#chat-colours) | | *Invalid colour* |
| | `anchor` | `chat` (needs `chat.read`; `a` a chat line id, `b` an offset 1 to 383), `hud` (no `a` or `b`), `point` (`a` 0 to 640, `b` 0 to 480) | | *Invalid callout anchor* |
| `sf.attention([mode])` | `mode` | `brief`, `until_focused` | `brief` | *Invalid attention mode* |
| `sf.tool_open(name)` | `name` | `models`, `lights`, `sounds`, `effects`, `screens`, `signs`, `shapes`, `manage` | | **Refusal**: any other word returns `false, "unknown"` |
| `sf.instrument(state, ...)` | `state` | `empty`, `jam`, `contact`, `blind` | | *Invalid instrument state* |
| `sf.instrument_face(face [, readout])` | `face` | `scope`, `fob` | | *Invalid instrument face* |
| `sf.pose_studio(level, bone [, hint])` | `level` | `easy`, `joints`, `gimbal` | | a Lua *bad argument* error |
| `sf.board_view(id, rev, doc, editable [, tool [, colour [, labels]]])` | `tool` | `""` (none), `draw`, `line`, `point`, `pan`, `relief` | none | *Invalid board tool* |
| | `labels` | `""` or `-` (plain), `aurebesh` | plain | *Invalid board labels* |
| `sf.data.*(scope, ...)` | `scope` | `profile`, `map` | | *Invalid data scope* |
| `sf.view_supports(name)` | `name` | see [`sf.view`](#sfviewsettings) | | never: an unknown name returns `false` |

### Server

| Call | Argument | Words | Default | Error |
|---|---|---|---|---|
| `sf.ability_define(id, kind, ...)` | `kind` | `force`, `skill` | | *Invalid ability kind* |
| `sf.ability_motion(id, ms, ease, ...)` | `ease` | `linear`, `out`, `inout`, `out3`, `step` | | *Invalid ability motion ease* |
| `sf.actors_near(actor, radius, kind [, opts])` | `kind` | `any`, `player`, `npc` | | *Invalid actor kind* |
| `sf.actor_cast(actor, name, ms)` | `name` | `push`, `pull`, `hold`, `heal`, `raise`, `trance`, `reach`, or `emote:` followed by 1 to 24 of `a-z`, `0-9`, `_` | | *Invalid cast*. An emote name the game does not list is the refusal `"unknown"`. |
| `sf.combat_watch(actor, on [, what])` | `what` | `hurt`, `dealt` | `hurt` | *Invalid watch kind* |
| `sf.spot_pin(where)`, `sf.npc_place(npc, where)`, `sf.point_capture(peer, where)` | `where` | `here`, `aim` | | *Invalid place* |
| `sf.actor_can(actor, what)` | `what` | `scene`, `npc`, `fade`, `centersay`, `trigger`, `rules` (0.9.1) | | *Invalid director tool* |
| `sf.stamp_drop(actor, file, where [, tag])` | `where` | `aim`, `feet` | | *Invalid stamp place* |
| `sf.use_point_set(..., audience)` | `audience` | `plugin`, `all` | `plugin` for a new point; unchanged for one set again | *Invalid use audience* |
| `sf.roster(kind [, from])` | `kind` | `any`, `player`, `npc` | | *Invalid roster kind* |
| `sf.show_fade(dir [, style])` | `dir` | `in`, `out` | | *Invalid fade direction* |
| | `style` | 1 to 16 of `a-z` | the default fade | *Invalid fade style*; a style the game does not have is the refusal `"unknown"` |
| `sf.show_slate([colour])` | `colour` | six hex digits `rrggbb`, either case | the accent hairline | *Invalid slate colour* |
| `sf.show_clock(verb [, amount])` | `verb` | `advance`, `reduce`, `freeze`, `resume`, `reset`; `amount` 1 to 8 | amount 1 | *Invalid clock verb* |
| `sf.npc_walk(npc, actor [, pace])` | `pace` | `walk`, `run` | `walk` | *Invalid pace* |
| `sf.npc_look(npc, look [, distort])` | `look` | `solid`, `holo`, `cloak`; `distort` 1 to 5, only with `holo` | | *Invalid NPC look*, *Invalid NPC distort* |
| `sf.npc_language(npc [, language])` | `language` | 1 to 30 letters, either case; `none` or `basic` (or `nil`) means Basic | Basic | *Invalid NPC language* |
| `sf.npc_emote(npc, name)` | `name` | 1 to 32 of `a-z`, `0-9`, `_`; `none` stops | | *Invalid emote name*; an unknown emote is the refusal `"unknown"` |
| `sf.chip(actor, slot, label [, tone [, secs]])` | `tone` | `plain`, `accent`, `good`, `bad`, `muted`, or the whole numbers 1 to 5 in that order | `plain` | *Invalid chip tone* |
| `sf.story_read`, `sf.story_write` | `scope` | `scene`, `personal` | | *Invalid story scope* |
| `sf.beacon_set(key, map, x, y, z, kind [, audience])` | `kind` | `sense` (blue motes), `gold` | | *Invalid beacon kind* |
| | `audience` | `plugin` (players using it), `all` | `plugin` | *Invalid beacon audience* |
| `sf.field_issue(peer, id, epoch, serial, recipient)` | `recipient` | `aim`, `self` | | *Invalid recipient mode* |
| `sf.field_layout(id, epoch, map, rows [, rebind])` | each row's anchor kind | `fixed`, `none`, `npc`, `vehicle`, `prop` | | *Invalid field anchor kind* |
| | each row's look | `hidden`, `near`, `shown` | | *Invalid field look* |
| `sf.point_observe(peer, item, map, x, y, z, radius, mode)` | `mode` | `range`, `radar`, `facing`, `both` | | *Invalid observation mode* |
| `sf.anim_hold(peer, id, anim, frame [, mode])` | `mode` | `hold`, `board` | `hold` | *Hold mode must be hold or board* |
| `sf.display_supports(kind)` | `kind` | `board`, `scene` answer `true` | | never: any other word returns `false` |
| `sf.data.*(scope, ...)` | `scope` | `account`, `character`, `server` | | *Invalid data scope* |
| `sf.data.batch(ops)` | each op's verb | `put`, `del` | | *Invalid data batch* |

## Shared vocabularies

### Tones

Two different sets. **HUD tones** are for `sf.hud`, `sf.chip`, marker specs and the `tone` key of
tag and announcement options:

| Word | Number (`sf.chip` only) |
|---|---|
| `plain` | 1 |
| `accent` | 2 |
| `good` | 3 |
| `bad` | 4 |
| `muted` | 5 |

**Scene tones** are for the tone fields of a `ui.scene` document (see [Tones](windows.md#tones)): `accent` (the
server's clan accent), `text`, `field`, `muted`, `notice`, `bad`, `navy`, `holo`, or a colour as six
or eight **upper-case** hex digits, `RRGGBB` or `RRGGBBAA`. HUD-tone words such as `plain` and
`good` are not scene tones.

### Chat colours

For `sf.chat_mark` and `sf.callout`: either one character `0`-`9`, `a`-`z` or `A`-`Z` (one of the
game's colour codes), or `#` followed by exactly six hex digits, either case (`#ff8800`). The chat
box draws line text in colour `7` (white) by default.

### Effect catalogue (`sf.fx_attach`, `sf.fx_update`)

| Key | Names |
|---|---|
| `at` | `chest`, `hand_r`, `hand_l`, `head`, `feet` |
| `sprite` | `orb`, `mote`, `spark`, `ring` |
| `aura` | `calm`, `heal`, `sense`, `energy` |
| `efx` | `hand_haze`, `calm_motes`, `heal_rise`, `sparkle`, `notes` |
| `sound` | `hum_soft`, `hum_deep`, `chime` |
| motion | `orbit=<radius>` or `roam=<radius>`, with `count`, `speed`, and for an orbit `tilt`, `wander` |

`none` clears `sprite`, `aura`, `efx` or `sound`.

### Burst catalogue (`sf.fx_burst`, and `sound` in ability options)

| Key | Names |
|---|---|
| `efx` | `shock`, `ring_out`, `flash`, `sparkle_burst` |
| `sound` | `cast_soft`, `cast_hard`, `scream`, `chime_once` |

### Tag icons

For `icon` in `sf.tag_put`: `arrow`, `star`, `dot`, `ring`, `flag`, `skull`, `hourglass`, `eye`,
`bolt`, `shield`, `heart`, `cross`, `check`, `question`, `exclaim`, `crown`.

### Ability icons

For `icon` in `sf.ability_define`: `generic`, `light`, `heal`, `mend`, `mind`, `beast`, `shield`,
`sense`, `push`, `pull`, `speed`, `jump`, `saber`, `grip`, `lightning`, `rage`, `drain`. These are
not the same list as the tag icons.

### Announcement sounds

For `sound` in `sf.announce`: `chime` (a rising chime, about 1.6 s), `turn` (a short blip), `alert`
(a sensor ping), `soft` (a soft tick), `console` (a console tone).

### Sizes

For `size` in `sf.tag_put`: `small`, `normal`, `large`. The `size` of an effect or burst is a number,
1 to 64.

### Art names

`art=` in effect specs, tag options and ability options names a sprite in your own package's
`atlas.txt` (the same names the sprites of a `ui.scene` document use): 1 to 24 of `a-z`, `0-9`,
`_`. Players who have your plugin installed and turned on draw it from their own copy; everyone
else sees the fallback (the catalogue sprite, the icon, or the text). For `art=`, a package with
no atlas, or no sprite of that name, gets `"unknown"`.

### Other word lists

| List | Words |
|---|---|
| Cast names | `push`, `pull`, `hold`, `heal`, `raise`, `trance`, `reach`, `emote:<name>` |
| Ability sides | `neutral`, `light`, `dark` |
| Ability use | `press`, `toggle`, `passive` |
| Ability and aim targets | `npc`, `player`, `actor` |
| Force marks | `ally`, `enemy` |
| Grade keep | `off`, `red`, `yellow`, `green`, `cyan`, `blue`, `magenta` |
| Beacon kinds | `sense`, `gold` |
| Building tools | `models`, `lights`, `sounds`, `effects`, `screens`, `signs`, `shapes`, `manage` |

### HUD layouts (`sf.hud_layout`)

A HUD layout (capability `ui.hudlayout`, used by Custom HUD) is its own text format, read
tolerantly rather than strictly: an optional `v=1;` first, then parts separated by `;`, each an
element word followed by space-separated `key=value` settings. An unknown element, key or word is
skipped and reported, not an error; a number out of range is brought into range and reported; a
key given twice takes its last value. The layout as a whole is refused, changing nothing, only when
it is longer than 10000 bytes (`"length"`), holds a byte outside printable ASCII or a `^`, `"` or
`\` (`"byte"`), or names a version the game does not read (`"version"`); `sf.hud_layout` also answers
`"editing"` while the HUD editor is open and `"rate"` past 2 a second. The elements and their keys
are many; ask the game for them at run time with `sf.hud_schema()` and `sf.hud_schema(element)`,
and check one with `sf.hud_supports(element, key, value)`. See [HUD layouts](hud-layout.md).

## Index: key to calls

| Key | Calls |
|---|---|
| `a`, `b`, `n`, `m` | `sf.data.put`, `sf.data.batch` (inside `tags`); `sf.data.find` (`where`) |
| `account` | `sf.data.*` options |
| `art` | `sf.fx_attach`, `sf.fx_update`, `sf.tag_put`, `sf.ability_define` |
| `at` | `sf.fx_attach`, `sf.fx_update`, `sf.fx_burst`, `sf.voices` (a time, not a place) |
| `attack`, `release`, `cents`, `gain`, `loop`, `ms`, `first_frame`, `end_frame`, `loop_frame` | `sf.voices` |
| `aura` | `sf.fx_attach`, `sf.fx_update` |
| `beacon` | `sf.place_point` |
| `breathe` | `sf.view` (`grade`, `overlays`) |
| `character` | `sf.data.*` options |
| `color` | `sf.fx_attach`, `sf.fx_update`, `sf.fx_burst` |
| `cone`, `los`, `mark`, `dead` | `sf.actors_near` |
| `count` | `sf.fx_attach`, `sf.fx_update` |
| `efx` | `sf.fx_attach`, `sf.fx_update`, `sf.fx_burst` |
| `fields` | `sf.place_model`, `sf.place_point` |
| `from`, `max`, `nocase` | `sf.find_words` |
| `give`, `model`, `near` | `sf.field_define` |
| `icon` | `sf.tag_put`, `sf.ability_define` |
| `inside` | `sf.find_words` (a word entry) |
| `kind` | `sf.actor_aim` |
| `id`, `label` | buttons of `sf.menu` and `sf.panel`; `label` also `sf.marker_put`, `sf.place_point`; both in place fields |
| `light` | `sf.fx_attach`, `sf.fx_update` |
| `need`, `range`, `target`, `side`, `use` | `sf.ability_define` |
| `orbit`, `roam`, `speed`, `tilt`, `wander` | `sf.fx_attach`, `sf.fx_update` |
| `order`, `page`, `per`, `prefix` | `sf.data.*` options (`prefix` also in `sf.data.find`'s `where`) |
| `pitch`, `yaw`, `roll`, `scale`, `x`, `y` | `sf.place_model` |
| `pulse` | `sf.fx_attach`, `sf.fx_update`; `sf.view` (`edges`, `beings`) |
| `secs` | `sf.fx_attach`, `sf.fx_update`, `sf.tag_put`, `sf.announce` |
| `seconds`, `where`, `to` (a list) | `sf.marker_put` |
| `size` | `sf.fx_attach`, `sf.fx_update`, `sf.fx_burst` (a number); `sf.tag_put` (a word); `sf.view` (`motes`) |
| `sound` | `sf.fx_attach`, `sf.fx_update`, `sf.fx_burst`, `sf.announce`, `sf.ability_define`, `sf.voices` (a package sound) |
| `sprite` | `sf.fx_attach`, `sf.fx_update` |
| `tag` | `sf.actors_near`, `sf.actor_aim`, `sf.ability_define` |
| `tags` | `sf.data.put`, `sf.data.batch` |
| `to` (an actor) | `sf.fx_attach`, `sf.fx_burst` |
| `tone` | `sf.tag_put`, `sf.announce`, `sf.marker_put` |
| `value`, `options` | place fields of `sf.place_model`, `sf.place_point` |
| `version`, `who` | `sf.data.*` options |
| `z` | `sf.place_model`, `sf.place_point` |
| `motion`, `ease_in`, `ease_out`, `stagger`, `grade`, `edges`, `overlays`, `beings`, `motes`, `wave` and their keys | `sf.view` |

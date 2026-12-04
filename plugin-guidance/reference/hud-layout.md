# HUD layouts: the layout document format

A client plugin with the `ui.hudlayout` capability can move, restyle and replace parts of the
player's own HUD by handing the game one line of text, the **layout**, and can open StoryForce's
HUD editor over the game. This page is the whole format for StoryForce 0.9: every part and key,
every range and word, who owns what, what is refused, what is skipped, and worked examples.

The short entries for these calls are in [Interface calls](api/ui.md#the-hud-layout); the
summary of layout options is in [Options](options.md#hud-layouts-sfhud_layout). This page is the
complete reference.

**Contents**

1. [The calls (`ui.hudlayout`)](#the-calls-uihudlayout)
2. [How a layout is written](#how-a-layout-is-written)
3. [Values](#values)
4. [Places, sizes and the screen](#places-sizes-and-the-screen)
5. [Parts and owners](#parts-and-owners)
6. [The elements](#the-elements)
7. [Free blocks](#free-blocks)
8. [HUD readings](#hud-readings)
9. [The HUD editor and styles](#the-hud-editor-and-styles)
10. [Events](#events)
11. [Errors, refusals and what is skipped](#errors-refusals-and-what-is-skipped)
12. [Worked examples](#worked-examples)
13. [Common mistakes](#common-mistakes)

## The calls (`ui.hudlayout`)

`ui.hudlayout` unlocks these, on the client. Custom HUD, which comes with StoryForce, is the one
official plugin that uses it. The screen where the player turns a plugin on says it may
*"Rearrange and restyle your HUD and console, add its own readouts to them, and open the HUD
editor when you choose to."*

Every call here counts as one of the client's **32 calls to the game in one event**, and raises
*Capability not declared* without `ui.hudlayout` in `client_capabilities` and *Too many host
calls in one event* past the 32. A layout is text, never a table; the game reads it and keeps
its own copy. A plugin with only `ui.hudlayout` can **show** HUD readings in free blocks but
cannot **read** them: reading needs the capabilities in [HUD readings](#hud-readings).

### `sf.hud_layout(layout)`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes, and a little
of the event's instruction budget for every 64 bytes · **Rate:** 2 applied layouts a second

Makes this plugin's layout exactly `layout`. Each part it names is taken and set, unless another
plugin holds it; every part this plugin held and no longer names goes back to StoryForce. `""`
gives back everything. Allowed from any event and from the script's first run, which is where a
plugin restores its saved layout.

| Argument | Type | Rules |
|---|---|---|
| `layout` | string | A layout as this page describes, 0 to 10,000 bytes. A number is turned into text first. |

**Returns:** `true, report` when the layout was applied (`report` is `""` when everything was
read as written, else the tokens in [Report tokens](#report-tokens)); or `false, reason`, and
nothing changed.

**Refusals** (`false, reason`; nothing changes, the plugin keeps running):

| Reason | When |
|---|---|
| `"length"` | More than 10,000 bytes; or the game's own written form of the parts it would hold would pass 10,000 bytes (see [The written form](#the-written-form)). |
| `"byte"` | A byte outside printable ASCII (32 to 126), or a `"`, `\` or `^`. |
| `"version"` | A first part `v=N` with `N` other than `1`, or not a number. |
| `"editing"` | The HUD editor is open (any plugin's). You receive `hud_edit("closed")` when it closes: try again then. |
| `"rate"` | Two layouts have already been applied in the last second. |
| `"denied"`, `"refused"`, `"unavailable"` | The game cannot take a layout from this plugin now, or has no HUD layout service. |

Sending the very text this plugin last applied cleanly does no work and answers the same report,
but still counts against the rate. A refused call does not count.

**Errors** (stop the plugin): a table, boolean or function argument
(*bad argument #1 to 'hud_layout' (string expected, got table)*); *Capability not declared*;
*Too many host calls in one event*. **Nothing inside the text is ever an error**: unknown parts,
keys and words are skipped and numbers are brought into range (see
[Errors, refusals and what is skipped](#errors-refusals-and-what-is-skipped)).

`sf.hud_layout()` or `sf.hud_layout(nil)` **reads back** this plugin's own parts as a layout in
[the written form](#the-written-form): `""` when it holds nothing, or `nil, reason` (`"refused"`,
`"unavailable"`). It never shows another plugin's parts.

```lua
local ok, report = sf.hud_layout("v=1;chat x=20 y=300 plate=soft")
if not ok then sf.notice("No HUD change: " .. report) end
```

### `sf.hud_release(part)`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes

Gives one part back to StoryForce; the other plugins with `ui.hudlayout` hear `hud_free`.

| Argument | Type | Rules |
|---|---|---|
| `part` | string | 1 to 15 characters of `a-z` and `0-9`: a part word such as `chat` or `block3`. |

**Returns:** `true` when this plugin held the part (it is StoryForce's again); `false` when it did
not, or there is no such part (`block` alone is not a part); `false, "editing"` when it holds
the part but the HUD editor is open (you receive `hud_edit("closed")` when it closes).

**Errors** (stop the plugin): *Invalid HUD element* (empty, longer than 15, or another
character); no argument, or a table, boolean or function (Lua's "bad argument" message);
*Capability not declared*; *Too many host calls in one event*.

### `sf.hud_owner(part)`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes

Who holds a part. It never names another plugin.

| Argument | Type | Rules |
|---|---|---|
| `part` | string | As `sf.hud_release`. |

**Returns:** `"self"`, `"other"` or `"none"`; or `nil, reason`: `"unknown"` for no such part
(including `block` alone), `"denied"` or `"unavailable"`.

**Errors** (stop the plugin): *Invalid HUD element*; no argument, or a table, boolean or
function; *Capability not declared*; *Too many host calls in one event*.

### `sf.hud_supports(part [, key [, value]])`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes

Whether this game knows a part, a key of it, and a value for that key. Use it to leave out what
an older or newer game would skip.

| Argument | Type | Rules |
|---|---|---|
| `part` | string | A part word, or `block` for every free block (they share their keys). 1 to 15 of `a-z`, `0-9`. |
| `key` | string or nil | Optional: 1 to 24 characters of `a-z`, `0-9` and `_`. |
| `value` | string or nil | Optional, and only with a `key`: 1 to 64 printable characters without `"`, `\`, `^`, `;` or a space. |

**Returns:**

- `true` when the part exists (with a key: the part has it; with a value: the key would take the
  value exactly as written, neither skipped nor brought into range; for `src`: the value names a
  [HUD reading](#hud-readings) this game has);
- `"player"` for a key that exists but only the player sets (see [Player keys](#player-keys)),
  with or without a value;
- `false` otherwise. `input` answers `false` on a game whose engine draws the typing line itself:
  a layout may still name it, and nothing changes;
- `nil, "unavailable"` when the game has no HUD layout service.

The cross-field rules (a chat box's `x + w`, a block's anchored point) are not tested: a value can
answer `true` and still be brought into range beside another key.

**Errors** (stop the plugin): *Invalid HUD element*; *Invalid HUD key* (a bad key, or a value
without a key); *Invalid HUD value*; no `part`, or a table, boolean or function for any argument
(Lua's "bad argument" message); *Capability not declared*; *Too many host calls in one event*.

```lua
if sf.hud_supports("block", "src", "net.ping") == true then
    -- this game has a ping reading for a block to show
end
```

### `sf.hud_schema([part])`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes, and a little
of the event's instruction budget for every 64 bytes it returns

The layout format this game reads, as data, for building a settings screen.

| Argument | Type | Rules |
|---|---|---|
| `part` | string or nil | Optional: a part word or `block`, as `sf.hud_supports`. |

**Returns** without a part: `{ version = 1, elements = { { name =, count = }, ... } }`, 21 entries
in this order: `chat`, `chat2`, `status`, `selector`, `powers`, `crosshair`, `name`, `telemetry`,
`chips`, `radar`, `clock`, `center`, `pickup`, `bubbles`, `console`, `vehicle`, `use`, `plines`,
`plists`, `input` (each `count` 1) and `block` (`count` 24).

With a part: `{ version = 1, element = <part as given>, keys = { ... } }`, one entry per key, in
the order of the tables on this page:

| Field | Type | |
|---|---|---|
| `name` | string | The key. |
| `kind` | string | One of the [value kinds](#values): `"int"`, `"enum"`, `"flag"`, `"text"`, `"colour"`, `"channels"`, `"word"`, `"label"`, `"hex"`, `"path"`. |
| `lo`, `hi` | integers | `int`: its range. `flag`: 0 and 1. `text`, `word`, `label`, `path`: the shortest and longest length. `hex`: 0 and 16777215. `enum`, `colour`, `channels`: the game's internal numbering, of no use to a plugin. |
| `words` | table | The words the key accepts, in order: an `enum`'s words; an `int`'s special words (such as `always` or `0`); a `colour` key's words then `"RRGGBB"`; a `channels` key's channel names. Empty otherwise. |
| `player` | boolean | `true` for a key only the player sets. |

Or `nil, reason`: `"unknown"` for no such part, `"refused"`, `"unavailable"`.

**Errors** (stop the plugin): *Invalid HUD element*; a table, boolean or function argument (Lua's
"bad argument" message); *Capability not declared*; *Too many host calls in one event*.

### `sf.hud_edit([styles])`

**Side:** client · **Capability:** `ui.hudlayout` · **Counts as a host call:** yes, and a little
of the event's instruction budget for the styles' length · **Only from:** `action`

Opens the HUD editor over the game, offering `styles` as ready-made looks. Opening claims
nothing. See [The HUD editor and styles](#the-hud-editor-and-styles) for what the player can do
and what you hear afterwards.

| Argument | Type | Rules |
|---|---|---|
| `styles` | table or nil | Optional: a list of strings `"<part>\|<Name>\|<settings>"` (see [Styles](#styles)). At most 128 are read; more are ignored and reported as `limit:styles`. |

**Returns:** `true, report` when the editor opened (`report` lists styles it could not use, see
[Report tokens](#report-tokens); a bad style never refuses the editor); or `false, reason`.

**Refusals:** `"busy"` while the HUD editor or another of the game's editors, pickers or dialogs
is open, or the screen cannot be taken; `"unavailable"` with no world on screen yet, during a
camera shot or in photo mode; `"denied"`.

**Errors** (stop the plugin): *Dialog requires a menu action* when called from any event but
`action`; *Invalid HUD style* when an entry of the list is not a string; a `styles` argument that
is not a table or nil (Lua's "bad argument" message); *Capability not declared*; *Too many host
calls in one event*.

## How a layout is written

A layout is one line of text: **parts** separated by `;`, each a **part word** followed by
**settings**, `key=value` pairs separated by spaces.

```
v=1;chat x=20 y=300 w=360 plate=soft;crosshair shape=dot size=10;block1 src=self.health form=bar anchor=bl x=20 y=-40
```

- **The version.** The first part may be `v=1`. A layout without it is version 1. Any other
  number refuses the whole layout (`"version"`). A `v=` part anywhere else is skipped
  (`skipped:v`), and so is anything written after `v=1` inside its own part.
- **Parts.** A part starts with its word, exactly as listed in [The elements](#the-elements) and
  [Free blocks](#free-blocks), in lower case: `chat`, `block7`. Spaces before the word are
  ignored. An empty part (`;;`, a `;` at the end, a part of spaces) is ignored. Parts may come in
  any order.
- **Settings.** After the word, one or more spaces, then `key=value` tokens separated by one or
  more spaces. The key runs to the first `=`; the value is the rest of the token, up to the next
  space. A value never holds a space. Keys are lower case and exact.
- **Applied on top of the base.** A key left out keeps the part's **base**, the value StoryForce
  draws it with (the *Default* column in the tables). A part written with no settings is taken
  at its base.
- **Twice.** A part named twice: the second is applied on top of the first. A key given twice in
  a part: the last one wins.
- **Size.** The whole text is at most **10,000 bytes**, of printable ASCII (32 to 126) without
  `"`, `\` or `^`. A real layout is far shorter.
- **No escaping.** There is no way to write `;`, a space or `=` inside a value.

### Counts

| What | At most |
|---|---|
| A layout | 10,000 bytes |
| Parts | 44: the 20 elements and `block1` to `block24`, one of each |
| Layouts per plugin | one: each `sf.hud_layout` replaces the plugin's whole layout |
| Applied layouts | 2 a second per plugin |
| A report | 512 bytes |
| Styles offered to the editor | 128 in all, 8 for one part, 200 bytes each |

### The written form

The game writes layouts back in one form: `sf.hud_layout()` returns it, and so does the
`hud_layout` event. It is not your text:

- it starts `v=1`, and the parts follow in the order of the tables on this page (`chat`, `chat2`,
  ... `input`, then `block1` to `block24`), each key in table order;
- it names only the keys that differ from the part's base, **plus** every key whose base comes
  from the player's own settings (marked *player's* in the tables), so a saved layout does not
  drift when the player changes those settings;
- values are written the game's way: numbers plainly, hexadecimal in upper case, a label's
  spaces as `_`;
- player keys are never written.

`sf.hud_layout("chat x=40")` reads back as `v=1;chat x=40 y=350 w=550 size=65 lines=5 life=10`
for a player with the game's default chat settings. To tell whether your layout changed, compare
it with the text you last sent, not with what you read back.

Because the written form can be longer than your text, the game writes it before it takes
anything, and refuses the layout with `"length"` if that would pass 10,000 bytes. That needs
nearly every part with long labels and image names.

## Values

Each key has one **kind**; `sf.hud_schema` gives it as `kind`. What a value may be, and what
happens when it may not:

| Kind | Written as | A value it cannot take |
|---|---|---|
| `int` | A whole number: an optional `-` and digits (`40`, `-12`, `007`). No `+`, no decimal point. Some `int` keys also take special words, such as `always` or `0`. | Not a number (`3.5`, `+5`, `ten`): skipped. A number out of range: brought to the nearest end, `clamped`. |
| `flag` | `0` or `1`. | Another number: read as `1` if it is not 0, `clamped`. A word (`on`, `true`): skipped. |
| `enum` | One of the key's words, exactly. Some words are numbers (`most=6`, `keep=20`): only those numbers. | Anything else, even a nearby number: skipped. Never clamped. |
| `colour` | One of the key's words, or six hexadecimal digits `RRGGBB` (either case) for any colour. | Skipped. |
| `channels` | `none`, or channel words joined by `,` with no spaces: `ooc,roll,tell`. | An unknown word or an empty item: the key is reported `skipped`, but the known channels in the list are still used. Nothing at all after `=`: skipped. |
| `text` | A style name: 1 to 24 of `A-Z`, `a-z`, `0-9`, with `_` allowed inside (not first or last). The editor shows `_` as a space. | Skipped. |
| `word` | A reading's name: 0 to 31 of `a-z`, `0-9`, `_` and `.`. Empty (`src=`) clears it. | Skipped. |
| `label` | 0 to 23 printable characters without `;`, `=` or a space (and, as everywhere in a layout, no `"`, `\` or `^`). A `_` is shown as a space. Empty clears it. | Skipped. |
| `hex` | Exactly six hexadecimal digits, either case. | Skipped. |
| `path` | An image name: empty, or `<pack>/<name>` with exactly one `/`, each side 1 or more of `a-z`, `0-9`, `_` and `-`, 3 to 47 characters in all, no extension. | Skipped. |

A skipped key keeps the value it had (the base, or an earlier value in the same layout).

## Places, sizes and the screen

**The screen.** Every position and length is in units of a virtual screen **640 wide and 480
tall**, whatever the size of the game window: `0,0` is the top left, `x` grows to the right and
`y` downwards. The game stretches it over the window, as the rest of the HUD.

**Three ways a part is placed:**

| Parts | How |
|---|---|
| `chat`, `chat2` | Absolute: `x` is the left edge, `y` the bottom edge (growing up) or the top edge (growing down). |
| `block1` to `block24` | From an anchor: `anchor` picks one of nine screen points, `x` and `y` move the block from it. See [Free blocks](#free-blocks). |
| Every other element | `place` (where the element has one) picks where it sits; `dx` and `dy` then move it from there. The crosshair's `dx`, `dy` are its offset from the centre of the screen. |

`dx` and `dy` are -640 to 640 and -480 to 480, except: `status`, `selector`, `powers`, `vehicle`
and `crosshair` take -320 to 320 and -240 to 240, and `name` takes `dy` -160 to 160.

**Kept on screen.** However far `dx` and `dy` reach, the game keeps at least 32 units across and
16 down (or all of it, if it is smaller) of what a moved element draws on the screen, nudging it
back as it draws. This holds for every element with `dx` and `dy` but the crosshair, whose offset
cannot leave the screen. The nudge is not part of your text and `sf.hud_layout()` never returns
it; a part the player moves in the editor keeps the place they see. The chat boxes are kept on
screen by their own rules (`x + w` at most 640; a box growing down has `y` at most 460), and a
block's anchored point is kept inside the screen.

**Sizes.** `size` is a percentage for most parts. The exceptions:

| Part | `size` means |
|---|---|
| `chat`, `chat2` | Text scale in hundredths, 40 to 100. |
| `crosshair` | The reticle's size in units, 8 to 64. |
| `powers` | Each icon's size in units, 24 to 56. |
| `radar` | Its width in units, 60 to 200. |
| `bubbles` | The bubble's radius, 8 to 24. |
| `console` | A word: `own`, `console`, `small`, `medium`, `large`. |

**Strength.** `alpha` multiplies what the part draws, in percent. Most parts take 0 to 100; some
keep a floor so they stay readable: `crosshair` 25, `center` and `use` 40, `plines`, `plists` and
`input` 60. The console's `alpha` is `0` (the player's own) or 15 to 100.

### Widescreen

On a 16:9 window one unit across is a third longer on screen than one unit down. In free blocks,
a `ring` is drawn round and an `image` keeps its picture's proportions (see `fit`); every other
form is drawn in units and stretches, so a `w=32 h=32` icon is a third wider than tall on 16:9.
A plugin that also holds `ui.scene` can measure the window with
[`sf.screen()`](windows.md#sfscreen) and narrow `w` to suit.

## Parts and owners

The HUD is made of **44 parts**: the 20 elements and the 24 free blocks. Each part has **at most
one owner**, a running plugin. A part nobody owns draws exactly as StoryForce ships it, with the
player's own settings.

**Taking a part.** `sf.hud_layout` takes every part its text names that is free or already this
plugin's. A part another plugin holds is left alone and reported as `busy:<part>`; the call still
succeeds and the rest of the layout applies. The player can also give a part to your plugin by
changing it in the editor your plugin opened.

**Giving parts back.** A part goes back to StoryForce, at its base, when:

- the plugin's next layout does not name it (`""` gives back everything);
- the plugin calls `sf.hud_release(part)`;
- the player resets it in your plugin's editor;
- the plugin stops for any reason: turned off, an error, a rescan of the plugins, a map change,
  or a restart of the renderer. **A plugin's layout lasts only while it runs**, so set it again
  from the script's first run each time the plugin starts.

When a part comes free, every **other** plugin holding `ui.hudlayout` receives `hud_free` listing
it (never the plugin that let it go). Nothing is announced while the HUD editor is open; the
parts are announced when it closes, to every plugin but the one whose editor it was. The first
plugin to take a free part keeps it: there is no queue and no priority.

**What the player sees.** Nothing on the HUD names the plugin that changed a part. In the HUD
editor, a part another plugin holds cannot be changed: clicking it shows *"&lt;PART&gt; is held
by &lt;plugin name&gt;. Pick another part."* While any running plugin holds `ui.hudlayout`, the
game's Setup also shows its Console Log and Notify pages and the console's customisation rows.

**What the player can undo.** Turning the plugin off gives every part back at once. In the
editor, each part's RESET (REMOVE for a readout, REMOVE IMAGE for an image, REMOVE BOX for the
second chat box) returns it to the StoryForce look, a panel's CANCEL undoes that panel, and
DISCARD undoes the whole visit, including the player's own settings changed in it.

### Player keys

Some keys decide what **other players** see of the player, or ask the server for something, or
decide whether **other plugins'** words are seen at all. They are the player's own: a layout
never reads or writes them, the report says `player:<part>.<key>`, `sf.hud_supports` answers
`"player"`, and `sf.hud_schema` marks them `player = true`. Only the player changes them, in Setup
or the editor.

| Part | Key | What it is |
|---|---|---|
| `crosshair` | `hit` | A hit marker when the player's attack lands. |
| `bubbles` | `mine`, `mychan`, `mylong` | The player's own typing bubble as others see it, and whether it shares their channel and a long message. |
| `plines` | `show` | Whether other plugins' HUD lines show. |
| `plists` | `show` | Whether the server plugins' HUD lists show. |

## The elements

Each table lists every key the element takes in 0.9. **Values** gives the range or the words;
**Default** is the base, the value used when the key is left out. *player's* means the base is
the player's own setting, with the game's default after it.

Every element's `style` key is the same: 1 to 24 characters (see `text` in [Values](#values)),
default `StoryForce` (`Second` for `chat2`). It is the look's name the editor shows (see
[Styles](#styles)); it changes nothing else.

The editor's own name for each element is in brackets.

### `chat` (CHAT BOX)

The chat lines, bottom left.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `x` | 0 to 600 | player's (30) | The box's left edge. |
| `y` | 20 to 480 (to 460 with `grow=down`) | player's (350) | The bottom edge when growing up, the top edge when growing down. |
| `w` | 120 to 640 | player's (550) | The width, the time and channel columns included. `x + w` is at most 640: `w` shrinks, or `x` moves left if `w` cannot. |
| `size` | 40 to 100 | player's (65) | Text scale in hundredths. |
| `lines` | 1 to 12 | player's (5) | Lines shown. |
| `grow` | `up`, `down` | `up` | Which way new lines push the box. |
| `plate` | `off`, `soft`, `solid` | `off` | A backing plate behind the lines. |
| `shadow` | flag | 1 | The text's drop shadow. |
| `stamps` | flag | 0 | The time each line arrived, in a column. |
| `tags` | flag | 0 | Each line's channel (SAY, OOC ...) in a column. |
| `above` | 0 to 2 | 0 | 1: the speaker on their own row above the words; 2: that row centred, without its colon. |
| `gap` | 0 to 12 | 0 | Extra space between two messages. |
| `life` | 2 to 60 | player's (10) | Seconds a line stays. |
| `history` | flag | 0 | With the chat prompt open, show recent lines, faded ones too, and let the wheel and Page Up / Page Down scroll back. |
| `alpha` | 0 to 100 | 100 | Strength. |

### `chat2` (SECOND CHAT BOX)

A second chat box that takes the lines of chosen channels away from the first. It is off until
`channels` names at least one.

The same keys as `chat`, with these defaults: `style` `Second`, `x` 424, `y` 126, `w` 206,
`size` 55, `lines` 6, `grow` `down`, `plate` `soft`, `tags` 1, `life` player's (10), the rest as
`chat`. Only `life` follows the player's settings. One more key:

| Key | Values | Default | What it does |
|---|---|---|---|
| `channels` | `none`, or a comma list of `say`, `me`, `whisper`, `shout`, `ooc`, `com`, `dn`, `npc`, `roll`, `tell`, `team` | `none` | The channels this box shows instead of the chat box: say, emotes, whispers, shouts, OOC, comlink, notes, NPCs, rolls, tells and team. With `none` the box is off and draws nothing. |

### `status` (CHARACTER STATUS)

Health, shield, ammo and Force, in the two bottom corners, with an optional portrait.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `arr` | `sf`, `mirror`, `dossier`, `bar`, `minimal`, `right` | `sf` | The arrangement. `sf` is the two corners. |
| `dx`, `dy` | -320 to 320, -240 to 240 | 0 | Moves the whole unit. |
| `size` | 70 to 130 | 100 | Percent. |
| `plate` | `off`, `soft`, `solid` | `off` | A backing plate. |
| `readout` | `words`, `numbers`, `bars`, `pips` | player's (`words`) | How each reading shows. |
| `captions` | flag | 1 | HEALTH, SHIELD, AMMO, FORCE. |
| `portrait` | `off`, `live`, `icon`, `mono` | `off` | A portrait: the live model, the model's icon, or initials. |
| `ground` | `framed`, `clear` | `framed` | A disc and ring behind the portrait, or none. |
| `shape` | `circle`, `rounded`, `hex`, `diamond` | `circle` | The portrait's shape. |
| `psize` | 32 to 96 | 60 | The portrait's size. |
| `react` | flag | 1 | The portrait's ring takes the health colour. |
| `name` | flag | 0 | The character's name. |
| `rings` | `off`, `halves`, `quadrants`, `concentric` | `off` | Ring gauges round the portrait, in any arrangement. A portrait with rings is always a circle, and initials when `portrait` is `off`. |
| `beside` | flag | 1 | With rings: the arrangement's readouts too; 0: the rings alone, with the portrait and name. |
| `show` | `context`, `always`, `after`, `never` | `context` | When it shows. `context`: as the StoryForce HUD does. |
| `after` | 5 to 60 | 20 | With `show=after`: seconds after the last change. |
| `fadeto` | `gone`, `dim` | `gone` | What a faded unit rests at. |
| `pin` | flag | 1 | Stays up while health or Force is low. |
| `keep` | flag | 0 | The portrait and name never fade. |
| `healthx`, `healthy` | -640 to 640, -480 to 480 | 0 | Moves the health readout alone from where the arrangement puts it. |
| `shieldx`, `shieldy` | as above | 0 | The shield readout. |
| `kitx`, `kity` | as above | 0 | The ammo readout. |
| `forcex`, `forcey` | as above | 0 | The Force readout. |
| `namex`, `namey` | as above | 0 | The name line. |
| `portx`, `porty` | as above | 0 | The portrait with its rings. |
| `alpha` | 0 to 100 | 100 | Strength. |

A readout moved on its own gets its own plate and always stays on the screen.

### `selector` (SELECTOR)

The strip of weapons, Force powers and items the player scrolls through.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `look` | `strip`, `compact`, `arc`, `wheel`, `list`, `single` | `strip` | The shape. |
| `place` | `bottom`, `belowx`, `abovex`, `top` | `bottom` | At the bottom, under the crosshair, over the crosshair, or near the top. |
| `dx`, `dy` | -320 to 320, -240 to 240 | 0 | Moves it from there. |
| `size` | 70 to 130 | 100 | Percent. |
| `side` | 1 to 4 | 3 | Icons either side of the selected one. |
| `names` | `off`, `selected`, `all` | `selected` | Which icons are named. |
| `highlight` | `bigger`, `ring`, `both` | `bigger` | How the selected icon stands out. |
| `backing` | `none`, `soft`, `ring` | `none` | A tile behind each icon. |
| `info` | flag | 0 | Ammo on weapons, levels on Force powers. |
| `empty` | `dim`, `hide` | `dim` | Weapons with no ammo. |
| `stay` | `always`, or 5 to 60 | 14 | Tenths of a second it stays after a scroll; `always` (or `0`) keeps it up. |
| `rest` | `dim`, `selected` | `dim` | With `stay=always`, when not scrolling: dimmed, or the selected icon alone. |
| `loadout` | `off`, `centre`, `corner`, `aim`, `status` | `off` | The selected weapon, power and item always up: centred low on the screen, low on the right, under the aim, or beside the status portrait (above the left corner without one). |
| `alpha` | 0 to 100 | 100 | Strength. |

### `powers` (ACTIVE POWERS)

The icons of the Force powers running now.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `place` | `row`, `aim`, `top`, `portrait`, `right` | `row` | A row above the left corner; a row centred at the aim; a row centred near the top; round the status portrait (the row when there is none); a column down the right edge. |
| `dx`, `dy` | -320 to 320, -240 to 240 | 0 | Moves it from there. |
| `size` | 24 to 56 | 40 | Each icon's size in units. |
| `timer` | `off`, `ring`, `bar` | `off` | The time a power has left. |
| `names` | flag | 0 | Each power's name. |
| `backing` | flag | 0 | A tile behind each icon. |
| `rage` | flag | 1 | The rage recovery icon. |
| `alpha` | 0 to 100 | 100 | Strength. |

### `crosshair` (CROSSHAIR)

The reticle. The name under the aim is its own part, `name`.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `shape` | `1` to `9`, `dot`, `gap`, `ring`, `tee`, `vee` | player's (`1`) | `1` to `9` are the game's crosshair pictures; the others are drawn. |
| `size` | 8 to 64 | player's (24) | In units. |
| `colour` | `art`, `white`, `amber`, `green`, `cyan`, or `RRGGBB` | `art` | `art`: the picture's own white at its own strength; `white` draws it solid. |
| `alpha` | 25 to 100 | 100 | Strength at full. |
| `outline` | flag | 0 | A dark edge for bright ground. |
| `open` | flag | 0 | The arms spread while the player runs. |
| `third` | `aim`, `centre` | player's (`aim`) | In third person: where the shot lands, or the centre of the screen. |
| `dx`, `dy` | -320 to 320, -240 to 240 | player's (0) | Off the centre of the screen. |
| `show` | `context`, `always`, `fight`, `never` | `context` | When it shows. |
| `still` | 1 to 10 | 3 | Seconds still before it fades. |
| `rest` | `gone`, `dim` | `gone` | What a faded reticle rests at. |
| `aim` | 0 to 3000 | player's (500) | Degrees a second of turning that count as aiming. |
| `saber` | `show`, `dot`, `hide` | `show` | While a saber is in hand. |
| `unarmed` | `show`, `hide` | `show` | With the Unarmed slot selected. |
| `react` | `none`, `tint`, `grow`, `brackets` | `none` | While a character is under it. |
| `bar` | flag | 0 | A health bar under it for a target that has one. |
| `hit` | flag | the player's | **Player key**: never read from a layout. |

### `name` (CROSSHAIR NAME)

Who is under the aim, with their FYI note.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `look` | `today`, `plate`, `pill`, `caps`, `card`, `quiet` | `today` | `today` is the StoryForce look. |
| `size` | 50 to 200 | player's (100) | Percent. |
| `colour` | `own`, `white`, `accent` | `own` | `own`: the name's own colours. |
| `edge` | `shadow`, `outline`, `none` | `shadow` | The text's edge. |
| `role` | `off`, `level`, `both` | `off` | A line under the name: their level, and *Directing* while they direct. |
| `for` | `all`, `players` | `all` | `players`: no names on NPCs. |
| `fyi` | `star`, `line`, `icon`, `card`, `off` | player's (`star`) | How their FYI note shows. |
| `open` | `dwell`, `key` | `dwell` | With `fyi=icon`: what opens the note, the aim resting on them or a key the player holds. |
| `dwell` | 250 to 3000 | 1000 | Milliseconds the aim rests before it opens. |
| `long` | `cut`, `two`, `three` | `cut` | A long note: cut at 50 characters, or wrapped to two or three rows. |
| `note` | `grey`, `white`, `name` | `grey` | The note's colour. |
| `typing` | flag | 0 | The note only while the chat prompt is open. |
| `fade` | `today`, `gentle`, `hearing`, `cut`, `none` | `today` | Strength with distance. |
| `after` | `clear`, `fade`, `hold` | `clear` | After the aim leaves them. |
| `place` | `above`, `head`, `below` | `above` | Above the aim, over their head, or under the aim. |
| `dy` | -160 to 160 | 0 | Up or down from there. |
| `shrink` | flag | 0 | With `place=head`: smaller with distance. |
| `dx` | -640 to 640 | 0 | Left or right from there. |
| `alpha` | 0 to 100 | 100 | Strength. |

### `telemetry` (TELEMETRY)

The readings in the top right.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `fps` | flag | player's (0) | Frames a second. |
| `ping` | `always`, `bad`, `off` | `always` | `bad`: only past `pingbad`, whatever `show` says. |
| `maptime` | flag | 1 | The Home Map's in-world clock. |
| `timer` | flag | player's (0) | Time since the map started. |
| `debug` | flag | player's (0) | The snapshot and command counters. |
| `loss` | `off`, `on`, `bad` | `off` | Snapshots lost over the last 64. |
| `clock` | `off`, `24`, `12` | `off` | The computer's clock. |
| `mapname` | flag | 0 | The map's name. |
| `players` | flag | 0 | Players connected. |
| `speed` | flag | 0 | The player's speed across the ground, units a second. |
| `tick` | flag | 0 | The server's frame rate. |
| `rate` | flag | 0 | Snapshots the server held back for the player's rate. |
| `inst` | flag | 0 | The private instance the player is in. |
| `look` | `house`, `strip`, `pills`, `plate`, `bare` | `house` | |
| `size` | 70 to 150 | 100 | Percent. |
| `caps` | `words`, `short` | `words` | Captions as FPS PING ... or FPS MS ... |
| `value` | `field`, `white`, `amber` | `field` | The values' colour. |
| `warn` | flag | 0 | Caution and danger colours near and past a threshold. |
| `show` | `chat`, `always`, `bad`, `never` | `chat` | `bad`: in play only while a reading is bad. |
| `pingbad` | 50 to 999 | 250 | Milliseconds of ping that count as bad. |
| `fpsbad` | 10 to 240 | 30 | Frames a second below which it is bad. |
| `place` | `right`, `left`, `side` | `right` | Top right; top left under the status indicators; the right side above the ammo. |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves it from there. |
| `alpha` | 0 to 100 | 100 | Strength. |

### `chips` (STATUS INDICATORS)

The state tags in the top left.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `dir`, `stunt`, `rec`, `notes`, `lang`, `com`, `fyi`, `kit`, `marks`, `shield`, `plug` | `off`, `chat`, `always` | `always` for `stunt`, `marks`, `shield`, `plug`; `chat` for the rest | One chip each, shown never, with the chat prompt, or always: director, stunt cue, recording, notes channel, language, comlink, FYI, translator / breather / intercept, Force marks, shielded, plugin chips. |
| `restr`, `down`, `cloak`, `inst`, `poss`, `follow`, `auto` | flag | 0 | Extra chips, up while true: cuffed or blindfolded, knocked down, cloaked, in an instance, possessing, following, automove. |
| `look` | `brackets`, `plate`, `pills`, `dots`, `summary`, `stack` | `brackets` | |
| `size` | 70 to 150 | 100 | Percent. |
| `colour` | `own`, `calm`, `roles` | `own` | Their own colours; white words with coloured marks; or tools orange, warnings red, the rest grey. |
| `words` | `full`, `short` | `full` | |
| `show` | `set`, `chat`, `always` | `set` | Each as its own key says; all with the chat prompt; all always. |
| `flash` | flag | 0 | A chip that appears or changes shows for 4 seconds. |
| `most` | `all`, `6`, `3` | `all` | Chips in play; the rest fold into a +N chip. |
| `place` | `left`, `right`, `bottom` | `left` | Top left, top right under the clock, or above HEALTH. |
| `vote` | `overlap`, `room` | `overlap` | `room`: start below a running vote. |
| `keep` | flag | 0 | Hold the line so an arriving chip moves nothing. |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves them from there. |
| `alpha` | 0 to 100 | 100 | Strength. |

### `radar` (RADAR)

The radar in the top right.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `players` | `off`, `team`, `all` | `team` | Which players show. |
| `npcs` | `off`, `hostile`, `all` | `off` | Which NPCs show. |
| `names` | `off`, `near`, `all` | `off` | Names: `near`, the nearest three. |
| `veh` | flag | 1 | Vehicles, their missiles and radar objects. |
| `poi` | flag | 0 | Points of interest. |
| `marks` | flag | 0 | Plugin world markers. |
| `chat` | `off`, `say`, `all` | `off` | The player's chat ranges as rings. |
| `speak` | flag | 0 | A pulse on whoever's chat line just reached the player. |
| `edge` | `drop`, `rim` | `drop` | Past the range: dropped, or kept on the rim. |
| `walls` | `show`, `hide` | `show` | `hide`: only who the player could see. |
| `range` | `map`, `1200`, `4000` | `map` | |
| `look` | `art`, `ring`, `plate`, `strip`, `bare` | `art` | The StoryForce picture, a drawn ring, a square plate, a compass strip, or the blips alone. |
| `north` | flag | 0 | North up instead of heading up. |
| `size` | 60 to 200 | 120 | Across, in units. |
| `ground` | 0 to 100 | 60 | The background's strength. |
| `colours` | `today`, `house`, `shapes` | `today` | |
| `rings` | `off`, `half`, `quarters` | `off` | Range rings. |
| `letters` | `off`, `n`, `all` | `off` | N, or N E S W. |
| `show` | `vehicle`, `always`, `combat`, `chat`, `never` | player's (`vehicle`; `never` when the player turned the radar off) | `vehicle`: in a vehicle or a team game. |
| `alarm` | flag | 0 | Keep the lock and impact alarms while hidden. |
| `place` | `right`, `left`, `ammo`, `health`, `top` | `right` | Top right; top left; low on the right, above the ammo; low on the left, above the health; top centre. |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves it from there. |
| `alpha` | 0 to 100 | 100 | Strength. |

Players and NPCs on foot show only on servers that allow it.

### `clock` (MISSION CLOCK)

The scene's progress clocks a director shows.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `look` | `circles`, `pie`, `bar`, `banner`, `pill`, `gauge` | `circles` | |
| `size` | 70 to 150 | 100 | Percent of every measure. |
| `colour` | `poi`, `orange`, `white`, `state` | `poi` | `state`: one colour each for running, paused, halted and complete. |
| `title` | `full`, `short`, `off` | `full` | `short`: 14 characters. |
| `count` | `off`, `done`, `left` | `off` | `2/5`, or `3 left`, beside the title. |
| `spent` | `dim`, `same`, `gone` | `dim` | Counting down: the spent beats. |
| `pulse` | flag | 1 | The current beat's slow pulse. |
| `word` | flag | 0 | PAUSED, HALTED, COMPLETE under the title. |
| `plate` | flag | 0 | A dark plate edged in the accent colour. |
| `show` | `always`, `chat`, `change`, `never` | `always` | `change`: with the chat prompt, and for `hold` seconds after a beat. |
| `hold` | 2 to 30 | 8 | Seconds, with `show=change`. |
| `camera` | `show`, `hide` | `show` | While a camera shot plays. |
| `flight` | `centre`, `clock`, `off` | `centre` | A new beat's dot flies from the screen centre, rings at the clock alone, or simply appears. |
| `done` | `none`, `flash`, `line`, `fold` | `none` | On completion. |
| `halted` | `dim`, `struck`, `hide` | `dim` | A halted (cancelled) clock. |
| `place` | `right`, `left`, `middle`, `top` | `right` | Top right, top left, right middle, top centre. |
| `lists` | `below`, `beside`, `above` | `below` | Beside the plugins' HUD lists: under them, to their left, or over them. |
| `chat` | `moves`, `holds` | `moves` | When chat opens: follow the telemetry down, or stay below it all the time. |
| `long` | `pill`, `bar` | `pill` | Too tall for its column: shrink to this. |
| `timer` | flag | 1 | A deadline the director set. |
| `clocks` | 1 to 4 | 4 | Clocks shown, the scene's first. |
| `desc` | flag | 1 | The director's description line. |
| `labels` | flag | 1 | The current beat's label. |
| `mover` | flag | 0 | Who moved it last. |
| `scene` | flag | 0 | The scene it belongs to. |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves it from there. |
| `alpha` | 0 to 100 | 100 | Strength. |

### `center` (CENTERSAYS)

A director's centred messages, the game's centre print and their history. Whatever is set, the
player sees every word, in its colour, on its rows, for at least as long as it was sent.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `look` | `today`, `plate`, `band`, `lower`, `banner`, `subtitle`, `toast` | `today` | |
| `size` | 70 to 150 | 100 | Percent. |
| `edge` | `shadow`, `outline`, `soft` | `shadow` | |
| `wrap` | `40`, `52` | `40` | Characters a row; never narrower than the server's. |
| `back` | `light`, `medium`, `strong` | `medium` | The backing's strength. |
| `fade` | `today`, `gentle`, `cut` | `today` | How it fades, inside the time sent. |
| `floor` | `sent`, `reading` | `sent` | `reading`: stay at least as long as it takes to read (only ever longer). |
| `left` | flag | 0 | A time-left hairline under the message. |
| `second` | `replace`, `cross`, `keep` | `replace` | A second message: replaces the first, cross-fades, or keeps the last above it for 3 seconds. |
| `place` | `today`, `higher`, `centre`, `lower`, `top` | `today` | |
| `plook` | `today`, `same` | `today` | The game's own centre print in this look and edge. |
| `kills` | `screen`, `console` | `screen` | Kill and holocron lines. |
| `maptext` | `screen`, `console` | `screen` | A map's own text. |
| `history` | `console`, `chat`, `key` | `console` | Past messages: in the console, with the chat prompt, or while a key is held. |
| `keep` | `5`, `10`, `20` | `10` | Past messages kept. |
| `echo` | `framed`, `off` | `framed` | The console copy. |
| `notes` | flag | 0 | Plugin lines in the history too. |
| `hints` | `same`, `toast`, `subtitle`, `lower` | `same` | Hints and reveals in their own look. |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves it from there. |
| `alpha` | 40 to 100 | 100 | Strength; never below 40. |

### `pickup` (PICKUP NOTICES)

What the player picked up, was given or earned.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `icon` | `stock`, `skin`, `off` | `stock` | `skin`: a weapon skin's own icon. |
| `words` | `none`, `name`, `amount` | `none` | The name, and what it added. |
| `repeats` | `replace`, `merge`, `stack` | `replace` | `merge`: one row with x3. |
| `given` | `off`, `show`, `giver` | `off` | A gift from a director, a trigger or a plugin. |
| `xp` | `off`, `amount`, `reason` | `off` | An XP award. |
| `level` | flag | 0 | A level up. |
| `hilts` | flag | 0 | A placed hilt by its name. |
| `low` | `off`, `line`, `corner`, `aim` | player's (`off`; `line` when the player has the ammo warning on) | The low-ammo warning. |
| `lowat` | `low`, `nearly`, `empty` | `low` | The ammo band it warns from. |
| `click` | flag | 0 | The empty click, once, when it starts. |
| `look` | `today`, `card`, `feed`, `toast`, `pop`, `chat` | `today` | |
| `size` | 70 to 150 | 100 | Percent. |
| `colour` | `calm`, `kind` | `calm` | `kind`: health green, shield blue, ammo amber, XP orange. |
| `pulse` | flag | 1 | The crosshair's swell on a pickup. |
| `place` | `right`, `ammo`, `top`, `aim`, `health` | `right` | On the right; low on the right; top centre; under the aim; low on the left. |
| `stay` | 10 to 100 | 30 | Tenths of a second. |
| `leave` | `fade`, `slide`, `long` | `fade` | How it goes. |
| `most` | 1 to 5 | 1 | Rows; the rest fold into +N more. |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves it from there. |
| `alpha` | 0 to 100 | 100 | Strength. |

### `bubbles` (BUBBLES)

The typing and menu bubbles over other characters' heads. All keys but the last three player
keys are how the player sees everyone's.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `on` | flag | player's (1) | Bubbles at all. |
| `menu` | `same`, `own`, `hide` | player's (`same`) | Someone in a menu: shown as typing, with its own glyph, or not at all. |
| `kinds` | `one`, `per` | `one` | One menu glyph, or one per kind of menu. |
| `away` | `off`, `2`, `5` | `off` | Minutes without input before "zz". |
| `spoke` | `off`, `1`, `3` | `off` | Seconds a "just spoke" mark lingers. |
| `npc` | `show`, `hide` | `show` | An NPC thinking of a reply. |
| `whose` | `all`, `earshot` | `all` | `earshot`: only within the player's say range. |
| `chan` | `off`, `on` | `off` | The channel they type in, when they share it. |
| `long` | `same`, `fuller` | `same` | A fuller bubble for a long message. |
| `look` | `today`, `stock`, `dots`, `balloon`, `pill`, `name` | player's (`today`) | |
| `size` | 8 to 24 | 13 | The bubble's radius. |
| `colour` | `theirs`, `white`, `amber` | player's (`theirs`) | |
| `blend` | `glow`, `flat` | `glow` | |
| `motion` | `still`, `build`, `pulse` | player's (`still`) | |
| `fade` | `today`, `earshot`, `near`, `none` | `today` | Strength with distance. |
| `far` | `world`, `readable` | `world` | `readable`: never smaller than about 24 pixels. |
| `walls` | `hidden`, `faint` | `hidden` | Behind walls; `faint` only where the server allows it. |
| `height` | `today`, `higher`, `beside` | `today` | |
| `own` | `third`, `never`, `chip` | `third` | The player's own bubble: in third person, never, or as a HUD chip. |
| `mine` | `always`, `nomenu`, `never` | the player's | **Player key.** |
| `mychan` | `private`, `share` | the player's | **Player key.** |
| `mylong` | `private`, `share` | the player's | **Player key.** |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves them from where they would draw. |
| `alpha` | 0 to 100 | 100 | Strength. |

### `console` (NOTIFY LINES)

The game console and its notify lines along the top. Every key but `style`, `dx` and `dy` takes
`own` first: the player's own setting in Setup. A layout never changes the player's settings; it
only overrides them while the part is held.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `ground` | `own`, `dark`, `mid`, `light`, `glass`, `terminal`, `log` | `own` | The console's background. |
| `stars` | `own`, `off`, `on` | `own` | |
| `alpha` | `0`, or 15 to 100 | `0` | The console's strength in percent; `0` is the player's own. |
| `ink` | `own`, `white`, `suit` | `own` | White text everywhere, or text that suits the ground. |
| `colour` | `own`, `off`, `kind` | `own` | Colour by kind of line. |
| `tags` | `own`, `off`, `on` | `own` | |
| `lines` | `own`, `0`, `2`, `4`, `6` | `own` | Notify lines shown. |
| `leave` | `own`, `vanish`, `fade` | `own` | How a notify line goes. |
| `shows` | `own`, `nochat`, `game`, `all` | `own` | Which lines are notified. |
| `place` | `own`, `top`, `chips`, `chat`, `centre` | `own` | Where the notify lines sit. |
| `plate` | `own`, `off`, `on` | `own` | A plate behind the notify lines. |
| `size` | `own`, `console`, `small`, `medium`, `large` | `own` | The notify lines' size. |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves the notify lines. |

The console's version line is drawn whatever is set.

### `vehicle` (VEHICLE BOARD)

The rows shown while riding or piloting a vehicle. On a swoop or a tauntaun the rider's own rows
are the status unit's.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `damage` | `off`, `two`, `all`, `diagram` | `two` | The damaged surfaces: the worst two, every one, or a plus of four. |
| `turbo` | `caption`, `row`, `pips`, `off` | `caption` | In the speed caption, its own row, five pips, or not shown. |
| `speed` | `word`, `number`, `both` | `word` | |
| `target` | `ships`, `all`, `off` | `ships` | A target: on vehicles whose rider is hidden, on every ride, or never. |
| `lock` | `silent`, `warn` | `silent` | `warn`: an INCOMING row for a missile homing on the player, which also opens the board. |
| `locking` | flag | 0 | A LOCKING row while the player's own lock builds. |
| `hyper` | flag | 0 | A HYPERSPACE row while the jump runs. |
| `passline` | `ship`, `pilot` | `ship` | A passenger's line: the ship's name or the pilot's. |
| `aboard` | `off`, `count`, `names` | `off` | Who else is aboard. |
| `rider` | `full`, `line`, `hide` | `full` | The player's own rows on a vehicle whose rider shows. |
| `wings` | flag | 0 | Wings and landing gear, when the server sends them. |
| `explode` | flag | 0 | The time until a dying vehicle explodes, when the server sends it. |
| `regen` | flag | 0 | The vehicle shield's recharge, when the server sends it. |
| `look` | `today`, `strip`, `gauges`, `pills`, `bars`, `follow` | `today` | `follow`: the status unit's arrangement picks the look. |
| `size` | 70 to 130 | 100 | Percent. |
| `captions` | flag | 1 | |
| `name` | `hull`, `head`, `off` | `hull` | The vehicle's name: in the hull caption, as a heading with the player's seat, or not shown. |
| `plate` | `off`, `soft`, `solid` | `off` | A backing behind each column, strip or card. |
| `show` | `context`, `always`, `chat` | `context` | `chat`: with the chat prompt (pins and warnings still show). |
| `pin` | `75`, `50`, `never` | `75` | The board stays up below this much hull, in percent. |
| `place` | `stack`, `machine`, `centre` | `stack` | The vehicle's rows above the player's, the vehicle's rows first, or meeting in the centre. |
| `clear` | flag | 0 | The chat box, the pickup notice and the active powers move off the board. |
| `dx`, `dy` | -320 to 320, -240 to 240 | 0 | Moves the board. |
| `alpha` | 0 to 100 | 100 | Strength. |

### `use` (USE PROMPTS)

What the Use key will do here, plugin use points included. Every key applies to every prompt
alike, and none can hide one.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `look` | `today`, `line`, `plate`, `pill`, `quiet` | `today` | `today`: each prompt as it draws without a layout. |
| `size` | 70 to 150 | 100 | Percent. |
| `edge` | `shadow`, `outline` | `shadow` | The text's edge. |
| `key` | `word`, `name`, `cap` | `word` | The control's word, the bound key's name, or that name in a key cap. |
| `words` | `today`, `same`, `short` | `today` | Each prompt's own sentence, one shape for all ("Press Use to ..."), or the key then the action. |
| `place` | `today`, `aim`, `low`, `beside` | `today` | `today`: the aim row and the lower line where they are; `aim`: stacked under the reticle; `low`: stacked down from the lower line; `beside`: to the right of it. |
| `show` | `always`, `context` | `always` | `context`: not while the chat prompt or the console is open. |
| `rest` | `full`, `dim` | `full` | `dim`: a prompt unchanged for 4 seconds eases to 60 %. |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves every prompt. |
| `alpha` | 40 to 100 | 100 | Strength; never below 40. |

### `plines` (PLUGIN LINES)

Other plugins' HUD lines (`sf.hud`) and the server plugins' announcement. They are other
plugins' words, so a layout moves and dresses them and never decides whether they are seen, how
many, or whose they look like: the `plugin <name>` prefix stays in every look.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `look` | `today`, `plate`, `pills`, `card` | `today` | |
| `size` | 80 to 130 | 100 | Percent; the announcement stops growing at 115. |
| `edge` | `shadow`, `outline` | `shadow` | |
| `place` | `top`, `left`, `bottom` | `top` | Centred near the top; down the left under the status indicators; centred low on the screen. |
| `most` | 3 to 5 | 3 | Lines at once: a layout can show more, never fewer. |
| `announce` | `fixed`, `follow` | `fixed` | The announcement in its own place, or under the lines. |
| `show` | `always`, `chat`, `never` | the player's | **Player key.** |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves them. |
| `alpha` | 60 to 100 | 100 | Strength; never below 60. |

### `plists` (PLUGIN LISTS)

The server plugins' HUD lists (`sf.list_show`), in the top-right column.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `look` | `today`, `glass`, `line`, `compact` | `today` | |
| `size` | 80 to 150 | 100 | Percent. |
| `place` | `right`, `left` | `right` | The top-right column, or down the left. |
| `w` | 200 to 320 | 200 | The widest a list grows, in units. |
| `most` | 2 to 4 | 2 | Lists at once. |
| `order` | `new`, `old` | `new` | Which shown list comes first. |
| `stack` | `down`, `beside` | `down` | The next list under the first, or beside it. |
| `mark` | `band`, `bar`, `text` | `band` | How the marked row shows. |
| `show` | `always`, `fold`, `chat`, `never` | the player's | **Player key.** |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves them. |
| `alpha` | 60 to 100 | 100 | Strength; never below 60. |

### `input` (TYPING LINE)

The line the player types chat into (`Say:` and the text). There is no `show` and no colour key:
nothing can hide the line or make one destination look like another.

| Key | Values | Default | What it does |
|---|---|---|---|
| `style` | name | `StoryForce` | The look's name. |
| `place` | `top`, `chat` | `top` | At the top left, as StoryForce draws it; or on the chat box's edge. |
| `w` | `0`, or 120 to 640 | `0` | The whole line, prompt included; `0`: StoryForce's width at the top, the chat box's width on it. |
| `size` | 50 to 150 | 100 | Percent of the font's own size. |
| `font` | `today`, `chat` | `today` | The console's character grid, or the chat box's font. |
| `look` | `today`, `underline`, `plate` | `today` | Bare, a rule under the line, or a dark plate. |
| `prompt` | `full`, `quiet` | `full` | `quiet`: no `Say:` for plain say; every other destination still names itself. |
| `tint` | `text`, `edge`, `both` | `text` | Where the destination's colour goes. |
| `lines` | 1 to 4 | 1 | Rows before it scrolls (1 scrolls sideways). |
| `dx`, `dy` | -640 to 640, -480 to 480 | 0 | Moves it; the whole line stays on the screen. |
| `alpha` | 60 to 100 | 100 | Strength; never below 60. |

On a game whose engine draws the typing line itself, `sf.hud_supports("input")` answers `false`
and these keys change nothing.

## Free blocks

`block1` to `block24` are empty parts a plugin builds its own HUD from. Each draws **one HUD
reading in one form at one place**, or a label, or one of the player's own images. A block draws
nothing until a layout names it. In the editor a block is a READOUT (or an IMAGE).

```
block1 src=self.health form=bar anchor=bl x=20 y=-40 w=120 h=6 colour=health
```

| Key | Kind | Values | Default | What it does |
|---|---|---|---|---|
| `src` | word | a [reading's name](#hud-readings), 0 to 31 characters | empty | What it shows. |
| `form` | enum | `text`, `number`, `bar`, `pips`, `ring`, `icon`, `label`, `image` | `text` | How (below). |
| `anchor` | enum | `tl`, `t`, `tr`, `l`, `c`, `r`, `bl`, `b`, `br` | `tl` | The screen point it hangs from. |
| `x`, `y` | int | -640 to 640, -480 to 480 | 0 | From the anchor. |
| `w`, `h` | int | `0`, or 4 to 640 / 4 to 480 | `0` | Its box; `0`: the form's natural size. |
| `size` | int | 50 to 300 | 100 | Percent: text, icons, natural sizes, images. |
| `colour` | enum | `white`, `accent`, `health`, `force`, `warn`, `own`, `hex` | `white` | `accent`: the server's accent colour. `health`, `force`: the HUD's health or Force colour for the reading's share of its maximum. `warn`: the HUD's warning colour. `own`: white. `hex`: the `rgb` colour. |
| `rgb` | hex | `RRGGBB` | `000000` | The colour, with `colour=hex` only. |
| `plate` | enum | `none`, `plate`, `pill` | `none` | A dark backing a little larger than the box. |
| `alpha` | int | 0 to 100 | 100 | Strength. |
| `show` | enum | `always`, `context`, `chat`, `change` | `always` | When it shows (below). |
| `max` | int | 0 to 32 | 0 | `pips`: how many. `0`: the reading's maximum, at most 10. |
| `label` | label | 0 to 23 characters | empty | `form=label`: the text. Any other form: a small caption above the block. |
| `img` | path | `<pack>/<name>` | empty | `form=image`: which image. |
| `fit` | enum | `keep`, `stretch`, `fill` | `keep` | `form=image` (below). |
| `layer` | enum | `front`, `back` | `front` | `back`: drawn before every HUD element, under the HUD. |
| `under` | int | 0 to 100 | 0 | With a `src`: shown only while the reading is below this percent of its maximum; `0`: always. A reading with no maximum is never below, so the block never shows. Not for `form=label` (below). |
| `zoom` | enum | `auto`, `hide`, `show` | `auto` | In a scope or binoculars. `auto` hides an image and shows any other form. |
| `vehicle` | enum | `auto`, `hide`, `show` | `auto` | While riding or piloting. `auto` as `zoom`. |

### Where a block sits

The nine anchors are the corners, edge midpoints and centre of the 640 x 480 screen:

| `anchor` | Point | | `anchor` | Point | | `anchor` | Point |
|---|---|---|---|---|---|---|---|
| `tl` | 0, 0 | | `t` | 320, 0 | | `tr` | 640, 0 |
| `l` | 0, 240 | | `c` | 320, 240 | | `r` | 640, 240 |
| `bl` | 0, 480 | | `b` | 320, 480 | | `br` | 640, 480 |

The block's point is the anchor plus `x`, `y`, and the game keeps that point on the screen: an
`x` or `y` that would take it off is brought back (`clamped:block1.x`). The box is laid inward
from the point: a left anchor puts its left edge there, a centre one its centre, a right one its
right edge; the same for top, middle and bottom. Text is aligned the same way (left, centred or
right) and centred top to bottom. So `anchor=br x=-12 y=-12` puts the box's bottom-right corner 12
units in from the bottom-right of the screen.

**Natural sizes** (`w` or `h` of `0`), times `size` / 100:

| Form | Width x height |
|---|---|
| `bar` | 100 x 8 |
| `pips` | 60 x 10 |
| `ring`, `icon` | 32 x 32 |
| `text`, `number`, `label` | 80 x 14 |
| `image` | The picture's own pixel size as seen on a 1,080-line screen, so its height in units is its height in pixels x 480 / 1080; never larger than the screen. |

The game does not move a block to keep it clear of other parts.

### Forms

| `form` | Draws |
|---|---|
| `text` | The reading's word (its `text`), or its number when it has none. |
| `number` | `M:SS` when the reading has time left (`ms`); `value/max` when it has a maximum; else `value`. |
| `bar` | A track filled to `value / max` in the block's colour. A reading with no maximum fills it. |
| `pips` | `max` pips (or the reading's maximum, at most 10, at least 1), the first ones lit for the value: scaled to the pip count when the reading's maximum differs from it. |
| `ring` | A round gauge filled to `value / max`, with the number in the middle: `M:SS` with time left, else the value. |
| `icon` | The reading's own picture: the weapon in hand (`self.weapon`), a running power (`power.<name>`), rage recovery (`power.rage_recovery`). Readings without one draw as `text`. |
| `label` | The `label` text alone. It never reads its `src`, so a label block with a `src` and `under` never shows; to warn on a low reading, use `number` or `bar` with a caption. Without a `label` it draws no text (only its plate, if it has one). |
| `image` | The image named by `img` (below). |

A block whose `src` has nothing to show now (no vehicle, no clock, a power not running: see
[HUD readings](#hud-readings)) draws nothing at all, plate and caption included. So does a block
whose `src` this game does not know: the layout reads it without a report token. Ask
`sf.hud_supports("block", "src", name)` first.

### When a block shows

| `show` | |
|---|---|
| `always` | Whenever the HUD is drawn. |
| `context` | Fades with the StoryForce HUD's own readouts: health and shield readings with the health, ammo, weapon and saber style with the ammo, Force and powers with the Force, anything else with whichever is showing. |
| `chat` | Only while the chat prompt is open. |
| `change` | For 3 seconds after the reading changes, then fades out over half a second. A countdown's ticking is not a change; time appearing or running out is. |

Blocks are not drawn while the scoreboard is held up, in a letterbox or title card, a cinematic
camera, at the intermission, in photo mode, or while the HUD editor is open (it draws its own
samples).

### Image blocks

`form=image` draws one of the **player's own** HUD images, by its pack and name:
`img=cockpit/visor`. Players install these themselves (the HUD editor has an ADD IMAGE picker for
them). A plugin package cannot carry them, and no plugin can tell which ones a player has: any
well-formed name is accepted, `sf.hud_supports("block", "img", name)` answers `true` for it, and a
name the player does not have draws nothing and adds no report token.

| `fit` | With an image |
|---|---|
| `keep` | Keeps the picture's shape. With both `w` and `h`, centred inside that box; with one of them, the other follows the shape; with neither, its natural size. |
| `stretch` | Fills `w` x `h` exactly when both are set; otherwise as `keep`. |
| `fill` | Covers the whole screen; `anchor`, `x`, `y`, `w` and `h` are not used. |

`colour=white` (or `own`, which is white) draws the image as it is; any other colour tints it. An image block needs no
`src`; with one, it shows only while that reading has a value (and, with `under`, while it is
low). `layer=back` puts it under the whole HUD, for a cockpit frame or a visor.

## HUD readings

Any of `self.state`, `scene.clocks` and `game.telemetry`, client. No official plugin reads
these; Custom HUD's free blocks show the same readings.

Every reading the game's HUD draws has a name. The same names are a free block's `src`, which
needs only `ui.hudlayout` because the block shows the reading on the player's own screen without
the plugin seeing it. **Reading** one with `sf.hud_value` needs the capability of its group:

| Group | Capability | Readings |
|---|---|---|
| `self` | `self.state` | The player's own status (the followed player's while following). |
| `powers` | `self.state` | The Force powers running now. |
| `vehicle` | `self.state` | The vehicle the player rides or pilots. |
| `clock` | `scene.clocks` | The mission clocks a director shows the player. |
| `net` | `game.telemetry` | Frame rate, ping, packet loss, map and level time. |

Each reading has four fields: `value`, `max` and `ms` (whole numbers within 1,000,000,000 either
way) and `text` (0 to 63 bytes, colour codes removed, no control characters). A field the reading
does not use is `0` or `""`. A reading with **nothing to show now** answers `"none"` (and a block
showing it draws nothing).

| Name | Fields | Nothing to show when |
|---|---|---|
| `self.name` | `text` the name shown; `value` the player's client number | No player on show (free-flying spectator, intermission). |
| `self.health` | `value` the figure, `max` the maximum health, `text` the HUD's word for it | The HUD shows no health row. |
| `self.armor` | `value` the shield, `max` the maximum shield, `text` the HUD's word | No shield row. |
| `self.force` | `value` the Force, `max` the server's Force maximum (100 when it has none), `text` the HUD's word | No Force row. |
| `self.ammo` | `value` the ammunition of the weapon in hand, `max` its maximum (0 for none), `text` the HUD's word | Nothing in hand, or a weapon without ammunition. |
| `self.weapon` | `value` the weapon's number, `text` its name | No player on show. |
| `self.saber_style` | `value` the saber style, `text` the HUD's word | No saber in hand. |
| `self.level` | `value` the character's level | No level. |
| `self.xp` | `value` the XP left to spend, `max` all the character has earned | Following someone, no player on show, or no XP known. |
| `self.speed` | `value` the speed across the ground, `max` the player's normal speed, in units a second | No player on show. |
| `self.instance` | `value` the private instance the player is in, 0 for none | No player on show. |
| `self.cuffed`, `self.blindfolded`, `self.automove` | `value` 1 or 0 | Following someone (these are the player's own only), or no player on show. |
| `self.downed`, `self.cloaked`, `self.director` | `value` 1 or 0 | No player on show. |
| `self.following` | `value` 1 while following someone, `text` their name | No player on show. |
| `power.active` | `value` how many Force powers are running | No player on show. |
| `power.rage_recovery` | `value` 1, `ms` the time left | Not recovering from rage. |
| `power.heal`, `power.jump`, `power.speed`, `power.push`, `power.pull`, `power.mindtrick`, `power.grip`, `power.lightning`, `power.rage`, `power.protect`, `power.absorb`, `power.team_heal`, `power.team_force`, `power.drain`, `power.sight`, `power.saber_offense`, `power.saber_defense`, `power.saber_throw` | `value` its level, `ms` the time left of the player's own timed powers, `text` its name | The power is not running. |
| `vehicle.mounted` | `value` 1 while riding or piloting, else 0 | (answers 0 when not mounted) |
| `vehicle.name` | `text` | Not riding or piloting. |
| `vehicle.hull`, `vehicle.speed` | `value`, `max` and the HUD's word in `text` | Not riding or piloting. |
| `vehicle.shield` | `value`, `max`, `text` | No vehicle, or one without a shield. |
| `vehicle.turbo` | `value` the charge in percent (0 while boosting), `max` 100, `text` `"burning"`, `"ready"` or `""` | No vehicle, or one without a turbo. |
| `vehicle.role` | `value` 0, 1 or 2, `text` `"pilot"`, `"gunner"` or `"passenger"` | Not riding or piloting. |
| `vehicle.target` | `value` the target's percentage, `text` its figures | No target. |
| `vehicle.incoming` | `value` 1 while a missile is homing on the vehicle | Not riding or piloting. |
| `clock1.title` to `clock4.title` | `text` the clock's title. Clock 1 is the scene's clock, 2 to 4 the others | That clock is not shown. |
| `clock1.progress` ... `clock4.progress` | `value` the progress, `max` the beats | That clock is not shown. |
| `clock1.beats` ... `clock4.beats` | `value` the beats | That clock is not shown. |
| `clock1.state` ... `clock4.state` | `value` 0 to 3, `text` `"running"`, `"paused"`, `"complete"` or `"cancelled"` | That clock is not shown. |
| `clock1.deadline` ... `clock4.deadline` | `ms` the time left to its deadline | No clock, or no deadline. |
| `net.fps` | `value` frames a second | Not measured yet. |
| `net.ping` | `value` ping in milliseconds | Playing a demo. |
| `net.loss` | `value` packet loss in percent, `max` 100 | |
| `net.maptime` | `value` the Home Map's clock in minutes of the day, `max` 1440, `text` `"HH:MM"` | No map time is known. |
| `net.leveltime` | `value` seconds since the map started, `text` `"M:SS"` | |

A plugin that also holds `net.service` reads nothing here while its window is neither shown nor
minimised: `sf.hud_value` answers `"not_shown"`.

### `sf.hud_value(name)`

**Side:** client · **Capability:** any of `self.state`, `scene.clocks`, `game.telemetry` ·
**Counts as a host call:** yes

One reading, now.

| Argument | Type | Rules |
|---|---|---|
| `name` | string | 1 to 32 characters of `a-z`, `0-9`, `_` and `.`. |

**Returns:** `{ value =, max =, ms =, text = }` (three integers and a string, as above), or
`nil, reason`.

**Refusals:** `"unknown"` for no such reading; `"denied"` when the plugin lacks the capability of
the reading's group; `"none"` when there is nothing to show now; `"not_shown"` (`net.service`,
above); `"refused"`; `"unavailable"`.

**Errors** (stop the plugin): *Invalid HUD value name*; no argument, or a table, boolean or
function (Lua's "bad argument" message); *Capability not declared* when the manifest has none of
the three capabilities; *Too many host calls in one event*.

```lua
local r = sf.hud_value("self.health")
if r and r.max > 0 and r.value * 4 < r.max then sf.hud("Find cover", "bad") end
```

### `sf.hud_values([group])`

**Side:** client · **Capability:** any of `self.state`, `scene.clocks`, `game.telemetry` ·
**Counts as a host call:** yes, and a little of the event's instruction budget for each name

The names this plugin may read, at most 128, in the game's fixed order: the table's, except that
`self.cuffed`, `self.blindfolded`, `self.downed`, `self.cloaked`, `self.automove`,
`self.director` come in that order, `vehicle.shield` comes between `vehicle.hull` and
`vehicle.speed`, and the clock names go clock by clock (`clock1.title`, `clock1.progress`,
`clock1.beats`, `clock1.state`, `clock1.deadline`, then `clock2.title` and so on).

| Argument | Type | Rules |
|---|---|---|
| `group` | string or nil | Optional: `"self"`, `"powers"`, `"vehicle"`, `"clock"` or `"net"`. |

**Returns:** a list of names, only from the groups the plugin may read (an empty list for a group
it may not), or `nil, "unavailable"`.

**Errors** (stop the plugin): *Invalid HUD value group* for any other string (a number is turned
into text and fails the same way); a table, boolean or function argument; *Capability not
declared*; *Too many host calls in one event*.

## The HUD editor and styles

### The editor

`sf.hud_edit` opens StoryForce's HUD editor over the game, from an `action` (a button or menu
item the player pressed). While it is open:

- the plugin's own window is hidden, and comes back when the editor closes;
- every part has an outline; the player clicks one to open its panel, drags it to move it, uses
  the wheel over it to resize it, steps through its **templates** (your styles, after StoryForce's
  own look) and changes its options, and can add readouts and images in free blocks;
- a part becomes your plugin's the moment the player changes it; opening the editor takes
  nothing. A part another plugin holds shows locked;
- every plugin's `sf.hud_layout`, and its `sf.hud_release` of a part it holds, is refused with
  `"editing"`.

The player ends the visit with **SAVE & CLOSE** (or Enter) or **DISCARD**, which puts everything
back as it was when the editor opened. If what they made would be too long to write, SAVE & CLOSE
keeps the editor open and says so. Esc, or a game menu taking the screen, closes it keeping what
they made; when that is too long, the last layout that could be written is put back instead.

Then your plugin receives, in this order:

1. `hud_layout(layout, report)`, when your plugin's layout is not what it was when the editor
   opened (or could not be kept). **Store `layout`**: it is already in force, and the game does
   not keep it once your plugin stops;
2. `hud_edit("closed")`, always.

The other plugins hear `hud_free` for any of your parts the player reset, and every plugin
refused with `"editing"` while the editor was open also receives `hud_edit("closed")`.

If the plugin stops while its editor is open, the editor closes as DISCARD.

### Styles

A **style** is a ready-made look for one part, offered in the editor as a template:

```
"<part>|<Name>|<settings>"
```

| Field | Rules |
|---|---|
| `part` | A part word: `chat`, `crosshair`, `block3`. Not `block` alone. |
| `Name` | 1 to 24 of `A-Z`, `a-z`, `0-9`, with `_` allowed inside, which the editor shows as a space: `Fight_only`. |
| `settings` | The part's settings, exactly as in a layout. |

The whole string is at most 200 characters. At most 8 styles for one part and 128 in all.

When the player picks a style, the part is set to its base, then the style's settings, and its
`style` key to the style's name. Where the player had put the part stays: its `dx`, `dy`, `x`,
`y` and `w` (where it has them), its `alpha`, the second chat box's `channels` and any status
readout moved on its own are kept, unless the style sets them itself (a style that sets `place`
also resets `dx` and `dy`).

When the editor opens, a part whose `style` key matches one of your style names (in any case)
shows that template as chosen.

A style the game cannot use is left out and reported in `sf.hud_edit`'s report, never refused:
`skipped:style<n>` (the `n`th string, from 1, has no valid part or name, or is over 200
characters), `limit:<part>` (a ninth style for a part), `limit:styles` (past 128), and each
style's own settings tokens (`skipped:chat.bogus`, `clamped:crosshair.size`).

## Events

| Event | Arguments | When |
|---|---|---|
| `hud_layout(layout, report)` | `layout`: this plugin's whole layout in [the written form](#the-written-form), up to 10,000 bytes (the one event argument that may pass 2,048). `report`: `""`, or `"error:length"` when the player's last change could not be kept and `layout` is the last one that could. | The HUD editor your plugin opened closed with your layout changed. |
| `hud_edit(state)` | `state` is always `"closed"`. | The HUD editor your plugin opened closed (after any `hud_layout`); or any HUD editor closed after your `sf.hud_layout` or `sf.hud_release` was refused with `"editing"`. |
| `hud_free(parts)` | `parts`: part words joined by `,`, such as `"chat,block3"`, at most 512 bytes; only parts still free when it is sent. | Parts another plugin held are free. At most 2 a second per plugin; parts freed meanwhile are merged into the next. Never to the plugin that gave them back, nor, for parts freed while the HUD editor was open, to the plugin whose editor it was. |

Each event comes only to a plugin holding `ui.hudlayout`. The full entries are in
[Events](events.md#hud_layoutlayout-report).

## Errors, refusals and what is skipped

### Errors (stop the plugin)

| Error | When |
|---|---|
| *Capability not declared* | No `ui.hudlayout` (or, for `sf.hud_value` and `sf.hud_values`, none of `self.state`, `scene.clocks`, `game.telemetry`). |
| *Too many host calls in one event* | Past the client's 32 calls to the game in one event. |
| *Invalid HUD element* | A part argument that is empty, over 15 characters, or has anything but `a-z` and `0-9`. |
| *Invalid HUD key* | `sf.hud_supports`: a key that is not 1 to 24 of `a-z`, `0-9`, `_`; or a value given without a key. |
| *Invalid HUD value* | `sf.hud_supports`: a value that is empty, over 64 characters, or holds a space, `;`, `"`, `\`, `^` or a non-printable byte. |
| *Dialog requires a menu action* | `sf.hud_edit` from any event but `action`. |
| *Invalid HUD style* | `sf.hud_edit`: an entry of the list that is not a string. |
| *Invalid HUD value name* | `sf.hud_value`: a name that is not 1 to 32 of `a-z`, `0-9`, `_`, `.`. |
| *Invalid HUD value group* | `sf.hud_values`: any string but the five group words. |
| *bad argument #n to '...'* | A table, boolean or function where text is expected, or no argument where one is required (`sf.hud_release`, `sf.hud_owner`, `sf.hud_supports`, `sf.hud_value`); anything but a table or nil for `sf.hud_edit`. |
| *Plugin instruction budget exceeded* | The event ran out of instructions; very long layouts and schemas take a little of them. |

**Nothing written inside a layout or a style is an error.**

### Refusals (returned; the plugin keeps running)

| Call | Reasons |
|---|---|
| `sf.hud_layout(text)` | `"length"`, `"byte"`, `"version"`, `"editing"`, `"rate"`, `"denied"`, `"refused"`, `"unavailable"` (see [the entry](#sfhud_layoutlayout)) |
| `sf.hud_layout()` | `"refused"`, `"unavailable"` |
| `sf.hud_release(part)` | `false`, or `false, "editing"` |
| `sf.hud_owner(part)` | `"unknown"`, `"denied"`, `"unavailable"` |
| `sf.hud_supports(...)` | `false`; `nil, "unavailable"` |
| `sf.hud_schema([part])` | `"unknown"`, `"refused"`, `"unavailable"` |
| `sf.hud_edit([styles])` | `"busy"`, `"unavailable"`, `"denied"` |
| `sf.hud_value(name)` | `"unknown"`, `"denied"`, `"none"`, `"not_shown"`, `"refused"`, `"unavailable"` |
| `sf.hud_values([group])` | `"unavailable"` |

### Report tokens

`sf.hud_layout` and `sf.hud_edit` answer `true` with a **report**: tokens joined by `,`, at most
512 characters of `A-Z`, `a-z`, `0-9`, `_`, `:`, `.` and `,`; `""` when everything was read as
written. Part and key names in a token keep only `A-Z`, `a-z`, `0-9` and `_` (at most 24 each;
`?` when nothing is left).

| Token | Meaning |
|---|---|
| `skipped:<part>` | An unknown part word (`skipped:Chat`, `skipped:block25`); the part is ignored. |
| `skipped:<part>.<key>` | An unknown key; a token without `=` (`skipped:chat.plate`); a token starting with `=` (`skipped:chat.?`); or a value the key cannot take. The key keeps its value. |
| `skipped:v` | A `v=` part that is not first, or anything after `v=1` in its part. |
| `clamped:<part>.<key>` | A number brought into range, or moved by a cross-field rule. |
| `player:<part>.<key>` | A [player key](#player-keys): ignored. |
| `busy:<part>` | Another plugin holds the part: left alone. The rest applied. |
| `skipped:style<n>` | `sf.hud_edit` only: style `n` (from 1) has no valid part or name, or is too long. |
| `limit:<part>` | `sf.hud_edit` only: a ninth style for that part. |
| `limit:styles` | `sf.hud_edit` only: styles past 128. |
| `more` | Always last: the report was cut; more tokens did not fit. |

A report with any `busy:` token means part of your layout is waiting: apply it again when
`hud_free` arrives.

### Dropped or changed without a token

| What | What happens |
|---|---|
| A `src` this game does not have | Read as written; the block draws nothing. |
| A reading with nothing to show now | The block draws nothing, plate and caption included. |
| An `img` the player does not have | The block draws nothing. |
| `form=label` with no `label`; `form=icon` for a reading with no picture | No text (a plate still draws); the reading as `text`. |
| `rgb` without `colour=hex`; `img` and `fit` on another form; `max` on another form; `under` without a `src` | Not used. |
| `form=label` with a `src` and `under` | Never shown: a label does not read its `src`. |
| `chat2` without `channels` | The second box stays off. |
| `input` on a game whose engine draws the typing line | No change. |
| A moved element that would leave the screen | Nudged back as it draws; not in your text. |
| A part named with no settings | Taken, at its base. |
| A `style` name matching no template | Kept as the part's name in the editor. |

## Worked examples

Each of these was run through StoryForce 0.9's own sandbox and its own layout reader. Put the Lua
in `client.lua` and add the capabilities shown to `client_capabilities`.

### 1. A fixed layout from the first run

`client_capabilities=ui.hudlayout,ui.menu`

```lua
local LAYOUT = table.concat({
    "v=1",
    "chat x=20 y=300 w=360 size=60 lines=8 plate=soft stamps=1 life=30",
    "crosshair shape=dot size=10 colour=white outline=1",
    "telemetry show=always look=pills fps=1 ping=bad warn=1",
}, ";")

local ok, why = sf.hud_layout(LAYOUT)
if not ok then
    sf.notice("Quiet HUD could not change the HUD (" .. why .. ").")
elseif why ~= "" then
    sf.notice("Quiet HUD left some settings out: " .. sf.clean(why, 100))
end

return {}
```

The layout is applied while the script first runs, every time the plugin starts, so it is back
after every map change. The chat box moves up and narrows, keeps 8 lines for 30 seconds with
times beside them on a soft plate; the crosshair becomes a small outlined white dot; the
telemetry shows always, as pills, with frame rate and a ping that appears only past 250 ms. Turn
the plugin off and all three go back. The report is `""` for this layout; on a newer game that
renamed a key, the plugin says what was left out instead of failing.

### 2. Readouts in free blocks, sharing the HUD

`client_capabilities=ui.hudlayout`

```lua
local WANT = {
    { src = "self.health", part = "block1 src=self.health form=ring anchor=bl x=24 y=-24 w=40 h=40 colour=health" },
    { src = "net.ping",    part = "block2 src=net.ping form=number anchor=tr x=-12 y=120 label=PING plate=pill show=chat" },
    { src = "self.health", part = "block3 src=self.health form=number label=LOW_HEALTH anchor=c y=60 colour=warn plate=pill under=30 size=140" },
}
local waiting = false   -- a part was busy: try again when one comes free

local function apply()
    local parts = { "v=1" }
    for _, w in ipairs(WANT) do
        if sf.hud_supports("block", "src", w.src) == true then parts[#parts + 1] = w.part end
    end
    local ok, report = sf.hud_layout(table.concat(parts, ";"))
    waiting = false
    if ok then
        for _, tok in ipairs(sf.split(report, ",")) do
            if tok:sub(1, 5) == "busy:" then waiting = true end
        end
    end
end

apply()

return {
    hud_free = function(parts)
        if waiting then apply() end
    end,
}
```

Three readouts, with no reading capability at all: the blocks show the readings on the player's
screen, and the plugin never sees them. A health ring 40 units across sits with its bottom-left
corner 24 units in from the bottom-left of the screen, coloured by how much health is left. The
ping, captioned PING on a pill, hangs from the top right while the chat prompt is open. Below
the centre, the health figure (such as `25/100`) in the warning colour, captioned LOW HEALTH (the
`_` is shown as a space), appears only while health is under 30 % of its maximum. A reading this
game lacks is left out. If another plugin already holds `block2`, the report says `busy:block2`,
the other two blocks still appear, and the plugin tries again when `hud_free` says a part came
free.

### 3. Templates in the editor, saved and restored

`client_capabilities=ui.hudlayout,ui.menu,storage.local`

```lua
local STYLES = {
    "chat|Transcript|plate=solid stamps=1 tags=1 lines=8 size=60 life=30 history=1",
    "chat|Subtitles|plate=soft above=2 x=120 y=392 w=400 size=80 lines=2 life=6",
    "crosshair|Dot|shape=dot size=12 colour=white outline=1",
    "crosshair|Fight_only|shape=dot size=12 colour=white show=fight rest=gone",
    "radar|Compass|look=strip show=always letters=all",
}
local layout = ""      -- what the player made; "" is the StoryForce HUD
local retry = false    -- refused with "editing": try again when the editor closes

local function apply()
    local ok, why = sf.hud_layout(layout)
    retry = not ok and why == "editing"
end

local saved = sf.data.get("profile", "layout")
if type(saved) == "string" then layout = saved end
apply()

return {
    open = function()
        sf.menu("My HUD", {
            { id = "edit", label = "Edit HUD" },
            { id = "reset", label = "Back to the StoryForce HUD" },
        })
    end,
    action = function(id)
        if id == "edit" then
            local ok, why = sf.hud_edit(STYLES)
            if not ok then sf.notice("The HUD editor could not open (" .. why .. ").") end
        elseif id == "reset" then
            layout = ""
            sf.data.put("profile", "layout", layout)
            apply()
        end
    end,
    hud_layout = function(text, report)
        layout = text
        sf.data.put("profile", "layout", text)
        if report == "error:length" then
            sf.notice("Your last change was too long to keep; the one before it is back.")
        end
    end,
    hud_edit = function(state)
        if retry then apply() end
    end,
}
```

OPEN shows a two-item menu. **Edit HUD** opens the editor with two chat box templates (*Transcript*
and *Subtitles*), two crosshair templates (*Dot* and *Fight only*) and a radar one; the player can
also change anything else. When they press SAVE & CLOSE, `hud_layout` hands over the whole
layout, already in force, and the plugin saves it on this computer; the next time the plugin
starts, the first run applies it again. **Back to the StoryForce HUD** gives every part back with
`""`. If another plugin's editor happens to be open when this plugin starts, the layout is
refused with `"editing"` and applied when `hud_edit("closed")` arrives.

### 4. Reading a value

`client_capabilities=game.telemetry,clock.timer,ui.hud`

```lua
local function show()
    local r = sf.hud_value("net.ping")
    if r then
        sf.hud("ping " .. r.value .. " ms", r.value > 150 and "bad" or "muted")
    else
        sf.hud()           -- "none": no ping to show, as in a demo
    end
    sf.timer("ping", 5000)
end

show()

return {
    timer = function(id)
        if id == "ping" then show() end
    end,
}
```

No `ui.hudlayout` here: reading needs only the reading's group capability, `game.telemetry` for
`net.ping`. Every five seconds the plugin's HUD line shows the ping, red past 150 ms. Asking for
`self.health` with this manifest answers `nil, "denied"`.

## Common mistakes

- **Expecting the layout to last.** It ends when the plugin stops, including at every map change.
  Apply it from the script's first run, and save what the editor hands you; the game keeps
  nothing.
- **Not saving `hud_layout`.** The player's work in the editor is in force until the plugin stops,
  then gone unless you stored the `layout` argument.
- **Treating `true` as "all applied".** A layout with a busy part, or with skipped keys, still
  answers `true`. Read the report: `busy:` means wait for `hud_free`.
- **Comparing the read-back with what you sent.** `sf.hud_layout()` and `hud_layout` give the
  [written form](#the-written-form), with every player-setting key added and parts reordered.
- **Upper case.** Part words, keys and words are lower case: `Chat`, `X=10`, `plate=Soft` are
  skipped. Hexadecimal takes either case, and style names and labels keep theirs.
- **A space inside a value.** `label=Low health` reads as `label=Low` and a stray token `health`
  (`skipped:block1.health`). Write `label=Low_health`; the `_` shows as a space.
- **Spaces around `=`.** `x = 40` is three bad tokens. Write `x=40`.
- **A `^` colour code, `"` or `\` anywhere.** The whole layout is refused with `"byte"`.
- **Decimals and plus signs.** `size=62.5` and `x=+5` are skipped. Use whole numbers; in Lua
  build them with `//` or `math.floor`.
- **A number for a word.** `chips most=4`, `console lines=3`, `radar range=2000`: only the listed
  numbers are words; anything else is skipped, not rounded.
- **`flag` words.** `shadow=on` is skipped; write `shadow=1`.
- **`block` alone, `block0`, `block01`, `block25`.** None is a part. Use `block1` to `block24`.
- **A warning label that never shows.** `form=label` with `under` is never drawn; use `number`
  or `bar` with a `label` caption, as example 2 does.
- **A `src` that does not exist.** It is read without complaint and draws nothing. Check with
  `sf.hud_supports("block", "src", name)`.
- **Turning on `chat2` without `channels`.** The second box stays off.
- **A chat box growing down from the bottom.** `grow=down y=470` is clamped to 460; the box's top
  edge is its `y`.
- **Setting a player key.** `crosshair hit=1`, `bubbles mine=never`, `plines show=never` are
  ignored (`player:`). Only the player decides those.
- **Calling `sf.hud_edit` from a timer, a message or the first run.** It stops the plugin with
  *Dialog requires a menu action*; open it from `action`.
- **Hammering `sf.hud_layout`.** Two applied layouts a second; a third answers `"rate"`. Change
  the layout when something changes, not every frame.
- **Ignoring `"editing"`.** While any HUD editor is open nothing can be applied; wait for
  `hud_edit("closed")`.

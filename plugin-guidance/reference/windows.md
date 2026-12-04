# Custom windows: the scene format

A plugin with the `ui.scene` capability draws its own window by handing the game one text
document, the **scene**, that describes everything inside it. This page is the whole format for
StoryForce 0.9: every row and field, every limit, what stops the plugin, and every event a window
raises, with worked examples to start from.

**Contents**

1. [The calls (`ui.scene`)](#the-calls-uiscene)
2. [How a document is written](#how-a-document-is-written)
3. [Size, place and coordinates](#size-place-and-coordinates)
4. [Header rows](#header-rows)
5. [Drawing rows](#drawing-rows)
6. [Flow lines and buttons](#flow-lines-and-buttons)
7. [Widgets (`ui.widgets`)](#widgets-uiwidgets)
8. [Tones, fonts, sprites and art](#tones-fonts-sprites-and-art)
9. [Errors, and what is quietly dropped](#errors-and-what-is-quietly-dropped)
10. [Opening, refreshing and closing](#opening-refreshing-and-closing)
11. [Clicks, events and the keyboard](#clicks-events-and-the-keyboard)
12. [Worked examples](#worked-examples)
13. [Common mistakes](#common-mistakes)
14. [Scene notes (`scene.data`)](#scene-notes-scenedata)

## The calls (`ui.scene`)

`ui.scene` unlocks these, on the client; nine official plugins use it, and
[Text Alerts](../../plugins/text-alerts/) and [Turn Tracker](../../plugins/turn-tracker/) are
the plainest to read.

The game draws the frame of the window (its panel, the title line, the status line and the
`Plugin: <name>` marker, which no plugin can remove or cover) and the plugin describes what goes
inside. You send the **whole** window every time something changes; the game compares it with
the one on screen to animate the difference.

### `sf.scene(document)`

**Side:** client · **Capability:** `ui.scene`, and also `ui.widgets` for a document holding a
`list`, `row`, `slider` row or a toggle or slider segment · **Counts as a host call:** yes

Opens your window, or redraws it in place, from `document`. `sf.scene()` or `sf.scene(nil)`
closes it.

| Argument | Type | Rules |
|---|---|---|
| `document` | string, or nil | A scene document of 1 to 16,384 bytes, written exactly as this page describes. `nil` (or no argument) closes your window. |

**Returns:** `true` when your window is now shown or redrawn (for `nil`: when you had a window
and it is now closed), else `false`. There is no reason string.

**Refusals** (returns `false`; the plugin keeps running):

- the call comes from an event that is not the player's own input (see
  [Opening, refreshing and closing](#opening-refreshing-and-closing)) and you have no window:
  nothing opens;
- the call comes from the player's input, but the player is busy elsewhere (a game menu, the
  chat line, photo mode or another tool has the screen; an open console counts too, except in
  `open`, `command` and `use`, which close it). If your window is minimised, its pill still
  takes the new document;
- your window is minimised and a document with no `mini` rows arrives from an event that is not
  the player's input, or while the player is busy elsewhere: the window closes and you receive
  `close`;
- `sf.scene(nil)` when you have no window.

**Errors** (stop the plugin):

| Error | When |
|---|---|
| *Invalid scene document* | The string is empty, longer than 16,384 bytes, or breaks any rule on this page, however small. |
| *Scene widgets need ui.widgets* | The document holds a `list`, `row`, `slider` row, or an `o` or `r` segment, and the manifest does not declare `ui.widgets`. |
| *Capability not declared* | No `ui.scene` in `client_capabilities`. |
| *Too many host calls in one event* | Past the client's 32 calls to the game in one event. |
| *Out of memory* | The game could not set aside room to read your first document. |
| *bad argument #1 to 'scene' (string expected, got table)* | A table, boolean or function. A number is turned into text and then fails as a document. |

`sf.scene(nil)` sends no `close` event. Opening a window closes your own `sf.panel` or `sf.menu`
window, and `sf.panel` or `sf.menu` closes your scene, without a `close` event either way.

```lua
open = function()
    sf.scene("SCN1\npanel|2400|1000|c\ntitle|HELLO\n" ..
             "txt||200|560|2000|c|2|60|text|Hello there.")
end,
```

### `sf.scene_supports(kind)`

**Side:** client · **Capability:** `ui.scene` · **Counts as a host call:** yes

Says whether the game the player is running knows a row kind. A row kind the game does not know
makes the whole document invalid, which stops the plugin, so a plugin that uses a newer kind can
check first and leave it out.

| Argument | Type | Rules |
|---|---|---|
| `kind` | string | A row name, `console` or `listscale`. |

**Returns:** `true` or `false`. In 0.9 it answers `true` for `panel`, `title`, `sub`, `status`,
`mini`, `spr`, `txt`, `para`, `bar`, `board`, `line`, `seg`, `list`, `row`, `ico`, `rule`,
`slider` and `model`, for `console` (the console style of panel) and for `listscale` (the
optional text scale on a `list`), and `false` for anything else. It does not answer for segment
letters.

**Errors** (stop the plugin): no argument, `nil`, or a table, boolean or function argument (Lua's
"bad argument" message; a number is turned into text); *Capability not declared*; *Too many host
calls in one event*.

Instruments asks `sf.scene_supports("model")` before it adds a model view, and Turn Tracker asks
`sf.scene_supports("listscale")`.

### `sf.screen()`

**Side:** client · **Capability:** `ui.scene` · **Counts as a host call:** yes

The game window's size in pixels, from any event. A scene is drawn on a stretched 640 x 480
screen, so use this when something must look square (see
[Widescreen](#widescreen)).

**Returns:** two integers `w, h` from 1 to 16,384, or `nil` when the game cannot tell.

**Errors** (stop the plugin): *Capability not declared*; *Too many host calls in one event*.

```lua
local W, H = sf.screen()
if W then
    local tall = 400                                   -- tenths, measured down the screen
    local wide = tall * 6400 * H // (4800 * W)         -- the same length across: 300 at 1920 x 1080
end
```

## How a document is written

A document is plain text: **rows** separated by a newline (`"\n"`), and **fields** inside a
row separated by `|`.

```
SCN1
panel|2400|1200|c
title|HELLO
txt||200|560|2000|c|2|60|text|Hello from a custom window.
```

- Row 1 is exactly `SCN1`. Row 2 is exactly one `panel` row. Every other row may come in any
  order, except that a `line`'s segments, and a `list`'s rows, follow it directly (see below).
- No empty rows, no `"\r"` anywhere (so no Windows line endings), and at most one newline at
  the very end.
- Every row has exactly its number of fields; an optional field at the end is either present or
  absent, never empty unless that field allows empty.
- There is no escaping. `|` and `^` can never appear inside a field, and nothing outside
  printable ASCII can appear anywhere.
- The whole document is 1 to 16,384 bytes.

### Field types

| Type | Rule |
|---|---|
| **number** | A whole number written plainly: digits only, no sign, no decimal point, no leading zero (`0` itself is fine). `600` is valid; `0600`, `-6`, `600.0` and `6e2` are not. |
| **text** | 1 to N bytes of printable ASCII (32 to 126) without `\|` or `^`, not starting or ending with a space. |
| **text or empty** | As text, or nothing at all (the field is empty). Only the fields marked so may be empty. |
| **key** | Empty, or 1 to 16 of `a-z`, `0-9` and `_`. Elements sharing a key move together (see [Keys](#keys-sliding-and-fading)). |
| **action** | Empty, or 1 to 32 of `a-z`, `0-9` and `_`. A click sends it to your `action` event. Where it says *required*, it may not be empty. |
| **tone** | A colour name or hex colour: see [Tones](#tones). |
| **sprite** | 1 to 24 of `a-z`, `0-9` and `_`: see [Sprites and art](#sprites-and-art). |
| **flag** | `0` or `1`. |

**Making text safe.** [`sf.clean(text [, max])`](api/core.md#sfcleantext--max) turns a string
or number into valid text of at most `max` bytes (96 when left out; more than 480 counts as 480):
bytes outside 32 to 126, `|` and `^` become spaces, runs of spaces collapse, and the ends are
trimmed. Any other type of `text` stops the plugin with *Invalid clean text*. It can return `""`,
which is **not** valid where text is required, so check it. Run every piece of text you did not
write yourself (player names, server messages, saved data) through it.

**Numbers from Lua.** `1200 / 2` is the float `600.0` and writes as `600.0`, which is invalid.
Use `//` on whole numbers, or `math.floor`, which both give `600`.

### Limits

| What | At most |
|---|---|
| The whole document | 16,384 bytes |
| `spr`, `txt`, `bar`, `ico` and `rule` rows together | 256 |
| `para` rows | 8 |
| `line` rows | 32 |
| `seg` rows, across all lines | 192 |
| `mini` rows | 6 |
| `list` rows (`ui.widgets`) | 4 |
| `row` rows, across all lists (`ui.widgets`) | 256 |
| `slider` rows (`ui.widgets`) | 8 |
| `model` rows | 2 |
| `title`, `sub`, `status`, `board` | 1 each |

## Size, place and coordinates

Every position and size is in **tenths of a unit** of a virtual screen 640 units wide and 480
tall, so the whole screen is 6,400 x 4,800 tenths. All of them are **panel-local**: `0|0` is the
top-left corner of your window.

Every rectangle must lie inside the panel: `x + w` at most the panel's `w`, and `y + h` at most
its `h`. That holds for `spr`, `txt` (with `h` counted as 0), `para`, `bar`, `ico`, `rule`,
`model`, `board`, `line`, `list` and `slider` rows; one outside the panel makes the document
invalid. Segments are the exception: they are laid out by the game, and one that does not fit is
not drawn (see [Flow lines](#flow-lines-and-buttons)).

### The panel and where it sits

The panel is `w / 10` by `h / 10` units, always centred top to bottom. With anchor `r` its right
edge is 18 units from the right of the screen, with `l` its left edge is 18 units from the left,
and with `c` it is centred.

**The menu style** (four fields in the `panel` row) is the game's menu look: a rounded panel with
the server's accent colour, and the game's own lines drawn at fixed places, in tenths:

| What the game draws | Where | |
|---|---|---|
| `+++  TITLE  +++` | top at 50, centred | Only with a `title` row. |
| A divider | at 270, 20 tall | With a `title` or a `sub`. |
| The subtitle | top at 320, centred | Only with a `sub` row. |
| **Your content** | **from 480 down** | When there is a title or subtitle; without either, from the top. |
| The status line | top at `h - 460`, centred | Only with a `status` row. Keep that row clear. |
| `Plugin: <your plugin's name>` | top at `h - 130`, ending 220 from the right edge | Always, drawn over your content. Keep the bottom-right corner clear. |

The title, subtitle and status line are cut with "..." to fit the panel less 80 tenths at each
side. A row of buttons along the bottom sits well at `y = h - 320`, 240 tall, as Text Alerts'
CLOSE does.

**The console style** (`panel|<w>|<h>|<anchor>|console`) is a dark glass slab with hairline
edges and bracketed corners. It may be as large as the whole screen. The game draws a
**title strip** 130 tenths tall across the top, holding the title, the subtitle, the status (in
its tone, at the right), the `Plugin:` marker and the window's own **close** button, plus a
**minimise** button when the document has `mini` rows. Put your content at `y` of 130 or more:
anything under the strip is hidden and takes no clicks. Named tones take the console's palette,
and buttons, toggles, sliders and lists take its flat, hairline look. Holo Table is drawn this
way.

| Style | `w` | `h` |
|---|---|---|
| Menu | 1,200 to 6,000 | 400 to 4,400 |
| Console | 1,200 to 6,400 | 400 to 4,800 |

`panel|6400|4800|c|console` fills the screen.

### Widescreen

The 640 x 480 screen is stretched over the game window, as the menus are. On a 16:9 window a unit
across is a third longer on screen than a unit down, so a `spr` 400 by 400 tenths is wider than it
is tall. Icons (`ico`) and the tick boxes in list rows keep their proportions by themselves; for
anything else that must look square, measure the window with [`sf.screen()`](#sfscreen) and
narrow the width as the example there does.

## Header rows

### `panel`: the window

`panel|<w>|<h>|<anchor>[|console]`, row 2, exactly once.

| Field | Type | Rules |
|---|---|---|
| `w` | number | Width: 1,200 to 6,000 tenths (console 1,200 to 6,400). |
| `h` | number | Height: 400 to 4,400 tenths (console 400 to 4,800). |
| `anchor` | letter | `r` right, `c` centre or `l` left. |
| `console` | optional | Exactly the word `console` for the console style; leave the field out for the menu style. |

### `title`, `sub` and `status`

| Row | Fields | Rules |
|---|---|---|
| `title\|<text>` | text, 1 to 40 bytes | At most once. The game adds the `+++` either side (menu style). |
| `sub\|<text>` | text, 1 to 96 bytes | At most once. A subtitle, in a softer colour. |
| `status\|<tone>\|<text>` | tone; text, 1 to 96 bytes | At most once. A line in its tone near the bottom (menu style) or at the right of the title strip (console). |

### `mini`: what the minimised pill shows

`mini|<tone>|<big>|<text>`, up to 6 rows.

| Field | Type | Rules |
|---|---|---|
| `tone` | tone | The segment's colour. |
| `big` | flag | `1` draws it in the big title font, `0` in the body font. |
| `text` | text | 1 to 24 bytes. |

A document with **any** `mini` row can be **minimised**: instead of closing, the window shrinks
to a pill at the top right of the screen holding the `mini` segments in order, then the key the
player bound to open your plugin, in brackets. The pill takes no clicks. See
[Opening, refreshing and closing](#opening-refreshing-and-closing).

## Drawing rows

`spr`, `txt`, `bar`, `ico` and `rule` rows are drawn in document order, a later one over an
earlier one. After them come all the paragraphs, then model views, lists, `slider` rows and
lines, in that order. Over everything the game draws your board, if the window has one, and
last its own `Plugin:` marker (or the console's title strip), icon hints and slider value
bubbles.

### `spr`: a sprite, a plate or a picture button

`spr|<key>|<x>|<y>|<w>|<h>|<sprite>|<tone>|<action>|<flags>`

| Field | Type | Rules |
|---|---|---|
| `key` | key | Optional. |
| `x`, `y` | number | 0 to 6,400; the rectangle inside the panel. |
| `w`, `h` | number | 1 to 6,400. |
| `sprite` | sprite | `white` for a plain rectangle, or a name from your art. |
| `tone` | tone | Tints the sprite (`text` shows art as drawn); the colour of a `white` rectangle. |
| `action` | action | Empty: not clickable. Otherwise a click sends `action(<action>, "")`. |
| `flags` | letters | Empty, `h`, `d` or `hd` (in that order). `h`: lifts 2 units under the pointer when clickable. `d`: dimmed to 40 % and not clickable. |

A clickable `white` sprite with a label drawn over it is the usual way to make a button of any
size: Turn Tracker draws all its buttons this way. A clickable sprite in a fully clear tone
(`FFFFFF00`) draws nothing but still takes clicks: Turn Tracker's tabs are a clear sprite under
a `txt` label.

### `txt`: one line of text

`txt|<key>|<x>|<y>|<w>|<align>|<font>|<scale>|<tone>|<text>`

| Field | Type | Rules |
|---|---|---|
| `key` | key | Optional. |
| `x`, `y` | number | `y` is the top of the text. `x + w` at most the panel's `w`, `y` at most its `h`. |
| `w` | number | 1 to 6,400: the width the text is aligned in. |
| `align` | letter | `l`, `c` or `r` within `w`. |
| `font` | number | 1 to 4 (see [Fonts](#fonts)). |
| `scale` | number | 30 to 200: text size in percent. |
| `tone` | tone | |
| `text` | text | 1 to 96 bytes. |

Text is **not** cut to `w`: a line wider than its box runs past it, even past the panel's edge.
Use `para` for anything that may be long.

### `para`: a wrapped paragraph

`para|<key>|<x>|<y>|<w>|<h>|<align>|<font>|<scale>|<tone>|<text>`, at most 8, not counted with
the 256 elements.

| Field | Type | Rules |
|---|---|---|
| `key` | key | Optional. |
| `x`, `y`, `w`, `h` | number | The box, inside the panel; `w`, `h` at least 1. |
| `align` | letter | `l`, `c` or `r`, for each row. |
| `font`, `scale`, `tone` | | As for `txt`. |
| `text` | text | 1 to 480 bytes. `sf.clean(text, 480)` fits it. |

The game wraps the text by words inside `w` (a word wider than the box is broken), rows 1.2 times
the font's height apart, top row first. Rows that do not fit inside `h` are not drawn, and the
last row drawn then ends in "...". Paragraphs are drawn after the elements above and before
lists, sliders and lines.

### `bar`: a gauge or a countdown

`bar|<x>|<y>|<w>|<h>|<value>|<total>|<run>`

| Field | Type | Rules |
|---|---|---|
| `x`, `y`, `w`, `h` | number | Inside the panel. |
| `value` | number | 0 to `total`. |
| `total` | number | 1 to 36,000. |
| `run` | flag | `0`: a still gauge filled `value / total`. `1`: a countdown, `value` and `total` in tenths of a second, emptying in real time from the moment the document arrives. |

A bar has no key and no tone: the game fills it in the accent colour (cyan in the console style).
A running bar that comes back in the next document with the same `x`, `y`, `w`, `h` and `total`
keeps counting from where it is when its `value` is no lower than what the bar shows now and at
most 10 above it, or when the document was built for the player's own input and repeats the last
`value`. Anything else
starts the countdown again from the new `value`. To restart one on purpose, change its rectangle
or `total`. Pazaak and Classic Sabacc times turns this way.

### `ico`: an icon button

`ico|<key>|<x>|<y>|<w>|<h>|<sprite>|<tone>|<action>|<state>|<hint>`, valid in both styles.

| Field | Type | Rules |
|---|---|---|
| `key` | key | Optional. |
| `x`, `y`, `w`, `h` | number | The plate, inside the panel. |
| `sprite` | sprite | Drawn centred in the plate, as large as fits inside a margin of a fifth of its shorter side, in the sprite's own proportions on screen. |
| `tone` | tone | Tints the sprite. |
| `action` | action | Empty: an indicator that never takes clicks. Otherwise a click sends `action(<action>, "")`. |
| `state` | letter | `n` normal, `a` active (drawn latched, on an accent-coloured plate), `d` disabled (faded, not clickable). |
| `hint` | text or empty | Up to 48 bytes, shown in a tag beside the icon once the pointer rests on it for a moment (disabled icons too). |

### `rule`: a hairline

`rule|<x>|<y>|<len>|<orient>|<tone>`, one screen pixel thick.

| Field | Type | Rules |
|---|---|---|
| `x`, `y` | number | The start. |
| `len` | number | 1 to 6,400. |
| `orient` | letter | `h` runs right to `x + len` (at most the panel's `w`, and `y` less than its `h`); `v` runs down to `y + len` (at most its `h`, and `x` less than its `w`). |
| `tone` | tone | |

### `model`: a turning 3D model

`model|<x>|<y>|<w>|<h>|<model>|<yaw>|<flags>`, at most 2. Instruments shows its instruments
this way.

| Field | Type | Rules |
|---|---|---|
| `x`, `y`, `w`, `h` | number | Inside the panel; `w` and `h` at least 200. |
| `model` | path | An installed model: `models/` ... `.md3`, 12 to 63 bytes of `A-Z`, `a-z`, `0-9`, `_`, `-`, `.` and `/`, with no `..`, `/.` or `//`. |
| `yaw` | number | 0 to 359: the degrees it is turned when the document arrives. |
| `flags` | letters | Empty, or `s` to turn slowly on its own. |

The game frames the model to fit the box, seen from a little above and lit like a menu preview,
over nothing: draw a plate under it with a `spr` if you want one. Dragging inside the box turns it
and sends nothing. Its turn is kept while later documents carry the same model and yaw in the same
place in the order. A model that will not load draws nothing, and plugin windows together load at
most 32 different models on one map; past that a new one draws nothing. Model views are drawn after
paragraphs and before lists.

### `board`: room for your board

`board|<x>|<y>|<w>|<h>`, at most once. With `ui.board`, the game draws your plugin's board in
this rectangle, and the pointer inside it belongs to the board. `w` and `h` are 400 to 6,400 and
the rectangle lies inside the panel. While your window is up, your board is shown only there: a
document without a `board` row closes it. Holo Table works this way.

## Flow lines and buttons

A `line` is a row of the window that the game lays out for you, left to right. Its **segments**
(`seg` rows) follow it directly, one after another; a `seg` anywhere else, even after another row
that comes between, makes the document invalid. A `line` with no segments is allowed and draws
nothing.

### `line`

`line|<x>|<y>|<w>|<h>`: the row's box, inside the panel, `w` and `h` at least 1. Segments are
centred top to bottom in `h`, and a button's or toggle's clickable area is the whole height.

The game gives each segment its own natural width, then shares what is left of `w` among the `f`
segments. A segment that would start past the line's right end, or end past the panel's right
edge, is **not drawn and takes no clicks**; the plugin does not stop. There is no call that
measures text, so leave room to spare and let `f` segments take up the difference.

### Segments

| Segment | Fields | Width | What it is |
|---|---|---|---|
| `seg\|t\|<font>\|<scale>\|<tone>\|<text>` | font 1 to 4, scale 30 to 200, tone, text 1 to 96 bytes | the text's | Text. |
| `seg\|s\|<sprite>\|<w>\|<h>\|<tone>` | sprite, `w` and `h` 1 to 6,400, tone | `w` | A sprite, centred top to bottom. |
| `seg\|g\|<w>` | `w` 1 to 6,400 | `w` | A fixed gap. |
| `seg\|f\|<tone>` | tone | a share of the spare width | A hairline across the spare width. With a fully clear tone such as `00000000` it is an invisible spring: one either side of a button centres it. An `accent` hairline is drawn at 40 %. |
| `seg\|b\|<action>\|<style>\|<enabled>\|<label>` | action, `p` or `m`, flag, text 1 to 24 bytes | the label's, plus 6 units each side | A button: `p` primary (accent), `m` muted. Disabled (`0`) buttons are faded and take no clicks; a button with an empty action is drawn but never takes clicks. A click sends `action(<action>, "")`. |
| `seg\|o\|...` | | | A toggle: see [Widgets](#widgets-uiwidgets). |
| `seg\|r\|...` | | | A slider: see [Widgets](#widgets-uiwidgets). |

Buttons are drawn at one size (the body font at 75 %, 42 % in the console style). For a smaller
or larger button, draw a clickable `spr` with a `txt` label over it.

## Widgets (`ui.widgets`)

`ui.widgets` is a client capability with no function of its own: it lets `sf.scene` accept lists,
toggles and sliders. Without it, a document holding one stops the plugin with *Scene widgets need
ui.widgets*. Text Alerts, Turn Tracker, Tracker, Instruments, Average Heighterizer and Holo Table
use it.

### `seg|o`: a toggle switch

`seg|o|<action>|<on>|<enabled>|<label>`, inside a line.

| Field | Type | Rules |
|---|---|---|
| `action` | action, required | 1 to 32 bytes. |
| `on` | flag | `1` on, `0` off. |
| `enabled` | flag | `0`: faded and takes no clicks. |
| `label` | text or empty | Up to 24 bytes after the switch. Put a longer label in a `t` segment. |

A click flips the switch on screen at once and sends `action(<action>, "on")` or
`action(<action>, "off")`, the **new** state. Your next document decides from then on, so keep
your own copy of the state and send it back.

### `seg|r`: a slider in a line

`seg|r|<action>|<value>|<min>|<max>|<step>|<enabled>|<w>`

| Field | Type | Rules |
|---|---|---|
| `action` | action, required | 1 to 32 bytes. |
| `min`, `max` | number | 0 to 1,000,000, `min` less than `max`. |
| `step` | number | 1 to `max - min`. |
| `value` | number | `min` to `max`. |
| `enabled` | flag | `0`: faded and takes no clicks. |
| `w` | number | Its width: 300 to 6,400 tenths. |

A press jumps to the pointer and drags. Values snap to `min + k * step`, and `max` can always be
reached. The value shows in a bubble above the thumb only while it is hovered or dragged, so draw
your own label for it. On release, if the value differs from the one shown when the drag began,
the slider keeps the new value on screen and sends `action(<action>, "<value>")`.

### `slider`: a slider row of its own

`slider|<key>|<x>|<y>|<w>|<h>|<orient>|<action>|<value>|<min>|<max>|<step>|<enabled>|<ticks>|<flags>[|<bias>]`,
at most 8, valid in both styles, drawn after lists.

| Field | Type | Rules |
|---|---|---|
| `key` | key | Optional; it does not slide with key groups. |
| `x`, `y`, `w`, `h` | number | Inside the panel. The long side (`w` for `h`, `h` for `v`) at least 300, the short side at least 60. |
| `orient` | letter | `h`: minimum at the left. `v`: minimum at the **bottom**. |
| `action` | action, required | 1 to 32 bytes. |
| `value`, `min`, `max`, `step`, `enabled` | | As for `seg\|r`. |
| `ticks` | numbers or empty | Up to 8 values between `min` and `max`, comma-separated (`0,50,100`): a tick mark at each. |
| `flags` | letters | Empty, `l`, `v` or `lv` (in that order). `l` (live): also reports while dragging, at most every 200 ms and only when the value changed. `v`: the value is always shown, at the right end of an `h` slider or the bottom of a `v` one (else only while hovered or dragged). |
| `bias` | number | Optional, 0 to 1,000,000 (0 when left out). The value **shown** is `value - bias`, so a range that includes negative numbers can read true while every number in the row stays 0 or more. Reports carry the raw value. |

It reports exactly like `seg|r`: `action(<action>, "<value>")`, every report meaning "the value
is now this".

### `list` and `row`: a scrolling list

```
list|<key>|<x>|<y>|<w>|<h>|<rowh>|<selected>|<show>|<rev>[|<scale>]
row|<tone>|<text>|<right>|<action1>|<label1>|<action2>|<label2>[|<check>]
```

A list's rows follow it directly, one `row` per line; a `row` anywhere else makes the document
invalid. A list may have no rows. At most 4 lists and 256 rows in all.

| `list` field | Type | Rules |
|---|---|---|
| `key` | name | Required: 1 to 16 of `a-z`, `0-9`, `_`; different for each list; not `row`, and not starting `host_`. It is the action a row click sends. |
| `x`, `y`, `w`, `h` | number | The box, inside the panel; `w` at least 600, `h` at least `rowh`. |
| `rowh` | number | Row height, 120 to 600. `h / rowh` rows show at once (rounded down). |
| `selected` | number | 0 for none, or a row of this list (1 = the first) to draw selected. |
| `show` | number | 0, or a row of this list to scroll into view (see below). |
| `rev` | number | 0 to 999,999,999: your revision of the list, sent back with every click. |
| `scale` | number | Optional, 30 to 100: the size of the rows' text and buttons in percent, instead of the style's own (65 in the menu style, 46 in the console). Either way the game shrinks it for rows too short to hold it. |

`selected` and `show` may not be more than the number of rows that follow.

| `row` field | Type | Rules |
|---|---|---|
| `tone` | tone | The colour of `text`. |
| `text` | text or empty | Up to 96 bytes, at the left, cut with "..." when the row is too narrow. |
| `right` | text or empty | Up to 48 bytes, right-aligned and muted, cut to fit. |
| `action1`, `label1` | action; text or empty (24) | A row button: both empty, or both set. |
| `action2`, `label2` | action; text or empty (24) | A second button; only when the first is set. |
| `check` | flag | Optional. `0` or `1` draws a tick box at the row's left, empty or ticked. |

How it behaves:

- The list draws no background; put a `spr` under it if you want one. Rows that fit are drawn
  whole, with a muted hairline between them; the selected row has an accent plate.
- With more rows than fit, a scroll bar appears at the right. The wheel scrolls 3 rows, the thumb
  drags and a click on the track pages. The game keeps each list's scroll position by its key
  while the window is open, across every new document.
- `show` scrolls that row into view when the pair (`show`, `rev`) differs from the last document's
  for that list, so a request is acted on once.
- Row buttons together take at most 60 % of the row and are cut to fit; one too narrow even for
  "..." is left out.
- The tick box is part of the row: a click on it is a row click. The game never ticks it for you:
  change your copy and send the document again.
- A row click sends `action(<list key>, "row <n> <rev>")`; a row button sends
  `action(<its action>, "<list key> <n> <rev>")`. `n` is the row (1 = the first) and `rev` the
  list's `rev` in the document that was on screen when the press began. Move `rev` on whenever a
  row number would mean a different thing, and ignore clicks whose `rev` is not your current one.

## Tones, fonts, sprites and art

### Tones

A tone is a colour name, or `RRGGBB` or `RRGGBBAA` in **upper-case** hexadecimal (`FFFFFF40`
is white at a quarter strength; `00000000` is fully clear).

| Name | Menu style | |
|---|---|---|
| `accent` | the server's accent colour | Follows the server's clan colour; in the console style it is the one warm colour. |
| `text` | FFFFFF | |
| `field` | CCD1E0 | |
| `muted` | 8A8F9C | |
| `notice` | FFD933 | |
| `bad` | F56657 | |
| `navy` | 1A2130 | |
| `holo` | 66E6FF | |

In the console style the names take the console's palette (cool white, pale cyan, cyan-grey and
so on); hex tones are always drawn as given.

### Fonts

| `font` | |
|---|---|
| `1` | Small. |
| `2` | Medium: the body font, used by buttons, lists and the game's own lines. |
| `3` | Big: the menus' title face. |
| `4` | A second small face. It draws `_` as a short ruled line. |

`scale` is 30 to 200 percent of the font's size.

### Sprites and art

A sprite name is one of:

- **`white`**: built in, a plain rectangle in the element's tone. Needs no art.
- **A name from your package's `atlas.txt`**, cut from its `atlas.png`.
- **`video`** or **`cameraview`**: the picture of a media session your plugin has bound
  (`media.playback`), or a camera view it has bound with `sf.camera_preview` (`view.render`).
  With nothing bound they are ordinary atlas names, so you can ship a placeholder under them.

A name that is in none of these draws nothing (an `ico` still draws its plate).

**The art files.** Put `atlas.png` and `atlas.txt` at the root of the `.pk3`, both or neither.

| File | Rules |
|---|---|
| `atlas.png` | At most 1 MiB. 8-bit RGBA or RGB, not interlaced, no palette, each side a power of two from 16 to 1,024 pixels. |
| `atlas.txt` | At most 12,288 bytes. One sprite per line, `<name> <x> <y> <w> <h> <mode>` with single spaces, lines ending in `"\n"` only (one at the end is fine). 1 to 192 lines. |

In `atlas.txt`, `name` is 1 to 24 of `a-z`, `0-9` and `_`, each different and never `white`;
`x`, `y`, `w` and `h` are plain whole numbers in pixels of `atlas.png`, `w` and `h` at least 1,
`x + w` and `y + h` at most 1,024. `mode` is what the sprite draws when the picture cannot be
shown: `f` a filled rectangle in its tone, `o` an outline, `n` nothing.

```
scan 0 0 64 64 o
pin 64 0 64 64 o
```

A package with only one of the two files, an `atlas.png` that does not start as a PNG file, or an
`atlas.txt` that breaks these rules is **refused** when the game reads it. An `atlas.png` the game
cannot decode (a side that is not a power of two, for example) does not refuse the package: the
console says why, and every sprite draws its `mode` instead; a sprite whose rectangle falls
outside the picture does the same on its own. The game holds the art of at most 8 running plugins
at once, and past that a plugin's sprites draw nothing (`white` still draws).

Art is drawn tinted by the tone, so draw it in white or full colour and use `text` to show it
as it is. Art drawn much smaller than its size is smoothed, so leave a few transparent pixels
between sprites, or a neighbour's edge bleeds in.

### Keys: sliding and fading

`spr`, `txt`, `ico` and `para` rows may carry a key. All the rows with the same key form a group,
placed by the **first** row that carries it (the first `spr`, `txt` or `ico`, else the first
`para`). When that row's `x` or `y` changes from one document to the next, the whole group slides
to its new place over about a sixth of a second. A key that was not in the window before fades in
over the same time, and its clickable rows take no clicks until half faded in. Rows without a key
simply appear. The first document of a window appears at once.

## Errors, and what is quietly dropped

**These stop the plugin** (*Invalid scene document*), so build every document from parts you
know are valid:

- anything but `SCN1` on row 1 and one `panel` row on row 2; a second `panel`;
- an empty row, a `"\r"`, more than one newline at the end, a byte outside printable ASCII;
- an unknown row name or segment letter, a wrong number of fields, or an empty field where one is
  required;
- a number with a sign, a decimal point or a leading zero, or outside its range;
- text that is empty, too long, or starts or ends with a space, or holds `|` or `^`;
- an unknown tone name, or a hex tone in lower case or of the wrong length; a sprite, key or
  action with other characters or too long;
- a rectangle outside the panel; a `rule` that leaves it;
- a `seg` that does not follow its `line` directly, a `row` that does not follow its `list`
  directly, a list's `selected` or `show` past its rows, two lists with one key, a list key of
  `row` or starting `host_`;
- more of a row than its limit allows, or more than 16,384 bytes in all;
- a widget row without `ui.widgets` (*Scene widgets need ui.widgets*).

**These are dropped or cut without any error:**

| What | What happens |
|---|---|
| A segment that would start past its line's right end or end past the panel's right edge | Not drawn, takes no clicks. |
| A `txt` wider than its box | Drawn past the box (it is never cut). |
| `para` rows that do not fit the box | Not drawn; the last row shown ends in "...". |
| A title, subtitle or status too wide | Cut with "...". |
| List text, right text and row buttons too wide | Cut with "..."; a row button with no room at all is left out. |
| A sprite name not in your art; art that cannot be shown | Nothing, or the sprite's `mode`. |
| A model that will not load, or past 32 different models on a map | Nothing. |
| Content under the console's title strip | Hidden; takes no clicks there. |
| Content inside the `board` rectangle | Takes no clicks there (the pointer is the board's); the board is drawn over it. |
| A button with an empty action; a sprite with an action and the `d` flag | Drawn, takes no clicks. |
| `host_minimize` on a window with no `mini` rows | Nothing happens. |
| More than 8 clicks waiting to be delivered | The oldest are dropped. |

## Opening, refreshing and closing

**A window can only be opened because the player asked.** While your plugin is handling one of
these events, `sf.scene` may open your window, or bring it back from the pill, and take the
pointer:

| Event | Comes from |
|---|---|
| `open` | OPEN in the plugin manager, the ESC menu's tool list (`ui.entry`), `plugin open <id>`, or a key bound to it. |
| `action` | A click in your window. |
| `command` | `plugin do <id> <text>` (`ui.command`). |
| `chat_click` | A chat line the player picked (`chat.read`). |
| `use` | The player's Use key at one of your plugin's points (set with `world.use`). |

From **any other event** (`message`, `timer`, `close`, `focus` and the rest, and the script's
first run) `sf.scene` only redraws a window you already have, shown or minimised, and returns
`false` when you have none. A message from the server can never pop a window up, nor bring one
back from the pill. Keep a flag of whether your window is up, as the example in
[Keeping a window up to date](#keeping-a-window-up-to-date) does.

**One window at a time.** The game shows one plugin window at a time. When the player opens
another plugin, your window steps aside: to its pill, or closed, as described below. If that
plugin then opens its own window while yours is a pill, yours closes and you receive `close`.

**Refreshing.** Send the whole document again from any event. The window stays where it is;
groups with a moved key slide, lists keep their scroll positions, and a press or drag in progress
carries on unless its target went away or was disabled. A toggle the player flipped, or a slider
they released, shows the player's value until your next document, which decides from then on.
A document that is byte for byte the last one (bar values aside) costs the game almost nothing,
so resending on every message is fine.

**Minimising.** A window whose document has any `mini` row minimises to its pill, instead of
closing, when:

- the player presses Esc or the right mouse button;
- a click reaches the action `host_minimize` (the console style's minimise button sends it; you
  may give any button, sprite or icon this action);
- a game menu or the plugin manager opens, or the player opens another plugin.

Minimising sends **no** event: your plugin keeps running, and `sf.scene` from `message` and other
events keeps redrawing the pill. The player brings the window back with OPEN, `plugin open <id>`
or its key, which sends `open`: send your document from `open` and the window returns. The pill
is hidden whenever the HUD is (menus, the scoreboard, while dead or following another player).

**Closing.** Your plugin receives `close()` when:

- the player presses Esc or the right mouse button, or something takes the screen, and the
  document has no `mini` row;
- a click reaches the action `host_close`, which always closes: the console style's close button
  sends it, and in the menu style you add your own (`seg|b|host_close|m|1|CLOSE`);
- another plugin opens its window while yours is a pill;
- your window is a pill and a document without `mini` rows arrives from an event that is not the
  player's input, or while the player is busy elsewhere.

`sf.scene(nil)`, and a `sf.panel` or `sf.menu` window replacing your scene, close it with no
`close` event, because your script asked.

`host_close` and `host_minimize` are the game's own actions: they never reach your `action`
event.

## Clicks, events and the keyboard

| Event | When | Arguments |
|---|---|---|
| `open()` | The player opened your plugin. | |
| `action(id, detail)` | A click in your window. | See below. |
| `close()` | Your window closed, as listed above. | |

`action` arguments, by what was clicked:

| Clicked | `id` | `detail` |
|---|---|---|
| A `seg\|b` button, a `spr` or an `ico` | its action | `""` |
| A list row (or its tick box) | the list's key | `"row <n> <rev>"` |
| A row button | the button's action | `"<list key> <n> <rev>"` |
| A toggle | its action | `"on"` or `"off"`, the new state |
| A slider (`seg\|r` or `slider`) | its action | the value, a plain whole number such as `"40"` |

A handler written as `action = function(id)` works for buttons and simply ignores `detail`.
Split a list's detail with `sf.split(detail, " ")` and `tonumber`.

**What counts as a click.** The press and the release must be on the same thing: release
somewhere else and nothing is sent. Sliders and scroll bars drag instead, and keep following the
pointer anywhere until it is released. Buttons, sprites and icons that share an action count as
one thing here. Each click reaches you as its own `action` event in the next frame (at most 8 a
frame), with the window still up (unlike `sf.panel`, which closes first), so the handler simply
redraws it. A click on a window that has been minimised or closed since is dropped, and so is one
made while the game's placement or prop editor or a site window is open over it.

**Which element gets the pointer.** Topmost first: the console's window buttons; segments in
lines (the last line first); `slider` rows; lists (a list box takes every click inside it, even
between rows); model views; then clickable `spr` and `ico` rows, the last in the document first.
`txt`, `para`, `bar` and `rule` never take clicks.

**The keyboard.** A window has no keyboard focus, no shortcuts and no text field: keys do not
move between controls or press buttons. While it is up:

- Esc and the right mouse button minimise it or close it, as above (a text box open over it
  closes first);
- the player's chat key still opens the chat line over it, so they can talk;
- the mouse wheel scrolls the list under the pointer;
- while your board shows in a `board` row, Tab, the arrow keys, Enter and Backspace go to it;
- other keys are swallowed. With `ui.keys` your plugin hears them as
  [`key` events](events.md#keyname-state) instead.

To ask for typed text, use `ui.input`: [`sf.input`](api/core.md#sfinputid-title-initial-limit)
opens the game's own text box over your window from an `action` and answers with a
[`text` event](events.md#textid-text). There is no tab control either: draw tabs as
buttons or plates and redraw the window when one is clicked, as Text Alerts and Turn Tracker do.

## Worked examples

Each of these was run through StoryForce 0.9's own sandbox and document checker. Put the Lua in
`client.lua` and add the capabilities shown to `client_capabilities`.

### 1. The smallest useful window

`client_capabilities=ui.scene`

```lua
local function render()
    local doc = table.concat({
        "SCN1",
        "panel|2400|1200|c",
        "title|HELLO",
        "txt||200|560|2000|c|2|60|text|Hello from a custom window.",
        "line|200|880|2000|240",
        "seg|f|00000000",
        "seg|b|host_close|p|1|CLOSE",
        "seg|f|00000000",
    }, "\n")
    sf.scene(doc)
end

return {
    open = function() render() end,
}
```

A 240 x 120 unit window in the middle of the screen. The text starts at 560, below the title
and divider. The button line sits at `h - 320`; the two clear `f` segments either side centre the
CLOSE button, whose `host_close` action the game handles itself, closing the window and sending
`close`. Esc and the right mouse button close it too.

### 2. Buttons, a status line and a pill

`client_capabilities=ui.scene`

```lua
local count = 0

local function render()
    local d = {
        "SCN1",
        "panel|2400|1400|r",
        "title|COUNTER",
        "sub|Press a button",
        "mini|accent|1|COUNTER",
        "mini|text|0|" .. count,
        "txt|num|200|560|2000|c|3|120|accent|" .. count,
        "line|200|1080|2000|240",
        "seg|b|minus|m|" .. (count > 0 and "1" or "0") .. "|- 1",
        "seg|g|120",
        "seg|b|plus|p|1|+ 1",
        "seg|f|00000000",
        "seg|b|host_close|m|1|CLOSE",
    }
    if count >= 10 then d[#d + 1] = "status|notice|That is plenty." end
    return sf.scene(table.concat(d, "\n"))
end

return {
    open = function() render() end,
    action = function(id)
        if id == "plus" then
            count = count + 1
        elseif id == "minus" and count > 0 then
            count = count - 1
        end
        render()
    end,
}
```

The window sits at the right of the screen. Each click redraws it in place from `action`. The
`- 1` button is disabled at zero. Because the document has `mini` rows, Esc minimises it to a pill
showing `COUNTER 3`; OPEN brings it back through `open`, which sends the same document. The status
row appears at `h - 460` once the count reaches 10.

### 3. A list with tick boxes, a toggle and a slider

`client_capabilities=ui.scene,ui.widgets`

```lua
local items = {}
for _, name in ipairs({ "Apples", "Bread", "Cheese", "Dates", "Eggs", "Flour", "Grapes" }) do
    items[#items + 1] = { name = name, done = false }
end
local selected = 0   -- 0 = none
local rev = 1        -- moves on whenever a row number would mean another item
local sound = true
local volume = 50

local function render()
    local d = {
        "SCN1",
        "panel|3000|2400|c",
        "title|SHOPPING",
        "sub|Click a row to tick it",
        "spr||160|540|2680|1060|white|00000060||",
        "list|items|200|560|2600|1000|200|" .. selected .. "|" .. selected .. "|" .. rev,
    }
    for _, it in ipairs(items) do
        d[#d + 1] = "row|text|" .. it.name .. "|" .. (it.done and "got it" or "") ..
            "|remove|REMOVE|||" .. (it.done and "1" or "0")
    end
    d[#d + 1] = "line|200|1700|2600|200"
    d[#d + 1] = "seg|o|sound|" .. (sound and "1" or "0") .. "|1|Sound"
    d[#d + 1] = "seg|f|00000000"
    d[#d + 1] = "seg|t|2|55|muted|Volume"
    d[#d + 1] = "seg|g|80"
    d[#d + 1] = "seg|r|volume|" .. volume .. "|0|100|5|" .. (sound and "1" or "0") .. "|900"
    d[#d + 1] = "seg|g|80"
    d[#d + 1] = "seg|t|2|55|text|" .. volume
    d[#d + 1] = "line|200|2040|2600|240"
    d[#d + 1] = "seg|f|00000000"
    d[#d + 1] = "seg|b|host_close|m|1|CLOSE"
    return sf.scene(table.concat(d, "\n"))
end

-- "row <n> <rev>" or "<list key> <n> <rev>" -> n, rev
local function where(detail)
    local f = sf.split(detail, " ")
    return tonumber(f[2]), tonumber(f[3])
end

return {
    open = function() render() end,
    action = function(id, detail)
        if id == "items" then
            local n, r = where(detail)
            if r == rev and items[n] then
                items[n].done = not items[n].done
                selected = n
            end
        elseif id == "remove" then
            local n, r = where(detail)
            if r == rev and items[n] then
                table.remove(items, n)
                selected = 0
                rev = rev + 1
            end
        elseif id == "sound" then
            sound = detail == "on"
        elseif id == "volume" then
            volume = tonumber(detail) or volume
        end
        render()
    end,
}
```

The list shows 5 rows of 200 (1000 / 200) over a dark plate, with a scroll bar for the other two.
A click on a row, or its tick box, arrives as `action("items", "row 3 1")` and ticks it; REMOVE
arrives as `action("remove", "items 3 1")`. Removing an item moves `rev` on, so a second click
made on the old list (still saying `rev` 1) is ignored instead of removing the wrong item. The
toggle reports `"on"` or `"off"` and the slider its value on release; the slider is disabled while
the sound is off. Without `ui.widgets` in the manifest, the first `sf.scene` stops the plugin with
*Scene widgets need ui.widgets*.

### 4. A console window with icons and a slider row

`client_capabilities=ui.scene,ui.widgets`, and in the package an `atlas.png` of 128 x 64 pixels
with this `atlas.txt`:

```
scan 0 0 64 64 o
pin 64 0 64 64 o
```

```lua
local range = 40
local scanning = false

local function render()
    local d = {
        "SCN1",
        "panel|3600|2400|c|console",
        "title|SENSORS",
        "sub|Sector 7",
        scanning and "status|notice|SCANNING" or "status|holo|IDLE",
        "mini|holo|1|SENSORS",
        "mini|muted|0|" .. (scanning and "scanning" or "idle"),
        "ico|scan|200|200|300|300|scan|holo|scan|" .. (scanning and "a" or "n") .. "|Start or stop a scan",
        "ico||560|200|300|300|pin|muted||n|Pinned points",
        "rule|200|560|3200|h|muted",
        "txt||200|640|1600|l|2|50|field|Range",
        "slider|range|200|760|3200|200|h|range|" .. range .. "|0|100|10|1|0,50,100|lv",
        "para||200|1060|3200|700|l|2|50|text|Drag the slider to set how far the scan reaches. " ..
            "While a scan runs, the bar below counts down thirty seconds. Press the scan icon again to stop.",
    }
    if scanning then d[#d + 1] = "bar|200|1900|3200|60|300|300|1" end
    d[#d + 1] = "line|200|2080|3200|240"
    d[#d + 1] = "seg|f|00000000"
    d[#d + 1] = "seg|b|reset|m|1|RESET"
    return sf.scene(table.concat(d, "\n"))
end

return {
    open = function() render() end,
    action = function(id, detail)
        if id == "scan" then
            scanning = not scanning
        elseif id == "range" then
            range = tonumber(detail) or range
        elseif id == "reset" then
            range, scanning = 40, false
        end
        render()
    end,
}
```

Everything sits below the 130-tenth title strip, where the game puts the title, subtitle, status,
the `Plugin:` marker and the close and minimise buttons, so the document needs no CLOSE button of
its own. The scan icon is drawn latched (`a`) while scanning; the pin icon has no action, so it is
an indicator with a hint. The live slider row reports as it is dragged, at most every 200 ms. The
bar counts down 30 seconds (300 tenths); moving the slider during a scan redraws the window from
`action` with the same bar, which keeps counting instead of starting again.

### Keeping a window up to date

`client_capabilities=ui.scene,net.server`

```lua
local up = false             -- true while our window is shown or minimised
local last = "Nothing yet."

local function render()
    if not up then return end
    up = sf.scene(table.concat({
        "SCN1",
        "panel|2400|1000|r",
        "title|NEWS",
        "mini|accent|1|NEWS",
        "txt||200|560|2000|l|2|55|text|" .. last,
    }, "\n"))
end

return {
    open = function() up = true; render() end,
    close = function() up = false end,
    message = function(payload)
        local t = sf.clean(payload, 96)
        if t ~= "" then last = t end
        render()             -- only refreshes: it never opens the window
    end,
}
```

`up` follows the window: set in `open`, cleared in `close`, and cleared too when a refresh comes
back `false`. Server text goes through `sf.clean`, and an empty result is never sent as text.

## Common mistakes

- **A float in a number.** `w / 2` writes `600.0`. Use `w // 2` or `math.floor(w / 2)`.
- **Text that cleans to nothing.** `sf.clean("   ")` is `""`; `title|` is then invalid. Check
  for `""` before using cleaned text in a required field.
- **Unchecked text.** A `|` or `^` in a player's name breaks the document, and the plugin stops.
  Clean everything you did not write.
- **A trailing or leading space** in text: a label such as `"+ 1 "`, or text you shortened
  yourself with `string.sub`, which can end on a space. `sf.clean(text, max)` cuts and trims.
- **A lower-case colour.** `ff0000` is invalid; write `FF0000`.
- **`panel` not on row 2.** Build the document with `panel` second, or keep a placeholder at
  index 2 and fill it in once you know the height, as Turn Tracker does.
- **A row between a `line` and its segments**, or between a `list` and its rows.
- **`selected` or `show` past the rows**, after removing an item.
- **A rectangle that leaves the panel** when the window shrinks: compute positions from the
  panel's size.
- **Widgets without `ui.widgets`.** Lists, toggles and sliders need it in the manifest.
- **A line wider than its room.** Segments that do not fit vanish without an error. Leave room
  and use `f` springs.
- **Opening from `message` or `timer`.** It returns `false`; only the player's input opens a
  window.
- **Content in the console's title strip** (`y` under 130), or in the bottom-right corner of a
  menu-style window, where the game's own lines are drawn over it.
- **Expecting `close` after `sf.scene(nil)`.** None is sent: your script asked.
- **Ignoring `rev`.** A click on a list that has changed since it was drawn names a row number
  from the old list.

## Scene notes (`scene.data`)

`scene.data` unlocks these, on the server; **Tracker** uses it. Despite the name they have nothing
to do with windows: a scene here is the set of things a director saves and loads on a map, and a
scene note is a small piece of text your plugin keeps with it.

Each plugin has one note in the live scene, of up to 2,048 bytes. When a director saves the scene,
the notes are saved with it; when a scene loads, each plugin with `scene.data` receives its own
note in a `scene_load` event. All plugins' notes in one scene together hold at most 32,768 bytes.
The server's operator lists them with `sf_plugin scenedata` and clears one plugin's note with
`sf_plugin scenedata forget <id>`.

### `sf.scene_put(text [, epoch])`

**Side:** server · **Capability:** `scene.data` · **Counts as a host call:** yes; and at most
one write reaches the scene per event

Replaces your plugin's note in the live scene. `""` deletes it.

| Argument | Type | Rules |
|---|---|---|
| `text` | string | 0 to 2,048 bytes: no control characters except newline, and not byte 127. A number is not accepted. |
| `epoch` | integer | Optional, 1 or more: write only if the live scene is still this one (from `sf.scene_epoch()`). |

**Returns:** `true`, or `false, reason`. Writing the note it already holds returns `true` and
changes nothing.

**Refusals** (returned; the plugin keeps running): `"stale"` when `epoch` is given and a different
scene is live now; `"busy"` while a scene is being loaded or replaced; `"full"` when all plugins'
notes in the scene would pass 32,768 bytes, or 128 plugins already keep one. Treat any other
reason as a write that did not happen. A `"stale"` refusal, and a `"busy"` one found by the
`epoch` check, do not use up the event's one write.

**Errors** (stop the plugin): *Invalid scene data* (not a string, more than 2,048 bytes, a
forbidden byte, or more than two arguments); *Invalid scene epoch* (a second argument, `nil`
included, that is not an integer of 1 or more; a float such as `2.0` is refused too); *Scene data budget exceeded* (a second write
in one event); *Capability not declared*; *Too many host calls in one event* (past 64).

```lua
local epoch = sf.scene_epoch()
if not epoch then return end                      -- a scene is loading: try again later
local ok, why = sf.scene_put("v1\n" .. text, epoch)
if not ok and why == "stale" then return end      -- another scene is live: scene_load follows
```

Pass the epoch only when you have one: `sf.scene_put(text, nil)` is an error, not a write
without an epoch.

### `sf.scene_get()`

**Side:** server · **Capability:** `scene.data` · **Counts as a host call:** yes

**Returns:** your plugin's note in the live scene as a string of 1 to 2,048 bytes, or `nil` when
it has none.

**Errors** (stop the plugin): *Capability not declared*; *Too many host calls in one event*.

### `sf.scene_epoch()`

**Side:** server · **Capability:** `scene.data` · **Counts as a host call:** yes

Which scene is live: a whole number of 1 or more that changes whenever a scene loads on the map
or the server starts its plugins again, and, for your plugin alone, when the operator clears its
note. Pass it to `sf.scene_put` so a
write prepared for one scene can never land in the next.

**Returns:** the number, or `nil` while a scene is being loaded or replaced.

**Errors** (stop the plugin): *Capability not declared*; *Too many host calls in one event*.

### The `scene_load(text)` event

**Side:** server · **Capability:** `scene.data`

Raised when a scene finishes loading on the map, with your note from it (`""` when it has
none); with `""` when a director hard-resets the map; and with `""` after the operator clears
your note. A server half that starts later on the same map receives it once when it starts.
`text` is 0 to 2,048 bytes. Rebuild your state from it.

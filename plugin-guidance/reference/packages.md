# Packages: layout, manifest, helper files and assets

Everything StoryForce 0.9 checks when it reads a plugin package, so you can build a valid `.pk3`
by hand or with your own script. Versions and feature checks are in
[compatibility.md](compatibility.md); the first steps are in the [guide](../README.md).

- [The package file](#the-package-file)
- [What goes inside](#what-goes-inside)
- [Limits](#limits)
- [The manifest](#the-manifest)
- [Splitting a half into several source files](#splitting-a-half-into-several-source-files)
- [Assets](#assets)
- [When a package is refused](#when-a-package-is-refused)
- [After a package is accepted](#after-a-package-is-accepted)

## The package file

A package is an ordinary zip archive whose name ends in `.pk3`. The game reads it from the
`plugins` folder of your StoryForce folder and identifies it by the SHA-256 of the whole file.

**File name.** 5 to 63 characters of letters, digits, `.`, `_`, `-`, space, `(`, `)` and `+`,
not starting with `.`, ending in `.pk3` (any case). The file name does not have to match the
plugin's `id`. A longer name, a name starting with `.`, and a link rather than a real file are not
read at all.

**One folder, 32 packages.** The game reads at most 32 `.pk3` files in the `plugins` folder: the
first 32 in name order, ignoring case. Two packages with the same `id` are both refused, even two
identical copies under different names.

**What kind of zip.** Any common zip tool works. The game accepts:

- entries stored, or compressed with deflate, and no other method;
- one archive in one file, without zip64;
- nothing before the first entry or between entries, and an archive comment (if any) that holds
  no zip records;
- entries marked as plain files or folders. A folder entry (a name ending in `/`) must be empty.

**Building with your own script.** In Python, add files from disk with `ZipFile.write`, or give
`ZipFile.writestr` a `ZipInfo` marked as a plain file:

```python
import zipfile

with zipfile.ZipFile("my-plugin.pk3", "w") as z:
    for name in ("plugin.manifest", "client.lua", "server.lua"):
        info = zipfile.ZipInfo(name)
        info.external_attr = 0o100644 << 16      # a regular file, rw-r--r--
        info.compress_type = zipfile.ZIP_DEFLATED
        with open(name, "rb") as f:
            z.writestr(info, f.read())
```

`writestr` with a bare file name marks the entry with no file type on macOS and Linux, and the
game refuses it as *not a regular file (symlink or special file)*.

## What goes inside

Entry names are exact and case-sensitive. `<id>` is the manifest's `id`.

| Entry | | Limits |
|---|---|---|
| `plugin.manifest` | Required. What the plugin is called and may do ([below](#the-manifest)). | 1 byte to 4 KiB of text |
| `client.lua` | Required, even for a plugin that does almost everything on the server. | 1 byte to 256 KiB of text |
| `server.lua` | Exactly when the manifest says `server=server.lua`. | 1 byte to 64 KiB of text |
| `atlas.png` and `atlas.txt` | Optional, both or neither: sprites and icons ([Atlas](#the-atlas-sprites-and-icons)). | PNG up to 1 MiB; map up to 12 KiB of text |
| `sounds/<name>.wav` | Optional: sounds for `sf.sound` and `audio.voices` ([Package sounds](#package-sounds)). | Up to 32 files, each up to 2 MiB |
| `models/plugins/<id>/…` | Optional: `.md3` models and `.png`, `.jpg`, `.tga` images ([Models](#models-and-textures)). | Each path up to 63 bytes |
| `shaders/plugin_<id>.shader` | Optional, at most one: shaders for your models and view effects ([The shader file](#the-shader-file)). | 1 byte to 64 KiB of text |
| `sound/plugins/<id>/…<name>.wav` | Optional: sounds played by path ([Game sounds](#game-sounds)). | Each path up to 63 bytes, each file up to 2 MiB |
| `clips.cfg` and `models/plugins/<id>/clips.gla` | Optional, both or neither: emotes for `anim.self` ([Emotes](#emotes)). | Table up to 16 KiB; library up to 2 MiB |
| Anything else | A README or notes, for example. Kept in the file, never used. | Counts towards every limit |

There is no place for anything else the game can load: no effect (`.efx`) files, Ghoul2 models,
skins, menus, maps or compiled code. Anything under `models/`, `shaders/` or `sound/` (in any
capitalisation) that breaks the rules below, or anything under a capitalised `Sounds/`, refuses
the package. Folder entries such as `models/` that some zip tools add are allowed, and count as
entries.

**Text** (`plugin.manifest`, the scripts, `atlas.txt`, `clips.cfg`, the shader file) means no
control bytes other than tab, line feed and carriage return. Scripts may carry UTF-8 in strings
and comments; save every text file without a byte-order mark. Scripts are Lua source, never
compiled Lua.

**Where to see a real one.** Each release on this repository's Releases page carries the official
plugins as `<name>.pk3`, ordinary archives you can open with any zip tool. Tracker's shows a
model, its textures, a shader file, game sounds and an atlas; Miraluka Vision's shows textures
and a shader file used by view effects; Holo Table's and Pazaak and Classic Sabacc's show larger
atlases; Instruments' shows a `sounds/` folder.

## Limits

| | Limit |
|---|---|
| The `.pk3` file | 16 MiB |
| Entries, folder entries included | 64 |
| One entry, uncompressed | 2 MiB |
| All entries together, uncompressed | 24 MiB |
| Compression | An entry over 4 KiB may be at most 100 times its compressed size |
| Entry name | 1 to 128 bytes of printable ASCII (space allowed); no `\`, no `:`, no leading `/`, no empty, `.` or `..` part |
| Names in one package | No two that differ only in case; no name that is both a file and a folder |
| Packages in the `plugins` folder | 32 read |

## The manifest

`plugin.manifest` is plain text, up to 4 KiB, one setting per line:

- A line ending in carriage return and line feed is fine.
- Empty lines, and lines whose first character is `#`, are ignored. A `#` later in a line is part
  of the value.
- Every other line is `key=value`. The key is everything before the first `=` and the value
  everything after it, both exactly as written: no spaces around `=`, no spaces at the end.
- Each key at most once, in any order. A key not listed here refuses the package.

| Key | Required | Value | Default |
|---|---|---|---|
| `format` | yes | Exactly `2`. | |
| `api` | yes | Exactly `2`: the plugin API of StoryForce 0.9 ([compatibility.md](compatibility.md)). | |
| `id` | yes | 1 to 32 characters of `a-z`, `0-9` and `_`. The plugin's permanent identity. | |
| `name` | yes | 1 to 60 printable ASCII characters (space allowed), no `^`. Kept exactly, spaces included. | |
| `description` | no | Spaces trimmed from both ends, then 1 to 96 printable ASCII characters, no `^`, `"` or `\`. Shown under the name. | none |
| `version` | yes | 1 to 20 printable ASCII characters, no `^`. Your own version, shown to players. | |
| `protocol` | yes | Exactly `1`. | |
| `client` | yes | Exactly `client.lua`. | |
| `server` | yes | `server.lua`, or nothing after the `=` for a plugin with no server half. | |
| `client_capabilities` | yes | Client capability names, comma-separated, may be empty. | |
| `server_capabilities` | yes | Server capability names, comma-separated, may be empty. Must be empty when `server` is. | |
| `data_version` | no | A whole number from 1 to 1000000: digits only, no sign, no leading zero. The layout of your saved data ([Saving data](../README.md#saving-data)). | `1` |

So all ten keys from `format` to `server_capabilities` must be present, even when their value is
empty.

**Capability lists.** Names from [plugin-capabilities.md](../../plugin-capabilities.md), each at
most once, separated by a comma alone: no spaces, no empty item, no comma at the end. A client
name in `server_capabilities` (or the reverse) refuses the package. These combinations are
refused too: `chat.mark` or `chat.edit` without `chat.read`; `world.instance` without
`world.areas`; `net.sendfile` without `net.service`; `net.service` beside `net.server`,
`media.playback`, `media.images` or `file.pick`. A plugin that declares `net.service` has further
keys and rules, which this reference does not cover.

**No game version.** There is no key for the StoryForce version a plugin needs. `api=2` and the
capability list are what a package states; [compatibility.md](compatibility.md) explains how a
plugin finds out the rest at run time.

**What the id names.** Besides identifying the plugin, the `id` is the folder its art must sit
in (`models/plugins/<id>/`, `sound/plugins/<id>/`, `shaders/plugin_<id>.shader`), the name in
console commands (`plugin open <id>`, `sf_plugin info <id>`) and the name at the start of its
script errors (`hello_world:45: '}' expected`).

## Splitting a half into several source files

Each half is exactly one script: the sandbox has no way to load another. The official plugins
are still written as several files, and the packer the official plugins are built with (not
published) joins them into that one script. The published sources in [plugins](../../plugins/)
say so, as in *"The packer binds this module as local R"*. You can do the same by hand.

**The transformation.** For each half, given its entry file (`src/client.lua` or
`src/server.lua`) and an ordered list of modules, each with a local name:

1. Start with one comment line: `-- Generated from the example sources; no runtime module loader.`
2. For each module, in the listed order, append `local <NAME> = (function()`, a line feed, the
   module file's text exactly as it is, a line feed, then `end)()` and a line feed. Each module
   runs once, in order, as the body of a function, so its own locals stay private; whatever it
   returns (normally a table) becomes `<NAME>`. A module can use the names of the modules before
   it, and the entry file can use them all.
3. Append the entry file's text exactly as it is. It must `return` the table of event handlers,
   as any script does.
4. Optionally make it smaller: remove the spaces and tabs at the start of every line of the
   joined script, and empty every line that then starts with `--` (the comment line from step 1
   included). Every line is kept, so line numbers do not change. Do this only for sources with
   no long strings or long comments (`[[ ]]`, `--[[`), no `\z` escape and no line ending in `\`,
   because it would change them.
5. Check the result against the size limit: 256 KiB for `client.lua`, 64 KiB for `server.lua`.

Nothing else is changed or removed. A half with no modules is the comment line followed by its
entry file. The same module can be joined into both halves, which is how shared code reaches
both.

For example, with `src/common.lua`:

```lua
-- Shared by both halves.
local C = {}
C.WIRE = "DB1"
function C.pack(kind, text) return C.WIRE .. "\n" .. kind .. "\n" .. text end
return C
```

and `src/client.lua`:

```lua
return {
    open = function() sf.panel("Dice", { "Roll the dice." }, { { id = "roll", label = "Roll" } }) end,
    action = function(id) if id == "roll" then sf.send(C.pack("roll", "")) end end,
}
```

joining `common.lua` as `C` gives this `client.lua` for the package:

```lua
-- Generated from the example sources; no runtime module loader.
local C = (function()
-- Shared by both halves.
local C = {}
C.WIRE = "DB1"
function C.pack(kind, text) return C.WIRE .. "\n" .. kind .. "\n" .. text end
return C

end)()
return {
    open = function() sf.panel("Dice", { "Roll the dice." }, { { id = "roll", label = "Roll" } }) end,
    action = function(id) if id == "roll" then sf.send(C.pack("roll", "")) end end,
}
```

The empty line before `end)()` is the line feed added after the module's own last line feed.

**The official plugins.** Joining the published sources this way, in this order, gives scripts
byte-for-byte identical to those inside each release's `.pk3`:

| Plugin | `client.lua` joins | `server.lua` joins | Made smaller (step 4) |
|---|---|---|---|
| Animal Influence and Force Light | nothing | nothing | no |
| Average Heighterizer | nothing | nothing | no |
| Holo Table | `B` = `board.lua` | `B` = `board.lua` | no |
| Instruments | `C` = `common.lua`, `midi` = `midi.lua`, `samples` = `samples.lua`, `voices` = `voices.lua`, `menu` = `client-menu.lua` | `C` = `common.lua` | both halves |
| Miraluka Vision | `C` = `common.lua` | no server half | no |
| My Room | nothing | nothing | server half |
| Pazaak and Classic Sabacc | `C` = `common.lua` | `C` = `common.lua`, `R` = `rules.lua` | both halves |
| Text Alerts | `W` = `words.lua`, `S` = `store.lua` | no server half | no |
| Tracker | `S` = `signal.lua`, `C` = `state.lua`, `U` = `ui.lua`, `RX` = `receiver.lua`, `DR` = `director.lua` | `S` = `signal.lua`, `R` = `rules.lua` | no |
| Turn Tracker | nothing | nothing | no |

**Line numbers in errors** count lines of the joined script, the one inside the package, with
the comment line as line 1. Open `client.lua` or `server.lua` from the `.pk3` to find the line.

**No published build or test tools.** The packer and the automated test harness the official
plugins are checked with are not published. Testing a plugin needs a running game: install the
package and use the steps in the guide's [Testing](../README.md#testing) section, with
`plugin info <id>` and `sf_plugin info <id>` to see what the game read.

## Assets

Art and sounds are drawn and played on players' computers, from each player's own copy of the
package, and only while that player has the plugin turned on. A player without the plugin has
none of its files, with one exception: a window a server half shows on a world display
(`world.display`) is sent to everyone in the room with its atlas. A file in the package can only
add to the game: where the game already has a file of the same name, the game's own file wins.

### The atlas: sprites and icons

`atlas.png` is one image holding all of a plugin's flat art; `atlas.txt` names rectangles in it.
The pair is used by:

- windows (`ui.scene`): the sprite fields of `spr`, `ico` and `seg|s` rows
  ([windows.md](windows.md));
- the `art=` option of `sf.fx_attach` and `sf.fx_update`, `sf.tag_put` and `sf.ability_define`,
  which replaces a sprite or icon from the game's catalogue for players who have the plugin
  ([api/actors-abilities.md](api/actors-abilities.md), [api/ui.md](api/ui.md));
- inventory icons: an item made with `sf.item_define` or `sf.field_define` shows the sprite whose
  name is the item's id ([api/items-animation.md](api/items-animation.md)). Without one the slot
  shows the initials of the item's name.

The pair is accepted whatever the manifest's capabilities, and a server half's effects, tags and
abilities draw from each player's own copy of it.

**`atlas.png`**

| | Accepted |
|---|---|
| Size | Width and height each a power of two from 16 to 1024 pixels (they need not be equal) |
| Colour | 8 bits a channel, RGB or RGBA. No palette (indexed) images and no palette chunk, no grey-only, no 16-bit |
| Layout | Not interlaced |
| File | Up to 1 MiB, starting with the PNG signature |

A package is not refused for an image outside these rules. The image is decoded the first time
something draws from it; one outside these rules is not shown, the console prints
*plugin &lt;id&gt;: atlas.png refused (&lt;reason&gt;); sprites use their fallback*, and every
sprite draws its fallback. Export a 24-bit or 32-bit PNG that is not interlaced; a PNG reduced
to a palette (indexed colour) is refused.

**`atlas.txt`**: one sprite per line, fields separated by single spaces:

```
<name> <x> <y> <w> <h> <fallback>
```

| Field | Rule |
|---|---|
| `name` | 1 to 24 characters of `a-z`, `0-9` and `_`, unique in the file, never `white` |
| `x`, `y` | Pixels from the image's top-left corner, 0 to 1024 |
| `w`, `h` | Pixels, 1 to 1024; `x + w` and `y + h` at most 1024. A sprite that runs off the real image draws its fallback |
| `fallback` | What a window draws when the image cannot be shown: `f` a rectangle filled with the element's tone, `o` a one-unit outline, `n` nothing |

Numbers are plain digits with no leading zero (`0` itself is fine). At most 192 sprites and
12 KiB. Line feeds only: a carriage return makes its line invalid, and so does an empty line
(one line feed at the very end is allowed). A bad line refuses the whole package with
*atlas.txt is not a valid atlas map*.

**Layout.** Sprites may sit anywhere and be any size. The official atlases:

| Plugin | Image | Sprites |
|---|---|---|
| Animal Influence and Force Light | 256 × 128 | Two 128 × 128 Force power icons side by side, `force_light` and `animal_influence` |
| Tracker | 256 × 128 | Two 128 × 128 inventory icons, `scanner` and `transmitter`, named after its items |
| Holo Table | 1024 × 128 | Twenty-nine 56 × 56 tool icons in two rows of 64-pixel cells, each 4 pixels in from its cell's edge |
| Pazaak and Classic Sabacc | 1024 × 1024 | 128 × 176 cards in rows 4 pixels apart, then a chip, pips and dice |

Animal Influence and Force Light's whole `atlas.txt` is:

```
force_light 0 0 128 128 n
animal_influence 128 0 128 128 n
```

**Drawing.** A window's `spr` stretches the sprite to its box; an `ico` and an inventory icon keep
the sprite's own proportions. In a window the sprite's colours are multiplied by the element's
tone, so draw art in white or grey to tint it, and use tone `FFFFFF` to show it as painted. A
sprite name that is not in `atlas.txt` draws nothing. `white` is built in: a plain rectangle in
the tone. In a window, the name `video` shows the picture of a media session the plugin has
bound, and a sprite of that name in the atlas is shown until there is one.

### Package sounds

`sounds/<name>.wav`, directly in the `sounds/` folder (no subfolders), with `<name>` 1 to 24
characters of `a-z`, `0-9` and `_`. A script names one by `<name>` alone:
`sf.sound("chime")` plays `sounds/chime.wav` (`ui.sound`), and `audio.voices` uses the same name
in each voice's `sound` field ([api/chat-sound-media.md](api/chat-sound-media.md)).

| | Accepted |
|---|---|
| Count | Up to 32 in a package |
| Format | WAV with plain PCM: signed 16-bit, mono or stereo |
| Rate | 22050, 44100 or 48000 Hz |
| Length | Up to 60 seconds and 2 MiB. The size limit comes first: about 47 seconds of mono at 22050 Hz, 23 at 44100 Hz, 11 seconds of stereo at 48000 Hz |
| `sf.sound` | Plays only sounds of up to 6 seconds; longer ones are for `audio.voices` |

The file is read strictly. Its RIFF size is exactly the file size less 8 bytes. It has one
`fmt ` chunk of 16 bytes (or 18 with an empty extension), then one `data` chunk holding whole
sample frames. Other chunks (such as `LIST`) may sit anywhere and are skipped, but each must be
complete, padded to an even length. The extensible WAV header, float, 8-bit, 24-bit, 32-bit and
compressed formats are refused, and so is one bad sound for the whole package.

### Game sounds

`.wav` files anywhere under `sound/plugins/<id>/`, subfolders allowed: lower-case `a-z`, `0-9`,
`_`, `-` and `.`, the whole path at most 63 bytes, each file following the same WAV rules as
package sounds (2 MiB, 60 seconds). They join the game's own sounds while the plugin is on and
play at the player's Effects volume. A script names one by its full path, for example
`sf.game_sound("sound/plugins/tracker/chirp1.wav")` or `sf.item_game_sound(...)`. Those calls
also play the game's own sounds by path, but never another plugin's `sound/plugins/` sounds.

### Models and textures

Under `models/plugins/<id>/`, subfolders allowed:

- `.md3` models, and `.png`, `.jpg` and `.tga` images for their textures;
- names in lower case `a-z`, `0-9`, `_`, `-` and `.`, no part starting with `.`, no `..` or `//`;
- the whole path at most 63 bytes, each file at most 2 MiB and not empty.

The game loads a packaged model as it loads any MD3, so test yours in the game. A model surface names its shader by path, so name your own:
`models/plugins/<id>/<name>`. With no shader of that name, the game uses the image of that name
as a plain texture; a shader in your shader file can layer and animate it instead. Tracker's
chip is `models/plugins/tracker/tracking_chip.md3`, with `tracking_chip.png`,
`tracking_chip_spec.png` and two shaders in `shaders/plugin_tracker.shader`.

A script names a model by its full path, `models/plugins/<id>/<name>.md3` (the calls are in
[api/world.md](api/world.md) and [api/items-animation.md](api/items-animation.md)):

| Call | Takes |
|---|---|
| `sf.place_model(key, model, spec)` | Only this package's own `.md3` |
| `sf.field_define(id, name, { model = ... })` | Only this package's own `.md3` |
| `sf.prop_show(peer, model, placement)` | This package's own, or one installed in the game (`.md3` or `.glm`) |
| A window's `model` row | Any installed `models/…md3` of up to 63 bytes, this package's included |
| `@hands` in `clips.cfg` | Any installed `models/…md3`; under `models/plugins/` only this package's |

### The shader file

At most one, `shaders/plugin_<id>.shader`, 1 byte to 64 KiB, in the game's ordinary shader
language. Every shader it defines must be named under `models/plugins/<id>/` (compared ignoring
case), at most 63 bytes, so no package can restyle anything else. Inside a shader, stages may
use any image, the game's own included. One of Tracker's two shaders, shortened:

```
models/plugins/tracker/tracking_chip
{
	q3map_nolightmap
	{
		map models/plugins/tracker/tracking_chip.png
		rgbGen lightingDiffuse
	}
}
```

The file is checked word by word, and refused for:

- anything but printable ASCII, tab, carriage return and line feed;
- a `#` outside a comment or quotes (use `//`);
- a quote mark inside a word, or a comment starting inside a word (put a space before `//`);
- `"{"`, `"}"` or `""` in quotes;
- a comment or quote left open;
- a top-level name that is not `models/plugins/<id>/<name>`, or not followed by `{`, or a `}`
  missing at the end.

View effects (`view.effects`, [api/ui.md](api/ui.md)) take shader names the same way: `sf.view`
accepts only names under your own `models/plugins/<id>/`, normally shaders from this file.
Miraluka Vision's package shows `.tga` images used that way.

### Emotes

A plugin with a server half that declares `anim.self` may bring its own humanoid animations:

- `models/plugins/<id>/clips.gla`: one Ghoul2 animation library (MDXA, version 6) with 1 to
  65535 frames and up to 1024 bones, built on the game's humanoid skeleton. A library whose
  skeleton does not match the player's model shows an idle pose instead.
- `clips.cfg` at the root: up to 16 KiB of text, one clip per line, blank lines allowed.

```
<slot> <emote> <RAW_NAME> <first> <count> <loop> <fps> [<alias> ...] [@hands <model> <scale> <roll>]
```

| Field | Rule |
|---|---|
| `slot` | 0 to 63, once in the file. Slots are shared by every plugin running on the server, and a slot another running plugin holds stops this server half at start: pick slots no plugin you run beside uses (Instruments uses 0 to 9) |
| `emote` | The emote's name: a lower-case letter, then `a-z`, `0-9` and `_`, at most 48 characters. Not a name the game or another running plugin uses |
| `RAW_NAME` | `BOTH_` followed by at least one of `A-Z`, `0-9` and `_`, at most 48 characters in all. Not in use either |
| `first`, `count` | The first frame (from 0) and the number of frames, inside the library |
| `loop` | `-1` to hold the last frame, or equal to `count` to repeat the clip |
| `fps` | 1 to 100 |
| `alias` | Up to four more names for the same emote, by the `emote` rule. No two names on a line may match, ignoring case |
| `@hands` | Optional, last: a `models/…md3` path (lower case, at most 63 bytes, no `..`, `//` or `/.`) drawn in each hand, a scale of 1 to 200 percent and a roll of 0 to 359 degrees |

Fields are separated by spaces or tabs; each is under 64 bytes. For example:

```
14 bandwave BOTH_BANDWAVE 120 30 30 25 bigwave
15 banddrum BOTH_BANDDRUM 150 40 -1 20 @hands models/plugins/my_band/stick.md3 100 90
```

The first line plays frames 120 to 149 over and over at 25 frames a second; the second plays
frames 150 to 189 once and holds the last, with `stick.md3` from the package in each hand. Each
clip becomes an emote under its name and aliases while the plugin runs. The server half plays one
on a player with `sf.anim_play(peer, "bandwave")` and ends it with `sf.anim_stop(peer)`
([api/items-animation.md](api/items-animation.md)). Where
the clip is not available, an idle pose shows instead.

### Naming assets from a script

| Asset | In the package | A script writes |
|---|---|---|
| Sprite | a line of `atlas.txt` | its name: `scanner` |
| Package sound | `sounds/chime.wav` | `chime` |
| Game sound | `sound/plugins/<id>/beep.wav` | the full path, `sound/plugins/<id>/beep.wav` |
| Model | `models/plugins/<id>/chip.md3` | the full path, `models/plugins/<id>/chip.md3` |
| Shader | a shader named `models/plugins/<id>/glow` in the shader file | the full name, `models/plugins/<id>/glow` |

Everything is lower case and exact. Sounds, models and shaders that come with the game are named
the same way, by their full paths, wherever a call accepts them. Built-in sprites, icons and
effects have names of their own: `sprite=`, `icon=`, `aura=`, `efx=` and `sound=` in effect, tag
and ability options choose from the game's catalogue, and `art=` from your atlas.

## When a package is refused

The plugin manager lists a refused package with the first problem the game found, and
`plugin list` (client) and `sf_plugin list` (server) show it in the console. Fix it and read the
folder again (`plugin rescan` on the client, `sf_plugin reload` on a server) to see the next one.
The guide lists [the common ones](../README.md#when-a-package-is-refused); here is every
reason a package made as this page describes can meet, as the game words it. `'x'` stands for
the entry's name.

### The manifest

These are shown after `plugin.manifest: `.

| Reason | Because |
|---|---|
| *Invalid API 2 package manifest or role capabilities* | Any of: a line with no `=`; a key not in the table above, or given twice; one of the ten required keys missing; `client` not exactly `client.lua`; `server` neither empty nor `server.lua`; an `id` over 32, `name` over 60 or `version` over 20 characters; an unknown capability, one listed twice, one for the wrong half, a space, an empty item or a trailing comma in a list; `server_capabilities` not empty when `server` is |
| *Unsupported package format (this StoryForce reads format=2)* | `format` is not exactly `2` |
| *Unsupported plugin API (this StoryForce provides api=2)* | `api` is not exactly `2` |
| *Unsupported plugin protocol (this StoryForce speaks protocol=1)* | `protocol` is not exactly `1` |
| *Invalid manifest: require api=1, id, name, version and known capabilities* | `id` is empty or uses a character other than `a-z`, `0-9` and `_`, or `name` or `version` is empty or holds `^` or a character outside printable ASCII |
| *description must be 1 to 96 characters* | Empty, or over 96 once the spaces at its ends are trimmed |
| *description may use only plain printable ASCII, without ^, a double quote or a backslash* | As it says |
| *data_version must be a whole number from 1 to 1000000* | As it says, with digits only and no leading zero |
| *This package needs replacing with a newer version* | A capability name that 0.9 refuses outright |
| *chat.mark needs chat.read*, *chat.edit needs chat.read*, *world.instance needs world.areas*, *net.sendfile needs net.service* | A capability declared without the one it needs |
| *net.service cannot be combined with net.server, media.playback or media.images*, *net.service cannot be combined with file.pick* | As it says |
| *Unknown service_ key in the manifest (this package may need a newer StoryForce)* | A key starting with `service_` that this game does not know |

Only the first problem found is shown. A plugin that declares `net.service` has further refusals
for its own keys, which this reference does not cover.

### The package's entries

| Reason | Because |
|---|---|
| *Package has no plugin.manifest at the archive root* | No entry named exactly `plugin.manifest`: usually the files sit inside a folder in the zip |
| *Package has no client.lua at the archive root* | No entry named exactly `client.lua` |
| *Manifest declares server.lua but the archive has none* | `server=server.lua` with no `server.lua` entry |
| *Archive contains server.lua but the manifest does not declare it* | A `server.lua` entry with `server=` empty |
| *Archive entry 'x' is empty or too large* | A file past its own limit (`plugin.manifest` 4 KiB, `client.lua` 256 KiB, `server.lua` 64 KiB, `atlas.png` 1 MiB, `atlas.txt` 12 KiB, `clips.cfg` 16 KiB), or one of those, a model, a texture, `clips.gla` or a game sound that is empty |
| *Archive entry 'x' is not plain text* | A text file holding a control byte other than tab, carriage return and line feed. Compiled Lua is refused this way |
| *Package has atlas.png but no atlas.txt (ship both or neither)*, and the reverse | One of the pair alone |
| *atlas.png is not a PNG image (bad signature)* | Not a PNG file |
| *atlas.txt is not a valid atlas map* | A line outside the rules in [The atlas](#the-atlas-sprites-and-icons) |

### Sounds

| Reason | Because |
|---|---|
| *Package entry 'x' must be in the lower-case sounds/ folder* | `Sounds/`, `SOUNDS/` or any other capitalisation |
| *Package entry 'x' is in a subfolder of sounds/ (only sounds/&lt;name&gt;.wav)* | As it says |
| *Package entry 'x' under sounds/ is not a &lt;name&gt;.wav sound* | Another file type, or `.WAV` |
| *Package sound 'x' has a name longer than 24 characters* | As it says |
| *Package sound 'x' has a name outside a-z 0-9 _* | As it says |
| *Package has more than 32 sounds under sounds/* | As it says |
| *Package sound 'x' is empty*, *Package sound 'x' is larger than 2 MiB* | As it says |
| *Package sound 'x' is not a supported WAV (16-bit PCM, mono or stereo, 22050, 44100 or 48000 Hz, at most 60 seconds)* | See [Package sounds](#package-sounds) |
| *Package entry 'x' must be a lower-case sound/plugins/&lt;id&gt;/&lt;name&gt;.wav of at most 63 bytes* | Anything under `sound/` (any capitalisation) that is not one of your game sounds |
| *Package sound art 'x' is not a 16-bit PCM WAV (mono or stereo; 22050, 44100 or 48000 Hz; at most 2 MiB)* | A game sound outside the WAV rules |

### Models, shaders and emotes

| Reason | Because |
|---|---|
| *Package art 'x' has a path longer than 63 bytes* | As it says |
| *Package art 'x' is not a lower-case name (a-z 0-9 _ - .) ending .md3, .jpg, .png or .tga* | Another character or file type under `models/plugins/<id>/`, or a part starting with `.` |
| *Package entry 'x' must be in the lower-case models/plugins/&lt;id&gt;/ folder* | Your folder with different capitals |
| *Package entry 'x' is art outside models/plugins/&lt;id&gt;/ (or shaders/plugin_&lt;id&gt;.shader)* | Anything else under `models/` or `shaders/`, in any capitalisation, including another id's folder or a second shader file |
| *plugin_&lt;id&gt;.shader: …* | The shader file broke a rule in [The shader file](#the-shader-file); the reason follows: *the shader file is empty*, *the shader file is larger than 64 KiB*, *the shader file is not plain ASCII*, *a # outside a comment (use //)*, *a quote mark inside a word*, *a comment starts inside a word (put a space before it)*, *a brace or nothing in quotes*, *a comment or quote is never closed*, *a shader name is not models/plugins/&lt;id&gt;/&lt;name&gt;*, *a shader is named outside models/plugins/&lt;id&gt;/*, *a shader name is not followed by {* or *a shader is missing its closing }* |
| *Ship clips.cfg and the package's clips.gla … together* | One of the pair alone |
| *Plugin clips require server anim.self* | Emotes in a package with no server half, or without `anim.self` in `server_capabilities` |
| *Invalid plugin clips.gla* | Not an MDXA version 6 library within the frame and bone limits |
| *Duplicate plugin animation slot in clips.cfg* | Two lines with the same slot |
| *Invalid animation declaration in clips.cfg* | A line outside the rules in [Emotes](#emotes), or a table with no clips |

### The zip itself

| Reason | Because |
|---|---|
| *Not a ZIP archive (too small)*, *Not a ZIP archive (no end record)*, *Archive is empty* | Not a zip, or a zip with nothing in it |
| *Archive has more than 64 entries* | Folder entries count too |
| *Archive entry 'x' is larger than 2 MiB*, *Archive expands to more than 24 MiB* | Uncompressed sizes |
| *Archive entry 'x' exceeds the compression ratio limit* | Over 4 KiB and more than 100 times its compressed size |
| *Archive entry 'x': bad name length*, *absolute path*, *non-ASCII or control character in name*, *backslash in name*, *drive or stream separator in name*, *empty path component*, *'.' path component*, *path traversal* | The name rules in [Limits](#limits) |
| *Archive has a duplicate entry 'x'*, *Archive entries collide by case: 'x'*, *Archive entry 'x' is both a file and a directory* | As it says |
| *Archive entry 'x' is not a regular file (symlink or special file)*, *has setuid/setgid/sticky bits*, *is a reparse point*, *has inconsistent directory attributes*, *Archive directory entry 'x' is not empty* | The entry is marked as something other than a plain file or an empty folder (see [Building with your own script](#the-package-file)) |
| *uses an unsupported compression method*, *uses unsupported ZIP flags*, *needs an unsupported ZIP version*, *has a data descriptor without deflate* | A zip feature the game does not read: use stored or deflate entries from an ordinary zip tool |
| *zip64 archives are not supported*, *Archive entry 'x': zip64 is not supported*, *needs zip64*, *Multi-disk archives are not supported*, *is on another disk* | Zip64 or a split archive |
| *has corrupt compressed data*, *fails its CRC check*, *Malformed central directory*, *Central directory does not end at the end record*, *Central directory size mismatch*, *Inconsistent archive entry count*, *Archive comment contains ZIP records (ambiguous archive)*, *has a bad local header offset*, *has a bad local header*, *local header disagrees with the directory*, *local header overruns*, *has a different local name*, *data overruns the archive*, *has a missing or mismatched data descriptor*, *Stored archive entry 'x' has mismatched sizes*, *has no compressed data*, *Archive entry 'x': malformed extra field* | A damaged or unusually written zip: pack it again |
| *Archive entries overlap*, *Archive has unaccounted data between entries*, *Archive has unaccounted data before the central directory* | Data outside the entries, such as something joined to the front of the file |

### Finding the package

| Reason | Because |
|---|---|
| *Unsupported package file name (use letters, digits, . _ - and end in .pk3)* | The file name breaks the rule in [The package file](#the-package-file) |
| *File too large: …* | The `.pk3` is over 16 MiB |
| *Duplicate plugin id 'x' (also in &lt;file&gt;); remove one copy* | Two packages declare the same `id`: both are refused |
| *StoryForce's own copy of 'x' (&lt;file&gt;) is used instead; remove this one* | Your package uses the id of a plugin that comes with StoryForce (`custom_hud`) |
| *Plugin id x is also used by &lt;file&gt; in the game folder; remove one of them*, *Plugin id x is also used by another package in the homepath plugins folder; remove one of them*, and on a server *Duplicate plugin id 'x' (also in home plugins/&lt;file&gt;); remove one copy* or *(also in base plugins/&lt;file&gt;)* | A game can read two `plugins` folders, one in its install folder and one in your user folder. A different package with the same `id` in the other folder refuses both; an identical copy in both is read once, without a refusal |

## After a package is accepted

These stop a half as it starts. The manager shows the plugin as **Stopped** with the error, and
`sf_plugin info <id>` shows a server half's.

| Error | Because |
|---|---|
| *&lt;id&gt;:&lt;line&gt;: …* | A Lua syntax error, or an error in the script's top-level code (see [Limits](../README.md#limits)) |
| *bad extra argument #-1 to '?' (table expected, got …)* | The script does not end by returning its table of event handlers |
| *Host does not support capability &lt;name&gt;* | This game cannot provide a capability the manifest declares |
| *Invalid clip declaration or emote name / slot already in use* | The server half's emotes clash with the game's or another running plugin's names or slots, two names on one line of `clips.cfg` match, or `@hands` names a model under another plugin's `models/plugins/` folder |

A client that cannot register a package's emotes says the plugin *could not register its
packaged animations*, and the rest of the plugin runs.

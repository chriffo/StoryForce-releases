# Making StoryForce plugins

A StoryForce plugin is a small package of Lua scripts that adds something to the game: a window,
a tool, a card table, a shared board. Players and server hosts install the packages they want,
and each player chooses which ones to run.

This guidance is for **StoryForce 0.9.1**. It covers enough to write, pack, test, save data and
share a plugin, with a complete example to start from:
[`examples/hello-world/`](examples/hello-world/). The [reference](reference/) has the rest:
every call, every event, the window format, option strings, limits and package rules, each with
its exact arguments, return values and refusal reasons. Every capability is listed in
[plugin-capabilities.md](../plugin-capabilities.md), and the Lua of the official plugins is in
[plugins](../plugins/).

## What a plugin is

A plugin is one `.pk3` file, an ordinary zip archive with a different extension. It holds:

| File | |
|---|---|
| `plugin.manifest` | What the plugin is called and what it is allowed to do. Required. |
| `client.lua` | The **client half**: runs in each player's game and draws its windows. Required, even for a plugin that does most of its work on the server. |
| `server.lua` | The **server half**: runs on the game server, shared by every player using the plugin. Optional. |

A package may also carry art, models and sounds for the richer capabilities. This guidance does
not cover them yet.

The two halves run separately, in their own sandboxes, and talk to each other only by sending
short text messages. A plugin with a server half needs the **byte-for-byte identical** `.pk3`
on the server and on every player's computer. The game identifies a plugin by the SHA-256 of
the whole file, so a different copy counts as a different version.

Plugins are never downloaded from a server and never switched on by one. Each player installs
the file and turns it on themselves, after reading what it is allowed to do. The one exception
is Custom HUD, which comes with StoryForce and is on until the player turns it off.

## Your first plugin

The [Hello World example](examples/hello-world/) is a window with a **Wave** button. Pressing it
tells the server, and the server tells everyone using the plugin who waved and how many waves
there have been on this map.

[Make your first StoryForce plugin](https://storyforce.fyi/docs/plugins/make-your-first-plugin/)
on storyforce.fyi walks the same example in game: change its button, install it on a server and
test it with a second player.

### 1. Pack it

Put the files at the **root** of the zip. Zip the files, not the folder that holds them: a
package whose files sit inside a folder is refused with *Package has no plugin.manifest at the
archive root*.

On macOS or Linux, from inside `examples/hello-world/`:

```sh
zip -X hello-world.pk3 plugin.manifest client.lua server.lua
```

On any system with Python 3, from the same folder:

```sh
python3 -m zipfile -c hello-world.pk3 plugin.manifest client.lua server.lua
```

On Windows, use `python` in place of `python3`. You can also select the three files (not the
folder) in 7-Zip and add them to a `.zip` archive, then rename it to `.pk3`.

### 2. Install it

Copy the `.pk3` into the `plugins` folder inside your StoryForce folder, on your own computer and
on your server:

```
<your StoryForce folder>/plugins/hello-world.pk3
```

Not next to `storyforce.pk3`: plugins are only read from `plugins/`.

### 3. Turn it on

- **Server.** A server starts every plugin with a server half on the next map load. In the server
  console, `sf_plugin list` shows what it found and `sf_plugin info hello_world` shows the
  details. To refuse it, or to get it in for a quick test, see *Testing* below.
- **Player.** In game, press **ESC**, open **Settings** and the **PLUGINS** tab (or type
  `plugins` in the console). Pick **Hello World**, press **TURN ON**, read what it may do and
  press **ALLOW**. Then press **OPEN**, or type `plugin open hello_world`.

Press **Wave**. Everyone with the window open sees the line change.

## The manifest

`plugin.manifest` is plain text, one `key=value` per line. Lines starting with `#` are comments.
Each key appears at most once, and any key not listed here refuses the package.

```
format=2
api=2
id=hello_world
name=Hello World
description=A first plugin: a window with a Wave button that the server shares
version=0.1.0
protocol=1
client=client.lua
server=server.lua
client_capabilities=ui.panel,net.server
server_capabilities=net.clients,clock.monotonic
```

| Key | |
|---|---|
| `format`, `api` | Always `2`. |
| `id` | The plugin's permanent identity: 1 to 32 characters of `a-z`, `0-9` and `_`. Two packages with the same id in one folder are both refused. Never change it once people use your plugin. |
| `name` | Shown to players: 1 to 60 printable ASCII characters, without `^`. |
| `description` | Optional. One short sentence saying what the plugin is for, shown under its name: 1 to 96 plain characters, without `^`, `"` or `\`. |
| `version` | Your version, such as `0.1.0`: 1 to 20 printable ASCII characters, without `^`. Shown to players; the file's hash is what really identifies it. |
| `protocol` | `1`. |
| `client` | `client.lua`. |
| `server` | `server.lua`, or nothing after the `=` for a plugin with no server half. A `server.lua` in the zip that the manifest does not declare refuses the package. |
| `client_capabilities`, `server_capabilities` | What each half may do, separated by commas with no spaces (see *Capabilities*). Either may be empty, and `server_capabilities` must be empty when `server` is. |
| `data_version` | Optional. The version of the way your plugin lays out its saved data, a whole number from 1 to 1000000; 1 when left out. See *Saving data*. |

A plugin that signs in to a website (the `net.service` capability) has four more keys, which
this guidance does not cover. [Packages](reference/packages.md) has the full rules for the
manifest, the package file and the art, sounds and models a package may carry.

## Scripts and events

Each script runs once when the plugin starts and **returns a table of event handlers**. Every
handler is optional: leave out the ones you don't need.

```lua
return {
    open = function() ... end,
    action = function(id) ... end,
}
```

**Client events**

| Event | When |
|---|---|
| `open()` | The player opened the plugin (OPEN in the manager, or `plugin open <id>`). |
| `action(id)` | The player pressed a button in its window; `id` is the button's id. A control in a custom window passes its value as a second argument. |
| `close()` | The player closed its window. |
| `message(payload)` | The server half sent a message. |
| `session("up")` | With `net.server`: the connection to the server half is now live, so `sf.send` can reach it. |

**Server events**

| Event | When |
|---|---|
| `connect(peer, name)` | A player's client half connected. `peer` is a handle such as `c0_1`: use it to reply to that player. |
| `message(peer, payload)` | That player's client half sent a message. |
| `disconnect(peer)` | That player left or turned the plugin off. |
| `tick()` | Once a second. |
| `shutdown()` | The server half is stopping, for example at a map change. |

Either half may also get `migrate(from, to)` when the plugin's `data_version` has changed (see
*Saving data*). Many capabilities add events of their own: [Events](reference/events.md) lists
all of them, for both halves, with their exact arguments.

### What the sandbox has

The scripts run in Lua 5.5 with a reduced library:

- `assert`, `error`, `ipairs`, `next`, `pairs`, `select`, `tonumber`, `tostring`, `type`;
- `string.byte`, `char`, `len`, `sub`, `lower`, `upper` and `rep` (also as methods, `s:sub(1, 3)`);
- `math.floor`, `ceil`, `abs`, `min`, `max`; `table.concat`, `insert`, `remove`;
- `sf.split(text, sep [, max])`, which splits on one separator byte, and `sf.clean(text [, max])`,
  which turns any text into a safe single line, at most 96 characters unless you pass a larger
  `max` (it may return `""`);
- everything else in the `sf` table, as your capabilities allow.

There is **no** `io`, `os`, `require`, `load`, `string.format`, `string.find` or any other
string pattern function, and no coroutines. Each half is a single file: there is no way to load
another script, so shared code is copied into both.

### Limits

Each event, and the script's first run, gets **100,000 Lua instructions**, a limited number of
calls to the game (32 on the client, 64 on the server) and a time limit: **50 ms on the
server**; on the client 250 ms, but 50 ms for a `message` event and 20 ms for a `timer`, `key`,
`chat` or `chat_click` event. A client `timer`, `key`, `chat` or `message` event that uses half
its time or more counts as slow, and five slow events, each within 10 seconds of the one before,
stop the client half. Each half may use 4 MiB of memory. Saving data has its own allowance (see
*Saving data*). [Limits and budgets](reference/limits.md) has every limit.

**Any error, or going past one of these limits, stops that half of the plugin.** Other limits,
such as how often a call may run, make the call return a refusal such as `"rate"` or `"full"`
instead. A stopped half starts again on the next map load. A stopped client half also starts
again when the player turns it off and on in the manager, or turns on a replaced file,
and the operator can restart a stopped server half at once with `sf_plugin enable <id>` or
`sf_plugin reload`. Other plugins carry on. Keep server events short and do heavy work a little
at a time from `tick()`.

## Talking between the halves

| Call | Capability | |
|---|---|---|
| `sf.send(payload)` | `net.server` (client) | To this plugin's server half. |
| `sf.send_to(peer, payload)` | `net.clients` (server) | To one player's client half. |
| `sf.send_all(payload)` | `net.clients` (server) | To every player using the plugin; returns how many. |

`sf.send` and `sf.send_to` return `true`, or `false` and a reason: `"offline"` when there is no
connection (on the client, not yet: wait for the `session` event, or let the player try again),
`"rate"` or `"full"` when messages are going out too fast, and `"budget"` when the event has
used its calls to the game. Hello World shows the player which it was.

A payload is 1 to 2048 bytes of text: no control characters except newline. A common pattern is
a few fields joined by `\n` and split with `sf.split(payload, "\n")`.

**Never trust a payload.** Anyone can send your server half anything, and a player's name is
whatever they chose. Check that every message has the shape you expect, ignore the ones that
don't, and run any text you show through `sf.clean`. The server half should limit how often
each player can make it do work, as Hello World does with its two-second wave limit.

The game, not the payload, says who sent a message: trust `peer`, never a name inside the text.

## Windows

The simplest windows come from three client calls:

| Call | Capability | |
|---|---|---|
| `sf.panel(title, lines, buttons)` | `ui.panel` | A window with a title (up to 60 characters), up to 12 lines of up to 96 characters, and 1 to 8 buttons. |
| `sf.menu(title, buttons)` | `ui.menu` | A title and 1 to 8 buttons. |
| `sf.notice(text)` | `ui.menu` | A short message (up to 160 characters) shown for a few seconds. |

Buttons are `{ id = "wave", label = "Wave" }`: the id is `a-z`, `0-9` and `_`, the label up to 60
characters, and no two buttons share an id. Text must be plain printable characters with no `^`
colour codes, and a panel line may not be empty (use `" "` for a blank line).

**A window can only be opened because the player asked**: during `open` or `action`, or another
event that comes straight from the player's own input: `command` (see `ui.command` below),
`chat_click` or `use`. From any other event, such as `message` or `timer`, the same call only refreshes a
window that is already open, and returns `false` otherwise. A message from the server can never
pop a window up.

Richer windows, with their own layout, art and controls, use the `ui.scene` capability.
[Custom windows](reference/windows.md) gives the whole format with worked examples; most of the
official plugins in [plugins](../plugins/) use one.

## Capabilities

Every capability a plugin declares is listed on the screen where the player turns it on, in plain
words, and the player agrees to that exact list. Calling something the manifest does not declare
stops the plugin with *Capability not declared*. Declare only what you use: players read the
whole list before they agree.

A few to start with:

| Capability | Half | Gives you |
|---|---|---|
| `ui.panel`, `ui.menu` | client | The windows above. |
| `net.server` | client | `sf.send`, and `message` and `session` events from the server half. |
| `net.clients` | server | `sf.send_to`, `sf.send_all`. |
| `clock.monotonic` | server | `sf.now()`: seconds, always increasing, for timing and rate limits. |
| `random.secure` | server | `sf.random(n)`: a fair random whole number from 1 to `n` (at most 1,000,000), for dice and shuffles. |
| `clock.timer` | client | `sf.timer(id, ms)` calls your `timer(id)` event once, after 100 ms to 10 minutes (up to 8 at a time); `sf.timer_cancel(id)`; `sf.now()`; `sf.wall()` for the date and time in UTC. |
| `ui.hud` | client | `sf.hud(text [, tone])`: one short line (up to 40 characters) on the player's HUD, tone `"plain"`, `"accent"`, `"good"`, `"bad"` or `"muted"`; `sf.hud()` clears it. |
| `ui.command` | client | A `command(text)` event when the player types or binds `plugin do <id> <text>`, and, from 0.9.1, slash commands of its own (`sf.command_define`). |
| `chat.act` | server | `sf.act(peer, text)`: an action line in chat as that player's character, marked with the plugin's name. Only for the player whose message you are handling. |
| `config.operator` | server | `sf.config(key)`: a setting the server's operator gives the plugin with `sf_plugin set <id> <key> <value>`. |
| `storage.local`, `storage.player`, `storage.server` | client, server, server | Saving data: see below. |

StoryForce 0.9.1 has 105 capabilities, for sounds, keys, chat, the scene's story variables, Force
powers, NPCs, the director's tools and more. [plugin-capabilities.md](../plugin-capabilities.md)
lists them all, with the words players see for each and the official plugins that use it, and
the rules for combining them. The [reference](reference/#capabilities-the-calls-and-events-each-one-unlocks)
lists the calls and events each one unlocks.

## Saving data

A plugin saves with `sf.data`, one set of calls for both halves. Where the data lives depends on
the **scope**, and each scope needs its capability:

| Scope | Half | Capability | Holds | Up to |
|---|---|---|---|---|
| `"profile"` | client | `storage.local` | This player's data, on their own computer, for every server and map. | 256 keys, 1 MiB |
| `"map"` | client | `storage.local` | The same, kept separately for each map. | 64 keys, 256 KiB a map |
| `"account"` | server | `storage.player` | One player's data on their StoryForce account. | 64 keys, 256 KiB a player |
| `"character"` | server | `storage.player` | One player's data on the character they are playing. | 64 keys, 256 KiB a character |
| `"server"` | server | `storage.server` | Data shared by everyone who uses the plugin on this server. | 400,000 keys, 256 MiB |

```lua
sf.data.get(scope, key [, opts])          --> value, version, tags
sf.data.put(scope, key, value [, opts])   --> the new version
sf.data.del(scope, key [, opts])          --> true
sf.data.list(scope [, opts])              --> { key, ... }, total
sf.data.find(scope [, where [, opts]])    --> { { key =, value =, version =, tags = }, ... }, total
sf.data.usage(scope [, opts])             --> { keys =, bytes =, max_keys =, max_bytes = }
sf.data.batch(ops)                        --> server only: up to 8 puts and deletes, all or none
sf.data.next_id(name)                     --> storage.server only: 1, 2, 3 ... never reused
```

- **Keys** are 1 to 48 characters of `a-z`, `0-9`, `_`, `.` and `-`, not starting with `.`.
- **Values** are any Lua value except `nil`: text, numbers, `true`/`false` and tables of them,
  at most 16 KiB once saved, nested at most 8 deep, and no table with more than 256 named fields.
  Text comes back exactly as it was saved, and must be valid UTF-8 with no zero byte. A table
  is a list or a set of named fields, never both.
- **`opts`** is always the last argument. `who = peer` names the player for `"account"` and
  `"character"`, and is required there. `version = n` on `put` or `del` acts only if the saved
  version is exactly `n` (0: only if there is nothing yet), so two changes cannot overwrite each
  other. `tags = { a =, b =, n =, m = }` on `put` gives `find` something to match: `where` is a
  table of `prefix`, `a`, `b`, `n` and `m`, all of which must match. `list` and `find` come in
  pages, chosen with `page` and `per` in `opts`; `list` takes a `prefix` there too.
- **Every call can fail**, answering `nil` and a reason: `"none"` (no such key), `"login"` (the
  player is not logged in, or not playing a character of their own), `"stale"` (a `version` did
  not match), `"full"` (past the scope's limit), `"rate"`, `"corrupt"` (the saved value cannot be
  read: write over it or delete it) and `"unavailable"`. Only writes answer `"rate"`. **Never write over a key you could not
  read because it was `"unavailable"`**: the data is still there.
- **Each event may make 48 reads** (`get`, `list`, `find`, `usage`) **and 8 writes** (`put`,
  `del`, `batch`, `next_id`); past either, the plugin stops. These do not count against the
  calls to the game. Each plugin may write 40 keys a second, more in short bursts.

On the client, with `storage.local`:

```lua
local n = sf.data.get("profile", "my_waves")           -- nil, "none" the first time
local version, why = sf.data.put("profile", "my_waves", (n or 0) + 1)
if not version then sf.notice("Not saved: " .. why) end
```

On the server, with `storage.player`, keeping a player's best score on their account:

```lua
local best, why = sf.data.get("account", "best", { who = peer })
if best == nil and why ~= "none" then return end       -- "login", "unavailable": leave it
if best == nil or score > best then
    sf.data.put("account", "best", score, { who = peer })
end
```

**Changing what you save.** When a new release lays its data out differently, raise `data_version`
in the manifest. The first time each half starts with the new number, its `migrate(from, to)` event
runs (on the client only with `storage.local`), with the old and new numbers as text, before any
other event: a player who never used the plugin gets it too, with nothing saved. The new number is
kept only if `migrate` finishes without an error. The top-level code runs before `migrate`, so do
data work in events. Account and character data of players who are not online cannot be reached
there: keep a format number inside such values and update them when you read them.

Server operators can `sf_plugin export <id>` a plugin's saved data to a file, `sf_plugin import`
it back, and `sf_plugin forget <id>` to delete it all.

## Testing

- **After changing a file**, pack it again and copy it over the old one. On the client,
  `plugin rescan` reads the `plugins` folders again. On the server, `sf_plugin reload` restarts
  every server plugin. Because the file changed, the game asks you to turn the plugin on again.
- **Both halves must be the same file.** If the server has a different copy, the manager shows
  the plugin as **Wrong version**.
- **When a plugin stops**, the manager shows it as **Stopped**, with the error. See *Limits* for
  when it starts again.
- `plugin info <id>` (client) and `sf_plugin info <id>` (server) print what the game read from
  the package. Players can type `/serverplugins` to see which plugins a server runs.
- A server operator can limit which plugins run with `sf_pluginsallow`, a comma-separated list of
  ids. An empty list allows them all. Players' games keep to it too, client-only plugins
  included: on that server the manager shows a plugin it leaves out as **Not allowed**.

## When a package is refused

The manager lists refused packages with the reason. These are the reasons for the most common
mistakes, as the game words them:

| You see | Because |
|---|---|
| *Package has no plugin.manifest at the archive root* | The files are inside a folder in the zip. Zip the files themselves. |
| *Package has no client.lua at the archive root* | Every plugin needs a `client.lua`, even if it only returns `{}`. |
| *Archive contains server.lua but the manifest does not declare it* | Add `server=server.lua` to the manifest, or leave `server.lua` out. |
| *Invalid API 2 package manifest or role capabilities* | A missing, unknown or repeated key, an unknown capability, a space in a capability list, or a capability listed for the wrong half (such as `net.clients` in `client_capabilities`). |
| *Invalid manifest: require ... id, name, version and known capabilities* | An `id` that is empty or has characters other than `a-z`, `0-9` and `_`, or a `name` or `version` that is empty or uses `^`. |
| *Unsupported package format*, *Unsupported plugin API* or *Unsupported plugin protocol* | `format` and `api` must be `2`, and `protocol` must be `1`. |
| *description may use only plain printable ASCII, without ^, a double quote or a backslash* | As it says; also keep it to 96 characters. |
| *data_version must be a whole number from 1 to 1000000* | As it says, with no sign or leading zero. |
| *This package needs replacing with a newer version* | It names a capability StoryForce 0.9 refuses outright. |
| *... is not a regular file (symlink or special file)* | The zip tool marked the files oddly. If you build packages from your own Python script, add them from disk with `ZipFile.write`: `ZipFile.writestr` with a bare file name produces entries the game refuses. |

A Lua syntax error stops that half when it starts and shows the line, such as
*hello_world:45: '}' expected*. [Packages](reference/packages.md) lists every refusal.

**Package limits in 0.9:** the `.pk3` at most 16 MiB, at most 64 entries (folder entries included), each at most 2 MiB
uncompressed and 24 MiB in all, and no file over 4 KiB compressed more than 100 to 1;
`client.lua` at most 256 KiB, `server.lua` at most 64 KiB, `plugin.manifest` at most 4 KiB.
Scripts are plain text, never compiled Lua. File names use `/`, never `\`, are at most 128
characters, and two names may not differ only in case. The game looks at no more than 32 `.pk3`
files in each `plugins` folder.

## Sharing your plugin

- Give people the `.pk3` exactly as you packed it. Anyone who repacks it makes a different
  plugin as far as the game is concerned.
- Say which half people need: everyone using a plugin with a server half needs the same file as
  the server; a client-only plugin works on any server that allows it.
- Publish the file's SHA-256 beside it, so people can check they have your copy.
- Change `version` with every release, and never change `id`.
- Players turn the plugin on again after every update, because the file is new. Keep the
  capability list stable so the screen they see stays familiar.

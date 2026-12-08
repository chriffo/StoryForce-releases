# Plugin capabilities

Every capability a StoryForce plugin can ask for, as of **StoryForce 0.9.1**, and which of the
official plugins use it.

A plugin's `plugin.manifest` lists what each half may do: `client_capabilities` for the half that
runs in the player's game, `server_capabilities` for the half on the server. Before a player turns
a plugin on, the game lists every capability it asks for in the words below, and the player agrees
to that exact list. Calling something the manifest does not declare stops the plugin with
*Capability not declared*, so declare only what you use: players read the whole list.

[plugin-guidance](plugin-guidance/) shows how to write, pack and test a plugin, its
[reference](plugin-guidance/reference/#capabilities-the-calls-and-events-each-one-unlocks) lists
the calls and events each capability unlocks, and [plugins](plugins/) holds the Lua of the
official plugins, to see each capability in use.

There are 49 client capabilities and 56 server capabilities. The official
plugins use 68 of the 105; the rest are marked *None yet*. Four are new in 0.9.1: `players.names`
on the client, and `actor.attach`, `game.rules` and `world.stamps` on the server. A 0.9 game does
not know them and refuses a package that declares one.

## Client capabilities

For `client_capabilities`.

| Capability | What the player is asked to allow | Official plugins using it |
|---|---|---|
| `anim.preview` | Pose a preview copy of your character. | None yet |
| `anim.studio` | Move the camera around your character and show a pose on your own body, to you only. | None yet |
| `audio.voices` | Play its own sounds to you, many at once, at a pitch and time it chooses. | **Instruments** |
| `capture.clean` | Take clean screenshots through photo mode. | None yet |
| `chat.compose` | Open your chat box with text filled in, which only you can send. | None yet |
| `chat.edit` | Change or hide what other players' lines say in your chat box (a changed line shows a \*). | None yet |
| `chat.mark` | Colour words in the chat lines you see. | **Text Alerts** |
| `chat.notices` | Read the centred notices directors and the game show you, each as it arrives. | None yet |
| `chat.read` | Read the chat you see, each line as it arrives, and the lines you click when you pick one. | **Text Alerts** |
| `clock.timer` | Run on a timer and read the time while the game is open. | **Average Heighterizer**, **Instruments**, **Text Alerts**, **Tracker** |
| `file.pick` | Read a file you pick for it from your plugin-media folder. | **Instruments** |
| `game.telemetry` | Read your game's readouts: ping, frame rate, packet loss, map time and level time. | None yet |
| `map.catalog` | Choose from the maps you have installed. | **Holo Table** |
| `map.file` | Read which file this map came from. With `net.service` the list adds "and its fingerprint". | None yet |
| `map.info` | Read which map you are on. | **Holo Table** |
| `map.layout` | Read the shape of this map. | **Holo Table** |
| `media.images` | Offer image upload for boards (not available yet). | None yet |
| `media.playback` | Play sound and video you pick, or media this server offers, through an enabled media provider. | None yet |
| `net.sendfile` | Send that site a file you approve each time in StoryForce's own window. The real line names the site. | None yet |
| `net.server` | Exchange messages with its copy on the server. | **Average Heighterizer**, **Holo Table**, **Instruments**, **My Room**, **Pazaak and Classic Sabacc**, **Tracker**, **Turn Tracker** |
| `net.service` | Sign you in at the site its package names and send that site what it reads here. The real line names the site. | None yet |
| `players.nearby` | See who is near you and who you are looking at (names and distances only). | None yet |
| `players.names` | See who is connected with their character's species, and change the names you are shown for them. | None yet |
| `presets.exchange` | Import and export small preset files in its own folder. | None yet |
| `prop.adjust` | Open the in-world prop editor when you choose to adjust a model. | **Instruments** |
| `scene.clocks` | Read the mission clocks a director shows you, and know when they move. | None yet |
| `self.focus` | Know whether the game window is focused, in the background or minimised. | **Text Alerts** |
| `self.position` | Read where you are standing. | **Holo Table** |
| `self.state` | Read your name, character and what your HUD shows of you (health, shield, Force, weapon and ammo, running powers, your vehicle), and know when you spawn, die, change character, land a hit, gain XP or are given something. | **Text Alerts**, **Tracker** |
| `self.view` | Read where you are looking from. | None yet |
| `storage.local` | Save its own data on this computer. | **Average Heighterizer**, **Custom HUD**, **Instruments**, **Miraluka Vision**, **Text Alerts**, **Tracker** |
| `ui.attention` | Flash the game's taskbar button when it is in the background. | **Text Alerts** |
| `ui.board` | Show a shared tactical board. | **Holo Table** |
| `ui.callout` | Show large words that fly across your screen. | **Text Alerts** |
| `ui.command` | Respond to commands you type for it, and add its own. | **My Room** |
| `ui.entry` | Add an entry for itself to the ESC menu's tool list. | **My Room**, **Turn Tracker** |
| `ui.hud` | Show a small line of text on your HUD. | **Tracker** |
| `ui.hudlayout` | Rearrange and restyle your HUD and console, add its own readouts to them, and open the HUD editor when you choose to. | **Custom HUD** |
| `ui.input` | Ask you to type short text. | **Average Heighterizer**, **Holo Table**, **Instruments**, **My Room**, **Text Alerts**, **Tracker**, **Turn Tracker** |
| `ui.instrument` | Show a small read-only instrument on your HUD. | **Tracker** |
| `ui.keys` | Read the keys you press while its window is open. | None yet |
| `ui.menu` | Show menus and short notices on your screen. | **Custom HUD**, **Instruments**, **Miraluka Vision**, **Pazaak and Classic Sabacc** |
| `ui.panel` | Show text panels with choices on your screen. | **Animal Influence and Force Light** |
| `ui.scene` | Draw its own window, using artwork from its package. | **Average Heighterizer**, **Holo Table**, **Instruments**, **Miraluka Vision**, **My Room**, **Pazaak and Classic Sabacc**, **Text Alerts**, **Tracker**, **Turn Tracker** |
| `ui.sound` | Play short sounds to you. | **Text Alerts**, **Tracker** |
| `ui.tools` | Open the game's building tools, such as Models or Lights, from its window. | **My Room** |
| `ui.widgets` | Use lists, switches and sliders in its window. | **Average Heighterizer**, **Holo Table**, **Instruments**, **Text Alerts**, **Tracker**, **Turn Tracker** |
| `view.effects` | Change how the world and other characters are drawn on your own screen. | **Miraluka Vision** |
| `view.render` | Draw a view of the map in its window. | None yet |

## Server capabilities

For `server_capabilities`. A plugin with no server half declares none.

| Capability | What the player is asked to allow | Official plugins using it |
|---|---|---|
| `ability.define` | Add Force powers and skills that any player can buy with XP and use. | **Animal Influence and Force Light**, **Instruments** |
| `actor.attach` | Attach a model to players' and NPCs' bodies, seen by everyone. | None yet |
| `actor.identity` | Know which character each player is playing, and keep one it relies on from being deleted. | **My Room** |
| `actor.info` | Read the name, health and Force of players and NPCs, and how far apart they are. | **Animal Influence and Force Light**, **Average Heighterizer**, **Instruments**, **My Room**, **Tracker**, **Turn Tracker** |
| `actor.roster` | List the players and NPCs on the server, for a director using it. | **Average Heighterizer**, **Tracker**, **Turn Tracker** |
| `actor.skills` | Read the skill levels of players' current characters. | None yet |
| `actor.tag` | Show small tags above players and NPCs, to everyone who can see them. | **Instruments**, **Turn Tracker** |
| `anim.cast` | Play Force-casting poses on players. | **Animal Influence and Force Light** |
| `anim.self` | Pose or animate your own character when you ask. | **Instruments** |
| `anim.world` | Hold or pose the NPC or vehicle you aim at (directors only). | None yet |
| `chat.act` | Post short action lines in chat as your character, marked with its name. | None yet |
| `clock.monotonic` | Use a timer. | **Holo Table**, **Instruments**, **My Room**, **Pazaak and Classic Sabacc**, **Tracker** |
| `clock.wall` | Read the current date and time. | **My Room** |
| `combat.act` | Heal, hurt, knock down or push players and NPCs, if this server allows it. | None yet |
| `combat.events` | Be told when players or NPCs it watches are hurt or killed. | None yet |
| `command.server` | Add its own commands and print short lines in players' consoles. | **Average Heighterizer**, **My Room**, **Turn Tracker** |
| `config.operator` | Read settings this server's operator gives it. | **Animal Influence and Force Light**, **Instruments** |
| `director.show` | Run centred announcements, fades, the slate, the progress clock and dice rolls, for a director using it. | None yet |
| `fx.attach` | Show glows, lights, effects and sounds on players and NPCs. | **Animal Influence and Force Light**, **Instruments** |
| `game.events` | Be told on the server when you speak, spawn, die or are downed. | **Instruments** |
| `game.rules` | Change game rules for everyone on the server, such as what Force powers cost. | None yet |
| `inventory.field` | Place and recover public scene items in the world, and issue them to players. | **Tracker** |
| `inventory.items` | Define inventory items that directors can give, and respond when you use one. | **Tracker** |
| `media.authorize` | Check access to board images. | None yet |
| `media.session` | Offer the server's approved media to players and keep their playback in step. | None yet |
| `net.clients` | Send messages to players who run this plugin. | **Average Heighterizer**, **Holo Table**, **Instruments**, **My Room**, **Pazaak and Classic Sabacc**, **Tracker**, **Turn Tracker** |
| `net.invite` | Let you invite the player you are facing to try it. | None yet |
| `npc.direct` | Make NPCs speak, emote, turn, walk and move, for a director using it. | None yet |
| `npc.events` | Be told when NPCs are spawned, killed or removed, and dress one a director just placed. | **Average Heighterizer** |
| `npc.mood` | Calm NPCs so they stop attacking for a while. | **Animal Influence and Force Light** |
| `npc.possess` | Let a player take control of an NPC, leaving their own body where it stands. | **Animal Influence and Force Light** |
| `npc.style` | Change NPCs' size, model, name, FYI, look, walk, run, language and attention for a director using it, and offer a height choice on directors' NPC Scale dial. | **Average Heighterizer** |
| `player.identity` | Read your account, character and rank, on the server. | **Average Heighterizer**, **Holo Table**, **Instruments**, **Pazaak and Classic Sabacc**, **Tracker** |
| `player.near` | Tell it which other players using it are near you. | **Instruments** |
| `player.origin` | Read where your character is, on the server. | **Holo Table** |
| `progress.award` | Give XP and items to players using it, when a director backs it. | None yet |
| `prop.show` | Show temporary model attachments on characters using this plugin. | **Instruments**, **Tracker** |
| `random.secure` | Use secure random numbers (shuffling, dice). | **Average Heighterizer**, **Pazaak and Classic Sabacc**, **Turn Tracker** |
| `scene.data` | Save a small note with the director's scenes and read it back when one loads. | **Tracker** |
| `storage.player` | Save its own data on your account and character, on the server. | **Holo Table**, **Instruments**, **Pazaak and Classic Sabacc** |
| `storage.server` | Save its own data on the server, shared by everyone who uses it. | **My Room** |
| `story.vars` | Read the scene's story variables; directors can set them, and fire trigger boxes or let it fire chosen ones for anyone. | None yet |
| `trigger.cues` | Be told when a trigger box calls it. | **Tracker**, **Turn Tracker** |
| `ui.ask` | Ask players to choose from a short list. | **My Room** |
| `ui.chip` | Show small status chips on players' HUDs and send them short console messages. | **Animal Influence and Force Light** |
| `ui.notify` | Show a centred line and a small list on players' screens, and play a short sound. | **My Room**, **Turn Tracker** |
| `world.areas` | Use the areas of the map a director marked. | **My Room** |
| `world.attachments` | Attach points to public scene NPCs, vehicles and placed models, and read where those points move. | **Tracker** |
| `world.beacons` | Show you glowing markers at points on the public map. | None yet |
| `world.display` | Show a board on a screen in the world, to everyone in the room. | **Holo Table** |
| `world.instance` | Make private copies of an area and move players in and out of them. | **My Room** |
| `world.markers` | Show markers in the world, to you and to others using it, where a player using it stands or aims. | None yet |
| `world.observation` | Measure your active item's distance and coarse facing toward a point on the public map. | **Tracker** |
| `world.points` | Read your position on the public map and place points as a scene director. | **Tracker** |
| `world.stamps` | Put props that directors saved into the world, where you or other players stand or aim. | None yet |
| `world.use` | Offer you, or every player, a Use prompt at points on the public map. | None yet |

## Rules for combining them

A package that breaks one of these is refused before the player is asked anything.

- `chat.mark` and `chat.edit` need `chat.read`.
- `net.sendfile` needs `net.service`.
- `net.service` cannot be combined with `net.server`, `media.playback`, `media.images` or
  `file.pick`. It needs four more manifest keys, which this guidance does not cover. A plugin
  that uses it may have no server half, no `.` or `/` in its name, and no
  "StoryForce" in its name or its site's.
- `world.instance` needs `world.areas`.
- A capability listed for the wrong half, or a name the game does not know, is refused as
  *Invalid API 2 package manifest or role capabilities*.

## By plugin

| Plugin | Client half | Server half |
|---|---|---|
| [**Animal Influence and Force Light**](plugins/animalinfluence-light/) | `ui.panel` | `config.operator`, `ability.define`, `actor.info`, `npc.mood`, `npc.possess`, `fx.attach`, `anim.cast`, `ui.chip` |
| [**Average Heighterizer**](plugins/average-heighterizer/) | `ui.scene`, `ui.widgets`, `ui.input`, `net.server`, `storage.local`, `clock.timer` | `npc.events`, `npc.style`, `actor.info`, `actor.roster`, `command.server`, `player.identity`, `net.clients`, `random.secure` |
| **Custom HUD** (ships inside the client) | `ui.menu`, `storage.local`, `ui.hudlayout` | No server half |
| **FFmpeg Media** (a native media provider) | Declares none: it plays audio and video for plugins with `media.playback` or `media.session` | Declares none |
| [**Holo Table**](plugins/holo-table/) | `ui.scene`, `ui.board`, `ui.input`, `ui.widgets`, `net.server`, `map.info`, `map.layout`, `map.catalog`, `self.position` | `net.clients`, `clock.monotonic`, `storage.player`, `player.origin`, `world.display`, `player.identity` |
| [**Instruments**](plugins/instruments/) | `ui.scene`, `ui.widgets`, `net.server`, `clock.timer`, `storage.local`, `audio.voices`, `file.pick`, `prop.adjust`, `ui.input`, `ui.menu` | `net.clients`, `clock.monotonic`, `player.near`, `player.identity`, `config.operator`, `ability.define`, `actor.info`, `storage.player`, `actor.tag`, `anim.self`, `prop.show`, `fx.attach`, `game.events` |
| [**Miraluka Vision**](plugins/miraluka-vision/) | `ui.menu`, `ui.scene`, `storage.local`, `view.effects` | No server half |
| [**My Room**](plugins/my-room/) | `ui.scene`, `ui.input`, `ui.entry`, `ui.command`, `net.server`, `ui.tools` | `net.clients`, `command.server`, `actor.info`, `actor.identity`, `world.areas`, `world.instance`, `storage.server`, `ui.ask`, `ui.notify`, `clock.monotonic`, `clock.wall` |
| [**Pazaak and Classic Sabacc**](plugins/pazaak-sabacc/) | `ui.menu`, `ui.scene`, `net.server` | `net.clients`, `random.secure`, `clock.monotonic`, `player.identity`, `storage.player` |
| [**Text Alerts**](plugins/text-alerts/) | `ui.scene`, `ui.input`, `clock.timer`, `ui.sound`, `chat.read`, `chat.mark`, `ui.callout`, `storage.local`, `self.state`, `ui.widgets`, `self.focus`, `ui.attention` | No server half |
| [**Tracker**](plugins/tracker/) | `ui.scene`, `ui.input`, `net.server`, `clock.timer`, `ui.hud`, `ui.sound`, `self.state`, `storage.local`, `ui.instrument`, `ui.widgets` | `net.clients`, `scene.data`, `trigger.cues`, `actor.info`, `actor.roster`, `player.identity`, `world.points`, `inventory.items`, `world.attachments`, `inventory.field`, `world.observation`, `clock.monotonic`, `prop.show` |
| [**Turn Tracker**](plugins/turn-tracker/) | `ui.scene`, `net.server`, `ui.input`, `ui.entry`, `ui.widgets` | `net.clients`, `random.secure`, `actor.info`, `command.server`, `actor.tag`, `actor.roster`, `ui.notify`, `trigger.cues` |

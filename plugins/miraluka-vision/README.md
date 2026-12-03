# Miraluka Vision

See the world the way a Miraluka does: through the Force. The world drains of colour and
falls dark, its edges (wall seams, door frames, the outlines of things) are traced in faint
lines of light, and every living being glows with a slowly moving aura. A pulse can travel out
from you, brightening the lines as it passes. Only your own screen changes; the HUD, the chat
and the menus are left alone.

Version 1.0.0. The look is now this plugin's own: the game draws it through its generic view
effects (`sf.view`), and every number and every piece of art that makes it Miraluka sight lives
in this package.

## Use

1. Install `miraluka-vision.pk3` in `StoryForce/plugins/` on **your own game** and enable it in
   **ESC -> + PLUGINS**. The server does not need the file.
2. Bind a key to it, for example in the console:

   ```
   bind v "plugin open miraluka_vision"
   ```

3. Press the key: the vision comes on with your saved settings.
4. Press it again while the vision is on: the settings panel opens. Every change applies at
   once, so you can tune it while you look. The panel has two pages, **WORLD** and **LIVING**,
   chosen by the tabs at its top; it reopens on the page you last used (until the map
   changes). **CLOSE** (or Esc) closes the panel and leaves the vision on; **TURN OFF**
   switches the vision off and closes the panel; **DEFAULTS** puts every setting back. All
   three are at the bottom of both pages.

The vision starts off on every map. Press the key once to bring it back.

## Looks

Three buttons at the top of the WORLD page set the traced lines in one click. A look changes
only Lines, World and Detail; everything else stays as you set it. The button of the look that
matches your current settings is lit; once you move one of those three sliders off it, none is.

| Look | Lines | World | Detail | |
|---|---|---|---|---|
| VEIL | 0% | 100% | (unchanged) | the original look: no lines, the whole room dimmed |
| TRACED | 60% | 50% | 50% | the default: the room half-seen under its lines |
| ECHO | 90% | 0% | 40% | only the lines and the living, on black |

## Settings

**WORLD page**

| Setting | What it does | Default |
|---|---|---|
| Strength | how far the world is drained of colour and darkened (0% leaves it as it is) | 70% |
| Lines | how bright the lines traced along the room's edges are (0% = no lines) | 60% |
| World | how much of the room you still see under the lines; at 0% only the lines and the living remain | 50% |
| Detail | which edges are traced: at 0% only strong edges (walls, doorways, outlines), at 100% fine texture detail too | 50% |
| Pulse | a wave that travels out from you every few seconds and brightens the lines as it passes | ON |
| Mist | the faint haze drifting over the world | 50% |

**LIVING page**

| Setting | What it does | Default |
|---|---|---|
| Aura | how brightly living beings glow | 80% |
| Through walls | how far through a wall you still sense someone: Off (only what you can see), Near (128 units), Room (256), Far (384), Farthest (512) | Far |
| Wisps | small motes rising off living beings | ON |
| Ripple | a ring that spreads out from you every few seconds | OFF |
| Colour | the colour of the auras and the traced lines: pale blue, violet, gold, sea green, ember red or white (NEXT cycles) | pale blue |
| Stillness | how calm everything that moves in the vision is. Low: it drifts and flickers. 100%: everything holds still | 30% |

## Privacy and servers

The plugin is **client-only**. It sends nothing to the server, the server never knows you use
it, and nobody else can see it.

A server operator can refuse it by naming an allow list in the server cvar `sf_pluginsallow`
that leaves `miraluka_vision` out. On such a server the plugin does not run at all, and the
plugin manager shows it as not allowed on this server.

## Limits

- **Settings are saved per map** (the `map` scope of `sf.data`), so on a map where you have
  never changed anything the vision starts with the defaults.
- Auras show only on characters the server is already sending to your game. Someone far away,
  or hidden in a part of the map the server does not send you, has no aura however wide the
  "Through walls" setting is.
- There is no colouring by alignment: every aura uses the one colour you picked.
- **The traced lines need the StoryForce renderer of this release or newer.** On an older one
  the plugin still works: the world is veiled and the living glow, but Lines, World, Detail and
  Pulse do nothing (the panel still shows them). The plugin asks `sf.view_supports("edges")`.
- Cloaked characters have no aura: the game draws a cloak for nobody.

## Requirements

Client capability `view.effects` (StoryForce plugin host, `docs/context/plugins.md`), plus
`ui.menu` (the notices), `ui.scene` (the settings panel) and `storage.local` (the saved
settings, through `sf.data`). A host without `view.effects` refuses the package as "unknown
capability".

The package carries its own art: `shaders/plugin_miraluka_vision.shader` and the textures under
`models/plugins/miraluka_vision/` (written by `tools/plugins/gen_vision_art.py`). The game loads
them only while the plugin is enabled.

The traced lines (Lines, World, Detail, Pulse) are the game's edge pass in the StoryForce
renderer (`rd-sf-vanilla`, renderer level 33 or newer). On that renderer the auras are also drawn
after the veil and the lines, so they keep exactly the colour you chose.

## How the look is built

`view_table()` in `src/client.lua` turns the panel's settings into one `sf.view` table; the
`LOOK` table above it holds every number that shapes the picture (the veil's grade trims, the
three aura shells, the wisps, the haze and frame overlays, the wave and the lines). Change the
look there, not in the game.

`shaders/plugin_miraluka_vision.shader` carries no comments. Keep these rules when you change it:

- **Colour comes from the game.** The body shells use `rgbGen entity`. The mote, the ground ring
  and the two overlays use `rgbGen vertex`. The additive haze takes `alphaGen identity`, and the
  blended frame takes `alphaGen vertex`. `rgbGen identity` would throw the chosen colour away.
- **No `glow` on any stage.** The aura stays up for as long as the view does, and glow blooms in
  Photo Mode.
- **The outer shell sits 1.5 to 1.75 units out** (`deformVertexes wave 48 sin 1.625 0.125 …`).
  That is the gap between the game's own body shells (0.25, 0.5, 0.75, 1.0, 1.25, 1.4 and 2.0
  units), so a healing or raging player does not z-fight it. The offset must stay positive, and
  it must be `wave`, not `bulge`: a bulge seams on skins that span several pages. The body wash
  has no deform at all.
- **The through-wall ghost blends; it never adds.** It is drawn without depth, so overlapping
  limbs layer, and an additive blend would run to white.
- **Clamp the round images** (`rim`, `ring`, `mote`, the shared `photo_vignette`). The vignette
  must keep `nopicmip` and `nomipmaps`, the same parameters as the game's own photo-mode shader.
- **Keep the motion slow and out of step.** Drifts take 8 to 110 seconds and waves 0.05 to
  0.25 Hz, with no two periods in step, so nothing visibly loops or strobes.

## Saved settings (format)

A table under the key `draft` of `sf.data`'s `map` scope
(`plugin-data/miraluka_vision/map/<map>/draft.json`):

```
{veil=, aura=, reach=, still=, mist=, wisps=, ripple=, colour=, lines=, world=, detail=, pulse=}
```

`veil` is Strength; `veil`, `aura`, `still`, `mist`, `lines`, `world` and `detail` are 0..100 in
steps of 10, `reach` is one of 0 128 256 384 512, `wisps`, `ripple` and `pulse` are 0 or 1,
`colour` 1..6 in the order above, all whole numbers. The page the panel shows is not saved.

Settings saved by 0.2.0 or earlier are moved there by the game the first time the plugin starts
after the update, as the old line (`MV2 <strength> <aura> <reach> <stillness> <mist> <wisps>
<ripple> <colour> <lines> <world> <detail> <pulse>`, single spaces; 0.1.0's `MV1` is the first
eight values alone, the four new settings at their defaults). That line still loads and is
replaced by the table on the next change. Anything else is ignored and replaced by the defaults
on the next change; if the settings cannot be read at all (a disk error), the session uses the
defaults and leaves the stored ones alone.

## 1.0.0

0.4.0 under its first public version number, for the StoryForce download page. No
code changed. The package bytes differ, so replace the old copy everywhere it is installed.
The shader file ships without comments; its rules are under *How the look is built*.

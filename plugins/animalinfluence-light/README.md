# Animal Influence and Force Light (1.0.0)

Two light-side Force powers that any player buys with XP, selects in the Force cycle and fires
with the use-force key, exactly like the game's own powers:

- **Animal Influence**: calm the animal you aim at; at rank 3, share a calmed animal's mind
  and move it while your own body kneels in a trance.
- **Force Light**: a soft white-blue light held in your hand that follows you around a dark
  room. Rank 2 adds a ring of small lights circling you, each wandering on its own, rising and
  falling as they go round; at rank 3 those lights fly off to the dark, open parts of the room
  around you and the light in your hand burns brighter.

The reference plugin for *plugin powers* (`sf.ability_define` and the actor services). The
powers live entirely in the server half: a player who never installed the package uses them
too. The client half is only a help window (**ESC -> + PLUGINS -> Animal Influence and Force
Light -> Open**), which needs nothing from the server.

**Icons.** Each power has its own icon in the package (`code/art/gen_atlas.py` draws
`atlas.png`: a flame of light between two cupped hands for Force Light, a clawed paw under the
brow of the mind for Animal Influence). A player who has the package installed sees it in the
Force select bar, the active-powers row and on the MORE POWERS screen; everyone else sees the
game's own light and beast icons. When a power is selected, the select bar's icon plays its own
motion (Force Light kindles and flares with a ring of light, Animal Influence settles in and
sways), for every player, with or without the package (`sf_forceiconanim 0` turns it off like
the stock powers' motions).

## The powers

| Power | Rank | What it does | Force |
|---|---|---|---|
| Animal Influence | 1 | calms the aimed animal for 10 seconds (reach 768) | 10 |
| | 2 | calms it until something hurts it (reach 1024) | 15 |
| | 3 | a **hostile** animal: calmed until hurt, as rank 2 (reach 1280). An animal that is **already calm** (or was never hostile): you share its mind | 15 / 20 to link, then 3 a second |
| Force Light | 1 | a light in your hand, radius 380 | 1 a second |
| | 2 | the hand's light and a **ring** of three small lights circling your chest (about 40 units out, about a turn every 3.6 s), each lighting the room with radius 380 at half the hand's brightness (a softer glow too), so the light and the shadows sweep round as they circle. The ring leans 40 degrees, so each light rises to about head height and sinks to about your knees as it goes round, and the lean itself turns slowly (once every 20 s), so where they rise moves round you. The ring is **loose** (0.5.5): each light speeds up and slows down, drifts in and out, and rises and falls on its own, so they bunch up and spread out instead of circling like clockwork, but always stay round you | 2 a second |
| | 3 | no ring: its three lights become **explorers** that fly off up to 900 units, drift to the open, unlit parts of the room and its corners, then move on, each lighting where it is (radius 380); they keep with you as you move. The light in your hand is bigger and brighter (radius 580) | 3 a second |

**The rank 3 rule.** Press once on a hostile animal to calm it, press again on the now-calm
animal to link with it. A calm or peaceful animal links at once.

**Animal Influence** needs an NPC that carries the `animal` tag and is alive, under your
crosshair within the rank's reach. The server finds it: with nothing there, or with less Force
than the rank needs, the press does nothing and costs nothing (the power's icon in the Force select
bar shows faded while your Force is too low). You hear the cast, reach out an open hand toward the
animal (Mind Trick's gesture) and a green ring breaks out of it as the calm takes. A calm shows a green aura and drifting motes on
the animal (rank 1: for its ten seconds; rank 2: until the calm ends, shown while a player is within
about 1500 units of the animal, so calmed animals nobody is near give their effect back). The calmed animal stops
attacking **everyone**; anyone else hurting it ends the calm. An animal already calmed **until
hurt** by this power (by you or anyone) cannot be calmed again at rank 1 or 2: the press says so
and costs nothing, and the calm is left as it was (0.5.6; before, a rank 1 press cut it to ten
seconds). At rank 3 it links as usual. A short cooldown follows each
calm (3 s at rank 1, 5 s after).

**The link (rank 3).** Your body kneels in a trance where it stands, still in the world and
still vulnerable; you see through the animal and steer it. A pale blue aura marks the animal
and a mote over your head marks you, so onlookers can read the link. The HUD shows the
animal's Force bar while you steer it, so a chip, **Force NN**, shows **your own** pool, live
(your game fills the number in every frame); a second chip reads **Animal link**. Opening the
link takes 20 Force, and only if it opens; when it does not, you are told why (too little Force,
too far, a creature whose mind cannot be shared or is bound to a scene, a place where no mind can
be shared). **Press any Force key to come back.** The
link also ends when your body is hurt, when your Force runs out (3 a second), when the animal
strays more than 4096 units from your body, or when it dies; you are told which. Your body
stands up out of the trance, the animal stays calm for ten more seconds (unless it died), and
Animal Influence cools down for 10 s.

**Force Light** toggles: use it to light it, use it again to put it out (a soft chime each time).
Lighting it needs five seconds of its drain in your pool (5 / 10 / 15 Force for ranks 1 / 2 / 3);
with less nothing lights and the icon shows faded. Putting it out always works. You hold it in
the game's own `hold2` emote pose; the pose blocks weapon fire, and an emote or a gun lowers the
hand, but the light stays on your hand anchor. Your Force does not
refill while it is lit. It also goes out when your Force runs out, when you die, log out or
switch character, or when the plugin stops. Any change of rank (buying the next one, lowering it
or raising it again on MORE POWERS, a refund) puts it out, and it stays out: light it again and
it has the new rank's lights and drain. Linking with an animal puts the light out too: the trance takes the hand,
and while linked the use key is refused and the Force keys end the link, so a light left on
would only drain unseen from your kneeling body. Whenever it goes out, the hand and the ring or
the explorers all go together.

**The moving lights** (0.5.0; 0.5.1 leans the ring and turns it into the explorers at rank 3; 0.5.5
loosens the ring and halves its brightness) are lights in the world, seen by everyone who can see
you. The ring circles your chest the same way on every screen (its wandering too: every player sees
each light in the same place), never pokes through a wall or the floor beside you, and its lights and shadows sweep
the room, up and down as well as round, as it turns. The explorers look for the open, unlit space
around you (a long hall, a corner, a ceiling), settle there, and after a few seconds move on; they
never fly through walls and they stay with you as you walk. Every player's game casts light only
from the plugin lights nearest to them (`sf_fxlights`, 10 by default, 0 to 16; a rank 2 or rank 3
light is four); the others still glow but light nothing on that screen. On a server already busy
with effects the ring or the explorers may be left out; the light in your hand always comes when
the power lights.

## Buying, using, refunding (players)

- **Buy**: **ESC -> Force -> MORE POWERS**. Each rank costs XP like a stock power (you never
  lose XP: spent XP is counted, as for every power). The character must be Force sensitive.
- **Lower**: on the same screen, exactly like a stock power. Lowering either power (even to 0)
  is free and keeps the ranks you bought: raising it again up to what you bought costs nothing,
  and only ranks above that cost XP. Lowering never gives XP back. Each power works at the rank
  you have it set to: Animal Influence lowered below 3 cannot link, and a light that was lit goes
  out. Typed: `/character ability set animalinfluence_light force_light 1`.
- **Use**: cycle your Force powers to select one and press **use force**, or bind a key:
  `bind f sf_ability animalinfluence_light animal_influence` and
  `bind g sf_ability animalinfluence_light force_light`.
- **Refund**: while the server runs this plugin its ranks cannot be refunded by a player. If the
  operator removes it, the ranks go **dormant** (shown greyed, unusable) and the player may
  refund them on the MORE POWERS screen; the XP is spendable again at once.

## Server operators

Put `animalinfluence-light.pk3` in `<homepath>/StoryForce/plugins/`. It starts on the next map
unless `sf_plugin disable animalinfluence_light`. Clients need it only for the help window.

| Setting | Default | Effect |
|---|---|---|
| `sf_plugin set animalinfluence_light animal_influence_costs <a,b,c>` | `10,25,45` | XP for ranks 1, 2, 3 (priced with Mind Trick) |
| `sf_plugin set animalinfluence_light force_light_costs <a,b,c>` | `5,10,20` | XP for ranks 1, 2, 3 (priced with Sight and Jump) |

A price setting is exactly three whole numbers 0..100000 joined by commas, no spaces; anything
else is ignored and the default used. Prices are read when the plugin starts: a change applies
on the next map or `sf_plugin reload`. A character keeps what it paid for ranks it already
holds. `sf_plugin refund animalinfluence_light [animal_influence|force_light]` returns every
character's XP for this plugin's ranks.

**Which NPCs are animals.** The host tags every NPC of an animal class: rancor, wampa, howler,
mine monster, and the unused creature classes glider, fish, lizard, swamp, claw and flier2.
Any other NPC becomes one with a line in its `.npc` file:

```
sfTags animal
```

(`sfTags` takes lower-case words separated by spaces, 48 bytes in all.)

## Capabilities

Client: `ui.panel` (the help window). It never contacts the server.

Server:

| Capability | Why |
|---|---|
| `ability.define` | define the two powers, their prices and what the server checks for them (the Force each rank needs, the animal to aim at and its reach, the cast sound); turn the light on and off and ask the server whether it is lit; cooldowns; spend Force; `sf.tell`, the one-line reasons when a power does not take hold |
| `actor.info` | whether the aimed animal is still alive, calm or hostile |
| `npc.mood` | calm an animal, and hear when the calm ends (each calm's token tells a late end of an earlier calm from the current one's) |
| `npc.possess` | the rank 3 link (the host takes its 20 Force only when it opens, and says why when it does not), and hear when it ends |
| `fx.attach` | the calm aura and its ring, the link aura and mote, the light in the hand, the circling, leaning, wandering ring (`orbit=`, `tilt=`, `wander=`) and the explorers (`roam=`) |
| `anim.cast` | the open hand reaching to a creature, the trance, the pose that holds the light (the `hold2` emote) |
| `ui.chip` | the HUD chips (Animal link, and `Force {force}`, which your game keeps live). No slash command is defined, so no `command.server` |
| `config.operator` | the two price settings |

## Known limits

- A possessed rancor cannot grab or eat anything.
- The mine monster has no multiplayer model, so it only exists on maps or servers that supply one.
- The effects in the world use only the host's catalogue (orb, mote; calm and sense auras; hand
  haze and calm motes; hum) and its two motions (orbit, roam); the package art is used for the
  two icons only.
- The moving lights are drawn with your body: a player who cannot see you (out of sight behind
  walls, far away) does not see your explorers either, even where one has flown into view.
- Linking with a calm animal ends its calm: a steered animal deals its damage. It is calmed
  again for ten seconds when the link ends.
- Stopping the plugin (disable, reload, the server shutting it down) ends the until-hurt calms
  it began, so those animals take up their fight again; timed calms run out by themselves.
- Needs a server with `sf.ability_state` (the plugin powers API round, 0.8.14): on an older one
  it refuses to start rather than run without the server's Force and target checks. 0.4.1 also
  needs emote casts (`sf.actor_cast(actor, "emote:hold2", ms)`, 0.8.14): a server with
  `sf.ability_state` but not emote casts would stop the plugin the first time a light is lit.
  0.5.0 also needs moving effects (`orbit=` / `roam=`, 0.8.14): a server without them would stop
  the plugin the first time a rank 2 or 3 light is lit. 0.5.1 also needs a leaning ring
  (`tilt=`, 0.8.14): a server with moving effects but without it would stop the plugin the first
  time a rank 2 light is lit. A game without the lean (an older client) draws the ring level.
  0.5.5 also needs a loose ring (`wander=`, 0.8.14): a server with the lean but without it would
  stop the plugin the first time a rank 2 light is lit. A game without it draws the ring steady.
- A press with nothing to aim at, or too little Force, gives no message: the faded icon is the
  only sign of too little Force, and nothing yet shows that no animal was in reach.
- An animal's calm and the link are the host's; a calm ends on damage from anyone, which is
  also what ends a rank 2 calm early.
- The Force chip keeps one colour: the number is filled in by the player's game, the tone is not.

## 1.0.0

0.5.6 under its first public version number, for the StoryForce download page. Only the
version named in its "needs a newer StoryForce server" error changed. The package bytes differ, so replace the old copy everywhere it is installed.

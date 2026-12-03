# Instruments 1.0.0

Copy `instruments.pk3` into `StoryForce/plugins/` on the server and each listening client. Load the server plugin on the next map or run `sf_plugin reload`. On each client, enable Instruments in Settings > Plugins and allow its permissions.

## Learn and equip an instrument

Buy **Instruments** on your active character in **Esc → Force → More Powers**. The XP price is for that rank. Listening is free.

| Rank | XP | Permanent instrument slots | Group play |
|---|---:|---:|---|
| 1 | 15 | 1 | Play solo or join a qualifying ensemble |
| 2 | 20 | 3 | A duet needs one member of rank 2 or higher |
| 3 | 30 | 5 | One rank-3 member anywhere in the group unlocks an ensemble of up to 16 musicians |

Open **Instruments → Manage**, select one of the 15 instruments and use **Preview** to hear it privately. Click **Learn → Confirm**. This commits a slot on that character. Switch between learned instruments freely. If you lower your rank, the earliest choices stay available and the remaining ones return when you regain the rank. An existing Instruments character keeps rank 1 and chooses their first instrument here.

In **Manage**, select a learned instrument to set its playing emote (**Change** opens the game's emote picker, with previews on your character) and its attachment. Eleven instruments carry their own model in this package and show it by default: the Nalargon, Quetarra, Xantha, Fanfar, Ommni Box, Chindinkalu flute, Slitherhorn, Opah-bladder bagpipes, Growdi harmonique, Cluster drum kit and Gungan drum. Manage shows the model turning slowly beside the list; drag it to turn it yourself. **Adjust** repositions the model in the in-world editor, with your character standing in the instrument's playing emote so you can place it where the hands are, **Pick Model** chooses any installed model instead, **Remove** plays without one and **Default** goes back to the instrument's own model. The emote and placement belong to that character and instrument. Each instrument with a model starts in an emote and placement tuned for it. The Ommni Box includes its own stool and pedals. During a performance, the prop appears on the musician and glowing music notes drift up off them. A server older than this release shows a musical chat bubble overhead instead.

Each learned instrument's row in **Play** (and in **Group → Your instrument**) has a **Hold** button. Away from a performance it takes the instrument out, in its playing emote and with its model, without any music: after a moment you stand still in that pose. **Put Away** puts it back. While you perform, the playing instrument's button hides or shows its model and the music carries on, so you can play an instrument the map already has, such as a placed Nalargon. A hidden model stays hidden in your next performances on that instrument until you hold it again. An instrument you were holding when you started a performance is still in your hands when the song plays to its end. Any other instrument stays out for five minutes after its song ends, so you can take a bow or start the next song. Once the music stops you stand still in the pose you were in, rather than carrying on playing to silence. Performing again, **Put Away**, or the five minutes running out puts it away. **Stop** puts the instrument away straight away, a held one too, and so does leaving the playing emote (jumping, crouching, the Exit Emote key or playing another emote), which also stops your performance. Walking does not leave the emote: your upper body keeps playing (or keeps still) while your legs walk. Pick a playing emote that loops: one that plays once and ends by itself ends the performance with it.

The models load from this package while you have the plugin enabled. Nothing else needs installing, on the client or the server. Since 0.11.5 the models ship sealed (`.sfmd3`), so they need a StoryForce game and server from 0.9 onwards that can read them; an older game plays the music without them. Other players see the model only if they have Instruments enabled too, which is also what lets them hear the music.

## Perform

**Hold** and **Perform** use `bopwoodwind` for the Fanfar, `bopslitherhorn` for the Slitherhorn, and `bopflute` for the Chindinkalu flute. The Quetarra and Xantha both use `bopguitar`, with a separate chest placement for each model. The Opah-bladder bagpipes use `bopbagpipe` with a fitted blowpipe and two-handed chanter fingering. The Gungan drum uses `bopconga` for alternating muted taps, low hits and a pair of open tones. The Growdi harmonique uses `bopharmonica`, with the right palm cupped under the case as the player sways. The Cluster drum kit uses `bopdrums`, with low, matched-grip strokes on the seated kit. The Nalargon uses `boborgan` (also available as `boporgan`), playing a bass pulse and a quicker melody across its curved keyboard. The Ommni Box uses `bopsynth` for seated bass pulses, upper-panel sweeps and a heel rocking on the pedal. Each emote plays a four-beat loop at 100 BPM. The animation runs at this tempo for every score. A character's chosen emote takes precedence. The package supplies its own humanoid clips and emote names. Install it on the server and clients running a build with plugin animation support. Rebuild the clips with Blender using `tools/gfx/make_wind_performances.py`, then run `python3 tools/pack_plugin.py instruments`.

Place a `.mid` or `.midi` file in your client's `StoryForce/plugin-media/`. For a solo, open **Play**, select a learned instrument, click **Pick Song**, then **Perform**. **Preview** auditions it privately. **Stop** ends the performance. The song stays loaded, so **Perform** plays it again. Tick **Repeat** to have it start again by itself each time it plays to its end. The volume slider and **Mute All** apply to this client.

Once a song is read, **Parts to play** lists each MIDI channel that has notes with a tick box, labeled with the score's own instrument and note count (for example *Ch 3  Overdriven Guitar, 1029 notes* or *Ch 10  Drums*). Every part starts ticked: your instrument plays all the melodic parts and channel 10 stays the drum kit. Untick the parts you don't want, for example **Ch 10 Drums** to play the whole song without its drums, or leave only one ticked to play a single line. **All parts** ticks everything, or clears everything when all are ticked. Listeners hear only the ticked parts.

For an ensemble, open **Group → Create Group**, refresh nearby musicians and invite them. Each invitee accepts in their own Group tab. If the leader leaves, the earliest remaining member leads whenever the remaining roster still qualifies. The leader leaving ends the current song for everyone. Any other member leaving drops out of it, and it plays on. Any group member can pick a MIDI file. When the score is ready, each member can select a learned instrument and tick the parts they play, labeled in the same way, or leave **Automatic** ticked. Players can select the same channel to play in unison, including when a score has only one part. Any member can start the score. Each listener hears the selected parts on one clock.

The leader's **Stop** stops the song for everyone and puts every instrument away. Any other member's button reads **Drop Out** while a song plays: their parts go quiet, the others play on, and they sit out the rest of the set (the members list says *Sitting out*). **Rejoin** brings them back from the next song, and the next **Perform** brings everyone back. A song stays loaded after it plays or is stopped, so **Perform** plays it again, and **Pick Song** replaces it. With a song loaded and not playing, the leader's button reads **Clear Score**. When the server needs the room for a new upload, the oldest loaded song is dropped.

The group leader can also deal out the parts. Select a member in **Group members**, and the parts list beside it ticks that member's channels. Select yourself to go back to your own. Members can still choose their own parts, and see a note when the leader changes them. Parts can change during a song and apply from the next one.

Music notes drift up from a performer only while their part is sounding, so a rest of a couple of seconds or more puts out none.

## Setlist

Open **Setlist** to queue the songs that follow the one you are playing. **Cue Song** reads a MIDI file into the list, and you can keep cueing while a song plays. Select a song to move it **Up** or **Down** or **Remove** it. Up to eight read songs wait on your client at once.

- **Solo.** The first song you cue with nothing loaded becomes your loaded song. The others play in order, each starting by itself a few seconds after the one before it ends. If you left the drums out of the last song, the next one leaves them out too. With **Repeat** ticked, each song that ends goes to the back of the list, so the set loops. **Stop** ends the set.
- **Group.** Every member can cue songs. The leader sets the order. Other members can remove the songs they cued. With no score loaded, **Perform** in the group reads **Play Set** and plays the list in order. The next song is sent while the current one plays. When a song ends, the next one counts down for six seconds, then starts by itself (**Start Now** skips the wait). Members can change their parts during the countdown. The leader's **Repeat** sends each song that plays to its end to the back of the list, so the set loops (with no other song queued, the same song comes round again). **Stop** halts the set and keeps the next song loaded for **Perform**. A group holds up to 12 queued songs, at most 8 from one member, and a member who leaves takes their songs with them.

**Automatic** shares out the channels nobody chose. A drummer on Automatic takes channel 10. Every other automatic player first gets a part of their own, preferring one whose MIDI instrument suits theirs (a bassist gets the bass line, a guitarist the guitar part). The remaining parts go to the player they suit, otherwise to whoever has fewest. Channel 10 always sounds as a drum kit unless the Gungan drum or the Ferrix marching drum plays it. The score chooses which kit: a song written for the rock (Power) kit gets the rock kit, and any other song the Standard kit.

| Instrument in the picker | Sound |
|---|---|
| Valachord | Grand piano |
| Nalargon | Percussive organ |
| Quetarra | Nylon acoustic guitar |
| Xantha | Overdriven electric guitar |
| Fanfar | Clarinet |
| Ommni Box | Synth bass |
| Hallikset | Violin |
| Chindinkalu flute | Flute |
| Slitherhorn | Tenor saxophone |
| Opah-bladder bagpipes | Bagpipes |
| Growdi harmonique | Harmonica |
| Balaxan | Marimba |
| Cluster drum kit | Rock drum kit (the Power kit): every piece, by key |
| Gungan drum | Hand drum with muted, open and low conga hits |
| Ferrix marching drum | Marching snare |

In solo play, a melodic selection replaces the score's melodic parts and preserves channel 10 percussion. The Cluster drum kit plays the rock kit's piece for each note's key, on channel 10 as a real kit; give it Ch 10 for the drum part, which a drummer on Automatic gets anyway. Selecting the Gungan or Ferrix drum turns every note into a hit on that drum, including notes on channel 10. The Gungan drum uses MIDI keys 62 and 64 for the muted and low hits. Other keys play the open hit. The private preview also works before you pick a file. Nearby players can hear a performance with the plugin window closed.

Install this PK3 on the server and on participating clients. The performances use the server engine and game module with package emote support, and the matching client engine, cgame, UI and vanilla renderer. Audio uses the software sound mixer. A model chosen with **Pick Model** must be installed on the client and the server.

The reader accepts standard MIDI formats 0 and 1 with quarter-note timing, up to 32 tracks, 512 KiB, ten minutes and 12,000 notes. It merges tracks, follows tempo and program changes, and resolves the sustain pedal. Channel volume (controller 7) and expression (controller 11) scale the velocity of later notes, so fades and quieter parts carry over. Settings above the General MIDI defaults leave notes as written. Pitch bend and other controllers are ignored. A 4½-minute, 6,500-note band arrangement reads in about 14 seconds. The server receives a title and timed note and program records. Each listener plays sampled notes locally. Every instrument carries all of its recorded notes from GeneralUser GS (the piano 25, the electric guitar 21), so a note is never stretched far from a real recording, and the drum kit has a separate sound for every key from 27 to 87, with the SoundFont's soft and hard recordings where it has them (the snares, the open hi-hat's attack, the ride under a soft crash). A closed hi-hat cuts an open one, as on a real kit. Bowed strings, organ, winds and overdriven guitar have sustain loops.

The server admits three simultaneous scores, including group scores being prepared. Each listener hears up to two nearby performances. For a group, distance is measured to its nearest playing member, with volume falling linearly to zero at the edge of range. Operator settings are `range` (200–4096 units, default 1200), `max_minutes` (1–10, default 10), and `directors_only` (0 or 1, default 0). The operator can also set `instruments_cost` (0–100000 XP, default 15) for rank 1. Set options with `sf_plugin set instruments <key> <value>`. A price change takes effect after a plugin reload or map change.

Score messages travel in order. The first position update tells a listener it has the next two seconds of onsets or the remainder of a shorter song. This includes silent intervals. Each listener validates every chunk, its index, and its timing before scheduling sound. A listener keeps the earliest-looking of its last eight position updates as its timing reference, so one update delayed in transit does not interrupt the music. It realigns only when that reference moves by more than 300 ms. A gap in position updates pauses playback after eight seconds. The next position can resume the buffered score.

The relay sends up to four chunks to a listener per tick and shares the server event budget among listeners in rotating order. An incomplete upload expires after 15 seconds without new chunks. Concurrent uploads share a 2 MiB score buffer. The mixer supports 32 simultaneous voices per plugin. A drum hit is damped by the next hit of the same drum on the same channel, as a drummer's next stroke would, so busy kit parts do not exhaust the voices. Pitch shifts reach three octaves either side of the packaged sample. When many loud notes coincide, the mixer lowers its level smoothly instead of clipping.


## Model source

The flute, Growdi harmonique, Gungan drum, Quetarra, Xantha and both bagpipe poses are rebuilt from their procedural geometry. The Gungan drum uses 1,128 triangles on one surface and retains its original skin. The 856-triangle flute keeps all seven recessed finger holes. The Xantha uses 1,338 triangles and a separate shader for its green lens. The Quetarra retains its six strings and raised frets on a 1,378-triangle mesh. The bagpipes use the original skin on an optimized mesh with 1,176 triangles in the display pose and 1,304 in the playing pose. Every surface has a lit base pass. Lacquer and metal fittings use masked highlights when detail textures are enabled. The bagpipe hide and linen stay matte, the Nalargon's pipe holes have a chrome reflection, and the Xantha lens has a green glow.

From the repository root, run `python3 tools/plugins/gen_instrument_models.py <instrument-pk3-folder>`, then `python3 tools/pack_plugin.py instruments`. The art generator requires NumPy, Pillow and Shapely.

## Sound source

The packaged notes were rendered from [**GeneralUser GS v2.0.3**](https://www.schristiancollins.com/generaluser.php) by S. Christian Collins.

To regenerate the samples, install `tinysoundfont==0.3.7` in a Python 3.10+ development environment (`pip install --no-deps` skips its optional `pyaudio`). From the repository root run `python3 tools/plugins/gen_instrument_sounds.py /path/to/GeneralUser_GS_v2.0.3--doc_r6.zip`, then `python3 tools/pack_plugin.py instruments`. The generator writes one WAV file per instrument plus the kit and their matching playback regions in `src/samples.lua`. The complete package, including the instrument models and animations, is about 13.3 MiB. The game loads the finished PK3 directly.

## 1.0.0

0.11.5 under its first public version number, for the StoryForce download page. No
code changed. The package bytes differ, so replace the old copy everywhere it is installed.
The performance animations ship sealed, as `models/plugins/instruments/clips.sfgla`, like the
instrument models. A StoryForce build older than 0.9's launch build plays the music but not the
animations. The GeneralUser GS licence text does not ship in the package; the credit above
applies.

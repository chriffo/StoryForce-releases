# Text Alerts (1.0.0)

Keep a list of words and names. When one appears in a chat line you can see, Text Alerts can
do four things, each switchable:

1. **Play a sound**: one of the game's own sounds, chosen in the game's sound browser
   (default `sound/interface/update.mp3`, the base game's short "update" chime from
   `assets0.pk3`). At most one alert sound every 1.5 seconds, so a burst of lines does not
   repeat it.
2. **Show the word big**: it appears in the middle of the screen, then shrinks and flies onto
   the word in the chat line, written exactly as the speaker wrote it.
3. **Highlight it**: the word stays coloured in the chat line (every match in the line, up to
   16).
4. **Flash the taskbar** (off to begin with): while the game is in the background (you have
   alt-tabbed away, or it is minimised), the game's taskbar button flashes a few times (on a
   Mac, its Dock icon bounces). The game mutes its own sound while it is in the background, so
   this is the part that reaches you when you are away. At most one flash every five seconds.

Client only: install `text-alerts.pk3` in `StoryForce/plugins/` on your own game, enable it in
**ESC -> Settings -> PLUGINS** and press **Open** (or `plugin open text_alerts`). It works on
any server.

## The window

Three tabs: **WORDS**, **ALERTS** and **FILTERS**.

**WORDS** is one list: the words that alert you on every character, then the ones that alert
you only as the character you are playing. Each row says which: "everyone", or "*Name* only",
and "inside words" when that word also matches inside longer words. The list scrolls (mouse
wheel, or drag its bar).

- **+ ADD A WORD** opens a text box; the new word is added for everyone, selected and scrolled
  into view.
- **Click a word** to select it (click it again to let go). Under the list it then shows with
  **EDIT** and **REMOVE**, a switch **Inside longer words**, and a switch **Only as *Name***
  that moves the word to your character's own list (and back to everyone when switched off).
  A line under them says how the word will match.
- With no words yet, the tab explains what it is for and offers **QUICK ADD FROM YOUR NAME**:
  one button per part of your character's name (up to three) that adds that part in one click.
- **OTHER CHARACTERS** (only when other characters have lists) lists each one with how many
  words it has and **OPEN**. Their words alert you only while you play them. An opened list has
  **< BACK**, its own **+ ADD A WORD**, the same select, **EDIT**, **REMOVE** and inside switch,
  and **FORGET *NAME*** to remove the whole list (for example after deleting the character),
  which asks again: **REALLY FORGET** / **KEEP**.

**ALERTS**: what happens when a word comes up. **Play a sound** with the sound's file name,
**CHANGE** (the game's sound browser, opened on the sound chosen now), **TEST**, the volume
slider (0 to 100 in steps of 5) and **DEFAULT** when another sound is chosen; **Show the word
big on screen**; **Highlight it in the chat line**; **Flash the taskbar when you're tabbed
out**. **COLOUR**: sixteen colours for the highlight and the big word, with a preview. **LAST
ALERT**: which word, in which channel, from whom, and whether every part worked or, in plain
words, what did not (the sound skipped because one played a moment ago, a part this game
version lacks, the taskbar not flashed again so soon). It updates by itself while the tab is
open, and counts alerts held back (a muted person, a line not understood) and lines too busy to
search.

**FILTERS**: **CHECK LINES FROM**, one switch per chat channel (say, emote, private, team, OOC,
comlink, whisper, shout, NPC, Director Notes, rolls, other; all on to begin with, with **ALL
ON** / **ALL OFF**), and **Skip lines *Name* doesn't understand**. **PEOPLE HEARD THIS MAP**:
everyone whose lines you have seen since the map started, newest first, with how many lines,
and **MUTE** / **UNMUTE**. A muted person never sets off an alert (their lines still show in
chat as usual). **UNMUTE ALL** shows while someone is muted. Your own lines never alert and are
not listed.

### PEOPLE and mutes last for this session only

The game names each speaker with a key that is only good until the map changes, the game
restarts or the video restarts (`vid_restart`); a key saved for later could name somebody else.
So the PEOPLE list and every mute start empty again then, and mutes are **never saved**. The
list keeps the 64 people heard most recently; when a 65th speaks, the one heard longest ago
drops off (a muted one only when everyone listed is muted), and a muted person who drops off is
still muted if they speak again before the map changes.

A disguised player is listed under the name the disguise shows, apart from their own name, and
a myNPC persona apart from the player typing for it: you can only mute what you can see.

### Lines my character did not understand

When someone speaks a language your character does not know, the line shows garbled words, or
only "sounds like ..."; the switch skips those. Lines that never went through the languages
(emotes, OOC, system lines, rolls) are never skipped. The plugin is told only what you see on
screen, never the real words.

## How words match

- Case is ignored: `ravi` finds `Ravi` and `RAVI`.
- By default a word matches only as a **whole word**: `Ravi` finds `Ravi,`, `(Ravi)` and
  `Ravi's` but not `Ravine`. A word set to match **inside words** matches anywhere, so `Rav`
  set that way finds `Ravine` too.
- Letters, digits and any non-English letter count as part of a word; anything else (space,
  punctuation, an apostrophe) ends one. An apostrophe, hyphen or space **inside** a listed word
  is part of it and must be there exactly: `Rav'i` finds `Rav'i` but not `Ravi`; `'fo` finds
  `'fo` after a space.
- Where two listed words start at the same place, the longer one wins (`Ravi Tar` over `Ravi`).
- Only the message is searched, never the speaker's name in front of it, so your name as a
  speaker does not alert. When the game cannot tell where the message starts, the whole line is
  searched. **Your own lines never alert.**
- Words are **printable ASCII only** (the text box takes nothing else), 1 to 24 characters,
  with at least one letter or digit. `|` and `^` cannot be used.
- The search is the game's own word matcher (`sf.find_words`), so the plugin cannot be stopped
  for taking too long. If the game ever declines a line as too much work, that line just does
  not alert, and the ALERTS tab counts how many did not.

## Limits and the settings file

Up to **40** words that always apply, and **24** for each of up to **8** characters. Everything
is saved in the game's plugin data store, in
`StoryForce/plugin-data/text_alerts/profile/settings.json` (one file for your profile, the
same on every map and server). It is readable JSON, `{"version":N,"value":{...}}`, the value
being one table:

```
format 3
sound, callout, mark      the alert switches (sound, big word, highlight): true / false
flash, skip               taskbar flash; skip lines not understood: true / false
volume 0..100, colour <one 0-9 a-z A-Z>, path <game sound path>
channels                  say me tell team ooc com whisper shout npc dn roll other: true / false
global                    [[<word>, <inside true/false>], ...]   the words that always apply
chars                     [{"slug": <character>, "name": <name>, "words": [[<word>, <inside>], ...]}, ...]
```

The largest settings those limits allow are under 15000 bytes even when every word and name is
quotes and backslashes; the store's limit is 16384. (Forty plus twenty-four is the 64 words the
game's matcher takes in one search. 0.1.0 allowed 48: words past the fortieth are left out when
a later version reads that file.) A part that does not read is left out (the window says how
many) and the rest is kept; the next change saves without it. Settings written by a newer
version of this plugin are never saved over. When they cannot be read at all, the window says
so and changes last only until you leave the game.

**Upgrading.** 0.5.0 moves the settings from `settings.dat` (the `NA2` text of 0.3.0 and 0.4.0,
or `NA1` from 0.1.x / 0.2.x) into the plugin data store. The game moves the old file across
once, the first time 0.5.0 starts, and 0.5.0 reads that text as it is; the first change then
saves it in the new form. 0.5.0 needs a StoryForce build with the data store (`storage.local`);
an older build refuses it, and a build with the store refuses 0.4.0 and older, so there is no
going back to them. Before 0.5.0: 0.3.0 and later read the 0.1.x / 0.2.x file (`NA1`) as it is,
both newer switches starting off.

The disposable extra (`*extra`) and playing with no character use the words for everyone only
(there is no **Only as** switch then). The game tells the plugin which character you play when
you join and whenever it changes; until it has (or on a game too old to say) only the words for
everyone apply. A character's list keeps the
name that character was last played under, so a renamed character's row follows the new name
the next time you play them.

## Older StoryForce versions

0.3.0 and later need a StoryForce client that knows scene widgets (`ui.widgets`, scrolling
lists and switches): an older client refuses to install them, so keep 0.2.1 there. On a client
that has them, each part still degrades on its own: without the big word, the highlight, the
sound browser, the taskbar flash, who-is-speaking (then FILTERS says so, nobody can be muted and
no line is skipped by language) or the game's clock (then there is no 1.5 second pause between
alert sounds, and the ALERTS and FILTERS tabs only update when you click) the other parts still
work, and LAST ALERT says what the last alert could not do. The taskbar flash needs a game
engine from cgame API `0x5346000E` on; before that it says "not available on this game
version". Before cgame API `0x5346000D` the game plays a plugin's game sound at your effects
volume (volume 0 still means silent).

Capabilities: `ui.scene`, `ui.widgets` (the lists, switches and the volume slider), `ui.input`,
`clock.timer` (`sf.now()` for the sound's 1.5 s cooldown, `sf.timer` to redraw the ALERTS and
FILTERS tabs), `ui.sound`, `chat.read` (the lines, and `sf.chat_line` for who spoke and whether
your character understood), `chat.mark`, `ui.callout`, `storage.local` (the settings), `self.state`,
`self.focus` (the `focus` event: whether the game is in the foreground) and `ui.attention`
(`sf.attention`, the taskbar flash).

## 1.0.0

0.5.0 under its first public version number, for the StoryForce download page. No
code changed. The package bytes differ, so replace the old copy everywhere it is installed.

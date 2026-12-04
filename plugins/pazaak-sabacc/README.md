# Pazaak and Classic Sabacc

**A StoryForce plugin that runs natively.** Two players sit at a card table drawn in a popup
beside the game; up to eight more can watch. The server deals, rules, times and scores every
match; each client draws only what it is allowed to see and sends intent.

The package is one **`pazaak-sabacc.pk3`**, installed byte-identical on the server and on every
client:

```text
<game>/StoryForce/plugins/pazaak-sabacc.pk3
```

The server starts it on the next map load (an operator can stop it with
`sf_plugin disable pazaak_sabacc`); each player approves it once in the plugin manager (ESC menu,
**+ PLUGINS**). There is nothing else to download and no native code
in the package.

## Player flow

1. Open the plugin from the plugin manager (or a key bound to `plugin open pazaak_sabacc`). The
   **CARD TABLES** popup lists every table on the server: open ones to **JOIN**, matches in
   progress to **WATCH** (greyed out at eight watchers). An open table is listed as
   *Name's table*. The server pushes the list when a table opens, fills, starts or closes, or a
   seated player is renamed, so it stays current by itself; there is no refresh button (closing
   and reopening the popup asks again).
2. **OPEN A TABLE**: **PAZAAK** or **CLASSIC SABACC**, and wait for a second player.
3. For Pazaak, pick a **SIDE DECK**: **BALANCED**, **POSITIVE**, **NEGATIVE** or **CUSTOM**.
   CUSTOM opens the **SIDE DECK** builder when you have no deck yet (afterwards **EDIT DECK**
   beside your ten cards): click a card in the PLUS, MINUS or FLIP rows to add it, a card in
   your deck to take it out, then **SAVE DECK** (lit at ten cards; **CLEAR** empties it,
   **BACK** leaves without saving). At most two of any one card and two flip cards; the cards
   you cannot add are dimmed. The deck is kept on your StoryForce account, or for this visit
   only when you are not logged in. Your deck and your choice are never shown to anyone else;
   changing them clears your own Ready. Either player may set the **TURN CLOCK** to
   **90 SECONDS** (the default) or **NO CLOCK**; changing it clears both players' Ready, and
   the lobby tags a table without a clock. Both players choose **READY**.
4. Play on the drawn table. Pazaak: click a side card to play it, then **END TURN** or **STAND**.
   A flip card (shown **+/-N**) takes two clicks: the card lifts and **PLAY +N**, **PLAY -N**
   and **CANCEL** replace END TURN and STAND; on the board it keeps its flip face.
   Sabacc: **CHECK**, **BET 2**, **MATCH 2** or **FOLD** in the betting round, then **DRAW**,
   **EXCHANGE**, **HOLD**, **FIELD** (protect a card) or, from round 4, **CALL**. Exchange and field
   are two clicks: the button arms the choice, then you click the card (or **CANCEL**).
5. Between sets or hands both players choose **NEXT SET** / **NEXT HAND**. At a Sabacc showdown
   both hands are turned face up for everyone at the table.
6. **MINIMISE** (or Esc) shrinks the popup to a pill at the top right that keeps showing whose turn
   it is and the totals or chips; open the plugin again to bring the table back. **FORFEIT** asks
   once more before it leaves an unfinished match.

Closing the popup keeps your seat. Leaving, disconnecting, `vid_restart` or a map change forfeits
an unfinished match. Turns and between-hand readiness last 90 seconds, or have no limit at a
table without a clock; waiting and finished tables close after 120 either way (before the deal, any choice, building a deck included, restarts the 120). Watchers see only public information (never a hand or a side deck) and
cannot act. The complete rules are in [RULES.md](RULES.md); the wire contract is
[PROTOCOL.md](PROTOCOL.md).

## Files

| Path | What it is |
|---|---|
| `plugin.manifest` | id `pazaak_sabacc`; client `ui.menu, ui.scene, net.server`; server `net.clients, random.secure, clock.monotonic, player.identity, storage.player` (the current player name, and the custom deck on the account) |
| `src/client.lua` | the popup: validates every reply, words every code, draws `sf.scene` documents (bundled with `common.lua`) |
| `src/server.lua`, `src/rules.lua` | tables, seating, watchers, clocks, privacy; the game rules (bundled with `common.lua`) |
| `src/common.lua` | shared helpers (`C`), including the custom deck rules both sides check |
| `art/atlas.png`, `art/atlas.txt` | the card, chip, die and marker sprites the popup draws |
| `RULES.md`, `PROTOCOL.md` | the house rules and the wire protocol |

The client draws in tenths of a virtual unit on a 280-unit panel anchored right (see the header of
`src/client.lua`). Every document it sends is valid by construction and stays within the scene
limits; the bundled `client.lua` is about 57 KiB of the 64 KiB allowed.

## Tests

The game's own plugin tests cover this plugin:

- A multiplayer test bundles the scripts straight from `src/` as the packer does and runs the
  real client and server halves against each other.
  Players act only by clicking what their popup shows: complete Pazaak and Sabacc matches with a
  watcher, every action kind, forfeit, minimise, a server without the plugin, malformed replies;
  building, editing and saving a custom deck through the builder (both limits shown by dimmed
  cards, and refused by the server on raw requests), a custom-deck match with a flip card played
  each way, a rename reaching a seated table and the lobby, and the logged-out deck (no storage
  touched, kept on login, read back by a later session, dropped on logout). The server's
  `player.identity` and account storage are test stand-ins.
  Every document is checked for valid sprites, protocol artefacts in visible text and clipped rows.
  It also covers the server's seating, watching, privacy, rate limit, replay/stale, capacity,
  clock and timeout behaviour with raw protocol requests.
- A rules test plays deterministic matches against the rules.

Not covered by automated tests: the in-game look on a real client (the setup screen,
side deck builder and flip cards are checked by hand in game), the native host's
input handling (the minimise pill, Esc, the bound key), real network timing, and the real
server data store and `identity` event (the tests use the in-memory fake and raise the event by
hand).

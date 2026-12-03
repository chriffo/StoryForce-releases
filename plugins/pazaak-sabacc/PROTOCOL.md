# Pazaak and Classic Sabacc: card message version 3

This is the complete contract between `client.lua` and `server.lua` (card message version 3: requests start `PS3`, replies carry
`protocol=3`). It is not the manifest's `protocol` key, which is the host's own wire version
and must stay `1` (the host refuses any other value); client and server can never run different
card versions because the host requires the identical package on both.
[RULES.md](RULES.md) is the authority on the games themselves; this file says what travels
on the wire, when, and to whom. The server is authoritative for everything: tables, decks,
hands, random draws, clocks, chips and results. The client only sends intent and draws what it
is told.

## Transport

- Client to server: `sf.send(payload)`. Server to client: `sf.send_to(peer, payload)`.
- Every payload is 1..2048 bytes of printable ASCII (32..126) plus `\n`. The host rejects
  anything else before Lua sees it.
- Messages to one client arrive **in order** and are never lost while the session lives (they
  ride the engine's reliable command stream). A session ends on disconnect, `vid_restart`, map
  change or a plugin reload; the server then forgets the player (a seated player forfeits,
  see *Lifecycle*). After a new session starts the client sends `sync`.
- Identity is the host's peer handle. Nothing in a request names the sender, and no text the
  client sends is ever echoed back (a saved custom deck is sent back only to its owner, re-encoded
  from the checked cards). Player names come from the host: `sf.player_info` (`player.identity`)
  when the player connects, opens a table and joins one, and again on every `identity` event
  (see *Names*); the connect event's name only when the host has no answer.

## Requests (client to server)

```
PS3|<seq>|<table_id>|<revision>|<action>|<arg>
```

Exactly six fields separated by `|`, at most **256 bytes** in total.

| Field | Type | Meaning |
|---|---|---|
| `PS3` | literal | protocol tag. `PS1|...` and `PS2|...` get error `protocol`; any other tag gets `invalid`. |
| `seq` | decimal 1..1000000000 | strictly increasing per session (see *Sequencing*). |
| `table_id` | decimal 0..1000000000 | the table the request is about (rules per action below). |
| `revision` | decimal 0..1000000000 | the `revision` of the state the player acted on. |
| `action` | word | one of the actions below. |
| `arg` | text | the action's argument, or empty. |

Every number is canonical decimal: digits only, no sign, no leading zeros (`0` itself is
allowed), at most 10 digits. Anything else is `invalid`.

Actions that take no argument require `arg` to be **empty**; a non-empty `arg` is refused with
`invalid`. Only `create`, `preset`, `clock`, `deck`, `side`, `lock` and `trade` take an argument.

### Cards in a custom side deck

A Pazaak side card is written as a **token**: `1`..`6` (plus), `-1`..`-6` (minus) or `f1`..`f6`
(a flip card: its sign is chosen when it is played). A deck is exactly ten tokens joined by `,`,
at most 40 bytes. The rules (RULES.md) are checked by `C.deck` in `common.lua`, which both sides
bundle: at most two of any one card (`3`, `-3` and `f3` are three different cards) and at most two
flip cards. The server always holds and sends a deck **sorted** plus (1 to 6), minus (-1 to -6),
flip (f1 to f6). Codes: `deck_size` (not ten cards), `deck_copies`, `deck_flips`, `bad_deck` (a
token that is not a card, or a value over 40 bytes).

### Actions

Checks run in the order listed; the first failing check gives the error code.

**Anywhere**

| Action | table_id / revision | arg | Effect and refusals |
|---|---|---|---|
| `sync` | ignored | empty | Nothing changes; the reply is your current view (lobby or state). The client sends it when the popup opens (so reopening it is the refresh) and after a new session starts. The lobby does not need polling: it is pushed (see *Lobby push*). |

**From the lobby** (you are neither seated nor watching; otherwise `busy`)

| Action | table_id / revision | arg | Effect and refusals |
|---|---|---|---|
| `create` | 0 / 0 | `pazaak` or `sabacc` | Opens a new table with you in seat 1. `invalid` (non-zero id/revision or bad arg), `no_slot` (all 8 tables in use), `id_exhausted` (the server issued 10^9 table ids; restart needed). |
| `join` | target id / 0 | empty | Takes seat 2 of an **open** table. `invalid` (revision not 0), `no_table` (no such live table), `table_full` (already has two players or has started). |
| `watch` | target id / 0 | empty | Watch any live table (open or in play). `invalid` (revision not 0), `no_table`, `table_full` (8 watchers already). Does not change the table's revision. |

**At your table** (seated or watching). No table: `no_table`. `table_id` not equal to your
table's id: `stale`.

| Action | Who | revision | arg | Effect and refusals |
|---|---|---|---|---|
| `unwatch` | watcher | ignored | empty | Stop watching; back to the lobby. A seated player gets `not_watching`. |
| `leave` | seated | ignored | empty | Leave the table. Before the deal: if you are seat 2 the table becomes open again for seat 1; if you are seat 1 the table closes. After the deal: an unfinished match is **forfeited** (reason `left`); a finished one is simply left. |

Every other action is refused with `watching` for a watcher and, for a seated player, with
`stale` when `revision` differs from the table's current revision, **except `deck` and
`touch`**, which are not bound to the revision (a deck is private and does not depend on the
table, so an opponent's Ready or a watcher must not throw away a deck being saved).

**Before the deal** (phase `waiting`)

| Action | arg | Effect and refusals |
|---|---|---|
| `preset` | `balanced`, `positive`, `negative` or `custom` | Pazaak only: choose your side deck (RULES.md); `custom` is your saved custom deck. Changing it clears **your own** readiness only (a side deck is private; until 0.3.0 it cleared both); choosing the one you already have is a no-op that still succeeds. `bad_preset` (Sabacc table, or another word), `no_deck` (`custom` and you have no custom deck). |
| `deck` | a deck (*Cards in a custom side deck*), any order | Pazaak only, any revision: save your custom deck and choose it (`preset` becomes `custom`); clears your own readiness. The deck is kept on your StoryForce account when you are logged in (the host's data store, `account` scope, key `deck`, value `{"v":1,"cards":"<sorted deck>"}`), otherwise for this session only; if the account write is refused the deck is still yours for the session and the view carries notice `deck_unsaved`. `bad_preset` (Sabacc table), `deck_size`, `deck_copies`, `deck_flips`, `bad_deck`. During a match: `bad_action`. |
| `clock` | `on` or `off` | Either seat sets the table's clock (`timed`): `on`, the default, gives every turn and between-hands readiness 90 seconds; `off` gives them no time limit (see *Clock and deadlines*). Changing it clears **both** players' readiness, so the deal always has both players' agreement to the clock it runs with; choosing the current setting is a no-op that still succeeds. `invalid` (another word). |
| `touch` | empty | Any revision: the side deck builder is open at this seat, whose edits stay on the client until `deck`. Restarts the table's 120-second idle deadline when at least 10 seconds of it have run (so it publishes at most once in 10 seconds whatever the client sends) and never changes the revision. After the deal it does nothing; the reply is the view either way. |
| `ready` | empty | Mark yourself ready. When both are ready the match is dealt. `no_opponent` (seat 2 empty), `already_ready`, and at a Pazaak table with `custom` chosen `no_deck` (none, e.g. after logging out) or the deck's rule code (it is checked again). At the deal **both** decks are checked once more; a seat whose deck no longer passes is made not ready instead of being dealt. |
| anything else | | `bad_action` |

**During a match** (phase is not `waiting`)

| Phase | Action | arg | Preconditions (refusal) |
|---|---|---|---|
| any | (any) | | phase `finished`: every action is refused with `finished`. |
| `between` | `next` | empty | Ready for the next set/hand (`already_ready`). Any other action: `not_your_turn`. |
| Pazaak `play` | `side` | `n`, or `n+` / `n-` | Your turn (`not_your_turn`); no side card played yet this turn and `n` (1..4) names one of your remaining side cards (`bad_card`). Index = position in your `hand` field, 1-based. A flip card (`f<v>`) **must** carry its sign (`n+` plays +v, `n-` plays -v) and any other card must not (`bad_card`). |
| Pazaak `play` | `end` | empty | Your turn. Ends your turn (bust resolved now). |
| Pazaak `play` | `stand` | empty | Your turn. Stands (bust resolved now). |
| Pazaak `play` | other | | `bad_action` |
| Sabacc `bet` | `check` | empty | Your turn and no bet this round (`bad_bet`). |
| Sabacc `bet` | `bet` | empty | Your turn, no bet this round, you hold at least 2 chips (`bad_bet`). |
| Sabacc `bet` | `call_bet` | empty | Your turn, the other player bet, you hold at least 2 chips (`bad_bet`). |
| Sabacc `bet`/`play` | `fold` | empty | Your turn. The opponent wins the hand pot; nothing is revealed. |
| Sabacc `bet` | other | | `bad_bet` |
| Sabacc `play` | `lock` | index 0..9 | Your turn, no field choice made yet this turn, index <= your card count (`bad_field`). 0 clears protection; n protects card n (moving protection). Does **not** end your turn. |
| Sabacc `play` | `draw` | empty | Your turn and fewer than 9 cards (`bad_action`). |
| Sabacc `play` | `trade` | index 1..count | Your turn, the index exists and is not your protected slot (`bad_card`). The card is replaced in place. |
| Sabacc `play` | `hold` | empty | Your turn. |
| Sabacc `play` | `call_hand` | empty | Your turn, `round` >= 4, nobody has called (`bad_action`). |
| Sabacc `play` | other | | `bad_action` |

Index arguments are canonical decimals; anything else (empty, `01`, `-1`, `x`, too large) is
refused with the action's card/field code. Indices are positions in the `hand` field **of the
revision you send**, which is why game actions must carry the current revision.

## Replies (server to client)

Every reply is a list of `key=value` lines separated by `\n`. Keys are unique, values never
contain `\n`, and a value may be empty (`name2=`). Unknown keys must be ignored (forward
compatibility). Every reply carries `protocol=3` and `ack`.

- `ack` (decimal) is the highest request `seq` the server has **accepted** from you (0 before
  the first). It is per recipient: a state or lobby pushed to you because someone else acted
  carries *your* ack, not theirs. A push therefore never acknowledges more than you have
  already been answered for (see *Sequencing*).
- `notice` (word, optional) is a one-shot event for you; see *Notices*. It is attached to the
  next lobby or state you receive and then cleared.

There are three kinds: `lobby`, `state` and `error`.

### `kind=lobby`

Sent when you are neither seated nor watching: in answer to your own request, when your
table closes or you leave it, and **pushed** while you are looking at the lobby whenever it
changes in a way you would act on (see *Lobby push* below). Do not poll.

| Key | Type | Meaning |
|---|---|---|
| `kind` | `lobby` | |
| `protocol` | `3` | |
| `table_<slot>` | record | one per live table, slot 1..8, in slot order; absent slots are free. |
| `notice` | word | optional, see *Notices*. |
| `ack` | decimal | see above. |

A table record is exactly **10 comma-separated parts**:

```
<id>,<kind>,<status>,<name1>,<name2>,<d1>,<d2>,<d3>,<watchers>,<clock>
```

| Part | Meaning |
|---|---|
| `id` | table id (decimal); use it for `join`/`watch`. Ids are never reused. |
| `kind` | `pazaak` or `sabacc`. |
| `status` | `open`: no match dealt and seat 2 empty, so `join` works. `play`: anything else (two players waiting to ready, in play, between sets/hands, or finished and waiting to expire). |
| `name1`, `name2` | seat names; `name2` is empty while open. A player who left a started table keeps their name here. |
| `d1,d2,d3` | Pazaak: `set,wins1,wins2` (`0,0,0` before the deal). Sabacc: `handno,chips1,chips2` (`0,100,100` before the deal). |
| `watchers` | number of watchers, 0..8. `watch` fails with `table_full` at 8. |
| `clock` | `1` the table has the 90-second clock, `0` it has none (the state's `timed`). |

Names are 1..24 characters of printable ASCII without `^ = | ,`, with no leading, trailing
or doubled spaces (`Player` when the host name has nothing usable), so splitting on `,` is
always safe.

#### Names

The server reads a player's name from the host (`sf.player_info(peer).name`, through the same
filter) when they connect, when they open a table and when they join one, so a table never
carries a stale connect-time name. On the host's `identity(peer, "")` event (a login, logout,
character switch or rename) it reads the name again; when it changed and the player is seated,
the table's `name1`/`name2` changes at once in the lobby (a lobby push, *Lobby push*) and the
table is published on the next tick (both seats and every watcher), unless something else
published it first. So a burst of renames costs at most one publish per table a second. A name
is not game state, so a rename does **not** change the revision: it never makes the opponent's
next action `stale` (until 0.4.2 it raised the revision by one). A login or logout that changes
a seated player's deck before the deal does raise it, at once, because it can clear a Ready. A player who left a started table keeps the name they had.

Worst case size: 8 records of at most 100 bytes plus 59 bytes of header, notice and ack is
859 bytes (the arithmetic is in a comment at the top of `server.lua`).

#### Lobby push

A client plugin has no timer, so the server pushes the lobby instead of the client polling.

- **Who.** A *lobby viewer* is a connected player whose most recent view from the server was
  a lobby: it has had a lobby as an answer, or was returned to the lobby when its table closed
  or it left. It stops being one as soon as it receives a state (it created, joined or started
  watching a table) or disconnects. The server cannot see whether the client's window is
  open; a player who closed it keeps receiving pushes, which a client may simply store.
  Seated players and watchers never receive pushed lobbies; they get states.
- **When.** Only when the lobby changes in a way a viewer would act on:
  a table is created; a table closes or expires; seat 2 is taken or freed on a table that has
  not been dealt (`open` to `play` and back); a match is dealt (d1 goes from 0 to 1); a
  table's watcher count reaches 8 or drops from 8 to 7 (`watch` stops or starts working); an
  `open` table's `clock` setting changes (part of choosing to join); a seated player's name
  changes (*Names*).
  Nothing is pushed for in-play detail: set/hand numbers, wins, chips, other watcher counts,
  forfeits, readiness, the clock setting of a table whose seat 2 is taken, or the clock's
  countdown. Those are correct in the next lobby a viewer gets for any other reason, including
  `sync`.
- **Content.** Always the complete current lobby, exactly the same format as an answer.
  Several changes are coalesced into one push.
- **Rate.** At most one pushed lobby per viewer per server tick interval (about 1 s). A
  change while a viewer was already pushed in the current interval is delivered at the next
  tick, so a viewer is at most about one second behind. Another player cannot make the
  server push to you more often than that, however fast they act.
- **Caps.** Pushes are sent at the end of the event that caused the change, after that
  event's own answers, and only while the event has used fewer than 60 sends; the rest are
  sent on the following ticks (once a second, under the same cap) until every viewer has
  the latest lobby. With 60 viewers the last of them is served on the next tick.
- **You are never pushed in your own request's event.** Your own request's answer already
  shows the change. Pushes never count against, or reset, your rate limit.
- **`ack` on a push** is your highest accepted `seq`, exactly as on a pushed state. The
  server answers each request completely (error if any, then the view) within the same
  event that accepts it, before it pushes anything to anyone. So every pushed lobby that
  arrives while you have a request outstanding carries `ack < pending seq` and must not clear
  it; one that carries `ack >= pending seq` can only arrive after that request's answer. A
  client that treats "a reply with `ack >= pending`" as the answer is therefore safe. Show
  a pushed lobby whenever you are in the lobby screen; while a request is outstanding, store
  it and keep waiting for the answer.

### `kind=state`

Sent to every seated player who is still at the table and to every watcher whenever the table
changes, and to you in answer to any request while you are at a table. Watchers and seated
players receive the same public fields; only `seat` and the private fields differ.

**Always present**

| Key | Type | Meaning |
|---|---|---|
| `kind` | `state` | |
| `protocol` | `3` | |
| `id` | decimal | table id. |
| `revision` | decimal | increases by at least 1 on every change of game or seating state. Watchers arriving or leaving, the clock, names and notices do **not** change it. Send it back with game actions. |
| `game` | `pazaak` / `sabacc` | |
| `name1`, `name2` | name | seat names (`name2` empty while seat 2 is empty). |
| `present1`, `present2` | `0`/`1` | 1 while that player is seated at the table; 0 for an empty seat or a player who left or disconnected. |
| `watchers` | 0..8 | number of watchers. |
| `remaining` | decimal >= 0 | whole seconds (rounded up) until the table's current deadline, measured when the message was built. Count it down locally from the moment it arrives. `0` while no deadline runs. |
| `limit` | decimal | the length of the current deadline window: `90` for a turn or between-hands readiness, `120` while waiting for players or after the match is over, `0` when no deadline runs (a table without a clock in play or between sets/hands). Draw the clock as `remaining / limit`, and none when `limit` is 0. |
| `timed` | `0`/`1` | the table's clock setting (`clock`): 1 turns and readiness have 90 seconds, 0 they have no limit. Public, and also shown in the lobby. |
| `phase` | word | `waiting` (before the deal), Pazaak `play`, Sabacc `bet` or `play`, `between` (set/hand over, both must ready), `finished` (match over). |
| `turn` | 0..2 | the seat that must act, 0 when nobody does (`waiting`, `between`, `finished`). |
| `ready1`, `ready2` | `0`/`1` | readiness: before the deal (`waiting`) and between sets/hands. |
| `seat` | 0..2 | **your** seat; 0 means you are watching. |
| `ack` | decimal | see above. |

**Phase `waiting` only:** the keys above, plus for a seated player at a Pazaak table, all
your own and never sent to anyone else:

| Key | Type | Meaning |
|---|---|---|
| `preset` | `balanced`, `positive`, `negative`, `custom` | your side-deck choice. |
| `custom` | deck or empty | your custom deck, sorted (*Cards in a custom side deck*); empty when you have none. Present whatever `preset` is. |
| `account` | `0`/`1` | 1 you are logged in, so a saved deck is kept on your account; 0 it lasts for this session only. |

**Every phase except `waiting`**

| Key | Type | Meaning |
|---|---|---|
| `round` | decimal | Pazaak: the set number (1-based). Sabacc: the round within the hand, 1..6. |
| `winner` | 0..2 | the result of the set/hand just completed (0 = tie, or nothing completed yet). After a forfeit: the remaining player. |
| `match` | 0..2 | meaningful only when `phase=finished`: the match winner, 0 for a tie (Sabacc equal chips). 0 otherwise. |
| `reason` | word | why the last set/hand/match ended, empty while it is in progress. Pazaak `nine` (nine cards without busting), `bust`, `higher`, `tie`; Sabacc `fold`, `call` (called showdown), `final` (round six showdown); any game `left`, `disconnect`, `turn_timeout`, `ready_timeout` (forfeits; `winner` and `match` are the remaining player). |
| `wins1`, `wins2` | decimal | Pazaak: sets won (3 wins the match). Sabacc: hands won (informational; chips decide). |

**Pazaak (public)**

| Key | Type | Meaning |
|---|---|---|
| `board1`, `board2` | list | comma-separated cards in the order played (empty when no cards): a main card is its value 1..10, a **side card** `s` + its value (`s3`, `s-2`) and a **flip card** `f` + the value it was played as (`f-3`, `f2`), so everyone, a watcher who arrives mid-set too, can tell them apart. At most 9 entries. Until 0.4.2 a plus or minus side card was a bare integer; a client still reads a bare `-1`..`-6` as a side card. |
| `total1`, `total2` | signed | the sum of each board. |
| `stand1`, `stand2` | `0`/`1` | standing this set. |
| `side1`, `side2` | 0..4 | how many side cards each player still holds. |
| `used` | `0`/`1` | the player on turn has already played their side card this turn. |

**Pazaak (seated only):** `hand` = your remaining side cards as tokens (e.g. `-5,-1,3,f4`),
possibly empty. Index `n` for `side` is the n-th entry.

**Sabacc (public)**

| Key | Type | Meaning |
|---|---|---|
| `handno` | 1..5 | the hand being played (or just played). |
| `lead` | 1/2 | the hand's lead seat: acts first in betting and in card play; receives an odd split chip. |
| `chips1`, `chips2` | decimal | match chips. `chips1+chips2+pot+sabacc_pot` is always 200. |
| `pot`, `sabacc_pot` | decimal | the hand pot and the Sabacc pot. |
| `bet` | `0`/`2` | the bet made this round. In `bet`: 0 means `check`/`bet` are open; 2 means the seat that is not `bettor` must `call_bet` or `fold`. It keeps its value through the round's `play` phase and resets at the next betting phase. |
| `bettor` | 0..2 | who bet this round (0 nobody). |
| `caller` | 0..2 | who called the hand (0 nobody). Once set, the other seat has one final card turn, then the showdown. |
| `count1`, `count2` | 1..9 | how many cards each player holds. |
| `lock1`, `lock2` | 0..9 | each player's protected slot (0 none). |
| `field1`, `field2` | 0..76 | the card id in that protected slot (0 none). Protected cards are public. |
| `fieldused` | `0`/`1` | the player on turn has made their field choice this turn. |
| `dice` | `d1,d2` | the last shift roll this hand, `0,0` before the first. |
| `shifted` | `0`/`1` | the last roll was doubles and the unprotected cards were redealt. |
| `reveal` | `0`/`1` | 1 only after a showdown (phase `between` or `finished`); never after a fold or forfeit. |
| `hand1`, `hand2` | list | **only when `reveal=1`**: both full hands, card ids in slot order. Sent to everyone at the table, watchers included. |

**Sabacc (seated only):** `hand` = your cards, comma-separated card ids in slot order. Index
`n` for `trade`/`lock` is the n-th entry; slots never move (draws append, trades and shifts
replace in place).

**Sabacc card ids.** 1..60 are the four suits: suit = `(id-1)//15` (0 Sabers, 1 Staves,
2 Flasks, 3 Coins), value = `(id-1)%15+1`. 61..76 are the specials: `k = (id-61)%8`, value
`{0,-2,-8,-11,-13,-14,-15,-17}[k+1]`, name `{Idiot, Queen of Air and Darkness, Endurance,
Balance, Demise, Moderation, Evil One, Star}[k+1]` (two of each). A hand's total is the sum of
its values; ranking is in RULES.md.

### `kind=error`

| Key | Type | Meaning |
|---|---|---|
| `kind` | `error` | |
| `protocol` | `3` | |
| `code` | word | see the table below. |
| `ack` | decimal | the request's `seq` if it was accepted, otherwise the previous highest accepted seq. |

Errors carry no state and no free text; the client words them. Treat an error as the answer
to your outstanding request.

| Code | Request accepted? | Followed by your view? | Meaning |
|---|---|---|---|
| `server_full` | no | no | The server's player table (64) was full when you connected. Sent at most once per second; you are admitted automatically as soon as a place frees. |
| `rate_limited` | no | no | More than 10 requests within one second. Sent once for the whole window, the rest are dropped silently. Retry on the player's next action (a second later is enough). |
| `too_large` | no | no | Request over 256 bytes. |
| `protocol` | no | no | A `PS1` or `PS2` request: this client is outdated. |
| `invalid` | no / yes | no / yes | Grammar error (bad tag, field count, number): not accepted, no view. Argument error for a known action (non-empty arg where none is allowed, bad create argument, non-zero revision on join/watch): accepted, view follows. |
| `busy` | yes | yes | `create`/`join`/`watch` while seated or watching. |
| `no_slot` | yes | yes | All 8 tables are in use. |
| `id_exhausted` | yes | yes | No table ids left until the server restarts. |
| `no_table` | yes | yes | The target table does not exist (closed or expired), or you have no table. |
| `table_full` | yes | yes | `join`: seat 2 taken or match started. `watch`: 8 watchers. |
| `stale` | yes | yes | `table_id` or `revision` is not current. The view that follows is current: redraw and let the player act again. |
| `not_watching` | yes | yes | `unwatch` from a seated player. |
| `watching` | yes | yes | A watcher sent a game action or `leave` (use `unwatch`). `create`, `join` and `watch` from a watcher answer `busy`. |
| `bad_preset` | yes | yes | See `preset`. |
| `no_opponent` | yes | yes | `ready` with seat 2 empty. |
| `already_ready` | yes | yes | `ready`/`next` twice. |
| `bad_action` | yes | yes | Action not valid in this game/phase (see the tables). |
| `finished` | yes | yes | The match is over; only `leave` and `sync` remain useful. |
| `not_your_turn` | yes | yes | It is not your turn (or the phase has no turn). |
| `bad_card` | yes | yes | Pazaak `side`, Sabacc `trade`: bad index or rule. |
| `bad_field` | yes | yes | Sabacc `lock`: bad index or already used this turn. |
| `bad_bet` | yes | yes | Sabacc betting action not allowed now. |
| `no_deck` | yes | yes | `preset custom`, or `ready` with `custom` chosen, while you have no custom deck. |
| `deck_size`, `deck_copies`, `deck_flips`, `bad_deck` | yes | yes | A deck broke a rule (*Cards in a custom side deck*): on `deck`, or on `ready` when the held deck is checked again. |

## Sequencing

- Keep **one request outstanding** at a time. Its answer is the first reply with
  `ack >= your seq`, or the first `error` that follows it.
- The server executes a request only if its `seq` is greater than the last one it accepted.
  A request with an equal or lower `seq` (a replay, or reordering) is **not executed** and is
  answered with your current view only (no error, `ack` unchanged). The client may keep
  counting across server sessions; a new session simply accepts any `seq >= 1`.
- Each accepted request gets exactly one view (lobby or state) back, preceded by one `error`
  if it was refused. Requests refused before acceptance get only the `error`.
- Besides answers, you receive a **pushed state** whenever something changes at your table
  (the other player acted, a watcher came or went, a deadline expired), a pushed lobby
  with a `notice` when your table closes or you are returned to the lobby, and, while you
  are a lobby viewer, a **pushed lobby** when the lobby changes (see *Lobby push*). Every
  push carries your own last accepted `seq` as `ack`, so it never answers a request.
- For a given `id`, ignore a state whose `revision` is lower than the one on screen. Accept
  an equal revision: it can carry new `watchers`, `present*`, `remaining` or a `notice`.
- An answer can be lost only if the session ends (then everything restarts with `sync`).
  The client has no timer and, since 0.4.0, no REFRESH button (the lobby is pushed): a player
  who feels stuck closes and reopens the popup, which sends `sync` with a new `seq`.

## Clock and deadlines

Each table has one deadline, `limit` seconds long. It is (re)started when:

| Event | Limit |
|---|---|
| table created; a player joins; the joiner leaves before the deal; before the deal, any accepted `preset`, `deck`, `clock` or `ready`, and a `touch` once 10 seconds of the deadline have run | 120 |
| a match is dealt; any accepted game action that ends a turn or changes the turn, phase or round | 90 (120 if the match just finished) |
| a forfeit (leave, disconnect, timeout) | 120 |

Once the match is dealt it is **not** restarted by one player's `next`, by a Pazaak `side` card
or a Sabacc `lock` (an optional choice does not buy more thinking time) unless that action
itself changed the turn, phase or round, nor ever by watchers. Before the deal every choice
counts as activity (until 0.4.2 none did, so a player building a deck lost the table at 120
seconds after the join whatever they were doing); a no-op choice (the preset or clock you
already have) does not.

**A table without a clock** (`timed=0`, set with `clock off` before the deal) has no deadline
at all in `play`, `bet` and `between`: the row for the 90-second events above starts none
(`limit=0`, `remaining=0`), so nobody times out and the table never becomes inactive between
sets/hands. The 120-second rows are unchanged: a waiting table, a finished match and the table
after a forfeit still close when their deadline passes, so an empty or decided table never holds
one of the eight slots. A player who stops acting holds the table until they leave or
disconnect; the other player's only way out of an unfinished match is to leave it, which
forfeits.

When it passes (checked every second and whenever a request touches the table, so up to about
a second late):

| Phase | Result |
|---|---|
| `waiting`, `finished` | the table closes: notice `table_expired` |
| `between`, nobody ready | the table closes: notice `table_inactive` |
| `between`, one ready | the other forfeits: reason `ready_timeout` |
| `play` / `bet` | the player on turn forfeits: reason `turn_timeout` |

## Notices

| Notice | Kind it rides on | To | When |
|---|---|---|---|
| `opponent_left` | state | seat 1 | Seat 2 left or disconnected before the deal; the table is open again. |
| `host_left` | lobby | seat 2, watchers | Seat 1 left or disconnected before the deal; the table closed. |
| `table_abandoned` | lobby | watchers | Both players have left a started table. |
| `table_expired` | lobby | everyone at the table | Waiting or finished table expired. |
| `table_inactive` | lobby | everyone at the table | Neither player readied between sets/hands in time. |
| `deck_unsaved` | the next view | the saver | A custom deck was taken for this session but the host refused to keep it on the account (`full`, `rate`, `unavailable`...). |

A forfeit is not a notice: it arrives as a state with `phase=finished`, the `reason` and
`present*=0` for the player who went.

## Lifecycle

- **Leaving** is explicit (`leave`). Closing the client's window keeps the seat.
- **Disconnecting** (including `vid_restart` and map change) acts as `leave` for a seated
  player and as `unwatch` for a watcher.
- After one player leaves a started match the other may stay to read the result until the
  table expires, or leave; when the last seated player leaves, the table closes and watchers
  get `table_abandoned`.
- A table holds 2 seats and up to 8 watchers; the server holds 8 tables and 64 players.
- Server-side state does not survive a map change or plugin reload, except a logged-in
  player's custom deck, which is on their account.
- **Custom deck and account.** On connect the server reads the player's account deck (one
  data read; never for a player who is not logged in, so the host's login hint is never
  printed). On `identity`, if the account changed: logging out drops the deck; logging in
  writes a deck built while logged out to the new account (it replaces any deck saved there),
  or else reads the account's deck. A seated player before the deal gets the new deck in their
  next view, and with `custom` chosen loses their readiness.

## Privacy

What each viewer receives, and nothing else:

| Information | Seat 1 | Seat 2 | Watcher |
|---|---|---|---|
| Pazaak boards, totals, standing, set wins, side-card **counts**, `used` | yes | yes | yes |
| Pazaak own side cards (`hand`), own preset, own custom deck and `account` | own only | own only | no |
| Pazaak flip cards on the boards (the `f` mark and the sign played) | yes | yes | yes |
| Sabacc card counts, protected slot and card, chips, pots, betting, dice, round, hand number, phase, turn | yes | yes | yes |
| Sabacc own hand (`hand`) | own only | own only | no |
| Sabacc both hands (`hand1`, `hand2`) | showdown only | showdown only | showdown only |
| Deck order, deck size, discards, the other player's cards or preset | never | never | never |

Folds and forfeits never reveal hands. Readiness and the clock are public.

## Examples

Real payloads from the server (line breaks are the `\n` separators).

Lobby (one Pazaak table in set 1 with nobody watching, one Sabacc table without a clock in
hand 1):

```
kind=lobby
protocol=3
table_1=1,pazaak,play,Bastila,Carth Onasi,1,0,0,0,1
table_2=2,sabacc,play,Revan,Malak,1,95,102,0,0
ack=5
```

Pazaak, seated, mid-turn (seat 1 is on turn, has drawn, has not played a side card):

```
kind=state
protocol=3
id=1
revision=7
game=pazaak
name1=Bastila
name2=Carth Onasi
present1=1
present2=1
watchers=1
remaining=83
limit=90
timed=1
phase=play
turn=1
round=1
winner=0
match=0
reason=
ready1=0
ready2=0
wins1=0
wins2=0
board1=3,4
board2=1,6
total1=7
total2=7
stand1=0
stand2=0
side1=4
side2=4
used=0
seat=1
hand=-5,-1,3,4
ack=4
```

Pazaak, the same moment for a watcher:

```
kind=state
protocol=3
id=1
revision=7
game=pazaak
name1=Bastila
name2=Carth Onasi
present1=1
present2=1
watchers=1
remaining=83
limit=90
timed=1
phase=play
turn=1
round=1
winner=0
match=0
reason=
ready1=0
ready2=0
wins1=0
wins2=0
board1=3,4
board2=1,6
total1=7
total2=7
stand1=0
stand2=0
side1=4
side2=4
used=0
seat=0
ack=2
```

Sabacc, betting, seated (seat 1 bet 2 chips; seat 2 must `call_bet` or `fold`):

```
kind=state
protocol=3
id=2
revision=5
game=sabacc
name1=Revan
name2=Malak
present1=1
present2=1
watchers=0
remaining=90
limit=90
timed=1
phase=bet
turn=2
round=1
winner=0
match=0
reason=
ready1=0
ready2=0
wins1=0
wins2=0
handno=1
lead=1
chips1=96
chips2=98
pot=4
sabacc_pot=2
bet=2
bettor=1
caller=0
count1=2
count2=2
lock1=0
lock2=0
field1=0
field2=0
fieldused=0
dice=0,0
shifted=0
reveal=0
seat=1
hand=66,28
ack=4
```

Sabacc, card play, seated, as seat 2 sees it (seat 1 protected slot 1, card 66 = Moderation
-14, then drew; seat 2 is on turn and holds 68 = Star -17 and 60 = Coins 15):

```
kind=state
protocol=3
id=2
revision=8
game=sabacc
name1=Revan
name2=Malak
present1=1
present2=1
watchers=0
remaining=90
limit=90
timed=1
phase=play
turn=2
round=1
winner=0
match=0
reason=
ready1=0
ready2=0
wins1=0
wins2=0
handno=1
lead=1
chips1=96
chips2=96
pot=6
sabacc_pot=2
bet=2
bettor=1
caller=0
count1=3
count2=2
lock1=1
lock2=0
field1=66
field2=0
fieldused=0
dice=0,0
shifted=0
reveal=0
seat=2
hand=68,60
ack=4
```

Sabacc, showdown reveal after round six, as seat 2 sees it (a watcher gets the same without
`hand`). Seat 1 holds 66, 28, 31 = Moderation -14, Staves 13, Flasks 1 = 0, which bombs; seat 2
holds 68, 60 = Star -17, Coins 15 = -2 and wins the 6-chip hand pot. Seat 1 paid one bomb chip
into the Sabacc pot (2 to 3). Hands are shown *after* the final shift roll (4,2: no shift):

```
kind=state
protocol=3
id=2
revision=29
game=sabacc
name1=Revan
name2=Malak
present1=1
present2=1
watchers=0
remaining=90
limit=90
timed=1
phase=between
turn=0
round=6
winner=2
match=0
reason=final
ready1=0
ready2=0
wins1=0
wins2=1
handno=1
lead=1
chips1=95
chips2=102
pot=0
sabacc_pot=3
bet=0
bettor=0
caller=0
count1=3
count2=2
lock1=1
lock2=0
field1=66
field2=0
fieldused=0
dice=4,2
shifted=0
reveal=1
hand1=66,28,31
hand2=68,60
seat=2
hand=68,60
ack=16
```

Error (a watcher tried a game action; the watcher's view follows it):

```
kind=error
protocol=3
code=watching
ack=3
```

Pazaak before the deal, seat 1, with a saved custom deck chosen (seat 2's own view carries its
own `preset`, `custom` and `account` and nothing of seat 1's; a watcher's carries none):

```
kind=state
protocol=3
id=1
revision=4
game=pazaak
name1=Bastila
name2=Carth Onasi
present1=1
present2=1
watchers=0
remaining=112
limit=120
timed=1
phase=waiting
turn=0
ready1=0
ready2=1
seat=1
preset=custom
custom=2,3,3,4,6,-2,-4,-5,f1,f3
account=1
ack=6
```

Saving that deck (any order; not bound to the revision) and playing its flip card 3 as -3:

```
PS3|6|1|4|deck|f3,-2,6,3,-5,2,f1,3,4,-4
PS3|9|1|8|side|2-
```

after which both boards read, for everyone, e.g. `board1=4,7,f-3`.

## Changelog

- **Card message version 2, package 0.2.0.** `PS2` requests; symmetric per-seat state;
  watchers; `remaining`/`limit` turn clock; lobby lists every table; machine codes for
  errors and reasons.
- **Lobby push (still version 2).** The server now pushes the lobby to lobby viewers when it
  changes in a way they would act on, at most once per viewer per tick and capped per
  event (*Lobby push*). The earlier advice to poll every 3 to 5 seconds is withdrawn: a
  client plugin has no timer. No request or field changed; a pushed lobby is byte-for-byte
  an ordinary lobby and its `ack` follows the existing per-recipient rule, so a client that
  ignores pushes outside the lobby screen keeps working.
- **Table clock (still version 2, package 0.3.0).** A `clock on|off` request before the deal;
  the state's `timed` key; a tenth lobby record part, `clock`; `limit=0` and `remaining=0`
  while a table without a clock is in play or between sets/hands, when nothing expires. The
  tag stays `PS2` because the host only ever pairs a client and server running the identical
  package, so no 0.2.0 script ever reads a 0.3.0 message.
- **Card message version 3, package 0.4.0.** Custom side decks with flip cards: the `deck`
  request (not revision-bound), `preset custom`, the waiting state's private `custom` and
  `account`, `f`-marked flip cards on boards and `f<n>` in hands, `side n+` / `n-`, the codes
  `no_deck`, `deck_size`, `deck_copies`, `deck_flips`, `bad_deck` and the notice
  `deck_unsaved`. A preset change now clears only the chooser's own readiness (it cleared both).
  Names come from `player.identity` at connect, create and join and follow the `identity`
  event (*Names*). Requests are `PS3`, replies `protocol=3`; `PS2` gets `protocol`. Bumped this
  time although the host still pairs identical packages, because the wire changed shape (a
  board entry is no longer always an integer). The manifest's `protocol` stays `1`: the host
  accepts no other value. The server needs `player.identity` and `storage.player`.
- **Package 0.4.1 (still version 3).** No message changed. The server's deck read and write pass
  the account it last read (`opts.account`); a login that reaches the host in the same packet
  as a `deck` makes the write answer `stale`, which reads as the existing notice
  `deck_unsaved`. The client sends `sync` again when its session comes up (`session("up")`)
  while its offline screen is showing.
- **Package 0.4.2 (still version 3: the host pairs identical packages).** Boards mark every side
  card (`s3`, `s-2`), so a watcher who arrives mid-set sees which cards were side cards (the
  client used to work it out from consecutive states). A waiting table's 120-second deadline
  restarts on every accepted choice before the deal (`preset`, `deck`, `clock`, `ready`) and
  on the new `touch`, which the side deck builder sends while it is open. A rename is
  published without changing the revision. The client tells the host's send refusals apart:
  only `offline` shows the offline screen; the scripts ship compacted (indentation and
  whole-line comments removed, line numbers kept).
- **Package 1.0.0 (still version 3).** 0.4.2 under its first public version number, for the
  StoryForce download page. No code or message changed; the package bytes differ, so replace it
  on the server and every client together.

# My Room

Your own private room on the Home Map. Every character can have one: a private copy of the map's
room area, furnished as you like, with a name and a door policy. Invite friends for the evening,
make a friend a permanent room admin, or hand the room to another character. Version 1.0.0.

This is StoryForce's former built-in "player rooms" (ESC > Player > My Room), rebuilt as a plugin
on the instance set (`sfp_runtime.h`, THE INSTANCE SET). The server keeps the room area, the
private copies and who is standing in which; this plugin decides everything about people: who
owns a room, who may come in, invitations, admins, transfers, defaults.

- **Server only** (nobody else installs anything): everything works. The `/room` commands work
  for every player, the doorway's Use prompt opens a choice list on their screen (drawn by the
  game, not the plugin), invitations and offers arrive as console lines and centred notices, and
  an offered room is accepted from a choice list or with `/room accept`.
- **Server and client**: a player who also installs the package gets the My Room window as well.
  Nothing is lost for those who do not.

## For players

### At the doorway

A director sets up one room area on the Home Map with up to three doorways. Stand at a doorway
outside and press **Use** ("Press Use to Enter Room"):

| Choice | What happens |
|---|---|
| **Enter your room** | no room yet: one is made for this character (a copy of the area as the director furnished it) and you go in; one room: you go in; several: you choose |
| **Shared / Invited rooms** | rooms you are a room admin of, and rooms someone invited you to this session |
| **Visit Another** | Open rooms whose owner is online |

A list longer than eight ends in **More...**. Inside, Use at the doorway ("Exit Room") takes you
back out.

### The window (package installed)

The plugin manager (ESC > Settings > PLUGINS), `plugin open my_room`, or a key:
`bind F6 "plugin open my_room"`. Two more words for keys: `plugin do my_room home` enters (or
creates) your room, `plugin do my_room leave` leaves it.

- Left: **MY ROOMS**, **SHARED** and **VISIT**, paged by your `sf_resultsperpage` (up to 12 a
  page here). `>` marks the room you are in, `*` your default room.
- Right, for the selected room:
  - **ROOM**: rename, Open / Invite / Locked, ENTER ROOM (LEAVE ROOM while inside), SET AS
    DEFAULT, and for the owner RESET CONTENTS (pressed twice).
  - **INVITES** (owner and admins): online characters on the left, current invitations on the
    right; INVITE and REVOKE.
  - **ROOM ADMINS** (owner): add from the online characters, remove from the paged list.
  - **OWNERSHIP** (owner): offer the room to an online character, keeping yourself as a room admin
    or not.
  - **DESIGN ROOM** (owner and admins, while inside): the game's own building tools (models,
    lights, sounds, effects, screens, signs, manage, walls / shapes) for this room.
- With no room yet: **CREATE / ENTER ROOM**.
- A room offered to you shows ACCEPT / DECLINE while the window is open.

The window only sends requests; the server checks each one again. If the room changed since the
window showed it (someone else renamed it, say), the request is refused and the window refreshed.

### Commands

`/room` lists them. A `<player>` is a character number from `/room people`, a name (a unique part
is enough), or nothing for the player you are aiming at.

| Command | Who | What it does |
|---|---|---|
| `/room list <mine\|shared\|visit> [page]` | anyone | your rooms (owner or admin), shared and invited rooms, open rooms of online owners |
| `/room create` | anyone | enter your room here (your default first), or create it |
| `/room enter <id>` | as the door policy allows | go into a room |
| `/room leave` | anyone, logged in or not | back to the world |
| `/room name <id> <name>` | owner, admin | up to 63 characters |
| `/room status <id> <open\|invite\|locked>` | owner, admin | who may come in |
| `/room people [page]` | anyone | online characters and their numbers |
| `/room members <id> [page]` | owner, admin | the permanent room admins and this session's invitations |
| `/room invite <id> [player]` | owner, admin | an invitation for this session |
| `/room revoke <id> <character>` | owner, admin | withdraw an invitation |
| `/room admin <id> <character> <add\|remove>` | owner | permanent room admins |
| `/room transfer <id> <player> <keep\|remove>` | owner | offer the room; keep or remove yourself as a room admin |
| `/room accept <id> <token>` | the player offered it | within 60 seconds |
| `/room default <id>` | owner, admin | your default room |
| `/room reset <id>` | owner | the area's starting furnishings again; everyone must be outside |

### Who may come in

- **Owner** and **room admins**: always, whatever the status. Both can rename it, change its
  status, invite and choose it as their default; admins can do all of that while the owner is
  offline. Only the owner assigns admins, transfers it or resets it.
- **Open**: anyone, while the owner is online. **Invite**: invited characters. **Locked**: owner
  and admins only. A new room starts as Invite, named after the area.
- An **invitation** lasts this session: it ends when either of you disconnects, logs out or
  switches character, and it admits you only while the character who invited you is still the
  owner or an admin.
- Locking a room or withdrawing an invitation stops new arrivals; **guests already inside stay**
  until they leave, or until the character who let them in (the owner for an Open visit, the
  inviter otherwise) disconnects or switches character, or the room changes hands. Then they are
  returned to the world.
- Any change of who you are (logging out or in, switching character, losing good standing)
  takes you out of a room and ends your invitations and offers. A rename does not.
- A **transfer** must be accepted within 60 seconds by the same character, still online, before
  the room changes. Accepting keeps your own room and default; you get this room as your default
  only if you had none. A character who owns a room cannot be deleted: transfer it first.
- A borrowed (community) character cannot use rooms: only a character your own account owns.

## For operators

1. **Server:** put `my-room.pk3` in `<homepath>/StoryForce/plugins/` and change map (or
   `sf_plugin reload`). `sf_plugin list` shows it running; `/serverplugins` lists `/room`.
2. **Players who want the window:** the same `my-room.pk3` in their own `StoryForce/plugins/`,
   switched on in ESC > Settings > PLUGINS. Optional.
3. **The room area:** a director with Home Map rights marks it and its doorways with the host's
   area tool (`/area`, Home Map > AREAS). The plugin claims the map's area when it starts and
   whenever the areas change (a finished area first; an unfinished one is claimed too, so its
   doorways work the moment it is finished).

Rooms are kept in the server database in this plugin's data store (`storage.server`, the
`server` scope of `sf.data`), the room contents in the host's instance table. Room data from the
former built-in rooms was not carried over. Rooms saved by 0.1.0 (`storage.records`) are moved
into the data store by the server on its first start with the new build, in the layout 0.2.0
reads and writes, so they carry on unchanged. `sf_plugin disable my_room` (or a reload) returns
everyone inside a room to the world; nothing is lost but this session's invitations and offers.
After a start, the plugin checks its character holds and its instances against its records, a
few a second: a hold on a character that owns no room is lifted, an instance with no room behind
it is deleted. A room record the store can no longer decode reads as no room (it cannot be
entered or listed) but its instance and its owner's hold are kept, for an operator to repair
(`sf_plugin export` / `import`) or remove; a default room record that no longer decodes names no
room until the character chooses one again.

## Limits

- One room area per map (the host's limit); rooms belong to an area, and a room whose area is
  not on this map can be managed but not entered.
- Lists follow each player's `sf_resultsperpage`, as before, capped by what one reply can
  carry: 13 rows for a typed list (one console block), 12 for the members list (its invitation
  line takes one), 12 for the window's room list (one message), 8 for the window's people and
  admin columns, 7 (plus More...) for a doorway list (the game's choice list holds 8 rows).
- At most 128 invitations at once across the server.
- Names lose colour codes and the characters `" \ ; % |` (the plugin text rules).
- Typed commands take no version tokens: the last change wins, as typed changes did before.
- The server writes at most 40 of this plugin's keys a second (a burst of 80); past it a
  change answers "The server is busy; try again in a moment." and nothing is written.

## How it works

`src/server.lua` is the whole authority; `src/client.lua` only draws and asks. Both files open
with the details: the record layout, the session state and its identity epochs, the budgets,
and the `MR1` message protocol between the two halves.

Records (`sf.data`'s `server` scope, written only by this plugin's server half, so it keeps them
cached): `room` (id = the instance id; owner, status, area, owner version and name; its version
is the room's change token), `admin` (one row per room and character), `default` (one per
character), `audit` (one row per transfer: room, outgoing and incoming characters, keep-admin,
the outgoing owner's account, the UTC time). Each record is one key, `<kind>.<id>` with the id
written as ten digits (`room.0000000012`, so key order is id order), its four look-up fields as
the key's tags `a b n m` and its text as the value; a new `admin` or `audit` id comes from
`sf.data.next_id`, which carries on from 0.1.0's ids. That is exactly the layout the server's
one-time upgrade gives 0.1.0's records. The store has no unique key: "one admin row per room
and character" is a look-up, then the write, in the same event. That is safe because one VM is
the only writer and runs one event at a time, so nothing can come between them.

Who is who: every player is known by account, character and the host's login epoch. A new
epoch (a logout and a login, a character switch) or a lost login is a new session and ends every
grant of the old one; the same three with a new name is a rename. When the plugin starts, the
host replays every logged-in player to it, so a reload knows who is online.

Its contract test, `tests/plugins/my_room.c`, runs the packed scripts in the real runtime
against a fake host with the instance set's rules.

## Parity with the built-in player rooms

The reference is the built-in player rooms this replaces.

| Behaviour | Status |
|---|---|
| Rights belong to the character, checked against a logged-in, owned, active character on every command | same (`sf.actor_key` before every request) |
| Owner: enter, edit, name, status, invites, admins, transfer, reset, default | same |
| Room admin: enter, edit, name, status, invites, default; not admins, transfer or reset | same, with the same refusals |
| Visitor: Open while the owner is online, or a live invitation; Locked admits owners and admins only | same |
| Invitations bound to guest and host sessions, valid while the host is still owner or admin | same (actor handle plus the session: account, character and the host's login epoch) |
| Locked / revoked stops new arrivals, admitted guests stay | same |
| Admitted guests leave when the admitting host disconnects or switches, or ownership changes (owner version) | same, checked every second and at once after the event that causes it |
| Identity change (logout, login, switch, standing) leaves the room and retires invitations and offers | same: a new login epoch, account or character, or no valid identity at all, is a change (as the native login epoch was); a rename (same epoch) is not |
| Transfer: 60 s, owner only, bound identities, room version; accept atomically moves owner, drops the incoming admin row, keeps or drops the outgoing owner, keeps the incoming default, writes the audit row | same (one `sf.data.batch`); audit time from `clock.wall` |
| A character owning a room cannot be deleted | same, through `sf.character_hold` ("Transfer this character's rooms first") |
| Deleting a character removes its admin rows and default (database triggers) | same, on the host's `character_deleted` event (a batch at a time, the rest at the next ticks) |
| Create: enter the owned room of this area, default first; else create with the area's furnishings, status Invite, the area's name, first default in the same transaction | same (instance first, then the records in one batch; a failed batch deletes the new instance, and a VM lost between the two is repaired by the reconciliation after the next start) |
| Owner rooms, holds and instances never drift apart (one SQL transaction) | the same in effect: holds and instances are checked against the records after each start, a few a second |
| Enter refusals: engine, recovering, spectator / dead / downed, saber / Wander / vehicle / possession, no area, no access, contents, arrival blocked | same words, the recovering one included; the host still answers one word ("busy") for both state groups, split here by `actor_info`'s alive, so a downed player reads the second message (no part of the API can tell downed apart) |
| Leave, inside Use, blocked exit message | same; a blocked exit after a revocation is retried every second |
| Lists mine / shared / visit with paging; the doorway's mixed list | same filters (one area, so no template argument); the doorway's list is three `sf.ask` lists |
| Doorway: own room (create / enter / choose), Shared / Invited, Visit Another, empty-chooser notice | same, as `sf.ask` choice lists for everyone |
| Optimistic version token on every menu write; stale token refreshes the panel | same in the window; typed forms take none, as they could omit it before |
| Room admins paged with PREV / NEXT and page readout; the selection notices | same, by the player's page size |
| Members list includes the session's invitations | same |
| Default room: chosen, else the lowest accessible | same |
| Reset only while everyone is outside | same (the host answers "busy") |
| Name up to 63 bytes | same length; colour codes and `" \ ; % \|` are removed |
| Invitation and transfer notices | invitation: a console line, a centred line and the window's status; transfer: console lines, plus the window's accept box when open, else a choice list (Accept / Decline) |
| `room people` | typed now prints the list (it only fed the menu before) |
| `room list` typed | prints to the console (it only fed the menu before) |
| Typed success | a short console line (the typed forms were silent; with no window nothing would show) |
| `room invite` / `transfer` by client number, with character and session checks | by character number, name or aim (a plugin never sees client numbers); the window's "player changed / reconnected" checks are kept |
| Page size from `sf_resultsperpage` | same (`sf.page_size`), capped by what one reply carries (see Limits) |
| Visit lists only rooms of owners online | same; a plugin that starts mid-map learns who is online from the host's replay of every login |
| Native panel: name field + SAVE, status combo + APPLY | a text box (RENAME...) and three status buttons; LEAVE ROOM and RESET CONTENTS added |
| Design tab shown to owner and admins, tools only when inside | same, the tools through `sf.tool_open` |
| Template authoring, shared furnishings, bounds, doorways, isolation, travel, layouts, quarantine, world restore | the host's (`/area`, the instance service), not this plugin |
| Invitations and offers lost on a map change | same, and on a plugin reload |

## 1.0.0

0.2.1 under its first public version number, for the StoryForce download page. No
code changed. The package bytes differ, so replace the old copy everywhere it is installed.

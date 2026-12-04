# Online services: requests and file sending

A client plugin with `net.service` can talk to one website of its own: StoryForce signs the
player in there, and the plugin sends that site JSON requests and reads the answers. With
`net.sendfile` as well, it can send the site a file the player approves in StoryForce's own window.

No official plugin uses these capabilities yet.

## Contents

- [Before you start](#before-you-start)
- [Who may act, and when](#who-may-act-and-when)
- [What the player sees](#what-the-player-sees)
- [The `service` event](#the-service-event)
- [Status and sign-in](#status-and-sign-in): `sf.service`, `sf.service_op`
- [Requests and answers](#requests-and-answers): `sf.request`, `sf.response`
- [Timers, the note and the memo](#timers-the-note-and-the-memo): `sf.service_after`,
  `sf.service_note`, `sf.service_memo`
- [Sending with the player's approval](#sending-with-the-players-approval):
  `sf.service_confirm`, `sf.service_task`
- [Sending a file](#sending-a-file): `sf.sendfile_start`, `sf.sendfile`, `sf.sendfile_cancel`,
  `sf.sendfile_resume`
- [JSON](#json): what a request body may hold and what an answer becomes
- [Limits at a glance](#limits-at-a-glance)

## Before you start

- Both capabilities are for the **client half** only. A package with `net.service` has no server
  half, and cannot also hold `net.server`, `media.playback`, `media.images` or `file.pick`.
  `net.sendfile` needs `net.service`, and sending the map's file needs `map.file` as well. The
  rules for combining capabilities are in [plugin-capabilities.md](../../../plugin-capabilities.md).
- The package names the one site the plugin talks to, and the player sees that site's address
  before they turn the plugin on and in every StoryForce window about it. Your Lua never gives an
  address, only a path on that site. Setting up sign-in for a website is not covered in this
  guidance yet.
- StoryForce signs the player in, adds their sign-in to every request and renews it when needed.
  Your plugin never sees the sign-in itself, only whether the player is signed in.
- StoryForce talks to **one plugin's site at a time**. `sf.service_op("activate")` makes your
  plugin the **bound** one (`sf.service().bound` is `true`) until another plugin with
  `net.service` activates. While the bound plugin has an open task or a send in progress, no
  other plugin can take over: its activate fails and its `busy_with` names the busy site.
- A sign-in belongs to one exact package: after an update to your plugin, the player signs in again.
- Holding `net.service` changes a few other things. The plugin never receives `message` events.
  It reads the camera (`self.view`), the player's position (`self.position`) and the HUD
  readings only while its window is open or minimised, and only then do the `hit`, `gain`,
  `given`, `notice` and `clock` events reach it.

Every call on this page counts as one of the event's
[32 calls to the game](../limits.md#calls-to-the-game). Each one stops the plugin with
*Capability not declared* when the manifest does not declare its capability, and with
*Too many host calls in one event* past the 32. Those two errors are not repeated in each entry.

## Who may act, and when

Three conditions decide what your plugin may do at a given moment:

- **A click.** An [`action`](../events.md#actionid-detail) event that comes from the player
  clicking in your plugin's own [`ui.scene` window](../windows.md), while that window is open
  (not minimised), your plugin holds it and no StoryForce window (the SIGN IN or SEND TO window,
  a text box, a picker) is in front of it.
  Buttons of `sf.panel` and `sf.menu`, typed commands, keys, timers and every other event are
  never clicks.
- **The window is up.** Your plugin's `ui.scene` window is open, or minimised to its pill.
- **An open task.** The player pressed Send in a SEND TO window your plugin opened, and that task
  has not ended (see [`sf.service_confirm`](#sfservice_confirmconfirm)).

| Call | Works |
|---|---|
| `sf.service()`, reading `sf.service_note()` and `sf.service_memo()` | Any time, also while the script first runs. |
| `sf.service_op("activate")` | During `open`, or during any `action`. |
| `sf.service_op("signin")`, `"signin_cancel"` and `"signout"`, `sf.service_confirm` | On a click. |
| `sf.request` with `GET` | When signed in, while the window is up or a task is open. |
| `sf.request` with any other method | When signed in, on a click or while a task is open. |
| `sf.sendfile_start`, `sf.sendfile_resume` | When signed in, while a task is open. |
| Everything else | During any event. |

A call made while the script first runs, other than the reads in the first row, stops the plugin
with *Service calls need an event* (`sf.service_confirm` with *Service call needs a menu action*).
`activate`, the three sign-in ops and `sf.service_confirm` also stop it when called during the
wrong kind of event (see each entry). An `action` that is not a click is a refusal, not an error.

So only a click, or the player's own Send, lets your plugin send the site anything other than a
`GET`.

## What the player sees

**When they turn the plugin on**, the capability list names your site. The `net.service` line
reads: *Sign you in at &lt;site&gt; (&lt;name&gt;); while it is open, send that site what it reads
here (the map, your camera, what you type into it); after you press Send, keep talking to it for
up to ten minutes after the send finishes*. The `net.sendfile` line reads: *Send &lt;site&gt; a
file you approve each time in StoryForce's own window (now: the current map's .pk3)*. A note under
the list says the plugin reaches only that site, sends nothing before the player signs in there,
and never sees their sign-in.

**SIGN IN AT &lt;site&gt;**, opened by `sf.service_op("signin")`. It says which plugin asked, and
that a sign-in belongs to this exact version of the plugin. StoryForce opens the player's browser
at the site's sign-in page (or shows the address to open), and the window shows a code for the
player to check and approve on that page. The window closes by itself once the sign-in succeeds or
fails. Cancel or Esc cancels the sign-in.

**SEND TO &lt;site&gt;**, opened by `sf.service_confirm`. From the top:

- the title with your site's address, and *&lt;your plugin&gt; calls it: &lt;name&gt;*;
- *To: &lt;site&gt;*;
- the file StoryForce checked itself, *File: &lt;file name&gt; (&lt;size&gt;), the .pk3 the current
  map came from*, or *No file*;
- *&lt;your plugin&gt; describes what it sends:*, then each of your rows: its label, with its value
  indented under it;
- *No file and nothing you see above is sent until you press Send in this window. The plugin
  cannot press it, and never sees your sign-in.*

A long description is split into pages, with To and File repeated on each; Send works only after
the last page has been shown. Send or Enter sends; Cancel, Esc or the right mouse button cancels.

No call can type into, press or close either window.

**Notices.** The player sees *Nothing was sent (&lt;reason&gt;)* when StoryForce refuses a Send,
*StoryForce is busy sending to &lt;site&gt;. Try again when it finishes* when activate meets
another plugin's busy site, and *Sign-in could not start. Try again in a moment* when a sign-in
window could not start one.

## The `service` event

`service(kind, detail)`, a client event that only plugins holding `net.service` receive. Both
arguments are strings.

| `kind` | `detail` | When |
|---|---|---|
| `"response"` | The ticket, such as `"12"` | A request finished. Read it with `sf.response` during this event: an answer not read now is gone. At most 8 a frame. |
| `"timer"` | The tag | A `sf.service_after` timer is due. |
| `"confirm"` | `"sent <ticket> <task>"`, `"cancelled"` or `"refused <reason>"` | A SEND TO window your plugin opened has closed (see `sf.service_confirm`). |
| `"send"` | `"<job> <state>"`, such as `"3 sending"` | Your send job changed state (see [Sending a file](#sending-a-file)). |
| `"status"` | The new `sf.service().seq`, such as `"41"` | Something `sf.service()` shows changed. At most every 250 ms. |
| `"identity"` | `"none"`, `"refused"`, `"hashing"` or `"ready"` | The `state` or fingerprint of `sf.map_identity()` changed. Only for plugins that hold `map.file` too. |

Numbers are 1 to 10 digits, a task is a lower-case UUID, and a reason is a word of `a-z` and `_`.

- Answers, confirm outcomes and send changes go to your plugin's running copy, also after a map
  change: requests and tasks outlive the map, so the answer to a request made on the last map can
  arrive in the new one. The request's `tag` tells you what it was for. A timer goes only to the
  copy that set it.
- A `confirm` outcome always arrives before the `response` of the request it sent.
- An answer that finishes while your plugin is not running waits for it for up to five minutes.
- When StoryForce has an online service, a freshly started copy gets a `status` event soon after
  it starts, and a `send` event if your site's send job is running or interrupted. The first look
  at the map's identity raises no `identity` event; later changes do.
- `send` and `identity` carry no progress. To show a percentage, read `sf.sendfile(job)` or
  `sf.map_identity()` from a `sf.service_after` timer.

```lua
service = function(kind, detail)
    if kind == "response" then
        local r = sf.response(tonumber(detail))
        if r then handle_answer(r) end
    elseif kind == "status" then
        redraw()
    end
end,
```

## Status and sign-in

`net.service`, client. No official plugin uses it yet.

### `sf.service()`

**Side:** client · **Capability:** `net.service` · **Counts as a host call:** yes

The state of your plugin's site: whether it is reachable, who is signed in, the open task, the
send job and the requests in flight. Works any time, also while the script first runs.

**Returns:** a table, or `nil` when StoryForce gave no valid answer.

| Field | Type | |
|---|---|---|
| `available` | boolean | StoryForce can reach sites from this computer. When `false`, nothing can be sent. |
| `bound` | boolean | Your plugin is the one StoryForce's service is working for (after `activate`). |
| `host` | string | Your site's address as the package names it: up to 64 lower-case letters, digits, `.` and `-`. |
| `name` | string | The name the package gives the site, up to 24 characters, or `""`. |
| `auth` | string | Where the sign-in stands (below). |
| `auth_reason` | string | Why, as a word (below), or `""`. |
| `auth_text` | string | A sentence about it to show the player: up to 160 plain characters, sometimes the site's own message. |
| `auth_retry` | integer | Seconds until StoryForce tries again by itself to restore or renew the sign-in; 0 when it will not. |
| `persisted` | boolean | The player will still be signed in after the game restarts. `false`: this sign-in lasts until the game closes. |
| `account` | string | 16 lower-case hex digits that stand for the account signed in at this site, or `""` (signed out, or the site names no account). It changes when a different account signs in. It is not the account's name or number. |
| `busy_with` | string | `""`, or the address of another plugin's site that StoryForce is busy sending to, which stops yours from activating. |
| `seq` | integer | Changes when the sign-in, the task, the send job (its state or part), `busy_with`, availability or the map's file identity changes. Compare it for inequality: it can go down. |
| `task` | string | Your open task's id, a lower-case UUID, or `""`. |
| `job` | integer | Your site's send job (running, interrupted or finished), or 0. |
| `inflight` | integer | Your requests still in flight, 0 to 4. |
| `now_ms` | integer | Milliseconds on StoryForce's service clock: it only goes up, and it carries on across map changes. Timers and `task_ends_ms` use it. |
| `task_ends_ms` | integer | When your open task ends if nothing changes, on the `now_ms` clock; 0 with no task. |
| `task_held` | boolean | A send in progress is keeping your task open (up to its 24-hour limit). |

A plugin that is not the bound one sees `bound` `false`, `auth` `"inactive"` (or
`"unavailable"`) and none of the bound plugin's sign-in, task, job or requests. Its `seq` moves
only for its own `busy_with`, for availability and for the map's identity.

`auth` is one of:

| `auth` | |
|---|---|
| `"unavailable"` | StoryForce has no online service on this computer; nothing can be sent. |
| `"inactive"` | Your plugin has not activated yet, or another plugin's site is in use (`bound` is `false`). |
| `"restoring"` | Checking a sign-in kept from before. |
| `"signed_out"` | Not signed in: offer a way to sign in. |
| `"starting"` | The SIGN IN window is starting a sign-in with the site. |
| `"waiting"` | Waiting for the player to approve the sign-in in their browser. |
| `"signed_in"` | Signed in: requests can go. |
| `"signing_out"` | Signing out; already signed out on this computer. |

`auth_reason` is `""` or one of:

| `auth_reason` | |
|---|---|
| `"server"` | The site refused; `auth_text` carries its message. |
| `"offline"` | The site did not answer. |
| `"bad_response"` | The site's answer could not be read. |
| `"transport"` | StoryForce cannot make secure connections on this computer. |
| `"store"` | The sign-in cannot be kept on this computer, so it lasts until the game closes. |
| `"cancelled"` | The player cancelled the sign-in. |
| `"code_expired"` | The sign-in took too long: start again. |
| `"denied"` | The sign-in was cancelled on the website. |
| `"session_ended"` | The sign-in ended: it ran out, the site ended it, or a plugin called `invalidate`. |
| `"session_lost"` | The sign-in was lost while being renewed, or the site refused it straight after: sign in again. |
| `"signed_out_offline"` | Signed out here, but the site could not be told. |
| `"browser"` | The browser could not be opened: the SIGN IN window shows the address to open. |
| `"no_binding"` | No plugin's site was ready when asked: activate again. |
| `"busy_elsewhere"` | Another plugin's site has a task or send in progress: see `busy_with`. |

**Errors** (stop the plugin): none of its own.

Read it again when a `status` event arrives, and redraw what changed.

### `sf.service_op(op)`

**Side:** client · **Capability:** `net.service` · **Counts as a host call:** yes; `signin` at
most every 3 seconds, `signin_cancel` and `signout` at most once a second, `invalidate` at most
every 10 seconds

Activates your plugin's site, starts or cancels a sign-in, signs out, or drops a sign-in your site
has refused.

| Argument | Type | Rules |
|---|---|---|
| `op` | string | `"activate"`, `"signin"`, `"signin_cancel"`, `"signout"` or `"invalidate"`. |

**Returns:** `true` when StoryForce accepted the op, `false` otherwise. There is no reason word:
`sf.service()` and the `status` event show what happened.

| `op` | When | What it does | `false` when |
|---|---|---|---|
| `"activate"` | During `open` or any `action` | Makes your plugin the bound one and restores a sign-in kept from before (`auth` goes to `"restoring"`, then `"signed_in"` or `"signed_out"`). Sends nothing about the map or the player. Calling it again does no harm. | Another plugin's site has a task or send in progress (the player sees the *busy sending* notice and `busy_with` names the site), there is no online service, or StoryForce is still switching over from another plugin's site. Try again on the next `open` or click. |
| `"signin"` | On a click | Opens the SIGN IN AT window. If a sign-in is already under way, shows it again. `true` means the window opened; if StoryForce then cannot start a sign-in (for example `auth` is still `"restoring"`, or one was started under 3 seconds ago), the window closes and the player sees *Sign-in could not start*. | Not a click; your plugin is not bound; `auth` is `"signed_in"`, `"inactive"` or `"unavailable"`; or the chat line, the console or a menu has the keyboard. Offer it when `auth` is `"signed_out"`. |
| `"signin_cancel"` | On a click | Stops a sign-in still under way (`auth` `"starting"` or `"waiting"`): `auth_reason` becomes `"cancelled"`. The player can also cancel in the window. | Nothing to cancel, not a click, or under a second since the last one. |
| `"signout"` | On a click | Signs the player out: StoryForce forgets the sign-in on this computer and tells the site. Requests in flight end with `net` `"cancelled"`, the memo and the answer cache are cleared, a send in progress is interrupted (`"signed_out"`) and the open task ends. A sign-in still under way is cancelled instead. | `auth` is not `"signed_in"`, `"restoring"`, `"starting"` or `"waiting"`, not a click, or under a second since the last one. |
| `"invalidate"` | Any event | Drops the sign-in on this computer without telling the site: `auth` becomes `"signed_out"` with `auth_reason` `"session_ended"`, and everything `signout` clears is cleared. Use it when your site's answer means this sign-in is no good for your plugin, such as an account your site will not serve. | Your plugin is not the bound, activated one, or under 10 seconds since the last `invalidate`. |

**Errors** (stop the plugin): *Unknown service op* (not one of the five);
*Service activate needs open or a menu action*; *Service call needs a menu action*
(`signin`, `signin_cancel` or `signout` outside an `action` event); *Service calls need an event*.

```lua
open = function()
    sf.service_op("activate")
    draw_window()
end,
action = function(id)
    if id == "sign_in" then sf.service_op("signin")
    elseif id == "sign_out" then sf.service_op("signout") end
end,
```

## Requests and answers

`net.service`, client. No official plugin uses it yet.

### `sf.request(request)`

**Side:** client · **Capability:** `net.service` · **Counts as a host call:** yes; at most 4
requests in flight, and 5 at once, then 1 a second (see `"rate_limited"`)

Sends one HTTPS request to your site. It returns at once with a ticket; the answer arrives later
as `service("response", ticket)`. StoryForce never repeats a request by itself, apart from the one
case under 401 below.

`request` is a table of these fields. Any other key stops the plugin.

| Field | Type | Rules |
|---|---|---|
| `method` | string | `"GET"` (the default), `"POST"`, `"PUT"`, `"PATCH"` or `"DELETE"`, in capitals. |
| `path` | string | Required. The path on your site, starting with `/`, up to 256 characters (see below). |
| `query` | table | Optional. Up to 16 keys (see below). |
| `json` | table | Optional. The body, as a table or `sf.empty_object`, written as JSON (see [JSON](#json)): at most 16 KiB. Sent as `Content-Type: application/json`. |
| `headers` | table | Optional. Up to 2 headers of your own (see below). |
| `etag` | string | Optional. Sent as `If-None-Match`: up to 128 printable ASCII characters. |
| `max` | integer | Optional. The largest answer you accept, 1 to 262144 bytes (256 KiB); 65536 when left out. |
| `tag` | string | Optional. 0 to 32 of `a-z`, `0-9` and `_`. Comes back in the answer, also after a map change. |
| `cache` | boolean | Optional. `true` asks StoryForce to keep and reuse the answer (see *The answer cache*). Only with `GET`, and not with `etag`. |

**`path`.** Letters, digits, `_ . ~ ! $ & ' ( ) * + , = : @ / -`, and `%` followed by two hex
digits for any other byte. Not allowed: `;`, `?` and `#` (the query goes in `query`), `//`, a
`.` or `..` segment, and a `%` code for a letter, a digit, `-`, `.`, `_`, `~`, `/`, `\` or `;`.
The path must also lie in the part of the site the package allows for requests; a path outside
it is refused with `"invalid"`.

**`query`.** Keys are strings of 1 to 64 bytes. Values are strings of 0 to 1024 bytes, or whole
numbers (a float with a whole value within ±2^53 counts as one), written in decimal. StoryForce
sorts the keys and percent-encodes every byte outside `A-Z a-z 0-9 _ . ~ -`, which then takes
three bytes; the encoded query is at most 1024 bytes.

**`headers`.** A table of names to values. A name is `X-` followed by 1 to 32 letters, digits or
`-`; no two names may be the same ignoring case. A value is 0 to 1024 printable ASCII characters.
Names starting `X-Forwarded-`, and `X-Real-IP`, `X-HTTP-Method-Override`, `X-Method-Override`,
`X-HTTP-Method`, `X-Original-URL` and `X-Rewrite-URL`, are not allowed. StoryForce sets every
other header itself.

**Returns:** the ticket, a whole number above 0, or `nil, reason`.

**Refusals** (returned; the plugin keeps running):

- `"not_allowed"`: not allowed at this moment. A `GET` needs your window up or an open task; any
  other method needs a click or an open task (see [Who may act](#who-may-act-and-when)).
- `"signed_out"`: the player is not signed in (`auth` is not `"signed_in"`).
- `"not_bound"`: your plugin has not activated, or another plugin's site took over.
- `"unavailable"`: there is no online service on this computer.
- `"busy"`: 4 of your requests are already in flight, or too many answers wait unread.
- `"rate_limited"`: more than 5 requests at once, or more than 1 a second after that. While only
  an open task allows requests (your window is closed), at most one every 10 seconds.
- `"invalid"`: StoryForce will not send the request as given: the path lies outside the part of
  the site the package allows, or a `GET` or `DELETE` carries a `json` body.

**Errors** (stop the plugin): *Request must be a table*; *Unknown request field*;
*Request method must be GET, POST, PUT, PATCH or DELETE*; *Request needs a path*;
*Request path is invalid*; for `query`: *Request query must be a table*,
*Request query has too many keys*, *Request query keys must be strings*,
*Request query key is invalid*, *Request query value is invalid*,
*Request query number must be an integer*, *Request query values must be strings or integers*,
*Request query is too long*; for `headers`: *Request headers must be a table*,
*Request has too many headers*, *Request headers must map names to strings*,
*Request header name is invalid*, *Request header value is invalid*,
*Request has the same header twice*; *Request max is out of range*;
*Request tag must be [a-z0-9_]{0,32}*; *Request etag is invalid*;
*Request cache must be a boolean*; *Request cache needs GET*;
*Request cache cannot carry an etag*; *Request json must be a table* (not a table or
`sf.empty_object`); *Invalid request json (&lt;why&gt;)* (see [JSON](#json));
*Plugin time budget exceeded* (the event's time ran out before the body was written);
*Service calls need an event*.

**The answer cache.** With `cache = true` on a `GET`, StoryForce keeps the last 200 answer that
came with an ETag, for up to 4 different path and query pairs of your site. The next time, it asks
the site with `If-None-Match` itself, and when the site answers 304 you get status 200,
`cached = true` and the kept body. A 304 with nothing kept stays a 304. A request with `headers`
is never kept or answered from the cache. The cache lasts across map changes, until sign-out,
`invalidate`, the end of the sign-in, another plugin's site taking over, or the game closing.

**401 and 403.** When your site answers 401, StoryForce renews the sign-in and sends the request
once more by itself; that first 401 never reaches you and is not counted against your rate. A 401
straight after that reaches you and signs the player out (`auth_reason` `"session_lost"`). A 403
leaves the sign-in alone, so it is the answer for "signed in, but not allowed".

[`sf.uuid()`](core.md#sfuuid), also under `net.service`, gives a fresh random id, for example to
let your site recognise a request it has already seen.

```lua
local ticket, why = sf.request{
    path = "/api/v1/notes", query = { page = 1 }, tag = "notes", cache = true,
}
if not ticket then show_status("Could not ask: " .. why) end
```

### `sf.response(ticket)`

**Side:** client · **Capability:** `net.service` · **Counts as a host call:** yes

Reads the answer to a finished request. It works only during the `service("response", ticket)`
event for that same ticket, and returns `nil` anywhere else. StoryForce hands each answer over
once: read it during its event or lose it.

| Argument | Type | Rules |
|---|---|---|
| `ticket` | integer | 1 to 2147483647: the number in the event's `detail` (use `tonumber`). |

**Returns:** a table, or `nil` (not this ticket's event, or no valid answer). Calling it again in
the same event returns the same table.

| Field | Type | |
|---|---|---|
| `status` | integer | The HTTP status, or 0 when no answer came (see `net`). |
| `ok` | boolean | `status` is 200 to 299. |
| `net` | string | `""`, or why the answer is missing (below). Check it before `ok`. |
| `retry_after` | integer | For a 429 or 503: the seconds to wait, from the site's `Retry-After` (1 to 3600), or 60 when it gave none it could read. Otherwise 0. |
| `etag` | string | The answer's ETag, up to 128 printable ASCII characters, or `""`. |
| `tag` | string | Your request's `tag`. |
| `cached` | boolean | The body came from the answer cache (`status` is then 200). |
| `json` | any | The body, decoded (see [JSON](#json)). Absent when the body is empty or could not be decoded. |
| `json_error` | string | Absent unless a body could not be decoded: `"json"` (not valid JSON, or a key given twice), `"limit"` (too deep, too many values, or a string or number too long), `"value"` (a number too large), `"memory"` (your plugin ran out of memory). |

`net` is one of:

| `net` | |
|---|---|
| `""` | An answer came; `status` says what it was. |
| `"offline"` | The site could not be reached, or the request could not be sent. |
| `"timeout"` | No whole answer within 60 seconds, or the transfer stalled for 30 seconds. |
| `"too_large"` | The answer was bigger than `max`. `status` is kept; the body is not. |
| `"tls"` | No secure connection could be made. |
| `"cancelled"` | Sign-out, `invalidate` or the end of the sign-in. |
| `"transport"` | Any other failure. |

**Errors** (stop the plugin): *Invalid ticket*; *Plugin time budget exceeded* (decoding the
answer ran past the event's time limit); *Service calls need an event*.

StoryForce does not retry a 429 or a 503: wait `retry_after` seconds before asking again.
`sf.service_after` is made for that.

```lua
local r = sf.response(tonumber(detail))
if not r then return end
if r.net ~= "" then show_status("No answer: " .. r.net)
elseif r.ok and type(r.json) == "table" then show_notes(r.json)
elseif r.retry_after > 0 then sf.service_after(r.retry_after * 1000, "retry_notes") end
```

## Timers, the note and the memo

`net.service`, client. No official plugin uses it yet.

### `sf.service_after(ms, tag)`

**Side:** client · **Capability:** `net.service` · **Counts as a host call:** yes; up to 8
timers pending

Calls your `service("timer", tag)` event once, after `ms` milliseconds. It needs no `clock.timer`.

| Argument | Type | Rules |
|---|---|---|
| `ms` | integer | 250 to 3600000 (one hour), or 0 to cancel. |
| `tag` | string | 1 to 32 of `a-z`, `0-9` and `_`. |

**Returns:** `true` when the timer is set, `false` when 8 timers are already pending and `tag` is
new. A tag that is already pending is set again for the new time. With `ms` 0: `true` when a timer
with that tag was pending and is now cancelled, `false` when none was.

Timers belong to the running copy of your plugin: a map change, or the plugin stopping, drops them.

**Errors** (stop the plugin): *Timer ms must be 0 or 250..3600000*;
*Timer tag must be [a-z0-9_]{1,32}*; *Service calls need an event*.

### `sf.service_note([text])`

**Side:** client · **Capability:** `net.service` · **Counts as a host call:** yes; one write per
event, counted apart from [`sf.data`](core.md#saving-data)

A small text your plugin keeps for its site on this computer. It survives sign-out, game restarts
and updates of your plugin: only your plugin changes or clears it. Use it for things such as which
project the player picked last. Do not keep anything private in it.

| Argument | Type | Rules |
|---|---|---|
| `text` | string | Optional. 0 to 4096 bytes with no control characters other than newline; `""` clears the note. |

**Returns:** without `text`, the note: a string, `""` when there is none, or `nil` when it cannot
be read now (for example before `activate` has made your plugin the bound one). Reading works any
time, also while the script first runs. With `text`, `true` when the note was accepted, `false`
when it was not (for example your plugin is not the bound one). Writing needs an event.

**Errors** (stop the plugin): *Service note must be a string*; *Invalid service note* (too long,
or a control character); *Note write budget exceeded* (a second write in one event);
*Service calls need an event* (a write while the script first runs).

### `sf.service_memo([text])`

**Side:** client · **Capability:** `net.service` · **Counts as a host call:** yes

A small text StoryForce holds for your plugin's site in memory only. It lasts across map changes,
and is cleared at sign-out, at `invalidate`, when the sign-in ends, when another plugin's site
takes over and when the game closes. It is never saved. Use it for working state that must not
outlive the sign-in.

| Argument | Type | Rules |
|---|---|---|
| `text` | string | Optional. 0 to 2048 bytes with no control characters other than newline; `""` clears the memo. |

**Returns:** without `text`, the memo, or `""` when there is none (also before `activate`); `nil`
only when StoryForce gave no valid answer. Reading works any time. With `text`, `true` when it is
held, `false` when not (your plugin is not the bound one). Writing needs an event, and has no limit
of its own beyond the 32 calls.

**Errors** (stop the plugin): *Service memo must be a string*; *Invalid service memo*;
*Service calls need an event* (a write while the script first runs).

## Sending with the player's approval

`net.service` (and `net.sendfile` for a file), client. No official plugin uses it yet.

### `sf.service_confirm(confirm)`

**Side:** client · **Capability:** `net.service`; `file` needs `net.sendfile`, and the kind
`"map_pk3"` needs `map.file` as well · **Counts as a host call:** yes

Opens the SEND TO window, where the player sees what you describe and decides. When they press
Send, StoryForce opens a **task** for your plugin and sends `request` at once. On a click only.

`confirm` is a table of these fields. Any other key stops the plugin.

| Field | Type | Rules |
|---|---|---|
| `rows` | table | Required. 1 to 32 rows, each `{ label, value }`. A label is 1 to 32 plain characters, a value 0 to 512 (an empty value shows the label alone). Plain characters are printable ASCII without `\|` or `^`. |
| `request` | table | Required. As `sf.request`'s table without `etag` and `cache`: `method`, `path`, `query`, `json`, `headers`, `max` and `tag`, with the same rules. Sent when the player presses Send. |
| `file` | table | Optional. `{ kind = "map_pk3" }`: the .pk3 the current map came from, 1 KiB to 500 MiB. It is the only kind in 0.9. |

Describe in `rows` exactly what `request` and the file will send. A row whose label or value
begins with `To:`, `File:`, `Site:` or `From:`, in any letter case, is refused with `"invalid"`:
those belong to the window's own lines.

**Returns:** `true` when the window opened, or `false, reason`.

**Refusals** (returned; the plugin keeps running):

- `"not_allowed"`: not a click.
- `"busy"`: a StoryForce window is already open, the chat line, the console or a menu has the
  keyboard, or your plugin already has an open task (end it with `sf.service_task("end")` first).
- `"invalid"`: a row starts like the window's own lines, the file kind is not one StoryForce
  knows, or the description is too long to show.
- `"unavailable"`, `"not_bound"`, `"signed_out"`: as for `sf.request`.
- `"hashing"`: StoryForce is still working out the map file's fingerprint. Try again shortly: the
  `identity` event says when it is `"ready"`.
- `"no_file"`: the current map did not come from a .pk3 StoryForce can send (for example a stock
  game file, or one outside the size limits).

The outcome arrives as `service("confirm", detail)`:

| `detail` | |
|---|---|
| `"sent <ticket> <task>"` | The player pressed Send. The task is open and `request` is on its way; its answer arrives as `service("response", ticket)`, after this event. |
| `"cancelled"` | The player cancelled, or the window closed some other way. Nothing was sent. |
| `"refused <reason>"` | The player pressed Send, but StoryForce could not send: `"file_changed"` (the map file changed after the window opened), `"no_file"`, `"signed_out"`, `"rate_limited"`, `"busy"`, `"unavailable"`, `"not_bound"` or `"invalid"`. Nothing was sent, and the player sees *Nothing was sent (&lt;reason&gt;)*. |

If the map changes while the window is open, it closes, nothing is sent and no `confirm` event
follows.

**Tasks.** A task is what the player approved. While it is open, your plugin may send requests of
any method without a click, even with its window closed (then at most one every 10 seconds), and,
with `net.sendfile`, start one send of the file the window showed. A task ends:

- 10 minutes after it opened, or after its send finished, whichever is later;
- while a send is running it stays open, but never more than 24 hours after it opened (a send still
  running then is cancelled, reason `"task_ended"`);
- at once on `sf.service_task("end")`, sign-out, `invalidate` or the end of the sign-in.

A task lasts across a map change but not a game restart, and your plugin has at most one.
`sf.service().task_ends_ms` says when it will end.

**Errors** (stop the plugin): *Service call needs a menu action* (outside an `action` event);
*Confirm takes a table*; *Unknown confirm field*; *Confirm needs rows*;
*Confirm needs 1 to 32 rows*; *Confirm rows must be {label, value}*;
*Confirm row label must be 1..32 plain characters*;
*Confirm row value must be 0..512 plain characters*; *Confirm file must be {kind=}*;
*Unknown confirm file field*; *Confirm file kind is invalid* (not 1 to 15 of `a-z`, `0-9` and
`_`); *Capability not declared* (a `file` without `net.sendfile`, or `"map_pk3"` without
`map.file`); *Confirm needs a request*; `request` errors as for `sf.request`, starting
*Confirm request* (such as *Confirm request path is invalid*), except *Unknown request field*,
*Request max is out of range* and *Request tag must be [a-z0-9_]{0,32}*, which read the same;
*Invalid confirm request json (&lt;why&gt;)*; *Plugin time budget exceeded*.

```lua
local title = sf.clean(note.title, 200)            -- rows take plain characters only
local ok, why = sf.service_confirm{
    rows = { { "Title", title }, { "Shared with", "everyone in your group" } },
    request = { method = "POST", path = "/api/v1/notes", json = { title = title }, tag = "post_note" },
}
if not ok then show_status("Not opened: " .. why) end
```

### `sf.service_task([op])`

**Side:** client · **Capability:** `net.service` · **Counts as a host call:** yes

Reads your open task's id, or ends the task. Any event.

| Argument | Type | Rules |
|---|---|---|
| `op` | string | Optional. Only `"end"`. |

**Returns:** without `op`, the task id (a lower-case UUID), `""` when there is none, or `nil` when
StoryForce gave no valid answer. With `"end"`, `true` when a task was open and has ended, `false`
otherwise. Ending a task cancels its send if that is still running (state `"cancelled"`, reason
`"task_ended"`).

**Errors** (stop the plugin): *Service task op must be end*; *Service calls need an event*.

## Sending a file

`net.sendfile` (with `net.service`, and `map.file` for the map's file), client. No official plugin
uses it yet.

The steps:

1. Read the map file's identity with [`sf.map_identity()`](core.md#sfmap_identityop) (`map.file`).
   For a plugin that also holds `net.service`, it carries the file's `sha256` and `size` once
   `state` is `"ready"` and `kind` is `"pak"`. StoryForce works the fingerprint out only while
   your window is up.
2. On a click, call `sf.service_confirm` with `file = { kind = "map_pk3" }` and a `request` that
   tells your site what is coming.
3. On `"sent <ticket> <task>"`, and your site's answer to that request, call
   `sf.sendfile_start(task, ...)`.
4. Follow the job with the `send` event and `sf.sendfile(job)`.

**How a job sends.** StoryForce first checks that the file is still the one the player approved,
by its fingerprint. Then it sends the file in parts, one at a time, in order. Part *n* goes as your
`method` to your `path`, with your query where `{n}` becomes the part number (from 1), your
headers, and the part's bytes as the body (`Content-Type: application/octet-stream`). A 2xx answer
accepts the part. A network failure (including a part that stalls or gets no answer in time), a
5xx or a 429 waits and tries again (respecting `Retry-After`), up to 6 tries a part. A 401 is
handled as for requests. Any other 4xx fails the job. Before each part, StoryForce checks the file
has not changed. The job sends the file the player approved, even if another map is loaded later.

One job at a time for your site: a new start replaces a finished job, but a running or
interrupted one must be resumed or cancelled first. An unfinished job survives a game restart:
once your plugin has activated, it is there as `"interrupted"` with reason `"restart"`, and
`sf.service().job` gives its number. An interrupted job belongs to no task, so ending a task does
not cancel it.

| `state` | |
|---|---|
| `"checking"` | Checking the file before the first part (also after a resume). |
| `"sending"` | A part is on its way. |
| `"waiting"` | Waiting to try a part again. |
| `"interrupted"` | Stopped by a sign-out or `invalidate` (`"signed_out"`) or a game restart (`"restart"`). Resume it with `sf.sendfile_resume`, or cancel it. |
| `"done"` | Every part was accepted. |
| `"failed"` | Stopped for good; `reason` says why. |
| `"cancelled"` | Cancelled by `sf.sendfile_cancel` (`"cancelled"`) or because its task ended (`"task_ended"`). |

| `reason` | |
|---|---|
| `""` | Nothing to report. |
| `"file_changed"` | The file changed on disk (its size, its date or its contents). |
| `"no_file"` | The file is gone. |
| `"retries"` | A part still got a 5xx or 429 after 6 tries. |
| `"offline"` | A part still could not reach the site after 6 tries. |
| `"rejected"` | The site answered a part with a 4xx other than 401, or StoryForce could not send the part at all. |
| `"bad_response"` | A part's answer was over 512 bytes, or its status was not 2xx, 4xx or 5xx. |
| `"signed_out"` | Interrupted by a sign-out, `invalidate` or the end of the sign-in. |
| `"restart"` | Interrupted by a game restart. |
| `"cancelled"` | Cancelled by `sf.sendfile_cancel`. |
| `"task_ended"` | Cancelled because its task ended. |

### `sf.sendfile_start(task, send)`

**Side:** client · **Capability:** `net.sendfile`; the kind `"map_pk3"` needs `map.file` as well
· **Counts as a host call:** yes

Starts sending the file the player approved in your open task. Any event while the task is open.

| Argument | Type | Rules |
|---|---|---|
| `task` | string | Your open task's id: a lower-case UUID, as in the `confirm` event. |
| `send` | table | The fields below. Any other key, here or in `expect` or `part`, stops the plugin. |

| Field of `send` | Type | Rules |
|---|---|---|
| `kind` | string | Required. `"map_pk3"`. 1 to 15 of `a-z`, `0-9` and `_`. |
| `expect` | table | Required. `{ sha256 = ..., size = ... }`: the file the window showed. `sha256` is 64 lower-case hex digits, `size` 1024 to 17179869184 bytes. |
| `part` | table | Required. `method` (required, `"PUT"` or `"POST"`), `path` (required, as for `sf.request`), `query` (required, as for `sf.request`, with the text `{n}` exactly once among its values, never in a key: `{ part = "{n}" }`), `headers` (optional, as for `sf.request`). |
| `part_size` | integer | Required. Bytes per part, 1 to 33554432 (32 MiB), giving at most 512 parts. |

**Returns:** the job number, a whole number above 0, or `nil, reason`.

**Refusals** (returned; the plugin keeps running):

- `"not_allowed"`: there is no open task, `task` is not it, or your plugin is not the bound one.
- `"signed_out"`, `"unavailable"`: as for `sf.request`.
- `"not_this_file"`: `kind`, `sha256` or `size` is not the file the player approved, or the task
  has no file.
- `"busy"`: a job is running or interrupted.
- `"invalid"`: StoryForce will not send these parts, for example a path outside the part of the
  site the package allows.
- `"no_file"`, `"file_changed"`: the approved file is gone, or has changed since.

**Errors** (stop the plugin): *Invalid task id*; *Send file takes a table*;
*Unknown send file field*; *Send file needs a kind*; *Send file kind is invalid*;
*Capability not declared* (`"map_pk3"` without `map.file`);
*Send file needs expect={sha256=, size=}*; *Unknown send file expect field*;
*Send file expect.sha256 must be 64 lower-case hex digits*;
*Send file expect.size is out of range*; *Send file needs a part template*;
*Unknown send file part field*; *Send file part method must be PUT or POST*;
*Send file part needs a path*; *Send file part path is invalid*;
*Send file part query needs {n} exactly once*; *Send file part query key may not hold {n}*;
the other `query` and `headers` errors of `sf.request`, starting *Send file part*;
*Send file part_size is out of range*; *Send file would need more than 512 parts*;
*Service calls need an event*.

```lua
local job, why = sf.sendfile_start(task, {
    kind = "map_pk3",
    expect = { sha256 = id.sha256, size = id.size },
    part = { method = "PUT", path = "/api/v1/files/" .. file_id, query = { part = "{n}" } },
    part_size = 8 * 1024 * 1024,
})
```

### `sf.sendfile(job)`

**Side:** client · **Capability:** `net.sendfile` · **Counts as a host call:** yes

Reads a send job's progress and the site's answers to its parts. Any event.

| Argument | Type | Rules |
|---|---|---|
| `job` | integer | 1 to 2147483647. |

**Returns:** a table, or `nil` when `job` is not your site's current job.

| Field | Type | |
|---|---|---|
| `state` | string | See the table above. |
| `part` | integer | The part being sent, or the one that failed; 1 to `parts`. |
| `parts` | integer | How many parts, 1 to 512. |
| `sent` | integer | Bytes accepted so far, plus those of the part on its way. |
| `total` | integer | The file's size in bytes. |
| `reason` | string | See the table above. |
| `results` | table | For each part with an answer so far, keyed by part number: `{ status = integer, json = any, json_error = string }`. Parts not answered yet are missing. A part being tried again shows its latest answer. |

A part's answer is read as JSON like `sf.response`'s body, with `json` and `json_error` the same.
An empty or non-JSON 2xx answer still accepts the part.

**Errors** (stop the plugin): *Invalid send job*; *Plugin time budget exceeded*;
*Service calls need an event*.

### `sf.sendfile_cancel(job)`

**Side:** client · **Capability:** `net.sendfile` · **Counts as a host call:** yes

Cancels your send job. Any event.

| Argument | Type | Rules |
|---|---|---|
| `job` | integer | 1 to 2147483647. |

**Returns:** `true` when it stopped a running or interrupted job (state `"cancelled"`, reason
`"cancelled"`), `false` otherwise.

**Errors** (stop the plugin): *Invalid send job*; *Service calls need an event*.

### `sf.sendfile_resume(job, resume)`

**Side:** client · **Capability:** `net.sendfile` · **Counts as a host call:** yes

Carries on with an interrupted job. It needs an open task whose approved file is the job's file:
after a game restart or a sign-out, the player signs in if needed and approves the same file again
through `sf.service_confirm`, then you resume. The job joins that task.

StoryForce does not keep an interrupted job's headers and query, so you give them again.

| Argument | Type | Rules |
|---|---|---|
| `job` | integer | 1 to 2147483647. |
| `resume` | table | `query` (required: the part query again, with `{n}` exactly once), `headers` (optional: again), `from` (optional: 1 to 512, the part to start from). Any other key stops the plugin. |

Without `from`, the job carries on from the first part not yet accepted; `from = 1` sends
everything again. It then checks the file (`"checking"`) before sending.

**Returns:** `true`, or `false, reason`.

**Refusals** (returned; the plugin keeps running):

- `"not_allowed"`: the job is not interrupted, there is no open task, or your plugin is not the
  bound one.
- `"signed_out"`: the player is not signed in.
- `"invalid"`: `job` is not your site's current job, `from` is past its last part, or the query
  or headers will not do.
- `"not_this_file"`: the open task's approved file is not the job's file.
- `"no_file"`, `"file_changed"`: the job's file is gone, or has changed.

**Errors** (stop the plugin): *Invalid send job*; *Send file resume takes a table*;
*Unknown send file resume field*; *Send file resume query needs {n} exactly once*; the other
`query` and `headers` errors of `sf.request`, starting *Send file resume*;
*Send file resume from is out of range*; *Service calls need an event*.

## JSON

Request bodies are written from Lua tables, and answers are read back into them, by these rules.

Two values exist in every plugin for JSON that Lua cannot say on its own:

- **`sf.null`** stands for JSON `null`, in a body and in an answer. Compare with `==`. An array
  with a `null` in it keeps its length.
- **`sf.empty_object`** stands for `{}`. An empty Lua table is written as `[]`.

**Writing a body** (`json` in `sf.request` and `sf.service_confirm`):

- The body itself must be a table or `sf.empty_object`.
- A table whose keys are exactly 1 to *n* is an array. A table whose keys are all strings is an
  object, written with its keys in byte order, so the same table always gives the same bytes.
- `true` and `false` are written as they are. Integers within ±(2^53 - 1) are written exactly. A
  float with a whole value under 2^53 is written as an integer (`3.0` as `3`); other floats in
  their shortest exact form.
- Strings and keys must be valid UTF-8 without a zero byte.
- At most 8 levels deep, 2048 values (keys not counted) and 16 KiB.

A body that breaks a rule stops the plugin with *Invalid request json (&lt;why&gt;)* (in
`sf.service_confirm`, *Invalid confirm request json (&lt;why&gt;)*):

| `why` | |
|---|---|
| `type` | A function or other value JSON cannot hold. |
| `integer_range` | An integer beyond ±(2^53 - 1). |
| `number` | NaN or an infinity. |
| `utf8` | A string or key that is not valid UTF-8, or holds a zero byte. |
| `mixed_keys` | A table with both string and number keys. |
| `sparse_array` | Number keys that are not exactly 1 to *n*. |
| `key_type` | A key that is not a string or a whole number. |
| `cycle` | A table inside itself. |
| `depth` | More than 8 levels. |
| `values` | More than 2048 values. |
| `too_large` | More than 16 KiB. |
| `memory` | Out of memory. |

**Reading an answer** (`json` in `sf.response` and in `sf.sendfile` results):

- An object becomes a table with string keys, an array a table with keys 1 to *n*, `null`
  becomes `sf.null`, `true` and `false` booleans.
- A plain integer within ±(2^53 - 1) becomes a Lua integer; any other number a float. `{}`
  becomes an empty table (which would be written back as `[]`).
- In strings and keys, a newline or tab becomes one space; any other control character becomes
  `?`, as does each byte of invalid UTF-8. Valid UTF-8 is kept.
- An answer of any JSON value is read: `json` may be a table, a string, a number, a boolean or
  `sf.null`.
- Refused, with `json_error` set and no `json`: anything that is not valid JSON, a key given twice
  in one object (`"json"`); more than 16 levels, more than 16384 values, a string or key over
  16 KiB, or a number over 32 characters (`"limit"`); a number too large for a float (`"value"`);
  running out of memory while building the tables (`"memory"`). The plugin keeps running.

Decoded answers count against your plugin's 4 MiB of memory.

## Limits at a glance

| What | Limit |
|---|---|
| Requests in flight | 4 |
| Request rate | 5 at once, then 1 a second; 1 every 10 seconds while only an open task allows them |
| Path | 256 characters |
| Query | 16 keys; key 1 to 64 bytes; value 0 to 1024 bytes; 1024 bytes once encoded |
| Headers | 2; name `X-` plus 1 to 32 characters; value up to 1024 characters |
| `etag` | 128 characters |
| Request body | 16 KiB of JSON, 8 levels, 2048 values |
| Answer | `max`: 64 KiB unless you ask for up to 256 KiB; JSON 16 levels, 16384 values, strings 16 KiB |
| Time for an answer | 60 seconds, or 30 seconds of a stalled transfer |
| `retry_after` | 1 to 3600 seconds; 60 when the site gave none |
| Answer cache | 4 path and query pairs |
| Timers | 8 pending; 250 ms to 1 hour |
| Note | 4096 bytes, one write per event |
| Memo | 2048 bytes |
| SEND TO rows | 1 to 32; label 1 to 32 characters, value 0 to 512 |
| Task | Ends 10 minutes after it opened or its send finished; at most 24 hours while a send runs |
| File (`map_pk3`) | 1 KiB to 500 MiB |
| Parts | 1 byte to 32 MiB each, at most 512; 6 tries each; an answer of at most 512 bytes |
| Sign-in ops | `signin` every 3 seconds; `signin_cancel`, `signout` once a second; `invalidate` every 10 seconds |

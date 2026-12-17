# The HTTP endpoints, version 1

Normative. Code disagreeing with this file is wrong.

Everything the daemon serves that is not the shell. All of it sits on the same
listener as `GET /v1/shell`, behind the same `tailscale serve` mapping, and
behind the same login allowlist and unlock secret.

| Endpoint | What it is for |
|---|---|
| `POST /v1/token` | Turn the unlock secret into a short-lived bearer token |
| `PUT /v1/files/{name}` | The inbox: a file from the phone onto the host |
| `GET /v1/sessions` | What is running here |
| `DELETE /v1/sessions/{id}` | Kill one session |
| `GET /v1/outbox` | Files the host has offered to the phone |
| `GET /v1/outbox/{id}` | Fetch one |
| `DELETE /v1/outbox/{id}` | Withdraw one |
| `GET /v1/status` | How the machine is doing: uptime, load, free disk, sleep setting |
| `GET /v1/edits` | Files `landlined edit` is waiting on |
| `GET`, `PUT`, `DELETE /v1/edits/{id}` | Read one, save it, or cancel it |

They are deliberately **not** part of the WebSocket protocol. Version 1 of that
protocol is frozen and caps a frame at 1 MiB, and multiplexing a photo onto the
socket carrying the terminal would stall typing behind it for as long as the
upload took.

## What this is not

A file manager, an SFTP browser, and a sync tool are permanent non-goals
(`docs/SCOPE.md`). Nothing here lists a directory, and no request anywhere names
a path. The inbox takes bytes and answers with the path it chose. The outbox
serves files by an id that a **local** process created by running
`landlined send`, which is the only way a path ever enters it. Edits work the
same way: `landlined edit <file>`, run on the host, reads the file and writes it
back itself, and the daemon only carries the text by an id that command
created. That is the entire surface, and it is meant to stay that way.

## Endpoints

Every endpoint requires the tailnet login on `Tailscale-User-Login`, verified
against `allowed_logins` exactly as the WebSocket upgrade verifies it. Every
endpoint but `POST /v1/token` additionally requires a bearer token minted by it.

`/v1/files` answers `404` with `{"error":"uploads_disabled"}` when
`uploads_enabled` is off or the inbox directory could not be prepared at
startup. The token endpoint stays available either way, because a token is
spent on sessions and the outbox too.

### `POST /v1/token`

Body: the unlock secret, verbatim, UTF-8, at most 1024 bytes. Empty on a host
with no unlock configured.

```json
{
  "token": "…64 hex chars…",
  "expires_in": 600,
  "max_bytes": 26214400,
  "features": ["sessions", "outbox", "attention", "status", "edit", "files"]
}
```

`features` names what this daemon serves, so a client can hide what is not there
rather than discovering it by 404. It is additive: a client ignores a name it
does not know, and an older daemon omits the field entirely.

| Status | Meaning |
|---|---|
| 200 | Token minted, valid for `expires_in` seconds |
| 401 | Wrong secret. Body carries `attempts_left` |
| 400 | The body is longer than 1024 bytes |
| 403 | This login is not in `allowed_logins` |
| 429 | The unlock failure budget is spent, for 15 minutes |

The secret is checked by the same `UnlockGate` the shell handshake uses, so
wrong guesses here serve the same backoff and spend the same budget, and
exhausting it locks the shell out too. That is intended: there is one secret,
and it has one budget.

Tokens live in the daemon's memory and nowhere else. A restart invalidates every
one of them, and there is nothing on disk to leak.

### `PUT /v1/files/{name}`

Headers: `Authorization: Bearer <token>`, plus the login. Body: the file.

```json
{ "path": "/Users/you/.landline/inbox/img_4821-3f9c2a41.png", "bytes": 184320 }
```

| Status | Meaning |
|---|---|
| 201 | Written. `path` is absolute on the host |
| 401 | Missing, expired, or unknown token, or one minted for another login |
| 403 | This login is not in `allowed_logins` |
| 404 | Uploads are not served here |
| 413 | Larger than `upload_max_bytes` |
| 500 | The inbox could not be written to |

`{name}` is a **suggestion**, not a destination. What is created is derived from
it: only the last path component is considered, the character set is reduced to
`[a-z0-9._-]`, leading dots are stripped, the stem is capped at 48 characters,
and a random suffix is appended before the extension. So `../../etc/passwd`
becomes `passwd-1a2b3c4d` inside the inbox, a name can never be created hidden,
and no upload can overwrite a file that is already there.

The body is streamed and counted as it arrives, so a lying or absent
`Content-Length` cannot get more than `upload_max_bytes` onto the disk. It is
written under a temporary `.name.part` and renamed on success, so a dropped
connection leaves something the reaper collects rather than a truncated file
that looks finished to whatever is about to read it.

### `GET /v1/sessions`

```json
[ { "id": "…uuid…", "shell": "/bin/zsh", "created_at": 1757000000,
    "attached": false, "idle_secs": 1428, "output_idle_secs": 312,
    "attention": { "secs_ago": 305, "text": "Approve command?" } } ]
```

Newest first. The daemon has always known this; until now only a local process
could ask, over the admin socket, which is exactly the machine you are not
sitting at when it matters.

`idle_secs` measures client attention (last attach or detach) and is what the
reaper uses. `output_idle_secs` measures the program: seconds since the PTY last
wrote anything, so a phone can tell a session that is still working from one
that has gone quiet.

`attention` is `null` unless the program asked for its user since the last
attach or keystroke: a bare BEL outside any escape sequence, or a desktop
notification escape (OSC 9, OSC 777 `notify`, OSC 99). `text` is the
notification's text, cleaned to one line of at most 140 characters, or `null`
for a plain bell. BELs that terminate an OSC (window titles) do not count, nor
does OSC `9;4` (progress). Attaching, or any STDIN from the attached client,
clears it.

Whether a program sends either signal is up to the program. Claude Code 2.1.326
at its defaults sent neither in a plain `xterm-256color` PTY, which matches its
documentation ("Other terminals: nothing"). Its documented switch is
`"preferredNotifChannel": "terminal_bell"` in `~/.claude/settings.json`.

Inside tmux only the bell arrives. tmux forwards a pane's BEL to its client
(the default `bell-action any`) but swallows OSC 9 and 777 unless the program
wraps them for `allow-passthrough`, so under tmux `text` is normally `null`.
The status line's clock also redraws about once a minute, so
`output_idle_secs` for a session running tmux rarely grows past that. Daemons from 0.5.0 serve both fields and list `attention` in `features`;
older ones omit them.

### `DELETE /v1/sessions/{id}`

`204` on success, `404` for an id that is not running, `400` for one that is not a uuid. Killing is the honest
verb: the child process is terminated and whatever was in it dies with it,
exactly as `landlined sessions kill` does.

### `GET /v1/outbox`, `GET /v1/outbox/{id}`, `DELETE /v1/outbox/{id}`

```json
[ { "id": "…16 hex chars…", "name": "report.pdf", "bytes": 18432,
    "offered_at": 1757000000 } ]
```

An offer is created only by `landlined send <path>` on the host, which reaches
the daemon over the owner-only admin socket. The registry holds the path rather
than a copy, so offering is instant and a file that changes on disk is served as
it now is; the cost is that an offer can go stale, which the fetch reports as a
plain `404` rather than pretending.

`GET /v1/outbox/{id}` answers with the bytes and a `Content-Disposition` naming
the file. `DELETE` withdraws the offer and **never touches the host's file**: the
phone saying "I have this now" is not the phone saying "delete your copy".

Offers older than `upload_ttl_hours` are dropped, and at most 64 are kept. An
outbox is a hand-off, not a folder.

### `GET /v1/status`

```json
{ "uptime_secs": 360000, "load1": 0.42, "cores": 10,
  "disk_free_bytes": 300000000000, "disk_total_bytes": 994662584320,
  "sleep_minutes": 0 }
```

Every field may be `null`: a machine that cannot tell one still answers the rest.
Disk is the volume holding the daemon's home folder. `sleep_minutes` is the idle
time before the machine sleeps on mains power, `0` for never; macOS only for now.
Nothing here is written or changed, and nothing is kept.

### `GET /v1/edits`, `GET`, `PUT`, `DELETE /v1/edits/{id}`

```json
[ { "id": "…16 hex chars…", "name": "nginx.conf", "bytes": 2210,
    "opened_at": 1757000000 } ]
```

An edit exists only while `landlined edit <file>` is running on the host. That
command reads the file (UTF-8 text, at most 1 MiB), hands the text to the daemon
over the owner-only admin socket, and blocks. The daemon keeps the text in memory
and never touches the file.

`GET /v1/edits/{id}` answers with the text, `text/plain; charset=utf-8`, exactly
as read. `PUT` carries the whole new text, UTF-8, at most 1 MiB, and answers
`204`; the waiting command then writes it: beside the file and renamed over it,
keeping its permissions and owner, following a symlink rather than replacing it.
If the file changed on the host in the meantime, the command leaves it alone,
writes the phone's version beside it as `<name>.landline`, and says so. `DELETE`
cancels and answers `204`. Unknown ids answer `404`, and a body that is not UTF-8
answers `400`.

The command exits 0 when saved and 1 when cancelled, so it works as `$EDITOR`.
Interrupting it ends the edit. At most 16 wait at once. Served only where the
admin socket exists, so not on Windows, and only then named `edit` in
`features`.

## Configuration

```toml
uploads_enabled  = true        # serve the two endpoints at all
upload_dir       = ""          # empty resolves to ~/.landline/inbox
upload_max_bytes = 26214400    # 25 MiB
upload_ttl_hours = 72          # 0 keeps files forever
```

The directory is created 0700 and each file 0600. Files older than
`upload_ttl_hours` are deleted by an hourly sweep, which also drops stale outbox
offers. `landlined doctor` reports the resolved directory and whether it can be
written to.

Sessions and the outbox have no configuration. There is nothing to size and
nothing to place, and both are strictly less than the shell the same credentials
already grant.

`uploads_enabled` defaults to **on**, which is the only default in this daemon
that is not fail-closed, and the reason is that it grants nothing new. Reaching
either endpoint requires the tailnet login and the unlock secret, and anyone
holding both already has an interactive shell on the machine, which can write
any file anywhere. Turning it off is for hosts that want the endpoint gone, not
for hosts worried about who can reach it.

## What the app does with the path

It types it, wrapped in bracketed paste (`ESC [ 200 ~` … `ESC [ 201 ~`) when the
far end has asked for that mode, followed by one space. Nothing is executed and
nothing is guessed about what is running: the path arrives at whatever prompt is
there, whether that is a shell, an editor, or an agent, and the person decides.

Control bytes are stripped rather than escaped. The naming rules above mean a
path cannot contain one, so a path that did would be a bug or an attack, and
neither is worth typing into a live prompt.

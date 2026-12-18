# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this
project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.6.0] - 2026-12-18

### Added

- Daemon: `doctor` warns, without failing, when a Mac sleeps on its own while plugged in, and
  prints the `pmset` line that keeps it awake. Landline never changes power settings.
- iOS: a machine that does not answer says more: Tailscale off on this device, or, when your other
  machines answer, that it is most likely asleep (with its sleep setting once known) and when it
  last answered.
- iOS: long-press the app icon for your four most recently used machines, and an optional OPEN
  LAST COMPUTER AT LAUNCH setting. Both go through Face ID and the purchase check like a tap.
- `landlined edit <file>` and an editor on the phone: one text file, opened from the host, saved
  back by the command itself (so `sudo` works), with a conflict check, permissions and symlinks
  kept, and exit 1 on cancel for use as `$EDITOR`. Checks it can write before the phone is involved,
  never drops saved text (kept beside the file or in the temporary folder, owner-only), and refuses
  to write as root in a folder another user controls. New endpoints under `/v1/edits`, feature `edit`.
- iOS: tap on the command line to move the cursor there (arrow keys, cursor row only, never in a
  full-screen program unless the session is tmux, never while a program has the mouse).
- iOS: FIND key and ⌘F search what the screen has received; under tmux, IN TMUX types tmux's own
  plain-text search of its whole history (tmux 3.2 or later) for you to run with Return.
- Daemon: `doctor` and `install.sh` end with a QR code of this machine's address, and
  `landlined qr` shows it on its own. The code carries a name and grants nothing.
- iOS: scan that code from the app, or with the Camera app. A link from outside the app is asked
  about before anything is saved, and only `.ts.net` names are accepted.
- iOS: setup is now four steps, one at a time, that check what they can: whether Tailscale is on
  here, and whether the computer answers. The step survives leaving the app.
- iOS: a setup prompt to hand to a coding agent on the computer.
- iOS: NOT AT YOUR COMPUTER? REMIND ME in the setup guide books one local reminder.
- iOS: an optional notification when a machine needs you (daemon 0.5.0 attention), checked in the
  background when iOS allows. Offered on the host list the first time a machine is waiting, and
  in Settings. No push server: the phone asks your machines directly.
- iOS: the purchase screen opens once after the session that leaves one free session, and once
  after the last.
- iOS 1.6: a PST key that pastes the clipboard in one tap, on the default key bar and in the
  catalog. Pastes go out as one bracketed chunk with any end marker inside the clipboard removed.
- iOS 1.6: a RATE LANDLINE row in Settings that opens the App Store review sheet, and the
  rating prompt is also offered once per version right after the unlock is bought.
- iOS 1.6: a privacy manifest declaring the required-reason APIs the app uses.

### Fixed

- Daemon: on a Mac where Tailscale is the app and `tailscale` is not on the PATH, `install` could
  not allow the owner or turn on serve, and `doctor` failed five checks and printed no address. The
  CLI inside the app is used now.
- Daemon: `landlined install` can be run again to finish a setup started before Tailscale was ready,
  and a machine that is not signed in is no longer reported as tagged.
- iOS: when Apple's app receipt could not be read, neither the trial nor the unlock could be tapped.
  Free sessions do not depend on it, and there is always a TRY AGAIN.
- iOS 1.6: paste did nothing in tmux with mouse mode on. Swipe-up scrolling sent wheel-ups that
  put tmux in copy mode, which ate the paste; every paste path now sends the matching wheel-downs
  first.

### Changed

- iOS: the seven-day trial is replaced by 5 free sessions. A session counts after a minute
  connected, and coming back within 30 minutes is the same one. A running trial runs to its end.
- Daemon: `doctor` ends with the bare address to type on the phone, or the one thing to fix first.
- `install.sh` finishes the setup itself instead of printing the next commands.
- iOS: shorter setup guide, purchase screen and error text. The purchase banner waits until there is
  a computer to reach, and a computer added by the guide is named `macbook`, not its full address.

## [0.5.0] - 2026-11-19

### Added

- Daemon: `GET /v1/sessions` reports `output_idle_secs` (seconds since the program last wrote
  anything) and `attention`, set when a program rings the bell or sends a desktop notification
  escape (OSC 9, OSC 777, OSC 99) and cleared by an attach or a keystroke. BELs that end an OSC,
  such as window titles, are not counted. `features` lists `attention`.
- iOS 1.5: the host list marks a machine NEEDS YOU when a session there rang the bell or sent a
  notification (daemon 0.5.0), and the session list shows the program's text and how long ago
  it last wrote output. The list only asks hosts whose secret is stored or that were seen to need
  none, so polling never spends an unlock attempt.
- iOS 1.5: an Open Machine shortcut for Shortcuts, Spotlight, Siri and the Action button ("Open
  studio in Landline"). It opens the machine through the same path as a tap, so Face ID and the
  trial gate still apply.
- iOS 1.5: an AGENTS group in the key catalog (RET, 1, 2, 3, shift-tab) and ADD ALL, which
  appends those plus Esc and ^C to the key bar, skipping any already there.
- iOS 1.5: text follows the Dynamic Type setting. Every face is sized with `ScaledMetric`; the
  measured columns, header cells and key bar still cap on purpose and now offer the large content
  viewer. The terminal view and the host editor's fields gained VoiceOver labels, the paywall
  links 44pt targets, and four labels drawn in `inkDim` or `alert` (both below the text floor in
  DESIGN.md) moved to `inkMuted` and `alertText`. `Landline Accessibility` runs Apple's audit over
  every demo screen and fails on missing descriptions, traits or undetectable elements.
- iOS 1.5: after three sessions that each held a live shell for a minute, closing the terminal
  offers the system rating prompt, once per version and only while the trial or unlock is
  active. Screenshot runs never trigger it.
- iOS 1.4: first-run setup finishes itself. One pasteable line installs and starts the daemon;
  the app then asks the typed machine name every few seconds and opens the terminal as soon as
  the daemon answers, or shows `landlined allow` when it answers with 403.
- iOS 1.4: the host list counts down the trial, and two local notifications (48 and 24 hours
  before the end, local price, switchable on the paywall) remind before it ends. The paywall
  leads with "One-time purchase. No subscription." and the ended screen has one unlock action.

### Changed

- iOS 1.5: the one-time unlock is $6.99 USD (was $2.99). The App Store description no longer
  states a dollar amount, so it cannot go stale. Listing copy and the first two screenshot
  captions lead with checking on a build or coding agent from the phone.

### Fixed

- iOS: host reachability probed `GET /v1/shell`, which the daemon refuses with 400 before it
  checks the login, so "login not allowed" could never show. It now probes `GET /v1/sessions`.

## [0.4.0] - 2026-11-13

### Changed

- `landlined install` now finishes the setup instead of leaving two steps to the reader. It
  allows the tailnet login that owns the machine when `allowed_logins` is empty (never on a tagged
  node, never over a list someone wrote), and runs `tailscale serve --bg --https=443` when the
  machine serves nothing yet (never over an existing serve config). Whatever it cannot do, it prints
  the command for. The allowlist step was missing from the app, the Homebrew caveats and
  `install.sh`, so following any of them exactly ended at a 403.
- `doctor` names `landlined allow` as the fix for an empty allowlist.

### Added

- `landlined allow [login]` adds a login to the allowlist, defaulting to this machine's owner, and
  restarts the running service so it takes effect.
- iOS 1.3: first-run setup is three commands, with a button that sends the whole setup to the
  computer through the share sheet. The NOT ALLOWED advice names `landlined allow`. App Store
  listing in eight more languages; the app itself stays English.
- iOS 1.3 on iPhone Duo: the app reads the hinge (`UIHingeInteraction`, iOS 27.1). Half open,
  the index and the terminal each take one page and the seam sits on the crease: side by side in
  landscape, terminal above and index below in laptop posture, where the keyboard rises over the
  index page instead of pushing the terminal across the fold. Open flat in portrait (669pt), the
  index now sits beside the terminal in a 272pt column instead of the app falling back to the stack.

- iOS 1.2: built with the iOS 27.1 SDK for iPhone Duo, edge to edge on both displays.
  A regular-width window narrower than 700pt, which is iPhone Duo open in portrait, now
  uses the stacked layout: there SwiftUI floated the machine index over the terminal and
  dimmed the session instead of setting them side by side. App Store screenshots for both
  Duo displays.

- iOS 1.1: a seven-day full-access trial and $2.99 USD one-time unlock, with
  localized App Store prices and purchase restoration. Existing customers keep
  full access. Trial expiry detaches terminal connections without killing remote
  sessions or deleting saved hosts, settings, or snippets.

## [0.3.0] - 2026-09-08

### Fixed

- Concurrent unlock requests now share one serialized verification budget, including requests
  abandoned during verification. Oversized attempts cannot overflow the failure counter.
- Simultaneous attaches cannot exceed the configured session limit.
- A manually verified unlock secret is reused in memory for HTTP requests. Background polling
  stops retrying rejected credentials instead of silently locking the host out.
- Terminal resize and keystrokes wait for authentication; the latest geometry is sent after attach.
- iOS downloads host offers directly to a temporary file, avoiding file-sized memory allocations.
- Homebrew binaries and bottle metadata are published in one formula update, preventing competing
  release jobs from overwriting each other. iOS build 18 includes the client fixes.

- The outbox served a fetch by reading the whole file into memory with a blocking call, so a large
  offer could take the daemon down and every live session with it. It streams now.
- A session whose child exited could leave its client hanging forever when the EXIT frame was
  dropped. The exit path now closes the channel, so the connection tears down either way.
- The registry write lock was held across `fork`/`exec`, stalling session listings, the admin
  socket and the reaper behind a slow shell start.
- The unlock backoff delayed the reply rather than the next attempt, so a caller that hung up never
  waited it out. The WebSocket UNLOCK frame also accepted a 1 MiB secret where the HTTP door capped
  at 1024.
- On the phone: a dying socket's in-flight frames each counted as a reconnect attempt; automatic
  reconnect walked into the manual unlock prompt despite a stored secret; a session that recovered
  from SESSION_GONE once refused to recover again; several async handlers wrote view state off the
  main actor; an upload that landed while the link was down cleared its band and lost the path; a
  5xx from `tailscale serve` read as a healthy host; fetched files accumulated in tmp forever.
- The Swift codec accepted a PONG of any length where the spec and the Rust codec pin it at 8.

### Added

- macOS release binaries are signed with a Developer ID and notarized
  (`packaging/sign-macos.sh`), shipped as a `.zip` beside the plain binary.
- A Debian package, which the changelog has claimed since 0.1.0 and nothing built.
- CI runs the iOS test suite and a dependency advisory scan, neither of which it did before.

- Sessions over HTTP: `GET /v1/sessions` and `DELETE /v1/sessions/{id}`, and a session list per
  host in the app with resume and kill. The daemon has always known what is running; only a process
  on the host could ask.
- The outbox: `landlined send <path>` offers a file to the phone, and the app shows a band and
  opens it. Offers are registered by a local process and fetched by id, so no request ever names a
  path.
- Snippets: saved text, tap to type, reached from a `SNIP` key in the bar. Pasted as one paste, and
  never run unless the snippet says to.
- Setup on the empty index now starts at `brew install`, with a copy button on every command.
- Every key in the bar can choose its own face: a label of up to four characters, or one of thirty
  Nerd Font icons drawn in the bundled terminal face. Catalog keys are editable too, where before
  only a custom key opened anything.

### Changed

- Dead connections are detected and reconnected. PONG was received and discarded, so a half-open
  socket, which is what a phone gets crossing between cellular and wifi, read as LIVE forever. Two
  missed pings now drop the socket and reattach with exponential backoff.
- A host that is not answering says which of the four things went wrong (name, port, TLS, login)
  rather than only showing an offline square.
- Reordering the key bar is a long-press drag and nothing else. The per-row up and down buttons are
  gone, and the annotation under the title says the row can be held.
- The attach key's drawn page mark is retired in favour of the icon mechanism every key now shares.

## [0.2.0] - 2026-09-08

### Added

- File inbox: `POST /v1/token` and `PUT /v1/files/{name}` on the daemon, and an attach key in the
  app's key bar that picks a photo or a file, uploads it, and types the path it landed at into the
  session. It exists because a phone cannot otherwise hand a file to whatever is running in the
  terminal. Normative spec in `docs/HTTP.md`.
- Config keys `uploads_enabled` (default on), `upload_dir` (default `~/.landline/inbox`),
  `upload_max_bytes` (25 MiB) and `upload_ttl_hours` (72).
- `landlined doctor` gains a ninth check: where the inbox lands, and whether it is writable.

### Changed

- The default key bar row carries the attach key, third. A stored layout is not migrated, so an
  existing install adds it from Settings.

## [0.1.0] - 2026-09-04

### Added

- Wire protocol v1: a single binary WebSocket protocol for PTY sessions, documented in
  `docs/PROTOCOL.md`.
- `landlined`, the host daemon: PTY sessions over WebSocket, bound to loopback.
- Session resume with scrollback replay, so a dropped connection does not kill the shell.
- Tailnet identity authentication via `tailscale serve` header injection and an allowlist of
  logins.
- Optional per-host unlock secret, argon2id hashed, with exponential backoff on repeated
  failures.
- Admin unix socket and `landlined sessions` for listing and killing sessions from the CLI.
- `landlined doctor`, diagnosing tailscaled, MagicDNS, serve mapping, and listener health.
- Service installation for macOS (launchd), Linux (systemd), and Windows (scheduled task at
  logon).
- `landline-cli`, a terminal test client for connecting to the daemon without the iOS app.
- iOS app scaffold: SwiftUI, SwiftTerm-based terminal view, host list.
- Packaging (Homebrew tap, `.deb`) and CI across macOS, Linux, and Windows.

[Unreleased]: https://github.com/mhrsntrk/landline/compare/v0.6.0...HEAD
[0.6.0]: https://github.com/mhrsntrk/landline/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/mhrsntrk/landline/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/mhrsntrk/landline/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/mhrsntrk/landline/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/mhrsntrk/landline/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/mhrsntrk/landline/releases/tag/v0.1.0

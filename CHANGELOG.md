# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/); the
project adheres to [Semantic Versioning](https://semver.org/).

## [1.9.0] — 2026-12-26

### Added
- **Private chats:** join or decline invitations at the top of the Chat tab, start a chat from the user list, invite more people, and set a topic (heidrun-protocol 1.4.0). On Heidrun servers this needs heidrun-server 1.5.3; older ones show private lines in public chat.
- **Block people:** right-click someone in the user list or in Messages to drop their private messages and chat invitations. Remembered by nickname, per server.
- **Refuse private messages or chat invitations** from everyone, with an optional auto-reply (Settings → Privacy, off by default).
- **Retry failed downloads** (Settings → General, off by default): resumes a dropped file up to three times.
- **Keep-alive pings** can be turned off (Settings → Connection; heidrun-protocol 1.2.0).

### Changed
- **New Settings window:** resizable, with a sidebar and nine panes instead of nine tabs. All settings keep their values.

### Fixed
- **Help → Settings** describes the settings that exist.
- **Resuming a download past 4 GiB** continues at the right byte; before, the finished file was corrupt (heidrun-protocol 1.3.0).
- **Resume without a partial file** downloads the file afresh; before, it could end up corrupt.
- **Send Message** shows its text field again (broken since 1.6.4).
- **Messages sent from the user list** appear in Messages.
- **Account editor:** click anywhere on a section's header to open it, not just the arrow.

## [1.8.1] — 2026-11-12

### Changed
- **Pinned certificate:** the connect form shows the full SHA-256 fingerprint; an ⓧ button forgets it.

### Fixed
- **Connect errors:** a server address that can't be resolved is reported as such, not as an untrusted certificate (heidrun-protocol 1.1.3).

## [1.8.0] — 2026-11-10

### Added
- **Bookmark shortcuts:** assign ⌃⌘1–⌃⌘9 to a bookmark to open it from the Bookmarks menu; applies immediately and shows in the bookmark sidebar.
- **Quit prompt auto-quits:** an unanswered quit confirmation quits after a countdown (default 30 s, Settings → Connection) and is skipped on logout, restart or shutdown.

## [1.7.1] — 2026-10-26

### Fixed
- **News remembers Board or Threaded per server** across reconnects and bookmark autoconnects.
- The Connection menu no longer goes inactive after switching the news view.

## [1.7.0] — 2026-10-26

### Added
- **News auto-download:** threaded servers load board and threaded news on first open and show the one with content (threaded when both have content); progress and Cancel in the Task Manager.
- **Settings → News:** turn auto-download off and pick the default news view (Automatic, Threaded or Board).

### Changed
- **Softer sound effects:** the classic sounds are denoised, filtered, faded and level-matched.
- **⌥⌘W closes all other windows and tabs** (File → Close Others), also ones showing the server agreement.
- **Disconnect closes the window** while other connections stay open; only the last one returns to the connection form.

## [1.6.4] — 2026-10-13

### Added
- **Per-sound switches:** turn each sound effect on or off in Settings → Sounds.
- **Board/Threaded switch in News:** threaded servers also show their plain news board, as in classic Heidrun.

### Changed
- The plain news input is a fixed, smaller height.
- The Connecting screen shows the New Connection and Task Manager toolbar buttons.

### Fixed
- The message input in Messages no longer touches the transcript divider; Chat uses the same gap.
- Closing a reopened connection no longer asks to save an “Untitled” document.
- Reopening connections at launch no longer leaves an extra tab stuck on “Connecting…”.
- Reopened connections open as tabs, even while Touch ID is waiting.

## [1.6.3] — 2026-10-10

### Added
- **Back and forward in threaded news:** two-finger swipe, mouse side buttons, ⌘[ / ⌘] or the new arrows.
- **New Connection button in the toolbar** opens another connection window.

### Changed
- The Task Manager toolbar button has a simpler arrows icon.
- New Connection uses the same icon in the toolbar and the Task Manager.

## [1.6.2] — 2026-10-07

### Added
- **Quick Look shows images:** PNG, JPEG, GIF, TIFF, HEIC, WebP and more.
- **Upload into a drop box** from its context menu, or select it and click Upload….
- A close button hides the transfer box under the file list without clearing the Task Manager.

### Changed
- Space bar closes Quick Look again when it already shows the selected file.

## [1.6.1] — 2026-10-05

### Fixed
- Opening a folder briefly showed the previous folder's files until the new listing arrived.
- The sidebar selection turns grey while Heidrun is in the background, like other Mac sidebars.

## [1.6.0] — 2026-10-04

### Added
- **Back and forward in Files.** Swipe with two fingers (the page slides like Safari), use the mouse side buttons, ⌘[ / ⌘] or the new ‹ › buttons; ⌘↑ goes up. Revisited folders appear instantly, with their selection and scroll position.

### Changed
- The sidebar marks the open feature with an accent-coloured pill.
- The Files column header has a single full-width divider line.

## [1.5.1] — 2026-09-27

### Added
- **Protocol Console:** Export… saves the shown transcript as a log file.

### Fixed
- **Uploads to classic Hotline servers stalled at 0 bytes.** The client sent the transfer handshake twice; it now sends it once, as the original Heidrun did.

## [1.5.0] — 2026-09-24

### Added
- **Connection uptime in the Task Manager.** Each server shows when it connected and for how long; the time stops at an unexpected disconnect.

## [1.4.1] — 2026-09-16

### Fixed
- **Downloads from classic Hotline servers were corrupt.** The client treated the transfer stream as a bare data fork, so the Hotline file envelope landed on disk and the last bytes of the file were cut off. Downloads, resumes and Quick Look previews now decode the envelope, sized from its own headers.
- Connecting from the tracker window now adds the server to Recent Servers, like the connect form does.

## [1.4.0] — 2026-09-09

### Added
- **Drop boxes and upload folders.** Classic icons for folders named `…upload…` / `…drop box…`; a refused drop box is explained; Finder drops onto a folder row upload into that folder.
- **Protocol Console:** server popup and text field filter the transcript.

## [1.3.0] — 2026-08-28

### Added
- **Per-server attention.** Each server window now shows unread badges on its
  sidebar items — private messages (counted per message), public-chat mentions
  of your nickname, private-chat invitations, server broadcasts, and new news
  posts. The window title carries a `(N)` marker (visible in the Window menu)
  and flashes briefly on new activity, and the Dock badge totals unread items
  across all connected servers. New toggles under Settings → Notifications →
  Attention.

### Changed
- A private message arriving in a background window no longer opens the
  thread automatically; it stays unread until you view it.

### Fixed
- The Dock badge no longer flip-flops between servers when connected to more
  than one.

## [1.2.0] — 2026-06-21

### Added
- **Large files — over 4 GiB.** Download and upload individual files, and whole
  folders, larger than 4 GiB when the server supports it. Transfers were
  previously capped at 4 GiB.
- **Unicode text (UTF-8).** Chat, nicknames, file and folder names, news, and the
  chat topic now handle emoji and non-Latin scripts when the server supports it.
  Connections to older servers keep using the classic Mac encoding.

## [1.1.0] — 2026-06-19

### Added
- **Folder downloads.** Download an entire folder in one go — the whole
  subtree is recreated locally with a live progress bar, and partially
  downloaded files resume where they left off. If the target folder already
  exists you're asked whether to **Replace**, **Merge**, or **Cancel**.
- **Drag and drop to move.** Drag files or folders onto a folder row to move
  them on the server. Every subfolder now shows a **`..`** row at the top:
  double-click it to go up a level, drop items on it to move them to the
  enclosing folder, or hover a drag over it to spring the view up while you
  keep dragging.

### Fixed
- The post count next to a news category now updates immediately after you
  post, delete, or edit a thread (it could previously stay stale — for
  example, showing one post over an empty category).
- Merging a downloaded folder into an existing local folder no longer
  duplicates or corrupts files that were already there.
- A folder download's progress tile no longer sticks at "Zero KB".
- The News view animates correctly when switched from the sidebar, the
  transcript keeps its scroll position, and a one-click sidebar selection
  glitch is fixed.

### Changed
- The folder-conflict and download/upload conflict prompts are now fully
  localized in German and Japanese.

### Developer
- Updated to heidrun-protocol 1.0.0-rc26 (folder download + live progress).
- Split `ThreadBodyPane` out of `NewsView` to keep files within the length
  limit.

## [1.0.7] — 2026-06-16

### Added
- **Content size.** A new density control in Settings with four choices —
  Compact, Standard, Comfortable, and **System Setting**, which follows the
  macOS "Sidebar icon size" preference. Lists and message text scale to match.
- **Complete German & Japanese localization.** The whole interface is now
  fully localized in both languages — including the feature sidebar, error and
  confirmation dialogs, the file and bookmark panels, and the Touch ID prompt
  shown when unlocking a saved password.

### Changed
- Refreshed sidebar styling and feature icons, plus assorted UI polish across
  Settings, the file list, and the task manager.

### Fixed
- Text in the Files, News, Chat, and Messages tabs that was already translated
  could still appear in English; it now renders in German and Japanese as
  intended.
- A "New…" menu item could reappear after being dismissed.

### Developer
- Transcript styling tests track the resolved content-size body/caption sizes
  rather than hardcoded system font sizes.

## [1.0.6] — 2026-06-07

### Fixed
- Fixed slow displaying of selected threads in threaded news.

## [1.0.5] — 2026-06-07

### Added
- Privilege-aware controls now cover **file** and **news** operations too
  (1.0.4 brought them to the admin controls). When a server reports your
  account's privileges, Download / Upload / New Folder / Rename / Delete and
  the news Post / Reply / Edit / Delete / bundle actions disable for accounts
  that aren't allowed to use them. A convenience only — the server still
  enforces every action — and fail-open on servers that don't report them.

### Fixed
- News actions the server denied (e.g. deleting a post without permission)
  used to fail silently; they now surface the server's error.

### Developer
- Protocol console: replies are correlated per connection, so two connections
  to the same server no longer mislabel each other's replies. The User Access
  push (TX 354) is labelled `userAccess`.

## [1.0.4] — 2026-06-07

### Added
- Privilege-aware admin controls. When a server reports your account's
  access privileges, the Admin tab, **Edit Account**, and **Disconnect
  User** now disable for accounts that aren't allowed to use them — instead
  of letting you try and hit a permission error. A convenience only; the
  server still enforces every privilege.

### Fixed
- Access privileges are now read in the canonical Hotline bit order, so the
  privilege-aware controls work correctly against classic Hotline servers,
  not just Heidrun's own server.

### Developer
- The protocol console labels the User Access push (TX 354) as `userAccess`
  rather than the misleading `userList`.

## [1.0.3] — 2026-06-07

### Fixed
- The user list could appear empty when connecting to some servers —
  classic Hotline/HXD servers that send a "user access" privileges
  message right after login. The roster now stays populated.
- Developer protocol console: a reply on a second simultaneous
  connection no longer shows as unknown (`???`) when both connections
  reuse the same task number.

## [1.0.2] — 2026-06-06

### Changed
- Errors now surface through one consistent alert. Failures that used to
  pass silently now tell you what happened — most visibly a chat or private
  message the server rejects (e.g. when your account isn't allowed to send),
  plus failed file, news, and account-admin actions and bookmark
  import/export.

### Fixed
- Roster desync after an automatic reconnect (e.g. when the server
  restarts): a user who joined during the reconnect could be missing from
  the user list even though chat showed them entering. The roster stays in
  sync now.

## [1.0.1] — 2026-06-05

### Added
- Undo / redo (⌘Z, ⇧⌘Z) in the chat, messages, and news composers.
- Drag to reorder bookmarks in the library.
- Copy support for the chat subject, status bar, and file-info fields.
- Keyboard shortcuts: ⌘I (user info), Spacebar (Quick Look), ⌘W.

### Changed
- Messages rebuilt on an AppKit conversation list, with Dock attention on
  incoming private messages.
- Threaded news rebuilt on AppKit panes with a persistent body divider.
- Account admin and the user editor reworked into a single unified view.
- Connection form no longer flashes on open; ⌘. cancels an in-progress
  connect. General animation and status-bar / banner layout polish.

### Fixed
- Window memory leaks: the per-window undo manager and the whole document
  scene (document, host state, table rows/cells, composers) are now
  released on window close instead of accumulating.

## [1.0.0] — 2026-05-31

Initial release. A complete Swift 6 port of the original 2002 Hotline
client, modernised for macOS 15+ while keeping wire compatibility with
classic Hotline 1.5 servers and Heidrun-server's extensions.

### Connection
- TLS connections with trust-on-first-use SHA-256 certificate pinning.
- Per-server identity (nickname, numeric icon, emoji avatar — single
  per-bookmark setting; default identity lives in Settings → Identity).
- Bookmarks live as `.heidrunbookmark` document files you can open
  from Finder, the Dock recents menu, the File → Open dialog, or by
  double-clicking in the bookmark library. Opening a file auto-
  connects to the server it describes; ⌘S saves edits with proper
  document-edited indication. Multi-bookmark connect — select
  several in the library and open them all at once, each in its own
  window. Connection → Bookmark (⌘D) toggles the focused window
  into / out of the bookmark library.
- Recent-servers list + tracker browser (UDP registration on 5499 plus
  TCP listing on 5498).
- Auto-reconnect with configurable retry count + delay.
- Session restoration on launch — re-opens the servers that were
  connected at quit (toggle in Settings).
- Confirm-before-disconnect prompt on Cmd+W / Cmd+Q while connected.
  Return confirms; Escape cancels. Closing the last window
  disconnects the session and keeps Heidrun running (Cmd+Q to quit).
- Touch ID password storage (opt-in) for saved server credentials.

### Chat & messaging
- Public chat with a selectable transcript (drag any selection out
  to Finder as a plain-text file). `hotline://`, `heidrun://`, and
  `http(s)://` URLs are clickable in chat, private messages, and
  news bodies — `hotline://` / `heidrun://` open a new connection
  in-app, http(s) hands off to the default browser.
- `/clear` slash command — wipes the local transcript without
  disconnecting or affecting other clients (replaced with a single
  system-trace line so the panel doesn't read as empty).
- Private chats — create, invite, accept, leave, change subject.
- Private messages with per-correspondent conversation threading.
- Broadcast banner (server-wide messages).
- Sound effects + system notifications for every event class, with
  per-cue Settings toggles.

### Files
- Browse + sort with per-row Finder icons derived from each file's
  HFS type / creator (installed-app associations honoured —
  `.sit` shows the StuffIt icon if installed, `.psd` shows the
  Photoshop icon, and so on).
- Drag-from / drag-to Finder for single-file transfers.
- Folder bulk transfers — download or upload an entire subtree
  in one operation, with HFS type / creator preserved.
- Mac resource forks round-trip end-to-end against Heidrun servers.
  Downloads write the rsrc to the file's native macOS resource
  fork (`..namedfork/rsrc`) so Finder, Get Info, and classic Mac
  apps see the file correctly; uploads read it back the same way.
  Negotiated via the `0xE002` Heidrun protocol extension and
  degrades gracefully (data-fork-only) against non-Heidrun servers.
- HFS type / creator codes stamped on uploads now come from each
  file's `com.apple.FinderInfo` xattr — classic Mac files (the kind
  that carry a real resource fork) keep their authentic codes
  (`APPL` / `DTSL`, `TEXT` / `ttxt`, etc.) instead of falling back
  to a generic `BINA` / `????` extension guess. The extension table
  still resolves modern files whose FinderInfo is absent or empty.
- Get Info on a remote file shows the resource-fork size alongside
  the data-fork size whenever the server reports one — a quick way
  to spot which files on a Heidrun server still carry a real rsrc
  without round-tripping them first.
- Replace / Resume / Cancel prompt when an upload collides with an
  existing server file.
- Partial-download resume via the project's own `.heidrunpart`
  sidecar files (re-opens, asks before continuing).
- Quick Look previews for selected files without downloading.

### News
- Plain bulletin-board news (read + post).
- Threaded news (browse bundles + categories, read posts, post
  top-level threads, reply with auto-derived "Re: <parent title>"
  one level deep).
- Per-post / per-thread / per-folder copy + export.

### Appearance & accessibility
- Three-step content density preset
  (**Compact** · **Standard** · **Comfortable**) with a per-preset
  body-size override (9–20pt fine-tuning) in
  Settings → Appearance.
- Light + Dark mode throughout (semantic system colours; no
  hard-coded palette).
- German + Japanese localizations alongside English.

### Window chrome
- Unified compact toolbar (icon-only) on host windows.
- Toolbar auto-hides on hover in full-screen mode.
- Sidebar wrapped in a GroupBox with a slightly wider default
  column for a cleaner read. The host sidebar's feature picker is
  an NSTableView for native row-height consistency with the
  Appearance density preset.
- Status bar shows the active login.
- Connect-form titlebar matches the host window chrome; the
  Heidrun glyph is rendered crisply at toolbar size.

### Developer
- Protocol Console window — wire-level transaction inspector
  showing every TX in + out, with class-ID-aware reply correlation.
  Off by default; enable in Settings → Developer.

### Documentation
- DMG ships with a `Documentation/` folder containing the README,
  this changelog, `LICENSE` (GPL-2.0), `NOTICE`, and
  `THIRD_PARTY_LICENSES`.

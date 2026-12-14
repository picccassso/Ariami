# Changelog

Down below is a summary of all the changes made under each update!

Thank you for those that actually support and use this project at all! :D

---

## 5.5.0

Ariami 5.5.0 introduces Ariami Wrapped, a full tablet redesign, and much broader
audio format support in Sonic. Wrapped turns your listening year into an
interactive story, dossier, mini-games, shareable posters and an auto-saved
playlist. On tablets, Ariami gains a slim navigation rail, a collapsible
Now Playing inspector and a Turntable Deck full-screen player.

Under the hood, Sonic now decodes M4A, AAC, ALAC, OGG, Opus and AIFF files,
Windows and Linux playback is hardened against silent stalls, mobile battery
and GPU usage are cut back, and Ariami Connect gets cleaner failover and real
device names.

### Highlights

- Added Ariami Wrapped across Mobile and Premium Desktop, with an interactive
  Genre & Era DNA story, Celebratory Dossier, interactive mini-games, 9:16
  share cards and an auto-saved Wrapped playlist.
- Redesigned the tablet layout with a slim 72px navigation rail, a floating
  slide-over Now Playing inspector, a Turntable Deck landscape player and a
  compact split-screen portrait player.
- Expanded Sonic input decoding to support M4A, AAC, ALAC, OGG, Opus and AIFF
  libraries alongside FLAC, MP3 and WAV.
- Hardened Windows and Linux libmpv playback against silent stalls and
  mid-track drops, and auto-skipped unreadable or corrupted tracks without
  removing them from the queue.
- Cut mobile battery drain, GPU memory and idle CPU during playback, and kept
  background playback and Chromecast alive across pauses and track transitions.
- Fixed Ariami Connect deadlocks, cold-start drops and failover hijacking, and
  switched Connect to show real host and device names.

### Full changes

#### Ariami Wrapped

- Added Ariami Wrapped with a Genre & Era DNA Story, Celebratory Dossier,
  unique-track DJ playback and an ambient Dossier soundtrack
- Added three interactive mini-games, including an opaque scratch-off artist
  foil card with raw pointer scrubbing
- Auto-saved the Wrapped playlist with custom cover art, handed off a random
  Top-10 Dossier track into the queue on exit, and handled January year
  rollover
- Added 9:16 Top 5 Instagram posters and share cards that fit the full preview
  with wrapped card-type chips for mouse access
- Placed the Wrapped re-entry tile in Mobile's Recently Played section and
  added replay access in Settings

#### Tablet & mobile UI

- Replaced the wide tablet sidebar with a slim 72px navigation rail featuring a
  circular download progress indicator
- Added a collapsible floating slide-over Now Playing inspector with shuffle
  and repeat controls, swipe-right dismissal into an edge handle, and automatic
  hiding during library scrolling or deeper navigation
- Added the Turntable Deck layout for all landscape and split-screen tablet
  Now Playing views, and a compact split-screen layout for portrait tablets
- Cleaned up the tablet full player with a full-height right drawer for lyrics
  and Up next, plus a remote volume slider on tablet player views
- Defaulted Mobile to a neutral dark theme, tidied up setup screens, and fixed
  vertical alignment in the mobile mini player and subtitle overflow on narrow
  tablet album tiles

#### Sonic & server

- Added M4A, AAC, ALAC, OGG, Opus and AIFF input decoding to Sonic
- Skipped unreadable files during library scans and verified file existence
  when issuing stream tickets
- Included Ariami Web in the Docker build context so container image builds
  bundle the web player cleanly

#### Playback, battery & downloads

- Hardened Windows and Linux libmpv playback against silent stalls and
  mid-track drops
- Auto-skipped corrupted tracks without removing them from the queue
- Kept mobile background playback and Chromecast sessions alive across pauses
  and track transitions
- Cut mobile battery drain, GPU memory and idle CPU from idle animations,
  wakelocks and background polling
- Added clear full-screen controls and a keyboard shortcut on Premium Desktop
- Marked downloaded tracks complete only after their companion lyrics are
  saved, and fixed paused downloads getting stranded after a background handoff

#### Ariami Connect & reconnection

- Fixed an Ariami Connect deadlock, cold-start drop and WebSocket self-recovery
- Restricted disconnect failover to actively playing queues with a recently
  controlling device so idle or paused devices do not hijack playback
- Displayed real host and device names across Premium Desktop, Android and iOS
  instead of generic labels
- Hardened mobile auto-reconnect with parallel LAN and Tailscale probing

---

## 5.4.0

Ariami 5.4.0 is the redesign release. Premium Desktop, Mobile, TV and the CLI
dashboard now share one look built around the record you're playing: Archivo
type, flat graphite and paper surfaces, and colours printed straight from the
cover art as a two-ink duotone.

It also brings Ariami Web, a browser player your server hosts at `/play/`.
Every account can curate its own library, and lyrics are now searchable on
every client.

### Highlights

- Redesigned Premium Desktop, Mobile, TV and the CLI dashboard around the
  playing record, with Archivo type, flat surfaces and cover-art colours.
- Added Ariami Web, a browser player served at `/play/` by the CLI, Docker
  image and Desktop Server, with an equalizer, visualizer and media controls.
- Added per-user curated libraries, so each account can keep the whole
  catalogue or pick its own artists, albums, playlists and songs.
- Added lyrics search to the server, Premium Desktop, Mobile and Ariami Web.
- Added a discovery wishlist that feeds Lidarr or a plain text list.
- Added shareable Listening Stats image cards to Mobile and Premium Desktop.
- Let the CLI dashboard upload music straight into the library.

### Full changes

#### Design

- Rebuilt Premium Desktop's look around the record: bundled Archivo in three
  widths, graphite and paper palettes, and flush columns divided by thin rules
- Printed cover-art themes as a two-ink duotone, with the window blending from
  the cover's main colour into its second and the transport bar filling with a
  third
- Turned the transport bar into the progress bar, with a seek strip along its
  top edge that shows a handle and the target time on hover
- Set the full-screen player's title beside the cover on wide windows, with
  lyrics rising into the column underneath
- Renamed the queue to "Up next" everywhere, numbered it, and put the playing
  song at the top
- Brought Settings, the sidebar, home and detail pages into the redesign, with
  sentence-case labels in place of tracked capitals
- Brought Mobile and TV into the same design, including a progress-filled mini
  player, progress-filled playing rows and sleeve-style album, playlist and
  artist headers
- Re-skinned the CLI setup wizard and dashboard with Premium Desktop's dark
  theme and Archivo type
- Brought the Moving background back behind the whole app on Premium Desktop
  and Mobile, with a still glow behind TV menus
- Added an AMOLED black option to Appearance on Premium Desktop and Ariami Web
- Added "Most played this month" to Premium Desktop's home
- Made progress fills glide one device pixel at a time and repaint only when
  the playhead moves
- Faded Premium Desktop's full-screen controls and cursor after 90 seconds of
  idle playback, matching TV

#### Ariami Web

- Added Ariami Web, the browser player at `/play/`, built from Premium
  Desktop's player screens
- Added a Web Audio equalizer and level meter that work over plain-HTTP LAN
  and Tailscale
- Kept the library and artwork thumbnails in IndexedDB between visits, so a
  reload shows your library straight away
- Gzipped the web bundle and served 640px covers for grids, bringing warm
  reloads over Tailscale to about half a second
- Built the search index in small slices so the page stays responsive while
  the library loads
- Let users sign in without an invite code and connect to `https://` addresses
- Bundled Ariami Web with the CLI, Docker image, Raspberry Pi build and Desktop
  Server

#### Libraries and search

- Added per-user curated libraries: keep everything with a few exclusions, or
  switch to Curated Mode and pick artists, albums, server playlists and songs
- Let owners curate any user's library from the CLI dashboard, the Desktop
  Server and Premium Desktop's server dashboard, with artwork thumbnails and
  four tabs
- Added My Library and Curate Library editors to Premium Desktop and Mobile,
  plus "Remove from my library" actions and a full catalogue search toggle
- Applied each user's curation on TV, refreshing live when it changes
- Added lyrics search, run off the UI thread so search opens and types
  without lag
- Cut lyrics search memory by about two thirds
- Used filename track numbers when an album's tags give every song the same
  number
- Merged duplicate song stats left by moved files or reordered artist credits

#### Discovery and stats

- Reworked music discovery on Premium Desktop and Mobile with better privacy,
  offline fallbacks, cached results and more balanced mixes
- Added a discovery wishlist with Lidarr and text feeds, a webhook and
  automatic pruning
- Added Listening Stats image cards to Mobile and Premium Desktop, ready to
  export, share or copy

#### Queue and playback

- Showed an undoable popup for every way you can queue a song on Mobile and
  Premium Desktop
- Fetched lyrics for songs you downloaded before the server had them, and added
  a Refresh lyrics action to Downloads
- Kept Premium Desktop's own volume across Ariami Connect handoffs
- Fixed Connect rejecting queues that contain songs with long lyrics
- Fixed the Chromecast seek bar jumping to zero on connect
- Fixed the queue drag preview turning into a grey box in Premium Desktop
- Added a playback debug overlay to Premium Desktop's Developer settings, fed by
  source bitrate and format from the server

#### Server and setup

- Let the CLI dashboard upload files and folders into any library folder
- Stopped a malformed MP3 tag from crashing the server
- Added WebP thumbnails, a batch artwork endpoint and a faster artwork cache
- Cut server memory and tuned Sonic streaming and transcoding for Raspberry Pi
- Made browsers pick up new web UI builds without a hard refresh
- Simplified Premium Desktop's setup: servers on your Wi-Fi appear
  automatically, you can paste or pick a licence file, and `https://` addresses
  work
- Let Premium Desktop recover from corrupted preferences on startup
- Sped up TV's session check to a single request
- Fixed TV's rail moving right into narrow Albums and Playlists grids

---

## 5.3.0

Ariami 5.3.0 adds synced and plain lyrics to the server, Mobile and Premium
Desktop, with an Instrumental badge for songs that have none. Premium Desktop
gains Cmd/Ctrl+K Spotlight navigation, Mobile can turn a desktop's volume from
the cover art, and every app uses far less memory for images. Connect and
reconnects are steadier, and the server shrinks uploaded photos and lets
external tools tag and query the library.

### Highlights

- Added synced and plain lyrics, read from `.lrc` and `.txt` sidecars or
  embedded tags, with a lyrics view on Mobile and Premium Desktop that follows
  the song and seeks on tap.
- Added LYRICS and INST badges to song rows on Mobile and Premium Desktop.
- Added Cmd/Ctrl+K Spotlight quick navigation and library quick jump shortcuts
  to Premium Desktop.
- Let Mobile control a Premium Desktop's volume by swiping on the cover art,
  as it already could for Chromecast.
- Cut image memory across Mobile, Premium Desktop and TV, taking Premium
  Desktop's launch footprint from about 570 MB to 320 MB.
- Added song attributes so external tools can tag songs and query the
  library by those tags.

### Full changes

- Added lyrics support to the server, with `.lrc` sidecars first, then
  embedded synced or plain lyrics, then `.txt` sidecars
- Added a lyrics view to Mobile's full player and Premium Desktop's full player
  and side panel, kept on the current line and steady while another Connect
  device plays
- Kept lyrics available offline alongside downloaded songs
- Added an Instrumental (INST) badge, set by the `instrumental` song attribute
  or an "Instrumental" title or genre
- Added `PUT /api/v2/song-attributes` and `POST /api/v2/songs/query` for
  tagging songs and querying the library by attributes and playlists
- Added Cmd/Ctrl+K Spotlight and library quick jump shortcuts to Premium
  Desktop
- Showed playback state and recent search badges in search on Mobile, Premium
  Desktop and TV, and let Escape clear a desktop search
- Let Mobile control a Premium Desktop's volume from the cover art, with the
  desktop slider moving smoothly
- Let Premium Desktop's full-screen player pin the queue and control volume
- Decluttered Mobile's full player bottom row to Lyrics, Device, Song options
  and Queue
- Faded TV full-screen controls after 90 seconds of idle playback, centring the
  artwork
- Decoded images at display size on Mobile, Premium Desktop and TV, and capped
  their image caches at 64 MB
- Shrank uploaded avatars, playlist covers and artist photos on the server,
  stored opaque PNG covers as JPEG, and let Mobile downscale oversized picks
- Disk-cached custom playlist and artist photos in Premium Desktop
- Sped up Premium Desktop's connection on cold start and after sleep
- Stopped Premium Desktop drawing frames while minimised, unfocused or paused,
  and cut redraws during playback
- Kept the music visualizer smooth on slow GPUs
- Prevented queue restarts when Mobile reconnects, and let a sole Connect
  player take back playback after a connection blip
- Kept single-song repeat looping in Premium Desktop
- Kept new song fields after upgrades by resyncing Mobile and Premium Desktop
  libraries when their schema changes
- Added suggested playlists and renamable LAN and Tailscale addresses to the
  Desktop Server dashboard
- Hid account and licence details in Premium Desktop's settings by default
- Put Premium Desktop's setup screens on the plain dark theme
- Fixed the artist page reopening when tapping a top track on Mobile
- Included Premium Desktop 5.2.3 build 25's fixes: the Windows and Linux
  visualizer crash, a visualizer that follows the music on Windows, an even
  volume slider on Windows and Linux, the bundled Visual C++ runtime, and
  Windows media keys
- Dropped debug info from Linux Sonic builds, shrinking the Linux CLI, Desktop
  Server AppImage and Docker image
- Shared duplicated code across the apps through Ariami Core and removed dead
  code

---

## 5.2.3

Ariami 5.2.3 brings a new ambient glass look to Mobile, Premium Desktop and
TV, with backgrounds that can move with the music and a full-screen music
visualizer. It adds negotiated high-quality offline downloads, undo for
accidental actions, and a stackable Play next, and makes Premium Desktop
noticeably lighter on CPU, GPU and memory. It also includes the 5.2.2 server
scan fix for every client release.

### Highlights

- Gave Mobile, Premium Desktop and TV an ambient glass visual overhaul, lit by
  the theme or by up to three colours from the current cover art.
- Added an optional moving background that pulses with the music, and a
  full-screen music visualizer on Premium Desktop and TV.
- Added negotiated Original, High, Medium and Low quality offline downloads,
  with Sonic WAV and FLAC conversion and platform-compatible containers.
- Let accidental actions be undone on Mobile and Premium Desktop, including
  replacing a queue with Play or Shuffle.
- Added a "Stack Play next" setting on Mobile, Premium Desktop and TV so
  several Play next picks play in the order they were chosen.
- Cut Premium Desktop's CPU use while playing from roughly 13-17% to 3-4%,
  capped decoded cover memory, and stopped the idle window loading the GPU.

### Full changes

- Added the ambient glass look to Mobile, Premium Desktop and TV, including
  the setup, connect and sign-in screens
- Added "Moving background" and "Music visualizer" motion settings, both off by
  default, with the visualizer running smoothly on a Fire TV Stick
- Kept TV menus at 60 fps under the ambient glass look
- Blurred the full-screen player's cover once per track on Mobile and Desktop
- Added negotiated high-quality offline downloads and Mobile quality controls
  for streaming and downloads across all tiers
- Fixed offline playback for negotiated download formats across all audio
  containers
- Made Mobile bulk downloads recover finished files after suspension and report
  accurate progress
- Showed an artist's full downloads on Mobile's artist page while offline
- Added Undo toasts for playlist removals, likes, equalizer resets, cleared
  recent searches, deleted downloads and replaced queues
- Added a "Keep My Queue When Tapping a Song" playback setting on Mobile
- Let Play next stack and said where Add to queue puts songs
- Turned Premium Desktop's Add to playlist into a multi-select playlists
  checklist
- Made album names clickable in Premium Desktop track rows
- Let the Premium Desktop volume slider follow the mouse wheel and touchpad
- Enabled trackpad scrolling for Premium Desktop scroll rails
- Redesigned Premium Desktop's settings controls
- Added a configurable recent searches limit to Mobile and Premium Desktop
- Merged Mobile's General settings into a single section and converted option
  dialogs to bottom sheets
- Showed song and playlist cover art in sheets and pickers
- Moved Mobile library top bar actions into an options sheet
- Made the back gesture cancel a batch selection instead of leaving the app
- Fixed "Unknown Album" when opening an album from recent searches
- Kept the listening stats period selector opaque over scrolling lists
- Kept Mobile's undo toast off the full-screen player
- Let Mobile build for iOS with current Xcode
- Included the 5.2.2 fix for repeated server scans after storage errors

---

## 5.2.2

Ariami 5.2.2 is a server-only hotfix for Docker and CLI installations. It
stops a temporary NAS or subdirectory read failure from sending the server
into a repeated full-library scan loop.

### Fixed

- Recheck the exact directory or file that failed before starting another scan
- Keep serving the saved catalogue when an unreadable folder contains known music
- Accept a usable scan when the unreadable folder is unrelated to the music library
- Log the affected storage path so the underlying mount or permission problem is visible

This release does not include new Mobile, TV, Premium Desktop or Desktop Server
app builds. Those remain on 5.2.1.

---

## 5.2.1

Ariami 5.2.1 makes playback and server management more dependable. Premium
Desktop can now cast directly to Chromecast, Mobile can control that cast
through Ariami Connect, and the CLI dashboard has been rebuilt around a clearer
browser-native layout with practical host controls. This release also protects
the library catalogue when music storage temporarily disappears and adds a
round of queue, navigation, search and player polish across the clients.

### Highlights

- Added Chromecast playback to Premium Desktop, including queue handoff,
  recovery, and remote control from Mobile through Ariami Connect.
- Rebuilt the CLI web setup and dashboard with responsive browser-native
  screens, clearer server status, endpoint aliases, IP masking, and owner-only
  start, stop, restart, autostart and reset controls.
- Preserved the existing catalogue when a NAS or music folder is unavailable,
  with honest availability reporting and automatic recovery when storage
  returns.
- Added Play next and Add to queue actions to Recently Played without
  interrupting the current playback session.
- Improved Mobile search, nested back navigation, multi-artist selection, and
  setup readability in light mode.
- Polished Premium Desktop with reshuffling, richer context menus, clickable
  artist and track links, marquee text, and a more natural volume curve.

### Full changes

- Added Chromecast discovery and playback to Premium Desktop
- Let Mobile control an active Premium Desktop Chromecast session through Ariami Connect
- Preserved cast queues across Connect handoffs and recovered from stalled or disconnected receivers
- Fixed Chromecast status parsing and unwanted track auto-advancing
- Rebuilt the CLI setup flow and dashboard around responsive web-native layouts
- Added dashboard controls for server lifecycle, autostart, music-folder changes and reset
- Added server endpoint aliases and optional IP-address masking to the CLI dashboard and Mobile
- Served the CLI web app shell for client-side routes so refreshed dashboard pages keep working
- Preserved cached library data while music storage is missing or unreadable
- Reported storage availability separately from basic server reachability and retried scans after recovery
- Added Play next and Add to queue actions to Recently Played on Mobile and Premium Desktop
- Preserved the active playback queue when revisiting listening history
- Added Standard and Spotify keyboard-layout search modes on Mobile
- Fixed Mobile back swipes on nested artist and album pages
- Added an artist picker when a Mobile track has multiple credited artists
- Improved iOS setup and offline-status contrast in light mode
- Added direct album navigation from Mobile's full player
- Added Chromecast disconnect cleanup and more reliable Cast playback watchdog behaviour on Mobile
- Added Premium Desktop reshuffle controls and queue-aware collection playback actions
- Added context menus to Now Playing artwork, track titles and search results
- Made artist names and track titles clickable across more Premium Desktop playback surfaces
- Added marquee handling for long player text without collapsing its layout
- Applied a perceptual volume curve and removed the redundant active-cast volume control
- Improved Discord pause, resume and stop state handling
- Reduced unnecessary playlist artwork work during startup
- Made rapid search-result removals reliable
- Added pointer cursors to interactive Premium Desktop controls

---

## 5.2.0

Ariami 5.2.0 makes the library feel more complete across every screen. Artists
now have proper destinations with top songs and album credits, artwork can be
corrected once and shared across the household, and Mobile gains practical
genre browsing. Discovery and library maintenance are also more accurate,
while Desktop and TV pick up the same artist-first navigation.

### Highlights

- Added artist pages across Premium Desktop, Mobile and TV, with top songs,
  albums, credited appearances and direct navigation from the player.
- Added editable artist photos that sync through the server, with album and
  embedded-artwork fallbacks when no custom image exists.
- Added genre filtering to Mobile and Premium Desktop, including album genre
  labels, compact long-tail filters and safer per-item genre parsing.
- Added account-synced hidden library items and shared Last.fm discovery keys
  across household clients.
- Improved duplicate revalidation so incremental scans make the same preferred
  choice as a full library rebuild.
- Hardened Discord Rich Presence across Windows and Linux desktop environments,
  with clearer connection and rejection diagnostics.

### Full changes

- Added artist pages to Premium Desktop, Mobile and TV
- Added top songs, albums and appears-on sections to artist pages
- Opened artist pages from full-player credits and library navigation
- Added editable, server-synced artist photos across clients
- Added album and embedded-song artwork fallbacks for artists without a photo
- Added Mobile library genre filtering and safer multi-value genre parsing
- Added Premium Desktop album genre labels and filtering, with long genre lists collapsed behind a compact toggle
- Treated plus signs as genre separators when reading library metadata
- Improved genre-tag discovery and sourced instrumental suggestions from Last.fm tags
- Shared Last.fm API configuration across signed-in household clients
- Stopped Last.fm discovery setup repeatedly prompting for macOS Keychain access
- Added account-synced hiding for library items
- Added persisted Premium Desktop sidebar filter toggles and artist fallback artwork
- Refreshed cached artwork when its source image changes
- Fixed current-period Mobile listening-stat queries
- Made Mobile search navigation behave correctly when the keyboard is open
- Revalidated duplicate mappings during incremental library rebuilds
- Matched incremental duplicate selection to full-scan preference rules
- Added the refreshed web dashboard icon set
- Added configurable Premium Desktop close behavior
- Improved Discord IPC discovery, reconnects and compatibility diagnostics on Windows and Linux

---

## 5.1.5

Ariami 5.1.5 is a reliability release for downloads. Every layer of the
download path — the server's queue, the desktop client and mobile — could hang
forever on a connection that went quiet without ever closing, and each one now
bounds its waits, reclaims the slot, and resumes from where the bytes stopped
instead of starting over. On top of that, every client now agrees on which
album or playlist is playing regardless of which device started it, Discord can
show what you're listening to, and the desktop queue picks up the menus and
drag reordering the library rows already had.

### Highlights
- Downloads no longer stall silently. A connection that stops delivering
  mid-file is failed after 60 seconds and resumed, rather than sitting at a
  frozen progress bar forever.
- Failed desktop downloads now retry themselves, up to three attempts, picking
  up from the partial file instead of restarting from zero.
- The server stops handing out download slots it can never get back, ending the
  permanent "429" that previously needed a restart to clear.
- Album and playlist buttons can show what's playing, Spotify-style, and the
  marker now survives a restart — including for a queue started on another
  device.
- Discord Rich Presence, opt-in, showing the playing track with album art.
- The desktop queue gains per-song right-click actions and multi-select drag
  reordering, and the library sidebar gains hover play buttons.

### Full changes

- Bounded the server's download queue waits and reclaimed slots held by dead connections, ending the permanent 429 that needed a restart to clear
- Stopped desktop downloads hanging forever on a connection that goes silent mid-transfer
- Capped desktop download memory when a fast connection outruns a slow disk
- Retried failed desktop downloads automatically, resuming from the partial file rather than restarting
- Backed off properly when the server is busy, instead of every queued track retrying at once
- Stopped desktop and mobile retrying downloads that can never succeed, such as songs deleted from the library
- Bounded every wait in mobile downloads, so a half-open connection fails and resumes instead of holding its slot
- Fixed mobile download slots leaking, which could wedge the queue with no free slots until the app restarted
- Made mobile download resumes verify the file has not changed underneath them
- Published the playing album or playlist from mobile, so other devices show what a phone started
- Showed the playing album and playlist in the mobile library
- Added an optional Spotify-style Play/Pause and live shuffle on album and playlist buttons, off by default
- Kept the playing-collection marker across a restart, and after playing a single track from inside a collection
- Added opt-in Discord Rich Presence, showing the playing track as "Listening to Ariami" with album art
- Added right-click actions and multi-select drag reordering to the desktop queue
- Added hover play buttons and queue menus to the sidebar's album, playlist and All Songs tiles
- Hover-highlighted album and playlist tiles in the library sidebar
- Queued a collection by shift- or cmd-clicking any Play control
- Stopped the playing bars hitching once a second, and cross-faded them between playing and paused
- Fixed the Linux app segfaulting on quit, which made a successful update look like a crash

---

## 5.1.0

Ariami 5.1.0 is the Ariami Connect release. 5.0.0 shipped Connect as a first
version; this one takes it apart and rebuilds it to survive real households —
devices that sleep, drop off Wi-Fi, get force-quit, or run three different
Ariami versions at once. Alongside that, the premium desktop player picks up
the library tools it was missing: an All Songs view, multi-select, and sidebar
search.

### Highlights
- Ariami Connect is now version-negotiated per peer, so a phone on 5.1.0 and a
  TV still on 5.0.0 agree on what they can ask of each other instead of
  guessing.
- Connect ownership is fenced and revision-safe — handoffs no longer race,
  stale devices can't reclaim a queue they've lost, and playback continues when
  the controlling client exits.
- Connect commands are bounded and reliably delivered rather than fire-and-forget.
- The desktop player gains an All Songs view, multi-select with queue and
  playlist actions, and sidebar library search.
- Song likes are now available from the overflow menu on both desktop and mobile.
- Albums whose tracks were scattered across inconsistent tags are grouped back
  into one album.

### Full changes

- Negotiated the Ariami Connect protocol version per peer, so mixed-version households agree on a common command set
- Advertised per-client Connect command capabilities so controllers only offer what the target can actually do
- Split Connect queue and progress state so a progress tick no longer republishes the whole queue
- Made Connect handoffs revision-safe, ending races where two devices both believed they held the queue
- Fenced stale Connect ownership work so a device that lost ownership stops acting on it
- Bounded and reliably delivered Connect commands instead of dropping them silently
- Hardened the Connect transport
- Made Connect failover safe, and resumed playback after owner loss
- Continued Connect playback when the controlling client exits
- Kept the Connect owner audible across foreground resumes
- Kept Connect controllers uninterrupted while another device is being driven
- Made Ariami Connect say which device is which, instead of showing anonymous entries
- Hardened Connect queue ownership across desktop, mobile and TV
- Sent single-song queue additions to the active Connect device rather than the local queue
- Cleared the active Connect device's queue from the desktop controller
- Prevented cleared queues from returning
- Kept mobile handoffs playing
- Mirrored Connect playback in the mobile notification
- Held the requested Cast volume until the receiver confirms it
- Measured and characterized Connect with a fixture-backed baseline before hardening it
- Documented Ariami Connect in one place
- Added an All Songs view and multi-select to the desktop player
- Added Premium sidebar library search
- Added queue and playlist actions to library multi-select on mobile
- Made the multi-select tick visible on every theme
- Added song like menu actions to desktop and mobile
- Remembered the Premium desktop window state across restarts
- Hid the batch Download action when this machine hosts the library
- Grouped tag-scattered compilations into one album
- Reduced playback progress UI work
- Advertised the port clients can actually reach
- Hardened Docker port and endpoint discovery, and clarified custom-port mappings
- Bundled JACK in the Linux AppImage and fixed its desktop library compatibility
- Shipped a thank-you note inside the desktop disk image
- Stopped CI rebuilding the desktop on every push

---

## 5.0.0

Ariami 5.0.0 is the largest release yet. It makes Ariami feel genuinely connected across devices with shared playback, synced statistics, pins, profile pictures, and playlist edits, then builds a whole listening-history experience on top of it — credited artists, period views, Recently Played, offline caching, and Spotify history imports. Mobile gains a graphic equalizer, gapless playback, and a proper tablet layout, the server gains zero-config LAN discovery and a serious security pass, and the CLI becomes something you can genuinely run headless or in Docker.

There is an enormous amount packed into this one, and I hope both listening and self-hosting feel better than ever! :D

### Highlights

- Added Ariami Connect for transferring, mirroring, and controlling playback across signed-in clients, with device renaming, ghost-device eviction, atomic queue clearing, and far more reliable handoffs.
- Overhauled listening statistics with server-derived credited-artist rollups, a day/week/month/year period selector, uncapped lists, offline caching and outbox overlays, and a Recently Played history screen.
- Added Spotify Extended Streaming History imports from the CLI web dashboard and the Desktop app, with match previews, import status reporting, and source-scoped removal.
- Added a graphic equalizer with Android and iOS support, plus gapless mobile playback.
- Optimized the mobile app for tablets with an extended sidebar, docked now-playing card, and landscape full player.
- Added zero-configuration LAN server discovery over UDP beacons and mDNS/DNS-SD.
- Completed a security hardening pass across the server, CLI, and mobile, including gated first-owner registration and hardened request handling.
- Made library scanning, metadata extraction, and playlist detection survive large, messy libraries, with M3U import and an auto-import/suggestion workflow.
- Added a shared search engine with tiered ranking, diacritic folding, transliteration, and keyboard-layout correction.
- Added Ariami TV license activation with a server-side license relay.
- Added complete CLI Docker packaging, multi-arch GHCR publishing, and per-package documentation for Core, CLI, Desktop, and Mobile.
- Overhauled the headless CLI experience with clearer startup details, new server flags, a real health-checking status command, and better diagnostics.
- Added automated CLI release archives for Linux x64, Raspberry Pi arm64, macOS arm64, and Windows x64, including a Windows launcher and startup coverage.
- Unified Ariami Connect and Google Cast into one responsive playback-output chooser across the mobile full player and mini player.

### Full changes

- Fixed the mobile tab back gesture collapsing two navigation levels at once and exiting the app instead of returning to the library
- Fixed CLI rescan tracking, music folder validation, and mobile catalog recovery when sync tokens are stale
- Fixed album tracks being dropped as playlist duplicates while keeping generated playlist copies deduplicated
- Added Ariami Connect playback transfers, remote queue selection, and playback control across signed-in clients
- Added live remote playback mirroring for the current song, queue, progress, play state, shuffle, and repeat controls
- Fixed Connect state recovery after reconnects and server restarts so clients no longer remained stuck on stale playback
- Fixed repeated Connect handoffs drifting in position or missing the first playback update after a transfer
- Added automatic Connect playback failover to the most recent controller when the active player disconnects, while allowing quick reconnects to reclaim the session safely
- Fixed repeat-one carrying across explicit Connect skips, queue selections, and remote play requests
- Unified Ariami Connect and Google Cast into one mobile playback-output chooser and removed duplicated player and settings controls
- Allowed an account to remain signed in on multiple distinct devices while replacing stale sessions from the same installation
- Bound stream tickets to their requested quality so concurrent clients could not reuse a ticket for a different stream profile
- Added account-wide listening statistics with durable offline event queues, idempotent server rollups, live refreshes, account isolation, and backup import compatibility
- Synced pinned albums and playlists per account with live updates while preserving offline fallback data
- Added server-synced JPEG and PNG profile pictures that can be uploaded, changed, or removed from the mobile profile screen
- Added per-account server playlist renaming, reordering, adding, and removing as non-destructive edits that survive library rescans
- Synced imported mobile playlist copies with server edits in both directions and queued offline changes for replay after reconnecting
- Fixed mobile playlist edits loading during startup, reconnects, manual refreshes, and live update notifications
- Added Remove from Playlist to each playlist song's overflow menu as an alternative to swiping
- Added a unified CLI startup summary with dashboard and network addresses, data and music paths, authentication state, and security guidance
- Added `--no-browser`, `--verbose`, and persisted `--host` CLI start options plus `ARIAMI_DATA_DIR` for relocating server data
- Upgraded `ariami_cli status` into a health check with PID, uptime, live reachability, build mismatch detection, and data and backup details
- Fixed headless first-run prompts at end-of-input, graceful shutdowns that could leave the process alive, and hidden shutdown messages during setup
- Improved CLI startup and usage errors with actionable stderr output, optional stack traces, and correct usage exit codes
- Added a headless-server guide covering SSH setup, backups, updates, systemd, security, and manual checks
- Added a release workflow that builds and verifies CLI archives for Linux x64, Raspberry Pi arm64, macOS arm64, and Windows x64
- Added a Windows CLI launcher and expanded setup instructions for each supported platform
- Fixed the CLI crashing at startup on Windows when it tried to watch an unsupported termination signal
- Added a multi-stage CLI Docker image, Docker Compose configuration, persistent data volume, health check, and server-mode process handling
- Added zero-configuration host networking for CLI containers on Linux
- Added `ARIAMI_ADVERTISED_HOST`, `ARIAMI_ADVERTISED_LAN_HOST`, and `ARIAMI_ADVERTISED_TAILSCALE_HOST` overrides so container pairing advertises reachable addresses
- Made the setup wizard detect containers, complete setup without an unavailable background transition, and explain container networking on the Tailscale step
- Fixed offline downloads vanishing when screens opened during startup before the restored queue was broadcast
- Added a graphic equalizer to mobile with 9 built-in presets, user-saved presets, a frequency-response curve, and native Android and iOS support
- Fixed iOS playback hanging forever with the equalizer pipeline by scoping audio effects per platform
- Added gapless mobile playback
- Hardened library scanning and tagging for large messy libraries, surviving unreadable directories, dead scanner isolates, and formats `dart_tags` cannot parse
- Added zero-configuration LAN server discovery via a UDP beacon and an mDNS/DNS-SD advertiser, with a matching client browser
- Synced client-created playlists and custom playlist cover photos across an account's devices
- Fixed iOS streaming over Tailscale by exempting cleartext HTTP from App Transport Security
- Removed ghost devices from Ariami Connect with protocol-level WebSocket pings and timeouts on relayed commands
- Made the CLI exit quietly when its output pipe closes early instead of crashing on a broken pipe
- Updated the app icon with new Ariami artwork across mobile, desktop, and the README
- Regenerated the mobile wordmark masks from the new icon artwork
- Added renameable device names synced through the server so Connect no longer lists identical devices
- Improved download reliability with background continuation, stall fixes, and sturdier download jobs
- Added smarter playlist detection with additive folders, M3U/M3U8 import, and a suggestion approval workflow
- Fixed duplicate-quality ties so the surviving song ID is deterministic across filesystems
- Added a shared search engine in core with tiered ranking, diacritic folding, Cyrillic transliteration, and QWERTY/ЙЦУКЕН layout correction, adopted by mobile search
- Exposed engine matching for order-preserving find-in-page style filters
- Removed the white border from the Ariami app icon and regenerated the launcher icons
- Added tap-the-downloaded-tick to remove a playlist or album's downloads on mobile
- Added automatic import of high-confidence playlist folders while keeping medium-confidence ones as suggestions
- Hardened the mobile setup flow and added an owner-controlled sign-in account picker with dashboard toggles
- Counted direct-from-disk playback in server stream accounting with delivery-typed stream tickets
- Fixed the mobile playlist downloaded tick counting stale entries with no library match
- Added a server-side credited-artist stats derivation layer with rebuildable rollups and day/period/artists/albums endpoints
- Added credited-artist and period listening stats to mobile with a floating day/week/month/year selector
- Unified mobile stats tracking onto the shared core engine and added playback source context to listening events
- Completed a security hardening pass across server, CLI, and mobile covering first-owner registration, rate limiting, request logging, file permissions, body caps, CORS, and container privileges
- Polished Desktop setup onboarding with contextual help on every step and a warmer welcome
- Added a TV account-picker toggle to the Desktop dashboard Users tab
- Improved CLI onboarding guidance
- Made mobile server disconnect reset cleanly into offline mode and removed the dedicated Server Offline screen
- Added a Cooler Downloads mode and serialized post-download artwork extraction to reduce device heat during bulk downloads
- Refined mobile playlist reordering
- Added live aggregate progress rings and cancellation state to mobile album and playlist download buttons
- Added Ariami TV license activation and a server license relay usable from mobile, Desktop, and the CLI web dashboard
- Softened the TV license card's stored-license copy
- Improved streaming and sync performance on Tailscale paths with progressive cold transcodes, gzipped API responses, at-least-once Connect delivery, and a pooled keep-alive mobile HTTP client
- Synced Liked Songs across devices through the shared account playlist contract
- Fixed Unicode metadata and recovered embedded JPEG and PNG artwork missed by `dart_tags`
- Hardened cross-format metadata importing with deterministic tag precedence, bounded parser inputs, and ffprobe/ffmpeg artwork fallbacks
- Protected queue swipe-removal with an undo toast and allowed queue edits over Ariami Connect
- Added the Ariami privacy policy
- Improved dynamic artwork theming so small accent details cannot dominate the UI
- Set the Ariami Mobile Android package name to `app.ariami.mobile`
- Fixed playlist bulk downloads pulling in songs from playlists not present in the mobile library
- Opened the mobile listening stats view on today's period by default
- Synced the themed listening stats period selector
- Repaired missing album metadata in mobile stats and download records
- Fixed the Sonic submodule not being fetched in CLI artifact builds
- Hardened license server test startup against parallel CI port claims
- Improved remote playback sync and made ranged original-quality downloads resumable with ETag and If-Range
- Fixed current-year listening stats totals dropping imported baseline hours
- Added a tappable playtime units toggle with a first-run hint to listening stats
- Hid uncounted listens from stat rankings while preserving partial listening in aggregate playtime
- Allowed playlists to share display names by keying identity on server IDs and import mappings
- Fixed nondeterministic streaming stats widget tests by seeding preferences
- Fixed missing mobile artwork fallbacks for sparse and stale listening-stat identities
- Kept CLI and Desktop scan results visible until the user explicitly continues, with exact attempted-file counts
- Clarified CLI and Desktop scan completion guidance for the new manual flow
- Moved the Desktop library scan ahead of owner account setup
- Fixed unreliable disconnect-server navigation by navigating on confirm and capping the server notify at 3s
- Added a Desktop notification banner when a newer release is available
- Optimized the mobile app for tablets with an extended sidebar, docked now-playing card, landscape full player, and width-capped sheets and settings
- Fixed mobile Connect refresh after app resume
- Added a fallback to the downloaded copy when stream startup stalls
- Cached listening stats per account and server for offline viewing
- Stabilized the owner bootstrap server test against dormant CI VPN and virtual adapters
- Added a mobile Recently Played history screen with deduplicated history, collapsible days, and per-day queue actions
- Changed Clear Queue to keep Now Playing and its position, locally and on an active Connect device
- Made Connect queue clearing atomic with a single `clear_queue` command
- Prevented Connect startup playback races so a pre-welcome phone play wins the session
- Kept mirrored queue identity stable across Connect broadcasts to stop queue rows flickering
- Dropped the redundant output button from the tablet sidebar now-playing card
- Made the stats PLAYTIME and AVG DAILY metrics cycle through hours, minutes, and compact minutes with a remembered unit
- Removed CocoaPods integration from the macOS project
- Ignored Gradle caches repo-wide
- Upgraded dependencies within existing constraints
- Bumped CI Flutter to 3.44.6
- Disabled Jetifier in the mobile Android build
- Deflaked the endpoint discovery test by awaiting the initial probe
- Modularised the streaming stats screen into a focused stats/ feature folder
- Fixed endpoint test cross-contamination from the singleton server's retained discovery callback
- Modularised Core auth and admin handlers into focused auth, admin, and media-ticket modules
- Modularized the CLI dashboard screen into auth, library, refresh, and user modules
- Modularized the listening stats store into schema, ingestion, rollup, and read modules
- Modularized the core metadata extractor into parsing, probe, and artwork part files
- Modularized the mobile playback manager, extracting Connect coordination and lifecycle wiring
- Eliminated the server info endpoint port race by recording the OS-assigned port
- Modularised the mobile API models into focused part files
- Modularised the LibraryManager catalog into focused part files
- Modularised the mobile playlist detail screen into lifecycle, resolution, action, and offline-copy modules
- Showed full listening stats lists instead of capping at 20/50, with `limit=0` support on the server endpoints
- Sped up uncapped listening stats views with lazy list building, memoized credited-artist matching, and instant cached snapshots
- Added auto-skip for queue entries deleted from the server library, with `410 SONG_NOT_FOUND` on stream tickets
- Gated web dashboard owner panels on the signed-in role so non-admin sessions stop collecting 403s
- Added Settings > Downloads > Clean Up Playlists to sweep ghost entries for songs deleted from the server
- Fixed offline library startup on mobile data by treating unconfirmed connections as offline
- Removed CocoaPods from the iOS project in favour of SPM only
- Added an offline outbox overlay so pending plays appear immediately in period listening stats
- Added Spotify Extended Streaming History imports from the CLI web dashboard and the Desktop server app
- Improved Spotify history matching by normalizing title and artist variants and rejecting unsafe matches
- Eliminated Core test port races with atomic OS-assigned port binding
- Bumped to 5.0.0 and added a multi-arch GHCR Docker publish workflow
- Fixed the Docker workflow not fetching submodules, leaving the Sonic source missing
- Fixed Spotify import 1970 timestamps and computed avg daily from distinct active listening days
- Updated the README with expanded client features and corrected session and stats accuracy
- Added per-package documentation for Core, CLI, Desktop, and Mobile
- Ignored Obsidian workspace config
- Fixed mobile cover art leading audio after rapid skips by serializing overlapping song loads
- Fixed mobile library sync stranding rows when the catalog changed mid-bootstrap
- Added Spotify stats removal to the Desktop dashboard
- Added Spotify stats removal to the CLI web dashboard
- Added a Spotify import status line reporting play count, last import, and history span beside the import actions on both dashboards
- Documented listening stats and the Spotify import lifecycle in Core's LISTENING_STATS.md
- Evicted Connect peers whose socket died without a close event by tracking last-seen and sweeping stale peers
- Made mobile Recently Played usable on a years-long history with indexed lookups and lazy day building

---

## 4.4.0

Ariami 4.4.0 is the biggest reliability and polish release so far, with 100+ commits focused on setup, security, Raspberry Pi performance, downloads/offline playback, queue reliability, mobile polish, CI/release builds, start-on-boot, and safe reset tools.

I hope people who use this new version can feel the difference in how much work has gone into making it as good as possible! :D

### Highlights
- Easier pairing with LAN/Tailscale address handling, manual server entry, QR invite tokens, and desktop-generated invite codes.
- Hardened auth and registration flow.
- Major download/offline reliability improvements, including native background downloads and better resume behavior.
- Improved queue behavior, repeat handling, swipe-to-queue, and playback controls.
- Raspberry Pi and Sonic transcoding improvements.
- Mobile UI polish across bottom sheets, mini-player spacing, search, downloads, and CLI mobile dashboard.
- Added CI checks, Android APK release builds, Desktop/CLI start-on-boot, and safe reset/factory reset tools.

### Full changes

- Excluded the dashboard from mobile client counts and softened QR auth error messaging
- Advertised both LAN and Tailscale addresses for mobile pairing across the dashboards and CLI web UI, fixing Tailscale being preferred on the same LAN
- Improved mobile download resume reliability
- Improved mobile download reliability with native background download support
- Fixed mobile downloads and stream warmup
- Fixed Raspberry Pi playback performance
- Added a /docs folder and Raspberry Pi 3 performance findings from real-world usage
- Fixed the Pi download job and catalog cleanup
- Added Raspberry Pi optimisations
- Updated the Sonic transcoding integration
- Tuned transcode concurrency per platform
- Improved full player queue and cast controls
- Consume one-shot queue entries after playback
- Added swipe-to-queue across song lists
- Unified bottom sheet design with mini-player awareness
- Grayed out the delete button in download settings when no songs are downloaded
- Grouped the downloads screen by album and virtualized the lists
- Fixed downloads summary percentage and active count
- Migrated add-to-playlist sheets to bottom sheets and added undo to the confirmation toast
- Fixed playback stats after lifecycle checkpoint
- Fixed the queue swipe popup
- Fixed CLI library scanning
- Fixed download lag for singles
- Polished startup screens
- Stopped tracking iOS SwiftPM resolution files
- Updated Flutter dependencies
- Fixed macOS desktop quit and shutdown races
- Fixed real-time download badges on album, playlist, and search screens
- Aligned playlist download with album action row placement
- Added a per-track overflow menu to playlist detail songs
- Auto-refresh Tailscale/LAN endpoints when the network changes after server start
- Added repeat-all wrap-around to the Now Playing carousel and previous skip
- Fixed song title truncation in the marquee and metadata extraction
- Moved playlist edit and delete actions into an action bar bottom sheet
- Resolved cross-platform safe-area spacing and bottom sheet overlaps on iOS
- Updated dependencies
- Fixed the destructive server disconnect reset flow
- Disabled the playlist download button when the playlist is empty
- Implemented multi-select and batch downloads with a robust local fallback
- Made the batch download bar animate smoothly when dismissed
- Prevented a cover art scrolling loop and visual flash on queue shuffle
- Added a disconnect server button to the login screen
- Wipe all local data on server disconnect
- Made full player skip controls respond to rapid taps
- Fixed queue confirmation toast spacing above the mini player when the keyboard is open
- Implemented library catalog integrity and sync resilience fixes
- Improved the CLI setup flow for headless servers
- Preserve library scroll position when closing the full player
- Show the Disconnect Server option on Connection Status while offline
- Added manual server address refresh across dashboards
- Preserve library scroll position during background refreshes
- Hardened unauthenticated server access
- Secured mobile registration with QR invite tokens
- Fixed macOS desktop quit hang on Cmd+Q and dock quit
- Fixed critical mobile search UX issues
- Fixed CLI web owner auth handoff
- Fixed playlist duplication on backup reimport
- Reorganized the desktop and CLI dashboards into intent-based tabs
- Removed snackbars in favor of less intrusive confirmations
- Stabilized the global download bar for multi-song batches
- Handle already-downloaded items in library batch download
- Replaced album and playlist track popup menus with bottom sheets
- Fixed the CLI web dashboard back arrow loop after setup
- Open the setup browser only after the HTTP server is listening
- Improved Chromecast metadata and notification handoff
- Moved the Now Playing overflow menu to the bottom toolbar
- Fixed the queue reorder drop target for the now playing row
- Added automatic port fallback when 8080 is busy
- Reserve library scroll space for the batch download bar on mobile
- Modularised the library controller, dashboard screen, playlist service, and server runner into focused part files
- Updated tests for hardened auth and the current mobile UI
- Fixed the CLI web build pulling native SQLite FFI
- Updated the Sonic streaming transcoder
- Fixed Pi CLI native bundle packaging
- Publish transcoded cache files atomically
- Added CI checks and fixed CI dependency setup and test failures
- Added Android APK release builds
- Clarified the setup flow and required owner account step across the docs
- Keep the mini player anchored when the keyboard opens
- Added a desktop-style user management dashboard to the CLI
- Hide the Disconnect Server button when the keyboard is open
- Preserve downloaded library items as offline copies
- Improved streamed artwork quality
- Added manual server entry and desktop-generated invite codes for pairing without a QR scan
- Allow a second-device login to take over instead of being blocked
- Fixed a song not playing after adding it to an empty queue
- Fixed CLI connect screen overflow
- Keep the dashboard QR page open when clients are connected
- Fixed the search keyboard gap without hiding the mini player
- Improved mobile search typo tolerance
- Fixed repeat-mode track selection and boundary skips
- Cache the profile image in memory and pre-warm it on boot to stop avatar flicker
- Keep download checkmarks across LAN/Tailscale route switches
- Sped up startup by deferring service init and showing the cached library first
- Fixed downloaded songs not playing on first tap offline
- Silence playback when media volume is muted and unsilence it when raised
- Made the CLI web UI mobile-friendly and fixed pairing-code copy
- Added a Material You themed (monochrome) launcher icon
- Fixed same-name artists splitting on invisible tag characters
- Route queue tap, remove, and clear actions through PlaybackManager
- Reduced queue row flicker on queue updates
- Re-link downloads when album IDs change under metadata normalization
- Stopped queue confirmation toasts from bouncing in the mobile app
- Repaired UTF-8 artist names mangled by truncated ID3v1 tags
- Fixed mobile backup import/export detection
- Fixed YouTube channel album artists in library metadata
- Improved background streaming stats accuracy
- Fixed Android Bluetooth media controls by configuring audio session focus
- Fixed desktop app icons for Windows and Linux
- Simplified Ariami CLI setup output
- Fixed the Android back gesture popping the nested route under the full-screen player
- Added start-on-boot to Desktop and CLI, and fixed the CLI owner-state probe error
- Added Reset Ariami to Desktop and CLI with a safe, music-preserving deleter
- Delete SQLite WAL sidecars during reset so the catalog can be recreated
- Disabled the Chromecast button when offline in mobile players
- Showed the "Added to queue" confirmation for album, playlist, and per-song add-to-queue actions that were previously silent

---

## 4.3.0

- Fixed artist stats double-counting after library moves and imports
- Remap stale song IDs during import and library sync, with auto-healing of playlists and stats after every sync
- Overhauled listening statistics tracking — switched from wall-clock timers to position-based tracking, with debounced DB writes, app-lifecycle flushing, and seek-gating
- Changed library mixed view sorting from last-opened to last-played
- Added search bar when adding songs to playlists
- Added undo snackbar for remove-from-recent and corrected bottom-chrome spacing

---

## 4.2.0

- Fetch Sonic binary via git submodule in CI Pi release workflow
- Handle interrupted downloads with recovery controls on reconnect
- Prompt user before resuming interrupted downloads after reconnect
- Fixed reconnect on app resume and deduplicated restore attempts
- Bundle Sonic in Pi CLI releases and tuned download concurrency limits for Raspberry Pi 5
- Redesigned all settings screens to a modern flat layout with updated typography and a profile header
- Used square corners for library list view tiles for consistency with the grid view
- Stopped the library refresh loop when bootstrap sync is not yet ready
- Added an actionable Profile hub with View Profile navigation
- Implemented a dynamic global theming system with light/dark mode, preset colors, custom colors, and cover art theming
- Applied global theming to the Settings screen and all sub-widgets
- Added horizontal swipe to skip tracks on the mini player
- Prevented redundant artwork network requests by checking local cached files first
- Replaced back button with a Lucide icon
- Implemented static cover art theming option
- Removed the menu button from the main player view
- Reworked the appearance system and polished player and settings UX
- Infer track numbers from common numeric filename prefixes when metadata tags are missing
- Auto-heal mobile album sync mismatches by triggering a fresh bootstrap when local track counts are stale
- Used folder structure as the source of truth for downloaded music classification and fixed playlist/album grouping regressions
- Applied dynamic theming to the Streaming Quality settings screen
- Added an indicator showing which song is driving the current dynamic theme
- Grayed out download icons for songs that are already being downloaded
- Improved animations in the main player and mini player
- Refactored download_manager.dart with added test coverage
- Split PlaybackManager into focused part files without behavior changes
- Split album detail screen into reusable album widgets
- Refactored library_sync_database.dart
- Added user management to the dashboard with a safe account deletion flow
- Upgraded GitHub Actions workflows to v6 runtimes and removed unused CI jobs
- Added user deletion to the Registered Users panel with mobile session invalidation
- Fixed library deletion not actually removing the library from disk
- Enforced a strict song-only cache size limit and decoupled artwork storage from the cache cap
- Reset theme on logout and isolated playback state and pinned items per user
- Added a per-user download and transcode activity board to the desktop and CLI dashboards
- Added local profile image support
- Fixed animation regressions in the main player
- Fixed seek bar position resetting when resuming playback after scrubbing
- Applied dynamic theming to the queue player screen
- Prevented bottom sheet action buttons from being clipped by the mini player and navigation bar
- Removed the download button from search results
- Deduplicated song results that appeared across playlist and source variants
- Hardened player and playlist swipe gestures to prevent accidental track skips
- Replaced the search overflow popup with a bottom sheet and removed the Download action
- Showed Downloaded badge on already-downloaded songs in the options menu
- Disabled "Fast Downloads (Original)" when download quality is set to Medium or Low to avoid conflicting settings

## 4.1.0

- Integrated FFI-based transcoder for improved performance and reliability
- Tuned download pipeline for better throughput and resource usage
- Fixed QR screen redirecting when only the CLI dashboard is connected
- Added client type tracking to distinguish dashboard vs mobile clients in WebSocket connections
- Stats endpoint now reports mobile client count separately from total connections
- Fixed interrupted downloads handling: active/pending downloads now pause cleanly on connection loss or app closure, with recovery controls and auto-resume preference support
- Added reconnect recovery prompt in Downloads so interrupted items can be resumed explicitly after connection is restored
- Fixed resume reconnection flow by triggering immediate reconnect on app resume and deduplicating concurrent restore attempts

## 4.0.0

- Major internal refactoring: split the HTTP server, library manager, and transcoding service into focused part files for maintainability
- Refactored the CLI dashboard screen and desktop dashboard into modular widgets, models, and services
- Refactored the mobile downloads screen into a controller/state/widget structure
- Fixed a long-standing bug with playlist timestamps not being set correctly
- Added Chromecast support: cast music to any Chromecast device on your network
- Chromecast: added volume control overlay on the artwork
- Chromecast: fixed next song not playing on track completion while casting
- Chromecast: fixed music continuing to play after the app is closed during a cast session
- Chromecast: improved handoff and resume reliability for edge cases
- Removed the unnecessary snackbar confirmation on Chromecast connect
- Redesigned the mobile app with a modern, Spotify-inspired layout
- Main player now uses Lucide icons and a cleaner layout
- Queue viewer updated with Lucide icons and shows the currently playing track at the top
- Artwork in the main player is now swipeable to skip tracks
- Added a Chromecast button to the mini player showing connected state
- Duration display now shows hours and minutes instead of minutes only for long playlists and albums
- Library sync is now v2-only; removed legacy `/api/library` reads
- Fixed v2 playlist sync identity and duration propagation
- Fixed v2 bootstrap refresh and legacy playlist backfill detection
- Fixed albums being split when track-level artist tags vary
- Improved song duration extraction: durations are now parsed during scan (preferring Dart MP3 parsing before ffprobe)
- Improved mobile download performance for large libraries
- Added pin-to-top support for albums and playlists in the library view
- Artwork is now cached from downloaded files instead of HTTP requests
- Fixed offline thumbnail loading from downloaded files
- Fixed online thumbnail loading after cache migration
- Fixed manual offline mode not persisting across app restarts
- Added reconnect trigger from library pull-to-refresh, with a shared manual-offline helper
- Fixed album detail hero artwork not being full width on mobile
- Fixed artwork letterboxing and playlist collage seams on mobile
- Fixed gap appearing between the mini player and keyboard when the IME is open
- Fixed extra bottom padding in the full-player overflow menu
- Fixed connected devices table not expanding to full card width on desktop
- Flutter updated to 3.41 with mobile compatibility fixes
- Added a RESET.md guide for resetting Ariami to a clean state
- Fixed CLI dashboard auth so logged-in dashboard sessions no longer block QR/mobile login for the same account.

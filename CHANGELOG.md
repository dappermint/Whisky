# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Native macOS Steam compatibility tools are now a single toggle in Settings
  (and a simplified File menu) that works without an administrator password or
  freezing Steam updates. Whisky installs compatibility tools directly into
  Steam's user-writable `Steam.AppBundle/Steam/Contents/MacOS/compatibilitytools.d`
  folder, syncs `package/*.installed` verification manifests instead of writing
  `steam.cfg` (migrating existing Whisky-only `steam.cfg` files automatically),
  seeds the default global `CompatToolMapping` entry in `config.vdf` when absent,
  and automatically re-applies across Steam self-updates.
- DLSS frame generation can be set per program, beside the Metal 4 override in a
  program's graphics overrides. It is the setting most likely to be right for one
  title and wrong for the next: a title that ships DLSS-G and holds is worth the
  frames, and one that deadlocks is not, and neither answer should decide it for
  every game in the bottle.
- The macOS Steam overlay can be put into a game's process, behind
  `WHISKY_STEAM_OVERLAY=1 %command%` in the game's Steam launch options. The
  received answer is that the overlay cannot work here, because the client
  injects a dylib into a native process and a Windows game is not one. The game
  is not, but the process running it is, and that process presents through a
  `CAMetalLayer`, which is what the overlay hooks. Injected into a Wine process
  running a DXVK swapchain it loads, reads the app id the client already set,
  and reports `Hooking _MTLCommandBuffer::presentDrawable:`. The missing piece
  was only ever `DYLD_INSERT_LIBRARIES`, which the client carries under a name
  dyld does not strip and expects whatever it launched to restore. It is not a
  default: with D3DMetal's Metal 4 backend the overlay's hook of
  `AGXG17GFamilyCommandBuffer::commit` leaves command buffers failing with
  `MTL4CommandQueueErrorDomain error 1` on an `MTL3On4CommandBuffer`, which
  cost Ready or Not a flashing screen, a black one and then a crash. Shift+tab
  does not reach it either.
- A game the macOS Steam client launches now runs under a helper that stands in
  for the client inside the bottle, and the game is the helper's child the way
  it is Proton's `steam.exe` stub's child on Linux. Several of the things a game
  asks before it will use the Steamworks API do not go through that API, so the
  bridge to the macOS client cannot answer any of them: whether the process in
  `ActiveProcess\pid` is alive, whether a window of class `vguiPopupWindow`
  exists, what `SteamPath` and `ValvePlatformMutex` are, and whether anything
  answers Steam's DRM start handshake. Helldivers 2 read its own Steam ID
  through a healthy bridge and then span its callback loop without ever
  requesting an auth ticket, which is what a game that has decided Steam is
  absent does. Being the parent is what makes the rest work: the environment the
  helper sets is inherited, a game that asks Steam to relaunch it gets
  relaunched in place, a title Steam hands a launcher URL rather than an
  executable goes through the shell, and the helper exits when the game does
  rather than outliving the session. It runs from the app bundle, writes nothing
  into a prefix, and starts only when the environment names a Steam session.
- The prefix is told where Steam is, who is signed in, and what the client's UI
  language is before a game the client launched starts. `steam_api` prefers the
  registry and falls back to resolving `steamclient64.dll` against `SteamPath`,
  and a clean bottle gave it nothing to fall back to; `ActiveUser` is read from
  the macOS client's own login list; the language and the app's installed and
  running state are filled in by `lsteamclient`, through an export that has
  shipped in the runtime all along and that nothing called. XBox Game Studios
  titles are told `GamingRepair` already succeeded, which is about twenty
  seconds of a game looking hung that they otherwise spend on a repair that
  cannot work here. Values the bottle's own Windows client wrote are left alone.
- `steam://` URLs opened inside a bottle reach the macOS client. Wine hands a
  scheme it does not recognise to `/usr/bin/open`, so the handler is two
  registry values. Bottles with their own Windows client keep pointing at it.
- Metal 4 can be turned off for one program while the bottle keeps it. D3DMetal
  only takes that command encoding path for D3D12 devices, and a queue fence
  there does not always signal: Helldivers 2 waits on three, finds one stuck
  exactly one signal behind, retries four times and then dereferences null on
  its renderer thread. Turning the whole bottle back is the wrong trade for one
  title, so this is a per-program setting, and the game ships with it off.
- A menu item turns compatibility tools on in the macOS Steam client, and
  another puts Steam back. Both quit Steam first, because the files being
  replaced are the ones it has open and it rewrites its own configuration on
  exit. Turning it on says what it costs before doing it: the client stops
  updating itself, since the check that would undo the change is the same one
  that keeps it. Applying again after a Steam update repairs whatever the update
  reverted, and a client that has changed too much to recognise is reported
  rather than patched.
- Whisky can make compatibility tools usable in the macOS Steam client, and put
  it back. Valve builds the whole compatibility manager for macOS and then
  switches it off with a string compare, and hides its Compatibility settings
  behind the same question in JavaScript, so three edits are needed: the compare
  in the client, the check in the interface bundle, and a `steam.cfg` beside the
  client, without which the client verifies its own executables at startup and
  undoes the other two within one launch. `SteamClientPatch` reports what state
  the client is in, applies whatever is missing, and reverts. Nothing hunts for
  a fixed offset: the compare is found by the shape of the code around it, so a
  Steam update moves it without breaking this, and anything that no longer
  matches is reported rather than patched.
- Whisky can start and stop the macOS Steam client itself, which it has to be
  able to do for two reasons that come from the client rather than from choice:
  it only looks for compatibility tools in directories named by
  `STEAM_EXTRA_COMPAT_TOOLS_PATHS`, and its interface only accepts changes when
  it was started with a debugging argument. The binary started is the downloaded
  client rather than the one in Applications, because that one is a bootstrapper
  that re-execs the real client and neither an environment nor an argument list
  survives the hop.
- `whisky steam-compat-run` runs a game the macOS Steam client hands over
  through the compatibility tool. It runs the executable directly in the bottle
  rather than through the bottle's own Steam client, because Steam already
  launched it and a second client would hand the game the wrong one, and it
  stays in the foreground until the game exits, because Steam treats the process
  it spawned as the game. Everything Steam named in the environment is passed
  through, since that is how a game finds the client it belongs to.
- Whisky can present itself to the macOS Steam client as a compatibility tool,
  the shape that client already knows how to drive: it picks a tool for a title,
  runs the tool's command line with the game's executable appended, and hands it
  an environment describing where the game and its prefix live. A game launched
  that way belongs to Steam the way a native one does, which is what the overlay
  and the Steam API need and what a launch started behind Steam's back cannot
  have. `SteamCompatTool` writes the two manifests and the runner, spelling the
  target platform the one way the client accepts, and reports the environment
  Steam has to be started with, since the client never scans its own
  compatibility tools directory on macOS.
- The operations the macOS Steam client will not perform for a Windows title are
  now available to Whisky. `SteamFrontend` reads which platforms a title ships
  builds for, so a Windows-only one is identified rather than guessed at; reads
  and sets the compatibility tool a title runs through; downloads a title's
  Windows build into a chosen library folder, which takes a platform override
  and an install command together because the override alone writes a manifest
  and fetches nothing; and hands a launch to Whisky for a title the client
  refuses with `AppError_29`. Names that reach a script are written as JSON
  literals, because a bottle or tool name is user input and a quote in one would
  otherwise end the literal early.
- Whisky can talk to the macOS Steam client's interface. That interface is a
  Chromium app whose behaviour is decided in JavaScript, which matters because
  the two things standing between the macOS client and a Windows game both live
  there rather than in the client binary: it refuses a Windows launch config
  with `AppError_29`, and it hides the compatibility settings behind a
  one-line check for whether the platform is Linux. `SteamDevTools` attaches to
  the client's shared scripting context, evaluates expressions in it, and
  installs a patch that survives the reloads the client does on its own. It
  needs the client started with `-cef-enable-debugging`; the marker file that
  enables this elsewhere does nothing on macOS.
- 32-bit Windows games can render. The backend resolver only ever looked at the
  machine and the launcher, so with GPTK installed it answered D3DMetal for
  every program. D3DMetal and DXMT live only in the runtime's x86_64-windows
  tree, so a 32-bit program offered either one quietly loaded Wine's builtin
  d3d11 on wined3d and the game reported that DirectX 11 was missing. The
  resolver now reads the executable's architecture and sends a 32-bit one to
  DXVK, the only backend with a 32-bit payload. An executable whose headers
  cannot be read keeps the path it took before.
- A bottle's Steam can be pointed at a library folder that lives on macOS, so
  the macOS Steam client and the bottle's client share one copy of a game. This
  exists because the two clients can each do half the job: the macOS client
  downloads Windows depots (its console takes `@sSteamCmdForcePlatformType
  windows` and then `app_install <appid>`, and both are needed) but refuses to
  launch them, while the bottle's client launches them but has to fetch them
  through Wine's networking. `whisky library show` lists what a bottle shares
  and what it could, `whisky library share` adds a folder, and
  `whisky library unshare` takes it back out without touching the games.
  Steam's own data folder is refused: it holds the macOS builds of native
  games, and a Windows client scanning those decides they are the wrong build
  and queues a redownload over them.
- Failed dependency installs now record the last few KB of winetricks output
  in dependency-history.plist alongside the exit code, so the reason for a
  failure (such as a vc_redist checksum mismatch) is on disk next to the
  attempt instead of lost with the process (#233).
- Ways into a game from outside the window. A whisky:// URL scheme launches a
  Steam game (whisky://launch?steam=<appid>) or a pinned program
  (whisky://launch?pin=<name>), optionally scoped to a bottle. Only games
  installed in one of your bottles and pins that exist resolve; anything
  else is refused before Steam is involved. A URL arrival names what it is
  about to launch and asks first, with a per-target "always allow" so the
  dialog does not nag on repeat. The Dock menu lists your pins and launches
  them without confirming, since you are already in the app, and dropping an
  executable anywhere on the window opens the same run-this-file sheet as
  opening it from Finder (#226, part of #172).
- Discord integration, off by default and per bottle: Whisky can publish the
  running program as your Discord presence, and games that speak Discord's
  IPC themselves are bridged from inside the bottle to the host client, so
  their own rich presence works (#203, fixes #201).
- Metal 4 command encoding can be turned off for a single program. The
  bottle-wide default stays on; a toggle in the program's settings masks it
  for D3D12 titles whose renderer wedges on the Metal 4 submission
  path (#230).
- Whisky now opens onto a library of your games and pinned programs instead
  of a sidebar of bottles. Steam games show their own store artwork from the
  client's cache, other programs get a backdrop derived from their icon, and
  cards show running state and last-played times. Bottles are one click away
  under their own heading (#206).
- D3DMetal now uses its Metal 4 command encoding backend by default, with a
  toggle beside MetalFX for titles it does not suit. The engine ignores the
  setting on macOS versions without Metal 4 and on Direct3D 11 titles, so it
  is inert where it cannot help (#205).
- MetalFX upscaling via the DLSS bridge, on by default for D3DMetal bottles.
  The bridge DLL Apple ships was never deployed, so the MetalFX switch had
  nothing to act on (#204). Apple's NVAPI is deployed alongside it so games
  using NVIDIA Streamline actually offer the DLSS option, with launcher
  helper processes exempted per executable so their embedded browsers stay
  up (#222, fixes #198).
- British English localization, generated from the English strings and kept
  complete by a CI check, so systems set to English (UK) see proper spellings
  instead of raw localization keys (#208).

### Changed
- DLSS frame generation is now its own bottle setting, separate from the MetalFX
  toggle, and it is off by default. Upscaling and frame generation reach MetalFX
  through the same bridge but fail differently: upscaling is measured good, and
  frame generation deadlocks Ready or Not's RHI thread within five minutes, on
  Metal 3 and Metal 4 alike, until the game gives up with `GameThread timed out
  waiting for RenderThread after 120.00 secs`. The thread is parked in a wait
  D3DMetal never releases. The same session with frame generation off and
  nothing else changed plays clean, with the interpolator confirmed running
  beforehand: the Metal HUD reported `Frame Interpolator Enabled` at 38 render
  FPS against 138 presented. The switch is `CX_ACTIVE_GRAPHICS_BACKEND`, which makes
  win32u answer `KMTQAITYPE_WDDM_2_7_CAPS` and is the only reason NVIDIA
  Streamline will enter its DLSS-G path; leaving it unset costs nothing else.
  A per-program D3DMetal override reads the same setting, so a game the Steam
  launcher steered onto D3DMetal inside a DXVK bottle cannot keep frame
  generation after the bottle turned it off.

### Fixed
- An Unreal game started from the macOS Steam client shows its own name and
  icon in the Dock. Steam starts those through a bootstrapper in the install
  root, which opens no window and starts the real binary under
  `<Project>/Binaries/Win64`. The identity was scoped to the bootstrapper, so
  Ready or Not and S.T.A.L.K.E.R. 2 came up as `ReadyOrNotSteam-Win64-Shipping`
  and `Stalker2-Win64-Shipping` with the bare icon out of the executable, while
  the composed one sat unused in the cache. The identity now follows the
  bootstrapper to the binary it starts.
- Turn On Compatibility Tools works with the current macOS Steam client again.
  It now writes the check that hides the Compatibility pages as
  `function $(){return a.TS.PLATFORM=="linux"}`, the other way round from before,
  so Whisky reported the interface as unrecognised. The patch now matches either
  order and keeps the function's own name: it used to always write `function C`,
  which only worked while the minifier happened to pick `C`.
- Play in the macOS Steam client no longer does nothing when the game is mapped
  to a compatibility tool that has since been renamed. A runtime update renames
  its tool, the old mapping stayed in `config.vdf`, and Steam ran a runner that
  looked for a bottle on a runtime nobody used and exited. Whisky now moves any
  mapping to a tool of its own that no longer exists onto the default one,
  refreshes its tools on launch and when a runtime is added or removed, and a
  launch that names a stale version falls back to a bottle on the same lane,
  then to any bottle, instead of refusing.
- A launch from Steam that still cannot start says why in an alert. Steam shows
  nothing for a tool that exits early, so every failure there read as a Play
  button that did nothing.
- Installing the compatibility tool asks for an administrator password when the
  folder Steam reads is not writable, instead of handing over a command to paste
  into Terminal, and restarts Steam afterwards when it was running, since it
  only looks for tools at startup.
- The GPU Vendor picker now reaches the adapter a game sees. Its `GPU_*`
  variables were read by nothing in the runtime, and with MetalFX on D3DMetal
  flipped only the vendor id to NVIDIA, so a Unity log read `Vendor: NVIDIA,
  Renderer: AMD Compatibility Mode (ID=0x66af)`. The picker now writes
  `D3DM_VENDOR_ID`, `D3DM_DEVICE_ID` and `D3DM_DEVICE_DESCRIPTION`, the three
  knobs D3DMetal answers DXGI from, and MetalFX writes the full NVIDIA identity
  at the bottle layer so a bottle with spoofing off tells one story as well.
- Turning Metal 4 off now turns it off. `D3DMDevice::MTL4OptionEnabled` seeds
  itself from `IsAtLeastOSVersions(macOS 27)` and only reads `D3DM_MTL4` when the
  variable is present, so omitting it left Metal 4 on for every bottle on macOS
  27 and the toggle did nothing in the off direction. The bottle setting and the
  per-program override both write `0` now rather than removing the variable.
  Ready or Not's game profile forced it on besides, from a layer above the
  bottle, and asks for Metal 3 now: on Metal 4 the title fails every command
  buffer carrying MetalFX work, 542 in one eight minute session, and
  WindowServer then blocks in `IOGPUFamily` until its watchdog ends the login
  session. On Metal 3 the same sessions log none.
- Quitting a game the Steam client launched now shuts the bottle down with it.
  The process holding Steam's presence open was started and forgotten, ran a
  message loop with no way out and had nothing watching it, so every session
  left one behind and a `wineserver` alive to host it. It is now the process the
  game runs under, and Wine is told not to count it, so the prefix closes on the
  game and not on the last thing anyone remembered to kill.
- A game the Steam client launches now gets the same per-program settings and
  the same game profile a direct launch does. The compatibility tool was
  building its own environment and ignoring both, so the graphics backend, the
  overrides and everything else set against an executable applied or did not
  depending on where it was started from, and Helldivers 2 kept Metal 4 through
  Steam while the identical exe run from Whisky did not.
- Steam no longer warns that it could not sync before every game. The macOS
  client asks the compatibility tool to run a game's install script through
  `legacycompat/iscriptevaluator.exe` and then does not ship that binary: the
  directory it names is created empty on every install. Wine answered "failed to
  open", and the client read the nonzero exit as a failed launch step. Answering
  for it skips nothing that was ever going to run.
- Steam finds Whisky's compatibility tool however it was started, including from
  the Dock. The tool was going into `<steam>/compatibilitytools.d`, which is the
  directory every guide names and the one the macOS client never reads, so it
  was only ever found when Steam was started with an environment variable
  pointing at it. It now goes to `/usr/local/share/steam/compatibilitytools.d`,
  which the client scans unprompted. That directory belongs to the system until
  an administrator says otherwise, so Whisky checks first and hands over the
  command rather than failing with a permission error.
- Whisky no longer gives Steam a second Dock icon. Starting it ran the
  executable inside the app bundle, which skips LaunchServices: macOS drew a
  separate generic icon beside the real Steam and the copy would not answer a
  normal quit. The bundle is opened instead.
- Whisky no longer mistakes a Windows-only Steam title for a native one. The
  platform list stops separating them once Steam Play is on, because the client
  synthesises `osx` into it for any title a compatibility tool covers, so
  Helldivers 2 and a genuinely native game read the same. What still separates
  them is the tool: the client attaches one only where there is no native build
  to run. The platform list is still consulted where no tool exists, which is
  the state a fresh install is in.
- A GPTK runtime is no longer left without a D3D12 or DXGI DLL if Whisky is
  killed while it installs one. The interposer was put in place by removing the
  slot and then copying, so anything interrupting that window left the slot
  empty, and the install guard then refused to repair it because there was no
  DLL left to rename aside. The shim is now staged beside the slot and swapped
  in by rename.
- Games no longer crash when a video finishes playing. The runtime's D3D12
  interposer backs each NV12 texture with a luma and a chroma texture and keeps
  a table pairing them, but nothing ever removed an entry. Once a video ended
  and the game released its texture, the entry held a freed pointer, and the
  table is consulted on every resource barrier the game issues rather than only
  on video ones. When the allocator handed that address to some later resource
  the stale entry matched again and the barrier was mirrored onto a texture
  nobody owned. Helldivers 2 hit it the moment its intro finished, having
  converted thirteen hundred frames without a complaint. Pairs now go away with
  the texture they belong to.
- Installing the Visual C++ Runtime from the Dependencies panel no longer
  fails silently on a stale checksum. Microsoft rotates the vc_redist
  binaries in place, so the SHA256 sums pinned in the bundled winetricks go
  stale between releases and the unattended install aborted with exit 1,
  leaving the panel on "Not Installed" with no hint why. The vcrun verbs now
  run with --force; every other verb keeps checksum enforcement (#233).
- A bottle opened on a runtime from the other Wine lineage no longer starts
  with an empty profile. Every Wine build names the profile after your Unix
  user, but CrossOver-lineage builds (the GPTK-capable v4 engines) hardcode
  `users/crossover` for the shell folders, so the same bottle had two profile
  directories depending on the engine and apps in it saw whichever was empty:
  Steam asked for a login again, saves were gone, nothing errored. Whisky now
  makes the profile reachable under both names before every launch, and only
  ever displaces a directory that is an untouched skeleton (moved aside inside
  the bottle, never deleted). Two populated profiles are left alone.
- The launch failure alert from the menu bar extra showed its raw localization
  key as a title instead of "Couldn't launch <name>". The key was looked up
  with the program name baked in, so it never matched the catalog entry; the
  name is now substituted into the translated string. The same alert serves
  Dock menu and whisky:// launches, so it would have shown far more often.
- Games that check the graphics driver version can start. D3DMetal answers the
  DXGI query with success and a version of -1, which reads back as
  65535.65535.65535.65535 and fails every minimum-driver check: Helldivers 2 put
  a modal "GPU drivers are out of date" box in front of the game. The runtime
  now interposes DXGI as well and answers with the same version Wine already
  publishes for the adapter, so the two agree. It has to be its own module
  rather than part of the D3D12 one, because the check happens before a game
  touches D3D12 at all.
- DLSS frame generation is offered to games Steam launches. Whisky steers Steam
  itself onto DXVK so its Chromium helper paints, and it was stripping
  CX_ACTIVE_GRAPHICS_BACKEND along with the rest of the DXVK-versus-D3DMetal
  environment. That variable selects no backend: the only thing in the runtime
  that reads it is win32u, and all it does there is answer the hardware
  scheduling query. Steam's games inherit Steam's environment and run on
  D3DMetal, since DXVK has no d3d12, so stripping it left every one of them
  reporting that frame generation needs GPU hardware scheduling turned on. It
  now survives the DXVK and DXMT overrides, and is still dropped for wined3d,
  which is the one path with no D3DMetal behind it.
- DLSS reaches games that use NVIDIA Streamline, which needed one more thing
  than deploying Apple's NVAPI. Wine resolves a builtin by the name in the PE
  export directory rather than the filename, and Apple's NVAPI ships as
  nvapi64.dll while exporting as nvapi.dll, so the loader looked for a builtin
  it could not find, loaded the PE without its unix half, and DllMain failed.
  Nothing surfaced that: Streamline asked for a GPU, got nothing, and offered no
  DLSS with no error to explain it. The same file is now installed under both
  names, and a runtime set up before this is repaired rather than skipped.
- Steam's helper process survives a game launch with MetalFX enabled. The entry
  that keeps Chromium away from NVIDIA's API was only written for a direct run,
  and a Steam launch takes the other path, where the same sync replaces each key
  it writes. So launching a game did not merely skip the helper's protection, it
  cleared it, and the helper died on the launch after.
- DLSS works in games that use NVIDIA Streamline, which is most of the current
  ones. Streamline asks NVAPI about the GPU before it will consider DLSS at all,
  and Wine ships an nvapi64 that exports nothing, so it concluded there was no
  NVIDIA driver and quietly offered no DLSS option, with nothing in any log to
  say why. Apple's NVAPI is now deployed alongside the MetalFX bridge. It is
  disabled for launcher helper processes rather than withheld from everything,
  because Chromium probes for an NVIDIA GPU on startup and answering takes the
  helper down. A bottle with MetalFX enabled also gets the NGX manifest a driver
  install would have written, which Streamline logged an error for on every
  launch.
- DLSS frame generation works under the MetalFX bridge. Wine answers the query
  behind "hardware accelerated GPU scheduling" only for a caller that says it is
  running on D3DMetal, and nothing ever said so, so every game was told
  scheduling was unavailable. NVIDIA Streamline refuses frame generation on that
  answer, which is why turning MetalFX on did nothing for the games that use it.
  A D3DMetal bottle, and any single program overridden to D3DMetal, now say so.
- DirectX 12 games run again in a bottle set to DXVK or DXMT. Neither ships a
  d3d12 of its own and neither said so, so that one DLL quietly fell through to
  D3DMetal while the rest of the stack was not. A DX12 game took its adapter
  from one translation layer into the other and died before it drew anything,
  with no error of its own to show for it. Both now turn d3d12 off, so such a
  game falls back to DirectX 11 rather than half landing on something else, and
  a bottle or a single program set to D3DMetal gets real DirectX 12 back.
- Dependencies install again. Winetricks was run without unattended mode, so
  anything it wanted to ask went to a prompt with nothing behind it and it
  quit with "Operation cancelled". Visual C++ Runtime could never install:
  Microsoft reissued the redistributable and the checksum question was the
  prompt nobody could answer. Visual C++ now installs the 2022 runtime, which
  carries the older ones with it, and a bottle that already has the 2019 one
  is not reported as missing it.
- The Windows version shown for a bottle is the one the prefix reports rather
  than the one the settings file remembers being asked for. The two could
  differ for good: a version change whose registry write failed, or a bottle
  adopted from another Whisky, left a picker saying Windows 11 over a prefix
  telling Steam it was Windows 7. The picker now applies the change before
  writing the setting, and every launch puts a drifted prefix right.
- A build number belongs to a Windows version. Setting one from another
  version made a pair nothing could name: `winecfg` read it as Vista, Steam
  read it as Windows 7, and the picker above it said Windows 11. Newer builds
  of the same version still go through.
- A WINEDEBUG you type yourself now wins over the diagnostics preset, which
  used to replace it silently and send you looking through a log that never
  had the channels you asked for.
- Two runs starting in the same second no longer share a log file. The second
  one replaced the file while the first kept writing into it, so a launch's
  own output was reachable from nowhere. This is why some logs stopped right
  after the environment listing.
- Every language reads as words, not keys. 163 strings had a row in English only,
  and a language that is missing a string shows the key itself rather than
  falling back, so the library screen said `library.card.settings` in all 22
  translated languages. The gaps now carry the English text until a
  translation arrives.
- Game Settings on a library card resolves the game's program before deciding
  anything, scanning the bottle on demand when needed. It used to fall through
  to selecting the bottle whenever the bottle had not been opened that
  session, silently; the genuine fallback now says why it went there.

### Added
- A Debug window, File > Debug Window or Cmd-Shift-B. Pick a bottle and a
  program, tick the Wine channels you want, launch, and the log streams in as
  it is written, filtered by problems, fixme or trace and searchable. Follow
  Latest Log attaches to the newest run instead, for a game started from the
  library. The bottle's running processes sit in the lower half, so a hung
  child can be stopped without taking the session with it.
- Programs started from the Debug window run attached, so what the window
  shows is the program's own output. Every other launch hands the program to
  wineserver, which gives it a console of its own, and its output reaches
  nothing Whisky can read.
- Library cards are yours to arrange: rename a game, mark it a favourite, or
  hide it. Favourites sort first, hidden cards sit behind Show Hidden, and a
  rename follows the game rather than the file it happens to be.
- Game Settings in a card's right-click menu opens the game's own settings,
  the same form the bottle's Programs tab shows. A Steam game finds the
  executable that speaks for it; when nothing single does, the bottle opens
  instead.
- Games launch from Spotlight. Every visible library entry is indexed by name,
  and picking one starts it through the same whisky:// launching the url
  scheme uses. Renames and hides keep the index current.
- Why These Settings, on every program's settings page: the launch plan's
  notes and each environment variable the next launch will carry, labeled
  with the layer that set it and the reason that layer recorded.
- A crash while Whisky is in the background lands in Notification Center, and
  clicking it opens the diagnosis. Audio device alerts go there too when a
  game is frontmost, with a Settings toggle to turn them off entirely.
- Cmd-N creates a bottle again, and macOS Game Mode can engage for fullscreen
  games now that Whisky declares it.

### Changed
- Every way of starting a program goes through one launch door, so launcher
  fixes, the game database profile and your own overrides apply whether the
  click came from the library, a pin, the bottle's run panel, a file drop or
  the cli. Known games get their recommended profile on direct runs too, not
  only through Steam.
- The audio driver and latency preset actually reach the Wine registry,
  synced at launch when they changed. They were settings-file decoration
  before.
- Troubleshooting fixes do what their cards say. The four fixes that had no
  implementation are real or gone, winetricks installs run from the card and
  only confirm once the verb lands, the audio buffer fix speaks the app's own
  presets, and a flow referencing an unimplemented fix fails validation
  instead of shipping a dead Apply button.
- The troubleshooting wizard is translated. Every other language saw
  hardcoded English in the one surface built for someone whose game is
  broken.
- Audio troubleshooting opens the guided wizard directly in its audio flow
  instead of a separate wizard running a duplicate engine.
- The bottle's Configuration screen leads with graphics, audio and
  performance; the Wine plumbing follows, collapsed by default.
- An empty library teaches adding a game: an Add a Game button opens the same
  flow a Finder drop lands in, and the copy says drops work anywhere on the
  window.
- Whisky no longer claims system-wide ownership of .bat and .msi files. It
  stays the app for .exe.
- Report Issues in the Help menu opens the upstream tracker. This fork has no
  issue tracker of its own, so the button used to open nothing; SUPPORT.md now
  says which build a report belongs to.

### Removed
- The Sparkle appcast template, empty since the in-app updater went, along
  with the feed URL nothing published to.

### Fixed
- A pinned executable that lives inside a Steam game's install folder merges
  into the Steam card instead of showing the game twice; matching is by
  location, not by name, so "Game" can never claim "Game II".
- Crashes are classified when the session ends rather than seconds after
  launch, and the classifier reads the head of long logs, where loader errors
  actually appear.
- Settings that did nothing were wired or removed: the shader cache toggle
  controls the cache DXVK actually reads, a dxvk.conf in the bottle is picked
  up at launch, and the invented network tuning variables and the Sequoia
  compatibility toggle are gone, since the real fixes ship unconditionally.
- Recommended graphics backend uses the same DXMT gate as the picker, so it
  can no longer choose a backend the installed runtime cannot deliver.
- Diagnosis remediation cards have a working Apply everywhere they appear,
  and a fix that cannot be performed is recorded as failed rather than
  applied.

### Removed
- The standalone audio troubleshooting engine and wizard, folded into the
  guided troubleshooting wizard.
- The unimplemented install-dependency fix and the unreferenced flow fragment
  that carried it.
- A release script that assumed signing credentials the project does not
  have; releases ship through CI.

### Added
- Ways to launch without opening the window. Right-clicking Whisky in the Dock
  lists the pinned games. `whisky://launch?pin=Name` and
  `whisky://launch?steam=12345` start a game from Shortcuts, Raycast or a
  stream deck, with `&bottle=Name` to pick when two bottles match. Dropping an
  installer or exe from Finder anywhere on the window opens the run flow.

### Changed
- Whisky tells macOS it is a games app, so the Apps window and the App Store
  category file it under Games rather than Utilities.

### Fixed
- The crash banner's View Diagnosis button opens the diagnosis it announced
  instead of only dismissing the banner. The launcher section's View
  Diagnostics and the missing-dependency Install button had the same problem,
  posting notifications nothing observed; both now do what they say, and
  Troubleshoot finds the right bottle instead of asking every time.

### Removed
- ClickOnce support. Games do not arrive as `.appref-ms` deployments, so the
  detection pass, the badge, the context menu and the .NET auto-recommendation
  are gone. A prefix containing ClickOnce artifacts still scans cleanly.
- The Sparkle updater. It was linked and delegated but never constructed, with
  no feed to check. Updates ship through the Homebrew cask.

### Fixed
- A new bottle is usable the moment it finishes. The spinner beside its name kept
  running after creation had completed and only a relaunch cleared it.
- Library recency reflects launches started in Whisky rather than reading Steam's
  manifest dates, which carried over playtime from other machines or external sessions.
- Steam games still read "Never run" in 2026.8.8. Recording launches only fills
  in from the build that started doing it, so everything already installed had
  nothing to show. Steam has been writing a last-played time into each game's
  manifest all along, including for sessions started inside the client, so that
  is where the time comes from now and the history you already have shows up.
- A focused library card drew two rings, a rounded one following the card and a
  squarer one outside it.

### Fixed
- Steam games in the library always read "Never run", and the Steam entry took
  the credit for every launch. A Steam game starts by running the client with
  `-applaunch`, so the run log belonged to the client rather than to the game.
  Launches are recorded per game now, which also means "most recently played
  first" sorts the way it says it does.
- Refresh rebuilds the library. It reloaded only when the set of bottles changed,
  so a game installed in Steam or a program pinned in a bottle stayed invisible
  until the app was restarted, while the button spun as though something had
  happened.
- Starting something from the library shows that it is starting. A card carries a
  spinner from the click and a badge while the game is running, rather than
  twenty silent seconds while Wine brings a window up.
- Card text in light mode. The backdrop faded towards transparent, so the corner
  holding the name composited against the window and left white text on something
  close to white.
- The same Steam game installed in two bottles appeared as two cards sharing one
  identity, which had them swapping artwork.
- The warning badge on a bottle in the sidebar is a button. It means the prefix
  still has a wineserver running, and it now stops it instead of only saying so.

### Added
- The library sorts by recency, name or bottle, and a card has a menu: run it,
  stop it, show it in Finder, remove the pin. Cards take keyboard focus and start
  on return, so the play button is not mouse-only.
- Storefront clients are labelled as launchers and sit below the games, named for
  what they are rather than for their executable, so the Steam client stops
  appearing as `steam`.

### Changed
- The sidebar's search field is gone. The library has one, and two fields side by
  side searching different things is a choice nobody should have to make to find
  a game.
- Cards are narrower and the window is wider at its minimum, so two columns fit
  at the smallest size the window can take.
- Pins in the bottle screen start on a single click, the same as a library card.
- Scrolling the library no longer re-reads Steam's manifests or re-decodes every
  banner, both of which happened on each pass.

### Added
- The app opens onto a library rather than a sidebar of bottle names. Everything
  worth launching is there, most recently played first: programs you pinned, and
  Steam games parsed out of the bottle. Steam games show the banner Steam already
  cached inside the prefix, so the art arrives with nothing fetched, and anything
  without art gets a card coloured from the icon in its own executable. A bottle
  is one click away under Bottles, and is named on a card only when you have more
  than one.
- British English. Thirteen strings differ, and macOS picks it up from Language &
  Region without anything to set in the app.

### Fixed
- The audio settings showed their own key names, so the driver picker read
  `config.audio.driver.auto` instead of Automatic. Every string in the audio
  feature had translations for 22 languages and no English source value. 63 keys,
  plus 37 more across the console and program overrides that were never in the
  catalogue at all.
- Play Test Tone now plays a tone. The executable it runs has never been included
  in a build, so the button ran, emitted nothing, and then asked whether you heard
  it. The tone is also 600ms with fades now rather than a 100ms click, since a
  click is what a broken audio path sounds like.

### Changed
- The bottle action bar reads as one control group, with Run as the only
  prominent button rather than four that look equally important.

### Added
- Discord now sees what a bottle is running. Two switches per bottle, both off
  by default: Whisky can publish the program it launched as your activity, and
  games that publish their own rich presence can reach the Discord client
  through a relay for the named pipe they expect. Neither writes anything into
  a prefix, and the presence half needs a Discord application id supplied at
  build time.
- MetalFX can be enabled at all now. It is reachable only through the DLSS API,
  which means a game calling `NVSDK_NGX_D3D12_*` in `nvngx.dll`, and the
  payload's copy of that bridge was the one file deployment skipped, so
  `D3DM_ENABLE_METALFX` had nothing to hook in any bottle. It is on by default
  under D3DMetal, and only engages for a game that asks for DLSS with DLSS
  switched on in the game's own settings.
- Metal 4 command encoding for D3DMetal, on by default. D3DMetal checks the OS
  version before it reads the variable and only takes that path for D3D12
  devices, so it is inert rather than harmful on older systems and D3D11 games.

### Fixed
- DLL overrides now actually reach the prefix. The `.reg` file was written
  without a byte order mark, which is the only thing Wine uses to recognise a
  Unicode `.reg`, so the import matched no header and did nothing while exiting
  successfully, and it was applied with `regedit`, which has no silent switch.

### Changed
- In sync with upstream Whisky 3.6.1, so the bottle location checks, the
  resumable runtime downloads and the launcher DXVK resolution match what
  upstream ships. Preview's own capability probe, which reports the first thing
  a location cannot do that a prefix needs, is kept on top of it.

### Added
- Video in games that ask D3D12 to convert their decoded frames now plays
  correctly under D3DMetal. D3DMetal exposes no video device at all, so a
  game that decodes video itself and asks D3D12 to convert NV12 to RGB was
  getting nothing back and falling into a fallback path no Windows machine
  runs: S.T.A.L.K.E.R. Call of Pripyat Enhanced Edition drew its intro and
  menu backgrounds at half resolution with the colour flattened to an olive
  cast. Deploying the GPTK payload now also installs the video processor the
  runtime ships, and installs that already have the payload pick it up at
  launch without reimporting.

### Fixed
- Stopping every game now asks first. **Clear Shader Caches** shut Wine down
  before wiping the cache and said nothing about it in the menu title, and
  **Kill All Bottles** (Cmd-Shift-K) asked nothing either. Both now name the
  bottles that are about to go down, and skip the dialog when nothing is
  running.
- Kill-on-quit does what it says. It scheduled the shutdown on a task that the
  app's own teardown outran, so quitting with the setting on usually left Wine
  running. It now waits for the shutdown, bounded so a wedged wineserver cannot
  hold up quitting.
- A game running in the foreground keeps the display awake. The screen saver
  could still come in during a session driven only by a controller: the power
  assertion that prevents it was written against a process registry nothing ever
  wrote to. Programs Whisky launches and holds are registered now, which also
  restores the process list's macOS PIDs and its force-quit fallback.
- Pinned programs can be reached from the keyboard and read by VoiceOver. A pin
  was a tap target with no button role, no focus and no label. Its green play
  glyph now appears on hover or focus instead of sitting over the icon at all
  times.
- A Steam game launching from the library says what it is waiting for. It showed
  one unlabelled spinner for up to three and a half minutes, covering both the
  client coming up and the game starting, with no way to call it off. The card
  names the phase now and offers a cancel during either.
- A crash report stays until you have seen it. The banner cleared itself after
  eight seconds, which is the window in which the game that just died still has
  the screen, and the Notification Center copy was only posted when Whisky was
  in the background.
- **Run Diagnostics** no longer dead-ends. Picking a bottle scans it for
  programs rather than showing an empty list, Analyze is disabled until there is
  a log to read, and a run it cannot classify says so instead of doing nothing.
- The VC++ runtime is marked installed once winetricks reports it installed. The
  green checkmark appeared the moment the installer was handed off, so it also
  appeared for an install that was cancelled or that failed.
- Winetricks opens the terminal chosen in Settings, instead of always driving
  Terminal.app and ignoring iTerm2 and Warp.
- Updating the Wine runtime no longer removes the working one first. Backing out
  of the setup sheet left the app with no runtime at all.
- Cmd-I, Cmd-L, Cmd-Shift-D and Cmd-Shift-T work as printed. Each was declared
  with an uppercase key, which silently added Shift to the real shortcut.
- The setup sheet's error state fits. It was framed at a fixed height that its
  icon, message and two rows of buttons overflowed, and translated text made it
  worse.
- A Steam game that failed to launch no longer leaves a last-played date and a
  remembered bottle behind it. Both were written before the client was asked to
  start.
- A stalled Steam download is reported in the library. The check for one has
  been running all along with nothing reading its verdict.
- Long sessions cost less while they run. An attached game's output was carried
  through to a consumer that discarded it, each launch left behind a crash
  watcher that polled for as long as Whisky ran, and the sidebar kept probing
  every bottle while Whisky sat in the background.
- Launch environments reach the system log by name only, matching what the run's
  own log file already did. A value can be a token.

### Fixed
- The Wine section no longer spins forever when the bottle is busy. Windows
  Version, Build Version, Retina Mode and DPI Scaling each read the prefix
  registry and waited on that read with no deadline, so a Wine process holding
  the prefix left four spinners with no explanation and, for Windows Version, no
  way to retry. Each read now gets 30 seconds, the row then offers a retry, and
  the section says the bottle is busy rather than that the values are
  unavailable. A read that runs out of time is cancelled rather than left
  running.

### Changed
- **Import Bottles from Another Whisky…** is offered where it is needed. Whisky
  Preview has its own bundle identifier, so arriving from another Whisky build
  meant an empty list with the bottles still on disk, and the import lived only
  in the File menu. Both empty states now offer it when there is something to
  find.
- **Force DX11** appears once, in Graphics beside the backend it affects. It was
  in two sections bound to the same setting, worded differently in each.
- **Help → Report Issues** opens the support page, which sorts out which tracker
  a report belongs on, rather than upstream's issue chooser where anything
  Preview-only is out of scope.
- The bundled runtime is documented as Wine 11.14 (runtime 4.5.114). The README
  and the dependency notes had it as Wine 10 and Wine 11.0, and the dependency
  file's checksum table stopped two runtimes back, which is the copy a fresh
  install is verified against.

### Fixed
- Removing a stale native dxgi.dll from a bottle now puts Wine's own marked
  builtin copy back in its place. Wine's loader only finds a builtin through
  its system32 placeholder, so an empty slot made `dxgi.dll` unloadable and
  Chromium's GPU process crash-looped into software rendering, which left
  Steam's Store, Community and Profile pages black. It only surfaced on a
  runtime whose wine.inf matched the bottle's update stamp, because every
  other runtime triggers a prefix update that silently reinstalls the
  placeholder. That is why it looked like a wine 11.16 regression (#251).
- The Recommended graphics backend now resolves launchers (Steam and other
  Chromium-based clients) to DXVK on every runtime. Previously a runtime
  without the D3DMetal payload resolved launchers to DXMT, whose Direct3D
  layer launcher UIs cannot render on, leaving the client running with no
  window (#163).
- Starting Steam no longer turns d3d12 off for every game in the bottle.
  Play's Steam profile switched the whole bottle to DXVK so the client could
  draw, which wrote DXVK's overrides, d3d12 disabled included, into the
  bottle-wide DLL overrides every game Steam starts reads, so a DirectX 12
  game with no DirectX 11 path, such as Red Dead Redemption 2, never came up.
  A bottle on Recommended with the D3DMetal payload now keeps its backend,
  and Steam's own processes (the client, its web helper, its service and the
  in-game overlay) get DXVK through overrides of their own. Those are written
  on every launch in a bottle with Steam, so the client draws on DXVK however
  it starts, including from its installer, Windows autostart or a game
  launch, and they keep your own overrides for steam.exe. Apply Launcher
  Fixes in guided troubleshooting now does the same instead of switching the
  bottle, and the launcher settings no longer warn that a Steam bottle needs
  DXVK. The Rockstar Games Launcher and Social Club, which a Rockstar title
  bought on Steam starts inside the Steam session, get DXVK with d3d12 off
  ahead of time, from the first launch of the title. Starting Steam no longer
  removes the MetalFX placeholder its games need. Without the payload, Play
  still switches the bottle to DXVK, and so did earlier versions; such a
  bottle goes back to Recommended once D3DMetal is installed, on the next
  launch of the app or right after importing GPTK, and its graphics settings
  say so. A DXVK you picked yourself is left alone. Bottles set to another
  backend explicitly, Ubisoft Connect, Battle.net and the standalone Rockstar
  Games Launcher still switch the bottle to DXVK as before (#302, fixes #276).

  In WhiskyKit, `SteamLauncher.launch` gains a `clientIsRunning` parameter
  and starts the client with `-silent` when it is not running, and
  `Wine.runProgram` gains `descendantExecutables` and `descendantLaunchers`.
  All default, so existing callers still compile.
- A game started from Whisky's library, `whisky launch` or a whisky:// link
  gets its own settings again: the game database's recommendation and what
  you set for its executables in the Programs tab. They only reached the game
  when the launch also started the Steam client, and then the client and its
  helpers inherited them too. They now go into overrides of the game's own
  executables, which also replaces a d3d12 that 3.7.0 turned off there when
  the game was started directly. The game database no longer recommends DXVK
  for Red Dead Redemption 2, a DirectX 12 game; that was meant for the
  Rockstar launcher, which gets it on its own (#302).
- Game database entries for DirectX 12 only games (including Cyberpunk
  2077's fallback, both Horizon games, Monster Hunter Wilds, Street
  Fighter 6 and Starfield) no longer recommend DXVK, which cannot run them
  and kept them from starting once a game's settings applied on every Steam
  launch. Several DirectX 11/12 games whose DXVK advice was unrelated to
  DirectX 11 now use the recommended backend too (#302).
- The game database entry for Train Sim World 5 now matches the game. It
  carried the Steam App ID of an unrelated playtest, so its settings never
  applied (#303).
- The warnings in a bottle's launcher settings can now be translated; they
  were shown in English in every language (#303).
- Enabling DXVK now reconciles the bottle's dxgi.dll against the D3DMetal
  payload. With the payload deployed, the builtin dxgi is Apple's forwarder,
  which DXVK's d3d11 cannot pair with, so Wine's own backed-up dxgi is
  installed into system32 with its builtin marker stripped and loads as a
  true native PE; it is only rewritten when the copy there no longer
  matches. A stale native dxgi.dll a previous DXMT launch left behind is
  removed instead, from both system directories without the payload and
  from syswow64 with it: that leftover paired DXVK's d3d11 with DXMT's
  dxgi, which cannot create window swapchains, leaving Chromium-based
  launchers such as Steam running with no window after a switch from DXMT
  to DXVK, and with the payload deployed it made the Steam client crash-loop
  (#251, #295, fixes #248).
- A Visual C++ Runtime whose installer hung under wine after installing
  successfully is now detected. The winetricks.log entry is only written once
  the installer exits, so the Dependencies panel kept saying "Not Installed"
  although the runtime was in place. When the log lacks the vcruntime verb,
  the presence of mfc140.dll in system32 -- the x64 redist's payload on the
  default win64 bottles, which Wine does not ship as a builtin -- now counts
  as installed, reported with heuristic confidence; a bottle whose log
  already says installed is never probed (#233).
- The runtime's GPTK interposers, the D3D12 video processor and the DXGI
  driver version fix, now only go in front of GPTK 4.0 beta 2, the build
  they were validated on. With GPTK 3.0 they crash Red Dead Redemption 2 at
  startup, and opening the app put the D3D12 one back into the runtime every
  time. Other builds, later GPTK 4 releases included, go without them until
  they have been checked. Opening the app also takes them back out of any
  other build they are already in front of, imported or copied into the
  runtime by hand, and puts Apple's d3d12.dll and dxgi.dll back exactly as
  they were, so a runtime an earlier version swapped recovers on its own
  (#276).
- Opening the app or Settings no longer writes over a GPTK payload copied
  into the runtime by hand. When a payload had been imported as well, launch
  installed the imported payload's NVAPI and MetalFX bridges into the
  runtime, setting the hand-placed nvapi64.dll aside and deleting nvngx.dll,
  and Settings deployed the imported payload over the whole runtime. Both
  now only act on the payload the importer deployed; importing a payload
  still replaces one copied in by hand (#276).
- Launcher compatibility mode no longer turns DirectX Raytracing on for every
  game in the bottle. Its GPU spoof, which Play switches on when it sets a
  bottle up for Steam, carried `D3DM_SUPPORT_DXR=1`, which D3DMetal reads and
  every game inherits from the launcher. It overrode the bottle's own ray
  tracing toggle (off by default, and not offered on Macs without hardware
  ray tracing) and the troubleshooter's Disable Ray Tracing fix, which now
  decide it alone (#276).
- The terminal environment (Open in Terminal and `WhiskyCmd shellenv`) now
  puts the real Wine bin directory on `PATH`. The path was backslash-escaped
  inside double quotes, so the entry kept a literal backslash before the
  space in "Application Support" and `wine64` was not found (#270, fixes
  #269).
- Open in Terminal and `WhiskyCmd shellenv` now export every variable with
  its real value. Each value was escaped for a bare shell word and then put
  inside double quotes, where most of those backslashes stay, so every `=`
  and `;` in `WINEDLLOVERRIDES` came out with a backslash in front
  (`d3d11\=n,b\;...`) and `WINEPREFIX` kept one before each space in a
  custom bottle location. Values are now single-quoted, which zsh, bash and
  fish read back verbatim (#280, fixes #267).
- Every `WhiskyCmd run` mode now prepares the bottle and applies the
  program's settings the way a launch from the app does. `run --command`
  printed a command that still set `WINEDLLOVERRIDES`, which Wine reads
  before the registry, so the per-executable overrides a launch writes were
  shadowed for the program and everything it started. The bottle is now
  prepared before the command is printed (DLL overrides and audio settings
  written to its registry, graphics backend files deployed), and the command
  clears the variable instead of setting it, so a terminal that exports the
  bottle's overrides (after `WhiskyCmd shellenv` or Open in Terminal) cannot
  bring the shadowing back. `run --follow` skipped the registry step
  altogether, and every mode ignored the program's own overrides and its
  WINEDEBUG preset. Like every launch from the app since #185,
  `run --command` and `run --follow` now replace the bottle's DllOverrides
  registry key with Whisky's set, which drops overrides added there with
  winetricks or winecfg (#281, fixes #266).
- Run in a program's context menu now applies the bottle's audio settings.
  It skipped the audio registry sync every other launch runs, so a changed
  driver or latency setting never reached programs started that way (#281).
- `WhiskyCmd launch` now starts the game. It printed its confirmation and
  exited while the launch was still preparing the bottle, which ended the
  process after the registry import and before Steam was started. Shortcuts
  to Steam games run the same command and failed the same way. The command
  now confirms once Wine is running the Steam client, waits for that
  invocation the way `run` waits for its program, and passes a failing exit
  code through along with the path of its log (#281, part of #276).

  This changes `SteamLauncher.launch` in WhiskyKit's public API: the task it
  returns is now a `Task<Wine.ProgramRunResult, any Error>` instead of a
  `Task<Void, Never>`, which breaks callers that await it. It ships in the
  same major version bump as the ClickOnce removal.
- Chinese, Japanese and Korean text in Chromium-based launchers such as
  Steam no longer renders as boxes in a bottle where winetricks' `cjkfonts`
  (or `fakechinese`, `fakejapanese`, `fakekorean`) installed Source Han
  Sans. Wine's DirectWrite falls back to Noto Sans CJK for characters a font
  lacks, and those verbs alias only the Microsoft font names, so the
  fallback found no font. Launches, and `WhiskyCmd run --command` when it
  prepares a printed command, now alias Noto Sans CJK SC, TC, JP and KR to
  the matching Source Han Sans faces when the fonts are present, also in
  bottles set up before this release, and leave any value already set alone.
  A launcher that is already running sees the aliases only after a full
  restart (#283, #289, fixes #278).
- Unity 6000.3 games start again in bottles on DXVK or DXMT, which on the
  standard engine is every bottle left on Recommended. 3.7.0 turned d3d12
  off under both backends so that a DirectX 12 game could not hand one
  layer's adapter to D3DMetal, but D3DMetal only sits behind d3d12 once the
  GPTK payload is deployed. On the standard engine it is Wine's own d3d12,
  which turns such a game away cleanly and lets it fall back to DirectX 11.
  Turned off, the DLL could not load at all, and Unity 6000.3 loads it at
  startup, so those games crashed with exception 0xC06D007E. d3d12 is now
  only turned off when the payload is deployed (#285, fixes #255 and #257, part of
  #258).

  The disabled d3d12 that 3.7.0 wrote into the registry entry of a game
  started directly is cleared the next time the game is started from
  Whisky, directly or with Play (#302). A disabled d3d12 entry in a bottle's
  DLL Overrides, which Presets > DXVK (D3D9/10/11) added on 3.7.0, still
  keeps the DLL off until it is removed.

  In WhiskyKit, `DLLOverrideResolver.dxvkPreset`, `dxmtPreset` and
  `managedPreset(for:)` now take whether the runtime's builtin d3d12 is
  D3DMetal's, which changes their public signatures.
- The conflict warning in a DXMT bottle's DLL Overrides section now names
  DXMT. It said every managed entry overrode a DXVK setting, whichever
  backend had applied it (#285).
- A launch's log holds the program's output again. Since 3.6.1 every launch
  first imports the bottle's DLL overrides into the registry, and the import
  opens a log of its own a few milliseconds after the launch's. Log names
  stopped at the second and the file was written atomically, so whenever
  the two fell in the same second, which was nearly always, the import's
  log replaced the launch's: the program went on writing to a file no
  longer on disk, and the log recorded for the run held only the import's
  output. Export Diagnostic Report, View Latest Diagnosis, crash
  classification and the run history all read that log. Log names now go
  to the millisecond, and a log file is only ever created, never replaced
  (#281, #286, part of #256, #260 and #261).
- Listing a bottle's processes no longer writes a log file. The Running
  Processes page lists them every few seconds, as does the Steam
  integration while it watches Steam, so the logs folder filled up with
  `tasklist.exe` logs and the newest file there was rarely the program's
  (#286).
- Start Guided Troubleshooting in Bottle Configuration now opens on the
  symptom picker. It opened on a "Running checks…" spinner with nothing
  behind it: that entry point never picked a symptom or started a check,
  and with Skip and Back disabled, Close was the only way out. The wizard
  now shows that spinner only while a check is running (#287, part of #261).
- Loading a bottle no longer rewrites its Metadata.plist when nothing has
  changed. `WhiskyCmd list` and `shellenv` (which Open in Terminal runs)
  load every registered bottle, so each run rewrote all of their settings
  files, and opening a terminal while the app was saving a bottle's
  settings could overwrite that change. Apart from repairs such as
  replacing a missing or damaged file, loading now saves only when it
  removes a stale or duplicate pin (#288).
- Pinning a program that is already pinned no longer adds a second pin. The
  start menu scan did this whenever it found another shortcut to a pinned
  program, and the duplicate was written back on every settings save and
  removed again on the next bottle load. Every start menu shortcut to a program
  is now cleaned up, not just the first one (#296).
- Strings that have not been translated yet now show their English text in
  every language instead of a raw identifier such as `library.title` or
  `sidebar.bottles`. About 130 strings per language were affected, including
  the Library and sidebar titles. A build step fills each compiled language
  from English for any key it lacks, so the catalog and Crowdin stay as they
  are (#297, fixes #291).
- Guided Troubleshooting's "Switch to DXVK" fix (Graphics problems and
  graphics-related launch crashes) now switches the bottle to DXVK. It used
  to preview Recommended to Recommended and leave the bottle unchanged (#298).
- The crash diagnosis card that resets the graphics backend is now titled
  "Reset Graphics Backend to Recommended" and describes that reset, and it
  no longer appears for a bottle that is already on Recommended (#298, fixes #294).
- A Game Porting Toolkit payload imported before Whisky checked Apple's
  signature is now checked once before it is deployed again, and again
  whenever the stored payload changes. One that fails is no longer
  deployed (a copy already in the engine stays until it is imported
  again), and the Game Porting Toolkit section in Settings asks you to
  import Apple's disk image again. Payloads copied into the engine by hand
  are left alone (#299).
- `whisky run` (default, `--follow` and `--command`) and `whisky launch` now
  set up a bottle's Wine prefix before preparing the launch when it doesn't
  have one yet, the same way the app does when it creates a bottle. A bottle
  made with `whisky create` previously failed its first run with "The file
  d3d11.dll doesn't exist", because preparation deployed the graphics
  backend's files into a system32 that wasn't there. When the prefix can't be
  set up, the error now says so instead of naming a DLL (#300, fixes #293).
- Shift-clicking Run (Run in Terminal) now prepares the bottle before the
  terminal opens, like `whisky run --command`: the program's DLL overrides go
  into the bottle's registry, the graphics backend's files and any missing
  CJK font aliases are put in place, and a missing Wine prefix is created.
  Previously the terminal ran the program without any of that. A failure to
  prepare the bottle or open the terminal is now reported instead of opening
  nothing (#300).

### Security
- A bottle name, bottle path or DLL override name can no longer run
  commands in the terminal that Open in Terminal or the Winetricks screen
  opens. Under fish, a backslash before an apostrophe ended the quoting
  early, because fish reads a backslash inside single quotes as an escape
  there, and in any shell a quote with a combining mark on it was left
  unescaped. Backslashes and quotes now always sit outside the quoted
  text, which zsh, bash and fish all read the same way (#280).
- Importing a Game Porting Toolkit payload now verifies the code it puts in
  every bottle's Wine tree, the D3DMetal framework and its shared library.
  Each must carry Apple's signature for the identifier Apple gives it, on
  every architecture it contains, and the folders around them must match
  Apple's layout, so nothing the loader could pick up in place of Apple's
  files sits outside the framework's sealed version. The checks run on the
  source and again on the copy that goes into the store, and a payload that
  fails is refused with the offending file named. The Windows DLLs cannot
  carry an Apple signature: the D3D forwarders keep their builtin-marker
  check, which a hand-made DLL can also pass, and the NVIDIA bridges are
  not checked (#265).

### Changed
- The "Auto-Enable DXVK for Launchers" toggle is now "Use DXVK for Rockstar
  Games Launcher", with help text that says what it does: Rockstar is the
  only launcher it applies to, and every other launcher already runs on
  DXVK under the Recommended backend (#298, part of #260).

### Removed
- ClickOnce support. Games do not arrive as `.appref-ms` deployments, and
  nobody spoke up for it during the window on #215. The manager, its
  detection pass in the program scan, the badge, the context menu, the
  .NET auto-recommendation and the `.appref-ms` file type in the run
  panels are all gone. The ClickOnce cache filter in the executable scan
  stays, since a prefix can still contain those artifacts.

  This removes `ClickOnceManager` and the `Program(appRefURL:bottle:displayName:)`
  initializer from WhiskyKit's public API, along with the `isClickOnce`
  property, so the kit needs a major version bump (#215).
- The performance presets (Balanced, Performance, Quality and Unity). No
  runtime Whisky ships reads most of what they set, and the Unity preset's
  `MONO_THREADS_SUSPEND=1` is an invalid value that makes Mono abort at
  startup, the likely cause of the Unity game crashes reported in #271. If
  you used the Performance preset with DXVK Async turned off, async shader
  compilation now follows the DXVK Async toggle, and Metal Validation now
  takes effect in a bottle that also had the Performance preset, which used
  to switch it off (#272, fixes #271).

  This removes `PerformancePreset` and the `performancePreset` properties of
  `BottleSettings`, `ProgramOverrides` and `GameConfigVariantSettings` from
  WhiskyKit's public API (#272).
- The Force DirectX 11 toggle, from both the Graphics and Performance
  sections of the bottle settings and from the per-program overrides. It
  only set `D3DM_FORCE_D3D11` and `D3DM_FEATURE_LEVEL_12_0`, and neither
  D3DMetal nor the Wine, DXVK and DXMT builds Whisky ships read them, so it
  never changed how a game ran. The launcher presets for Rockstar, Epic,
  Ubisoft, Paradox and EA App no longer set those keys or turn the toggle
  on, the launcher warnings no longer recommend it, the GPU spoof drops its
  equally unread `D3DM_FEATURE_LEVEL_*` keys, and the troubleshooter offers
  Switch Graphics Backend for D3D12 errors instead of the old "Force
  DirectX 11 Mode" fix. Saved bottles, program overrides and game configs
  that still carry the setting load as before and drop it on the next save
  (#292, fixes #284).

  This removes the `forceD3D11` properties of `BottleSettings`,
  `ProgramOverrides` and `GameConfigVariantSettings` (and the matching
  `GameConfigVariantSettings` initializer parameter) from WhiskyKit's
  public API, and `GPUDetection.validateSpoofingEnvironment` no longer
  requires `D3DM_FEATURE_LEVEL_12_1` (#292).
- Environment variables Whisky set that no runtime it ships reads. On
  macOS 15.3 and later every launch carried eleven of them, among them
  `D3DM_VALIDATION`, `WINE_CPU_TOPOLOGY`, `WINE_DISABLE_FAST_PATH` and the
  `WINE_MACH_PORT_*` pair; the Rockstar, Epic, Battle.net and Paradox
  launcher presets added `DXVK_REQUIRED`, `WINE_DISABLE_NTDLL_THREAD_REGS`,
  `WINE_CPU_TOPOLOGY` and `WINE_DISABLE_FAST_PATH`; and GPU spoofing set
  `GPU_VENDOR_ID`, `GPU_DEVICE_ID`, `GPU_DESCRIPTION`, `GPU_MEMORY_SIZE` and
  `D3DM_SHADER_MODEL`. They no longer appear in the Active Environment
  Overrides list or in launch logs. Rockstar still gets DXVK, the Paradox
  preset now has no environment fix, and `WINEESYNC` and `WINEFSYNC` stay
  because the v2.5.0 runtime reads them (#301).

## [3.7.0] - 2026-08-29 (App)

### Added
- Failed dependency installs now record the last few KB of winetricks output
  in dependency-history.plist alongside the exit code, so the reason for a
  failure (such as a vc_redist checksum mismatch) is on disk next to the
  attempt instead of lost with the process (#233).
- Ways into a game from outside the window. A whisky:// URL scheme launches a
  Steam game (whisky://launch?steam=<appid>) or a pinned program
  (whisky://launch?pin=<name>), optionally scoped to a bottle. Only games
  installed in one of your bottles and pins that exist resolve; anything
  else is refused before Steam is involved. A URL arrival names what it is
  about to launch and asks first, with a per-target "always allow" so the
  dialog does not nag on repeat. The Dock menu lists your pins and launches
  them without confirming, since you are already in the app, and dropping an
  executable anywhere on the window opens the same run-this-file sheet as
  opening it from Finder (#226, part of #172).
- Discord integration, off by default and per bottle: Whisky can publish the
  running program as your Discord presence, and games that speak Discord's
  IPC themselves are bridged from inside the bottle to the host client, so
  their own rich presence works (#203, fixes #201).
- Metal 4 command encoding can be turned off for a single program. The
  bottle-wide default stays on; a toggle in the program's settings masks it
  for D3D12 titles whose renderer wedges on the Metal 4 submission
  path (#230).
- Whisky now opens onto a library of your games and pinned programs instead
  of a sidebar of bottles. Steam games show their own store artwork from the
  client's cache, other programs get a backdrop derived from their icon, and
  cards show running state and last-played times. Bottles are one click away
  under their own heading (#206).
- D3DMetal now uses its Metal 4 command encoding backend by default, with a
  toggle beside MetalFX for titles it does not suit. The engine ignores the
  setting on macOS versions without Metal 4 and on Direct3D 11 titles, so it
  is inert where it cannot help (#205).
- MetalFX upscaling via the DLSS bridge, on by default for D3DMetal bottles.
  The bridge DLL Apple ships was never deployed, so the MetalFX switch had
  nothing to act on (#204). Apple's NVAPI is deployed alongside it so games
  using NVIDIA Streamline actually offer the DLSS option, with launcher
  helper processes exempted per executable so their embedded browsers stay
  up (#222, fixes #198).
- British English localization, generated from the English strings and kept
  complete by a CI check, so systems set to English (UK) see proper spellings
  instead of raw localization keys (#208).

### Changed
- DLSS frame generation is now its own bottle setting, off by default, instead
  of riding on the MetalFX toggle. Both reach MetalFX through the same bridge,
  but frame generation ended the login session on the machine it was measured
  on: every command buffer carrying MetalFX work failed and WindowServer wedged
  in the GPU driver until its watchdog killed it. Upscaling is unaffected and
  stays on. Some NVIDIA Streamline titles refuse to start with frame generation
  off, Deep Rock Galactic among them, so those need the toggle flipped for that
  bottle (#231).
- The per-bottle Steam library screen has been removed; the library on the
  landing screen does that job for every bottle at once (#206).
- The bottle action bar now emphasizes Run as its primary control, with
  Liquid Glass styling on macOS 26 and bordered buttons on earlier
  releases (#210).
- The Sequoia Compatibility Mode toggle has been removed. The fixes it
  claimed to control ship unconditionally, so the switch changed nothing in
  either position (#216).

### Fixed
- Installing the Visual C++ Runtime no longer stalls on an invisible install
  wizard. winetricks was run without -q, so the vc_redist installer showed
  its setup dialog inside the prefix and waited for a click nothing in the
  Dependencies panel prompts for -- the process never exited, the
  winetricks.log entry was never written, and the panel stayed on "Not
  Installed" even after a successful install. The vcrun verbs now run
  unattended (#233).
- Five labels showed their raw localization key instead of text: the
  "currently using" line on the Recommended graphics card and the helper
  under it, the detected display size next to Virtual Desktop, and the exit
  code badge and footer in the console. Each interpolates a value, and the
  catalog only carried the plain key.
- "Analyze last run" and "View Latest Diagnosis" no longer open a small empty
  sheet that only cmd-period could dismiss. The sheet was presented on a flag
  while its content read a separate optional, which SwiftUI can evaluate
  before the value lands; both are presented from the value itself now.
- The bottle's "Export Diagnostic Report" and "View Latest Diagnosis" buttons
  can enable. A recorded crash diagnosis never stamped the program's last
  diagnosis date, so the buttons stayed disabled forever and the ZIP export
  was unreachable.
- The crash diagnosis sheet has a Done button. It had no control of its own,
  so the only way out was cmd-period or closing the window behind it.
- "Analyze last run" is disabled until the program has a run to analyze.
  Before the first run it clicked through to nothing.
- The crash diagnosis history on a program's page refreshes when a diagnosis
  is recorded while the page is open, instead of waiting for it to be reopened.
- A program pinned in a bottle created during the same session now shows up
  in the library, the Dock menu, and the menu bar extra right away. The
  bottle list was rebuilt at the end of creation, so the bottle page kept
  writing to an instance the rest of the app no longer read.
- "Terminate Wine processes when Whisky closes" (and a bottle's Always Kill
  policy) now actually ends the bottle's processes on quit. Two things kept
  it from working: the setting read as off until the toggle had been touched
  once, because its default was never written to disk, and the kill was
  queued asynchronously from the termination handler, so the app exited
  before it ran.
- "Audio Troubleshooting" no longer opens as a small empty sheet. Same cause
  as the diagnosis sheet: presented on a flag while the content read a
  separate optional; it is presented from the engine itself now.
- The bottle's Terminal button works for bottles whose name contains a space.
  The name was backslash-escaped inside double quotes, so the shell passed
  the backslashes through and WhiskyCmd reported that no such bottle exists.
- Guided troubleshooting no longer dead-ends on a findings card. Info steps
  such as "Missing dependencies found" only carry a Continue transition, and
  nothing followed it; the wizard now shows a Continue button there, and Skip
  moves on as well.
- Guided troubleshooting no longer reports "Problem resolved" when it has
  run out of automated steps. The flows' escalation node shares the export
  phase with the resolved node, and the wizard drew both the same way; a node
  that hands off to the escalation fragment now shows the escalation screen
  with its export and retry options.
- Applying a game configuration now sets the graphics backend it lists. The
  entry's legacy DXVK flag was written after the backend and its "off" value
  meant "back to Recommended", so every apply ended on Recommended while the
  toast said it had applied. The preview also no longer lists Sequoia
  Compatibility Mode, a setting that no longer exists.
- Export as Archive writes the bottle as `<folder>/...` entries instead of
  its absolute path, so the archive no longer carries the user's home
  directory name and extracts where it is opened. Neither export carries
  AppleDouble `._` files any more.
- The Duplicate Bottle sheet's confirm button says Duplicate, not Rename.
- Guided troubleshooting's install step names the verb it will install after
  a resumed session, and its game-database check sees the program the wizard
  was opened from.
- Cancelling a dependency install stops it. Cancel only closed the sheet,
  leaving winetricks and the installer it had spawned running in the bottle;
  it now cancels the install and ends the bottle's Wine processes.
- Diagnostic exports with "Include sensitive details" off no longer carry
  credentials in plain sight. Launch arguments were written to the archive
  verbatim regardless of the toggle, and log redaction only rewrote the home
  path, so a `-token` argument or a bearer token a game logged went out in a
  ZIP the sheet described as scrubbed. Arguments and both log members now
  have common secret shapes removed (`name=value` and `--name value` forms
  for token, password, secret and key style names, Bearer and Basic
  credentials, URL user info, sensitive query parameters, JWTs), and the
  sheet says so. It is best effort by nature; the toggle still exports raw.
- Running a winetricks verb from the bottle's Winetricks screen no longer
  hands the bottle's path to the terminal as shell text. A bottle imported
  from a directory whose name carried `$(...)` or backticks would have had
  that executed in the user's terminal; the command now goes through a temp
  script with every value quoted, the same route as the bottle's own Open
  Terminal, which also means it follows the preferred terminal setting
  (iTerm and Warp) instead of always opening Terminal.
- A Windows executable whose icon declares a bitmap height of exactly
  -2147483648 no longer crashes Whisky while the library renders its icon.
  The parser took the absolute value of that height before checking its
  range, and that value has no absolute value in 32 bits.
- Installing the Visual C++ Runtime from the Dependencies panel no longer
  fails silently on a stale checksum. Microsoft rotates the vc_redist
  binaries in place, so the SHA256 sums pinned in the bundled winetricks go
  stale between releases and the unattended install aborted with exit 1,
  leaving the panel on "Not Installed" with no hint why. The vcrun verbs now
  run with --force; every other verb keeps checksum enforcement (#233).
- A bottle opened on a runtime from the other Wine lineage no longer starts
  with an empty profile. Every Wine build names the profile after your Unix
  user, but CrossOver-lineage builds (the GPTK-capable v4 engines) hardcode
  `users/crossover` for the shell folders, so the same bottle had two profile
  directories depending on the engine and apps in it saw whichever was empty:
  Steam asked for a login again, saves were gone, nothing errored. Whisky now
  makes the profile reachable under both names before every launch, and only
  ever displaces a directory that is an untouched skeleton (moved aside inside
  the bottle, never deleted). Two populated profiles are left alone.
- The launch failure alert from the menu bar extra showed its raw localization
  key as a title instead of "Couldn't launch <name>". The key was looked up
  with the program name baked in, so it never matched the catalog entry; the
  name is now substituted into the translated string. The same alert serves
  Dock menu and whisky:// launches, so it would have shown far more often.
- Games that check the graphics driver version can start. D3DMetal answers the
  DXGI query with success and a version of -1, which reads back as
  65535.65535.65535.65535 and fails every minimum-driver check: Helldivers 2 put
  a modal "GPU drivers are out of date" box in front of the game. A runtime that
  carries the DXGI interposer is now deployed with it, answering the same version
  Wine already publishes for the adapter so the two agree. It has to be its own
  module rather than part of the D3D12 one, because the check happens before a
  game touches D3D12 at all. Runtimes without it are skipped as before (#227).
- DLSS frame generation is offered to games Steam launches. Whisky steers Steam
  itself onto DXVK so its Chromium helper paints, and it was stripping
  CX_ACTIVE_GRAPHICS_BACKEND along with the rest of the DXVK-versus-D3DMetal
  environment. That variable selects no backend: the only thing in the runtime
  that reads it is win32u, and all it does there is answer the hardware
  scheduling query. Steam's games inherit Steam's environment and run on
  D3DMetal, since DXVK has no d3d12, so stripping it left every one of them
  reporting that frame generation needs GPU hardware scheduling turned on. It
  now survives the DXVK and DXMT overrides, and is still dropped for wined3d,
  which is the one path with no D3DMetal behind it. The variable is only set
  at all when the bottle's frame generation toggle is on (#225, #231).
- Games that decode video themselves no longer fall back to a broken
  half-resolution path under D3DMetal: when the runtime ships the D3D12
  video processor interposer, it is installed automatically alongside the
  GPTK payload (#197).
- The Play Test Tone button now actually plays a tone. The test executable
  was never included in any build, so the button silently did nothing and
  then asked whether you heard it. The tone is also gentler: 600ms with
  fades instead of a 100ms full-scale click (#209).
- Audio settings, the console, and program overrides no longer show raw
  localization keys in place of text on English systems: the English source
  strings were missing from the catalog and have been restored (#207).
- Troubleshooting fixes now do what their cards say: the crash banner's
  buttons open the diagnosis they promise, remediation cards actually apply
  (winetricks installs run and report their real outcome, and a fix that
  cannot be performed is recorded as failed rather than applied), and the
  troubleshooting wizard is localized (#213).
- The shader cache toggle now controls the cache DXVK actually reads, and a
  dxvk.conf file placed in the bottle root is picked up at launch. The
  Recommended backend applies the same availability check as the backend
  picker, so it can no longer select a backend whose payload is missing and
  then fail at launch (#216).
- The audio driver and latency settings now actually take effect: they are
  written to the bottle's Wine registry at launch, which nothing did before,
  so the options were recorded but never applied (#214).
- Crash diagnosis now covers games that die later in a session, not just at
  launch: classification runs when the bottle's Wine session actually ends,
  and it reads the start of the log as well as the end, which is where
  missing-DLL and backend failures appear (#217).
- A D3DMetal bottle answers when a game asks whether hardware accelerated GPU
  scheduling is available. Wine only answers that query for a caller that says
  it is running on D3DMetal, and nothing said so, so the answer was always that
  the feature is not implemented. Since #231 the bottle says so only when its
  frame generation toggle is on.
- DirectX 12 games run again in a bottle set to DXVK or DXMT. Neither ships a
  d3d12 of its own and neither said so, so that one DLL quietly fell through to
  D3DMetal while the rest of the stack was not. A DX12 game took its adapter
  from one translation layer into the other and died before it drew anything,
  with no error of its own to show for it. Both now turn d3d12 off, so such a
  game falls back to DirectX 11 rather than half landing on something else, and
  a bottle or a single program set to D3DMetal gets real DirectX 12 back.
- Newly created bottles are now immediately interactive: the inFlight guard
  is reset after a successful creation so that state-dependent actions (move,
  export, duplicate) no longer require an app restart to become available.

## [3.6.1] - 2026-08-13 (App)

### Changed
- With D3DMetal installed, the Recommended graphics backend now resolves
  launchers to DXVK, since their Chromium-based clients cannot render on
  D3DMetal, while the games they start still resolve to D3DMetal. Bottles
  without D3DMetal installed behave exactly as before (#188).
- Interrupted runtime downloads now resume where they left off and retry
  transient failures automatically instead of restarting the full archive
  from zero. Partial downloads survive quitting the app, the Retry button
  continues rather than starts over, and a completed archive left behind by
  an interrupted setup is verified and reused. The SHA-256 integrity check
  before install is unchanged (#174).
- Pressing Play on a Steam game no longer creates settings files for every
  executable near the game's install folder: only the program that actually
  launches is materialized, so Play is snappier for games that ship many
  helper executables and bottles stop accumulating unused settings plists
  (#181).
- Waiting for a cold Steam client no longer spawns a Wine tasklist process
  every two seconds: a host-side process check answers the common
  nothing-running-yet case, so cold starts stop competing with the client
  they are waiting for (#189).

### Added
- Creating a bottle on an external or network volume now checks the location
  up front, while the creation sheet is still open: if macOS is withholding
  Files and Folders access, the sheet says so and offers a direct route to
  the privacy settings instead of failing later with a cryptic prefix error.
  The default location is checked on submit too, and creation stays disabled
  until the location is usable (#190, #191).
- Community translations from Crowdin for the new interrupted-setup message,
  covering all 22 supported languages (#195).

### Fixed
- The external-volume checks above now actually engage on disk images and
  other removable volumes that macOS cannot place on a bus: those volumes
  answer nil rather than false to the internal-volume query, so both the
  consent check and the capacity fallback had classified them as internal
  and never ran (#193).
- Bottles on non-APFS removable drives are no longer refused as "full" when
  the drive has plenty of space: the capacity check now falls back to the
  standard figure on external volumes, where the purgeable-space service
  behind the preferred figure has no backing and reports zero (#192).
- DLL overrides now reach Wine through the prefix registry instead of the
  WINEDLLOVERRIDES environment variable: the bottle's set goes to the prefix
  default and the launched program's resolved set to its own AppDefaults
  entry (helper processes like steamwebhelper.exe included). A launcher's
  graphics backend no longer silently becomes every game's backend, and
  per-program backend overrides now take effect instead of being masked by
  the inherited variable (#184, #185).
- The DLL Overrides section now lists the managed overrides of the graphics
  backend actually in effect: a DXMT bottle shows the four entries it applies
  at launch instead of none, and a stale legacy DXVK flag no longer credits a
  D3DMetal bottle with overrides that are never applied (#186).
- Program override settings now resolve Recommended before reporting: the
  DXVK sub-controls appear for a program that resolves to DXVK, and the
  inherited summary names the backend that actually runs instead of reading
  "Recommended" (#187).
- A bottle no longer shows up twice in the bottle list and `whisky list`
  when the registry holds the same path in two URL forms (with and without
  a trailing slash). The registry now compares canonical paths everywhere
  entries are added, and a registry already carrying duplicates is healed
  on first load (#183).
- `whisky run` now passes options it doesn't recognize through to the
  program, so `whisky run MyBottle app.exe --disable-gpu` works without a
  bare `--` separator. A program option that shares a name with one of
  run's own options still goes after `--`, which the help text now
  explains (#183).
- The command line tool now uses consistent exit codes: 64 with a usage
  block only for malformed invocations, and 1 with a plain error on stderr
  for well-formed commands that fail (no such bottle, game not found). The
  convention is documented in `whisky --help`, and `run` and `launch` still
  pass through the launched program's own exit code (#182).
- Steam game routes are now forgotten when their bottle is deleted instead
  of lingering in the routing store; removing a bottle from the list while
  keeping its files preserves the routes so a re-imported bottle picks them
  back up (#180).
- Output from very short-lived Wine processes is no longer occasionally
  lost: a race between the pipe reader and the termination drain could
  finish the process stream before the final chunk was delivered, dropping
  it from logs and the in-app output view. This was also the cause of the
  long-standing intermittent CI failure in the process stream tests.

## [3.6.0] - 2026-08-04 (App)

### Added
- Settings gains a Game Porting Toolkit section: point it at your own
  download of Apple's evaluation environment (the disk image or a mounted
  volume) and the D3DMetal payload is validated and imported. Imported
  payloads are stored safely across engine updates and deploy automatically
  once an engine capable of running them is installed; the section states
  plainly whether the current engine can (#164).
- Bottles with Steam installed now show a games library: installed games are
  listed with their state (running, downloading, update stalled), and Play
  brings the client up quietly, starts the game, and applies its community
  configuration for that launch only instead of rewriting bottle settings.
  Per-program settings you have tuned yourself still win over the community
  profile (#161).
- The command line tool gains `whisky games` (list a bottle's installed
  Steam games) and `whisky launch <appid>` (launch one), both with `--json`
  output. Launches route through the same pipeline as the app's Play
  button, remember which bottle an App ID last launched from, and need no
  `--bottle` flag for games installed in one place (#169).
- Whisky is now fully translated in all 22 supported languages: Arabic,
  Chinese (Simplified and Traditional), Czech, Danish, Dutch, Finnish,
  French, German, Italian, Japanese, Korean, Polish, Portuguese (Brazil
  and Portugal), Romanian, Russian, Spanish, Swedish, Turkish, Ukrainian,
  and Vietnamese. Translations are managed on Crowdin, where corrections
  and improvements from native speakers are welcome (#177).

### Changed
- Program shortcuts now launch through the live pipeline instead of baking
  the environment in when the shortcut is created: a shortcut made today
  picks up tomorrow's graphics, GameDB, and override changes. Existing
  shortcuts keep working; recreate a shortcut to adopt the new behavior
  (#169).

### Fixed
- The sidebar's running-status check no longer writes a log file per probe:
  at one probe per minute per visible bottle, the old path accumulated
  ~1440 stray log files per idle bottle per day and rescanned the whole log
  folder each time, all on the main thread. The probe now asks wineserver
  directly, with no logging side effects (#153).
- A failed bottle move no longer corrupts the bottle's state. Previously the
  pin and blocklist paths were rewritten (and saved) to point at the new
  location before the move was attempted, and the bottle stayed marked busy
  until the app restarted; both are now rolled back when the move fails
  (#154).
- Bottle actions no longer re-enable mid-operation: a bottle that is
  exporting, duplicating, or moving keeps its busy state even when the
  bottle list reloads (previously any registry reload, such as creating a
  bottle or re-importing an orphan, dropped the guard and let conflicting
  actions run against files still being copied) (#155).
- Games installed in a Steam library are no longer mistaken for the Steam
  client: executables under `steamapps/common` stop inheriting the client's
  compatibility profile and get their own launcher detection instead (a
  Rockstar title bought on Steam now detects the Rockstar launcher).
  Launches from the program list and pins also run launcher detection now,
  matching every other launch path (#160).
- Two programs sharing a filename (the classic `Launch.exe` case) no longer
  share one settings file. Settings are now keyed by the program's location
  inside the bottle, existing settings migrate automatically, and the old
  files are kept so downgrading loses nothing (#162).

## [3.5.2] - 2026-07-30 (App)

### Added
- Bottles on disk that aren't in the library — created by an older version,
  left behind by a reset registry, or restored from a backup of the Bottles
  folder — are now detected at startup and offered for one-click re-import
  (Closes #145).

### Changed
- Engine archive extraction is now staged: the archive is unpacked and its
  symlinks audited in a temporary directory, and only content that passes
  every safety check is moved into place. A rejected archive leaves the
  existing installation completely untouched (Closes #147).

### Fixed
- The backend picker no longer offers D3DMetal when the installed engine
  doesn't include it, and bottles already configured for D3DMetal show a
  warning explaining the WineD3D fallback instead of games failing silently
  at launch (Closes #146).
- The "Recommended" graphics backend now resolves to one the installed
  runtime actually provides: DXMT when the runtime bundles it, otherwise
  DXVK, and D3DMetal only when its payload is present. Previously it always
  chose D3DMetal, which the runtime doesn't ship, so fresh bottles silently
  fell back to wined3d and DirectX 11 games failed to launch out of the box
  (Fixes #141).
- First-run engine setup no longer fails with "Archive contains unsafe path"
  on systems whose language formats dates day-first (e.g. UK or French
  locales). The archive safety check parsed tar's localized listing and
  wrongly rejected every entry; the listing now runs with a pinned locale so
  it reads the same everywhere (Fixes #139).
- An unreadable bottle registry no longer silently wipes the bottle list. On
  startup the corrupt file is moved aside (an alert says where) and, when the
  file is in the older paths-only fallback format, the bottle paths are
  recovered instead of being overwritten with an empty list (Refs #61).
- Bottle creation now fails loudly when the new bottle can't be saved to the
  registry: the save is verified on disk and the existing failure alert (with
  copyable diagnostics) fires. Previously the error case existed but was never
  raised, so the bottle silently vanished on the next launch (Refs #61).
- Creating a bottle while the Wine runtime (WhiskyWine) isn't installed now
  shows a clear "runtime missing" error with a Run Setup button instead of a
  low-level file-not-found failure (Refs #61).
- The Winetricks button now shows an error when the bundled winetricks
  resources can't be found, instead of silently doing nothing (Refs #134).

## [3.5.1] - 2026-07-24 (App)

### Fixed
- Installing bottle dependencies (VC++, .NET, DirectX, fonts) and the Winetricks
  verb browser now work out of the box. `winetricks` was expected inside the
  downloaded Wine runtime but was never shipped there, so dependency installs
  failed with a missing-file error and the verb list showed empty. `winetricks`
  (and its verb catalog) are now bundled in the app itself, so they work on a
  clean install with no extra setup (Closes #134).

## [3.5.0] - 2026-06-14 (App)

### Added
- Bottle configuration options now carry inline descriptions explaining what
  they do. The Wine section (Windows version, build, enhanced sync, DPI, Retina
  mode) and the DXVK section (DXVK, async, HUD) previously had no explanation;
  each now shows a one-line caption so you can make an informed choice without
  hunting through docs (Closes whisky-app/whisky#807).
- Optional menu-bar extra (**Settings → General → "Show Whisky in the menu
  bar"**, off by default). When enabled, a menu-bar item lets you launch a
  bottle's pinned programs, reopen Whisky, or quit without the main window
  focused — and Whisky keeps running after the window is closed, so it stays
  reachable from the menu bar and running Wine processes aren't terminated.
  When disabled, behaviour is unchanged (Closes whisky-app/whisky#571).

### Changed
- Scanning a bottle for installed programs now runs off the main thread —
  walking the `Program Files` trees and parsing each executable's metadata no
  longer blocks the UI, so opening or switching to a bottle with many installed
  programs no longer hitches. The programs list shows a progress indicator while
  the scan runs (Closes whisky-app/whisky#574).
- Update checks are now gentler: a scheduled background check that finds a new
  version no longer interrupts you with a focus-stealing dialog. Instead a Dock
  badge appears and the "Check for Updates" menu item reads "Install Update…",
  so you can apply it when ready. User-initiated checks and the install itself
  are unchanged (Closes whisky-app/whisky#765).

## [3.4.0] - 2026-06-13 (App)

### Added
- DXMT (Direct3D 11 → Metal) as a selectable per-bottle and per-program
  graphics backend, marked Experimental. Deployed per-bottle like DXVK
  (native DLLs in the prefix), so selecting it for one bottle never affects
  others. Requires the matching Wine runtime that bundles the DXMT backend
  (shipped alongside this release); the backend card explains how to update
  when it's unavailable. D3DMetal remains the recommended default.

### Fixed
- Per-program graphics overrides now reliably win over the bottle's
  setting: the override UI's legacy DXVK flag could silently re-enable or
  disable the wrong translation layer when an explicit backend was chosen
  for a program.
- Installing or updating the Wine runtime no longer erases the rest of
  Whisky's Application Support folder. Previously the installer wiped the
  whole folder instead of just the runtime, destroying unrelated app state —
  including the telemetry queue and anonymous ID, which is why a completed
  install could go missing from the opt-in funnel.
- A launch error for a Windows program opened from Finder is no longer
  silently swallowed — it now surfaces as an error notification instead of
  only being logged while the dialog closes.

### Changed
- Wine runtime updated to Libraries v3.1.1, which ships DXMT 0.80 as the
  native per-bottle backend (see Added). Wine 11.0 and DXVK 1.10.3 are
  unchanged from the previous runtime.

## [3.3.0] - 2026-06-11 (App)

### Added
- Optional, **opt-in** anonymous usage telemetry. A checkbox during first-run
  setup (off by default, changeable anytime in Settings → Privacy) enables five
  anonymous events covering the first-run funnel — runtime install
  started/succeeded/failed (with a coarse reason), first bottle created, first
  program launch attempted — so install failures in the field become visible.
  The first-program-launch event now fires from both the programs list and a
  program's detail view, so no real launch path is missed. Nothing is sent
  without explicit consent; no person profile is created, and no personal data,
  paths, or raw error text is ever included. The full event list, the SDK context
  that accompanies it, and the IP/GeoIP handling are documented in the README and
  SECURITY.md.

### Fixed
- The first-run telemetry opt-in is now always reachable: when the Wine runtime
  is missing, setup no longer skips straight past the welcome screen (the only
  place the consent checkbox lives) before you can make a choice.
- Bottle and per-program settings are now written atomically, so a crash
  mid-save can no longer leave a truncated settings file that wipes the
  configuration.
- Every persisted settings choice — graphics backend, performance and resolution
  presets, Windows version, launcher mode/type/locale and spoofed GPU vendor,
  audio driver/latency/output mode, clipboard and process-cleanup policies, and
  the per-program equivalents — now tolerates an unknown value written by a newer
  Whisky. A single unrecognized choice falls back to its default (per-program
  overrides fall back to inheriting the bottle's choice) instead of failing to
  load the entire bottle's settings.
- An unreadable settings file is no longer silently overwritten. When a bottle's
  `Metadata.plist` or a program's settings plist can't be decoded (corruption or
  an unexpected file version), the original is moved aside to a
  `.corrupt-<timestamp>` sibling before defaults are written, so the unreadable
  data is preserved for recovery rather than destroyed.
- Closed several crash vectors when opening a Windows executable with crafted or
  corrupt headers during icon extraction (also reached by the Finder thumbnail
  extension): overflow traps in resource-offset math, unbounded recursion on
  circular or pathologically deep resource directories, and header reads
  straddling the end of a truncated file. Resource offsets are now resolved with
  overflow-checked math, the directory walk is depth-capped, and short reads are
  rejected instead of loading past the buffer.
- Hardened icon and thumbnail extraction against crafted executables that could
  previously hang the parser or render garbage: resource directory entry counts
  are clamped to the file size, the whole resource walk shares a total-entry
  budget so fan-out can't amplify, and icon bitmap dimensions and palette lengths
  are validated before reading pixels. An executable with no usable icon now
  falls back to a generic system icon instead of showing a blank tile.
- The "Failed to Export Diagnostics Report" alert is now localizable instead of
  English-only, matching the rest of the launcher diagnostics UI.

## [3.2.0] - 2026-06-10 (App)

### Added
- The Wine runtime download is now verified against a published SHA-256 before
  installation. A corrupted or truncated download is caught and rejected with a
  clear error and a retry, instead of unpacking a broken runtime. Runtime
  metadata that predates the published checksum still installs unchanged.

### Fixed
- Bottle creation now validates the chosen location before doing any work: if
  the folder isn't writable or the disk is nearly full, you get a clear,
  actionable error up front instead of the bottle silently disappearing after a
  cryptic Wine failure. Builds on the bottle-creation diagnostics added for
  issue #61.
- Runtime installation failures now surface their cause. `install(from:)`
  propagates the underlying error (missing tarball, disk full, archive
  extraction failure) instead of swallowing it, so the setup screen shows the
  specific reason and the diagnostics report captures it.
- A half-installed Wine runtime is no longer mistaken for a working one. The
  install check now requires the `wine64` binary on disk, not just the version
  file, so a partial extraction or removal prompts a clean re-install instead of
  leaving every bottle to fail with cryptic Wine errors.
- Bottle-creation error messages are now localizable instead of English-only,
  so non-English users see translated text when creation fails.

### Documentation
- Landing page (`frankea.github.io/Whisky`) now shows app screenshots, adds an
  honest "Graphics backends" section (D3DMetal default, why DXVK is pinned at
  1.10.3 by design, and the Wine-wide anti-cheat limitation), and bumps the
  advertised version to 3.1.0.
- Replaced the dead "Game Support wiki" links (the wiki page bounced to the repo
  root) across the README, landing page, and issue templates with the bundled
  Game Configurations database.

## [3.1.0] - 2026-06-08 (App)

### Added
- **File → Migrate from the Original Whisky** discovers bottles created by the
  archived original app (`com.isaacmarovitz.Whisky`) and imports them in one
  step, with checkboxes to choose which. Bottles are referenced in place —
  nothing is moved or copied — so the import is non-destructive and the original
  app keeps working, replacing the previous manual export/import dance.
- Bottle creation now copies host fonts (Arial Unicode, Arial, Tahoma) into
  `drive_c/windows/Fonts` so Unity titles render fallback glyphs instead of
  empty boxes (Closes whisky-app/whisky#1050).
- File pickers for "Run" and "Pin Program" now accept `.msix`, `.appx`,
  `.appref-ms`, and `.url` files in addition to `.exe`/`.msi`/`.bat`. Steam
  desktop shortcuts (`.url`) launch correctly via Wine's `start` handler
  (Closes whisky-app/whisky#756, whisky-app/whisky#815, whisky-app/whisky#826).
- Winetricks verb browser is searchable: filter the verb table by name or
  description (Closes whisky-app/whisky#763).
- Wine inherits the host timezone (`TZ`) so games keying off date/time render
  correctly instead of treating the bottle as UTC
  (Closes whisky-app/whisky#1001).
- PE icon extraction returns a generic Windows-executable system icon when
  parsing fails, so program tiles and pins never render blank
  (Closes whisky-app/whisky#687).
- Display sleep / screen saver is now suppressed via an `IOPMAssertion` for
  as long as any Wine process is registered. Controllers don't generate user
  activity events on macOS, so without this, gaming with only a controller
  would still trigger the screen saver
  (Closes whisky-app/whisky#547).
- Bundled GameDB ships 29 new per-game entries with curated configs that
  GAME-02/GAME-03 surface as one-click recommendations:
  - Diablo IV, Skyrim Special Edition, Warhammer 40,000: Space Marine
    (Closes whisky-app/whisky#813, whisky-app/whisky#1125, whisky-app/whisky#1246).
  - AVX-off recipes for Granblue Fantasy: Relink, Turtle WoW
    (Closes whisky-app/whisky#508, whisky-app/whisky#805).
  - DXVK + runtime recipes for Age of Empires II DE, Bannerlord II,
    Warframe, Thunderstore Mod Manager, Animal Well, Supermarket Together,
    Talos Principle 2, Street Fighter 6, PS Plus PC App, Fields of Mistria,
    Horizon Forbidden West, Injustice 2, Monster Hunter Wilds, Trackmania
    2020, Trackmania Nations Forever, Team Fortress 2, Potion Craft,
    TMNT: Shredder's Revenge, Assetto Corsa, Futureport 82
    (Closes whisky-app/whisky#314, whisky-app/whisky#524, whisky-app/whisky#548,
    whisky-app/whisky#594, whisky-app/whisky#647, whisky-app/whisky#679,
    whisky-app/whisky#699, whisky-app/whisky#757, whisky-app/whisky#769,
    whisky-app/whisky#782, whisky-app/whisky#845, whisky-app/whisky#867,
    whisky-app/whisky#880, whisky-app/whisky#891, whisky-app/whisky#982,
    whisky-app/whisky#1026, whisky-app/whisky#1037, whisky-app/whisky#1105,
    whisky-app/whisky#1192, whisky-app/whisky#1236, whisky-app/whisky#1281,
    whisky-app/whisky#1350).
  - D3DMetal-preferred recipe for Among Us (DXVK shadow glitch)
    (Closes whisky-app/whisky#1123).
  - "Broken/unplayable" entries for Cities: Skylines II and Metal Gear Solid
    Master Collection Vol. 1 with diagnostic notes
    (Closes whisky-app/whisky#1032, whisky-app/whisky#1268).
  - Classic-DDraw recipe (wineD3D + WinXP) for Zuma Deluxe
    (Closes whisky-app/whisky#484).
- Input config gains "Map Command Key to Windows Ctrl" toggle (under
  Controller Compatibility Mode). Writes
  `HKCU\Software\Wine\Mac Driver\{Left,Right}CommandIsCtrl` so common
  Cmd+A/C/V/S keystrokes register inside Wine apps as Ctrl+A/C/V/S
  (Closes whisky-app/whisky#1060).
- Setup/Welcome view's "Uninstall" button now offers two options: remove the
  WhiskyWine runtime only (preserves bottles for later reinstall) or remove
  everything (runtime + default bottles directory + BottleData registry).
  Bottles at custom paths outside the default directory are preserved
  (Closes whisky-app/whisky#411).
- The bundled DXVK version is now tracked alongside the runtime version. The
  WhiskyWine version record carries an optional `dxvkVersion`, and the setup
  diagnostics report gained a `[VERSION]` section listing the installed runtime
  and DXVK versions to speed up triage of runtime-mismatch issues. The field is
  backward-compatible: runtime plists without it still load.

### Changed
- Diagnostic reports (WhiskyWine setup and Wine prefix) now link to this fork's issue tracker
  (`frankea/Whisky`) instead of the archived upstream, so reports reach a maintained repo. Internal
  Logger subsystems and notification names also moved off the archived `com.isaacmarovitz.Whisky`
  namespace onto `com.franke.Whisky`.
- Bundled GameDB grows by 4 more entries from the third-pass retriage:
  DJMAX RESPECT V (Korean fonts + DXVK), They Are Billions (vcrun + DXVK),
  SpellForce 3 (corefonts + d3dcompiler), Fallout 4 (Sequoia compat + xact)
  (Closes whisky-app/whisky#748, whisky-app/whisky#890,
  whisky-app/whisky#980, whisky-app/whisky#1312).
- Bundled GameDB gains 20 more entries from the fourth-pass retriage —
  full coverage of the long tail of mainstream titles in the upstream
  backlog: Jusant, Ready or Not, Persona 3 Reload, Binding of Isaac,
  Trackmania Turbo, It Takes Two, Tales of Berseria, Cobalt Core,
  Psychonauts 2, Assassin's Creed Odyssey, killer7, Train Sim World 5,
  Black Mesa, Far Cry 4, Severed Steel, Halo: Master Chief Collection,
  Mortal Kombat Komplete Edition, YS X: Nordics, Slime Rancher 2,
  Monster Hunter: World (Iceborne) (Closes whisky-app/whisky#279,
  whisky-app/whisky#631, whisky-app/whisky#694, whisky-app/whisky#727,
  whisky-app/whisky#829, whisky-app/whisky#1025, whisky-app/whisky#1108,
  whisky-app/whisky#1119, whisky-app/whisky#1124, whisky-app/whisky#1137,
  whisky-app/whisky#1157, whisky-app/whisky#1160, whisky-app/whisky#1162,
  whisky-app/whisky#1180, whisky-app/whisky#1190, whisky-app/whisky#1208,
  whisky-app/whisky#1214, whisky-app/whisky#1235, whisky-app/whisky#1258,
  whisky-app/whisky#1320). The bundled DB now covers 79 titles.
- Diagnostic system-info reports use sysctl-based hardware detection
  (`hw.optional.arm64`) instead of the `#if arch(arm64)` compile-time
  macro, so a universal binary running its x86_64 slice through Rosetta
  no longer misreports the host as Intel
  (Closes whisky-app/whisky#1097).
- Installed-programs list filters out known launcher helpers and crash
  reporters (steamerrorreporter, steamservice, steamwebhelper, GameOverlayUI,
  vc_redist, UEPrereqSetup, the CrossOver HTML engine helper, etc.) so the
  visible list stays clean by default while leaving the user blocklist for
  app-specific filtering
  (Closes whisky-app/whisky#432, whisky-app/whisky#1215).
- WhiskyWine download survives transient Wi-Fi/Ethernet/VPN disconnects via
  `waitsForConnectivity` and bounded request/resource timeouts so a stalled
  download surfaces an error instead of hanging forever
  (Closes whisky-app/whisky#293, whisky-app/whisky#995, whisky-app/whisky#1020, whisky-app/whisky#1070).

### Fixed
- Wine no longer pegs a CPU core when a running process goes quiet. After a
  process closed its stdout/stderr but kept running, the pipe's readability
  handler fired continuously on the permanently-readable EOF condition. The
  handler now removes itself on EOF (the final bytes are still drained when the
  process exits), so an idle Wine process no longer spins
  (Closes whisky-app/whisky#917, whisky-app/whisky#1010).
- Moving a bottle no longer wipes its pinned-program list. The `move()` loop
  was shadowing the bottle's `url` with `pin.url`, causing
  `updateParentBottle` to compare a pin path against itself instead of the
  bottle root. Pin paths are now correctly rewritten to point at the new
  bottle location (Closes whisky-app/whisky#830).
- Right-click "Add to blocklist" no longer creates duplicate entries. The
  context-menu actions dedupe against the existing blocklist before
  appending, both for single-row and multi-selection cases
  (Closes whisky-app/whisky#431).
- DXVK installation no longer stops short when the bundle directory contains a
  non-DLL file. The copy loop returned on the first non-`.dll` entry (e.g. a
  stray `.DS_Store`), which could leave some DXVK DLLs uninstalled; it now skips
  non-DLL entries and continues.
- Pinning start-menu programs no longer stops at the first already-pinned entry.
  The pin loop returned early once it found a program already in the pin list,
  leaving every subsequent start-menu program unpinned; it now skips that entry
  and continues processing the rest.

### Documentation
- Added project governance and support docs: `docs/GOVERNANCE.md` (honest single-maintainer
  continuity stance), `docs/SUPPORT.md` (where to file and what to expect), and
  `docs/DEPENDENCIES.md` (pinned Wine/DXVK/D3DMetal/DXMT runtime components and their sources).
- Documented the reproducible runtime-assembly procedure in `docs/ReleaseWorkflow.md` (previously
  marked "out of scope") and added a weekly `RuntimeTrack` workflow that flags when a bundled runtime
  component falls behind upstream. The bug-report template now asks reporters to confirm they're on
  this fork rather than the archived original.
- `SECURITY.md` now documents how Wine/DXVK runtime vulnerabilities are handled — pinned versions are
  tracked against upstream, and a critical bundled-component CVE triggers an out-of-band runtime rebuild
  and release. Added `FUNDING.md` describing the volunteer, single-maintainer sustainability model.
- Removed the inherited CrossOver affiliate links (`ad=1010`) from the README and funding config; this
  fork has no affiliate or revenue-sharing arrangement, and those links credited the original project.

## [3.0.1] - 2026-05-01 (App)

### Fixed
- WhiskyWine install hung at "Installing WhiskyWine — Almost there" because
  `Tar.validateArchivePaths` waited for the `tar -tvzf` process to exit before
  reading its stdout pipe. With the 313 MB Wine Libraries archive the verbose
  listing easily exceeds the pipe buffer, so tar blocked writing while Whisky
  waited for it to finish — a classic pipe deadlock. The pipe is now drained
  before `waitUntilExit`.

## [3.0.0] - 2026-05-01 (App)

First app release of the active community fork of [whisky-app/whisky](https://github.com/whisky-app/whisky)
(archived April 2025). Resolves all 54 v1.0 milestone requirements covering 10 categories of
upstream issues (#40, #41, #42, #43, #44, #45, #47, #48, #49, #50). Bumps the macOS minimum
to 15 (Sequoia).

### Added
- Guided troubleshooting wizard with step-by-step diagnostic flows for 8 issue categories (Issue #50)
- Terminal application selection: choose between Terminal, iTerm2, or Warp (Refs #47, upstream #911)
- Duplicate bottle feature for cloning bottles without export/import (Refs #47, upstream #822)
- App Nap management: disable macOS process throttling for better game performance (Refs #47, upstream #1297)
- Controller & Input Compatibility settings for game controller detection issues (Issue #42)
- Toast notifications showing launch success/failure feedback (Refs #49)
- Archive progress indicator with toast notifications for bottle export (Refs #49, upstream #827)
- Icon caching for faster program list loading (Refs #49, upstream #941)
- Improved UX for unavailable bottles with warning icon and quick remove button (Refs #49, upstream #1039)
- Retry button for failed config values (Build Version, Retina Mode, DPI) (Refs #49, upstream #967)
- Comprehensive Launcher Compatibility System including detection, diagnostics, and configuration
- Stability diagnostics export for crash/freeze reports (Refs #40)
- WhiskyWine download/install diagnostics with copy-to-clipboard workflow (Issue #63)
- SwiftFormat integration for automated code formatting
- DocC documentation for WhiskyKit public API
- Code coverage reporting and badges
- GitHub Pages and Releases infrastructure
- WhiskyKit test infrastructure and initial test suite
- Dependabot configuration for dependency updates

### Changed
- Refactored shared program launch logic into reusable `LaunchResult` and `launchWithUserMode()` (Issue #68)
- Refactored `BottleSettings` and `Wine` modules into smaller, focused components
- Replaced `print()` statements with `os.log` Logger for better debugging
- Consolidated CI workflows for improved efficiency
- Implemented proper thread safety by removing `@unchecked Sendable` usage
- Raised minimum deployment target from macOS 14 (Sonoma) to macOS 15 (Sequoia)
- AVX toggle and Sequoia compatibility mode are now always visible (no longer gated by OS version)

### Fixed
- Fixed Terminal launch (shift-click) producing malformed commands due to double-escaping (Issue #71)
- Fixed localization fallback showing raw keys to non-English users (Refs #49)
- Fixed WhiskyCmd `run` command not launching programs (now uses Wine directly) (Refs #49, upstream #1088, #1140)
- Corrected Dependabot Swift configuration
- Capped Wine process logs and pruned old logs to prevent excessive disk usage (Issue #46)
- Surface bottle creation failures with diagnostic information (Issue #61)
- Fixed winetricks dependency installs failing when %AppData% is empty (Issue #64)
- Fixed hardcoded "crossover" username in user profile path detection
- Added Wine prefix validation before running winetricks with repair option

### Security
- Process environment logging now records keys only (not values) to avoid persisting secrets in logs

### Removed
- Unmaintained CLI dependencies (SwiftyTextTable, Progress.swift)
- Removed `#available(macOS 15, *)` availability checks as macOS 15 is now the minimum

### Documentation
- Added comprehensive Launcher Troubleshooting and Steam Compatibility guides
- Removed obsolete Markdown files from the root and `docs/` directory
- Updated `README.md` and `CONTRIBUTING.md` to reflect current project state
- Consolidated documentation into the `docs/` directory

## [3.0.0] - 2026-01-18 (Wine Libraries)

### Changed
- Upgraded Wine from 7.7 to 11.0 (Gcenx stable build) for improved application compatibility
- Updated DXVK to macOS-compatible v1.10.3

### Fixed
- Steam "steamwebhelper is not responding" error caused by stubbed WSALookupServiceBegin (Issue #72)
- Improved networking stack for better launcher compatibility

## [2.5.0] - 2026-01-10

### Added
- Initial release of Whisky Wine binaries for this fork
- Wine/GPTK libraries packaged as `Libraries.tar.gz`
- GitHub Pages hosting for version metadata
- Sparkle appcast support for automatic updates
- Release workflow documentation

### Changed
- Fork setup with new distribution infrastructure
- Updated GitHub Pages URLs for the frankea fork

### Documentation
- Added `RELEASE_WORKFLOW.md` for publishing releases
- Added `DOCUMENTATION_AUDIT.md` for tracking documentation status
- Updated `README.md` with fork-specific information

---

## Categories Guide

When adding entries to this changelog, use the following categories:

- **Added** - New features
- **Changed** - Changes in existing functionality
- **Deprecated** - Soon-to-be removed features
- **Removed** - Now removed features
- **Fixed** - Bug fixes
- **Security** - Vulnerability fixes
- **Documentation** - Documentation-only changes

[Unreleased]: https://github.com/frankea/Whisky/compare/v3.0.0...HEAD
[3.0.0]: https://github.com/frankea/Whisky/releases/tag/v3.0.0
[2.5.0]: https://github.com/frankea/Whisky/releases/tag/v2.5.0

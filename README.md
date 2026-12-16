# Game Theme Music (for Millennium)

Plays a game's main menu theme while that game is **selected in your Steam
library** - like a console's game hub. Click another game and the current
theme fades out with the same fade a library leave has; the new game's theme
fades in once it is silent.

**No files to hunt down:** when a selected game has no local track yet, the
plugin can search YouTube via `yt-dlp` for `<game> main menu theme`,
download the theme automatically, or play exactly the track you picked for a
game - a pasted link or an audio file from your disk, per game. Downloads run **in the
background** while you keep browsing - the theme starts as soon as it lands,
and a small status note in the bottom-left corner of the library shows what
is happening (including *why* a fetch failed). Downloaded files are cached -
see [Auto-fetch](#auto-fetch) below.

Built for the [Millennium](https://steambrew.app) Steam client modding framework.

> **Updating from v1.1.0?** That version had a bug where the settings page
> showed *"Could not read the music folder (backend not running?)"* even
> though the backend was fine: the RPC handlers were registered in a way
> Millennium never exposed. **v1.2.0 fixes it** - replace the plugin folder
> and fully restart Steam.
>
> **Updating from v1.2.x or older?** v1.2.x used a second download source
> *first*, which nowadays often rejects non-browser clients with a Cloudflare
> challenge, so auto-fetch could silently fail. That source is removed
> entirely; yt-dlp is the one source now, and the plugin brings its own - see
> [Bundled tools](#bundled-tools).
>
> **Updating from v1.3.x?** v1.3.x needed a `yt-dlp` that Millennium's backend
> could actually run, which is not the one installed for your user or
> system-wide on most Linux setups. **v1.4.0** fetches a standalone
> `yt-dlp` and `ffmpeg` into `<config>/bin/` itself at the first Steam start,
> runs `yt-dlp -U` at every start, and adds a *Bundled tools* section with
> **Update yt-dlp** / **Update ffmpeg** buttons to the settings panel (see
> [Bundled tools](#bundled-tools)). Replace the plugin folder and fully
> restart Steam; your `settings.json` and music are kept.
>
> **Updating from v1.4.0?** **v1.4.1** shows the progress of the bundled
> yt-dlp / ffmpeg download and update in the library's status note (percent
> and megabytes, then the result), and no longer cuts the current theme off
> when you click another game in the library. Replace the plugin folder and
> fully restart Steam; your settings, music and the bundled tools are kept.
>
> **Updating from v1.4.1?** **v1.4.2** gives a game switch the exact fade a
> library leave has: the current theme fades out to silence, and only then
> does the new game's theme fade in. v1.4.1 crossfaded the two themes over
> each other (which can sound uneven), and a fade in between (volume knob,
> mute) could still make it stop the old theme mid-fade. Replace the plugin
> folder and fully restart Steam; your settings, music and the bundled tools
> are kept.
>
> **Updating from v1.4.2?** **v1.5.0** adds per-game control: set one game's
> theme from a link or an audio file (copied into the music folder), turn a
> single game's music off, and remove a game's theme again, all in the new
> *Per-game themes* section of the settings panel. The old fallback download
> source is gone; yt-dlp is the only source. Replace the plugin folder and
> fully restart Steam; your settings, music, per-game settings and the
> bundled tools are kept.
>
> **Updating from v1.5.0?** **v1.6.0** pauses the theme with the window:
> minimized (or closed) it fades out and pauses, back on screen it fades in
> where it left off. In the panel, the per-game fields now live inside the
> *Theme tracks* section, the plain detected-tracks column below it is gone
> (the per-game rows show the same and more), and the floating *Theme music*
> toggle on game pages is removed - the per-game on/off lives in the settings
> panel. Replace the plugin folder and fully restart Steam; your settings,
> music, per-game settings and the bundled tools are kept.

## Play bar toggle (v1.7.0)

On a game's library page a music-note button sits next to the gear (desktop
mode). It turns that game's theme off or back on, the same setting as *Theme
music* in the settings panel. It copies the gear button's classes, so it takes
the look of the active Steam theme.

## Settings layout

The panel switches to a stacked layout when it is under 600 px wide or the
window is taller than it is wide.

## Requirements

- **Millennium v3.7.0 or newer** - https://steambrew.app
- Steam desktop client (desktop library mode is fully supported; Big Picture
  mode is best-effort)
- Nothing to install for auto-fetch: since v1.4.0 the plugin downloads its
  own standalone `yt-dlp` and `ffmpeg` on the first Steam start - see
  [Bundled tools](#bundled-tools). A system `yt-dlp` is only used when you
  turn that off ([Installing yt-dlp](#installing-yt-dlp)).

## Install

1. Copy the whole `game-theme-music` folder into Millennium's plugins folder:
   - Windows: inside your Millennium install, e.g.
     `C:\Program Files\Steam Millennium\plugins\`
   - Linux: `~/.local/share/millennium/plugins/`
2. Restart Steam **completely** (Steam > Exit, then start it again).
3. Open Steam **Settings > Millennium** and enable **Game Theme Music**.

## Add your games' themes (manual way)

1. Find the game's **AppID** - open its store page, the number in the URL:
   `https://store.steampowered.com/app/72850/...` → `72850`.
2. Name your audio file after it: `72850.mp3`.
3. Drop it into the plugin's music folder:
   - Windows: `<Millennium install>\music\` (e.g.
     `C:\Program Files\Steam Millennium\music\`)
   - Linux: `~/.config/millennium/music/`
   
   The settings panel shows the exact path on your machine and has an
   **Open folder** button.
4. Click the game in your library - the theme plays. No restart needed.
   (If it was already selected, click another game and click back.)

Supported formats (one file per game, checked in this order):
`.mp3` `.ogg` `.m4a` `.flac` `.wav` `.opus` `.aac` `.webm`

Tip: many games ship their soundtrack inside their install folder
(`steamapps\common\<game>`), often as `.ogg` - just copy and rename the menu
track. Otherwise use your own rip/recording that you legally own.

## Auto-fetch

When you select a game that has **no** local track and *Fetch missing themes*
is enabled (default), the plugin searches for the theme once per game:

1. **yt-dlp (YouTube)** - searches YouTube for `<game name> main menu theme`
   and saves the top result as audio. The download runs as a detached
   background process, so the plugin stays responsive even for slow fetches.
2. **A link you set yourself** - the *Per-game themes* section of the
   settings panel can pin one game's theme to an exact URL (a YouTube video
   or any direct audio link); yt-dlp then downloads that link instead of
   searching.

If the game's display name could not be read from Steam's library data, the
backend asks the public Steam store API for it before searching. You can
always override the search with a `<appid>.txt` file (see below).

Everything is cached in the music folder, so a downloaded theme plays
instantly on later visits. On Linux, this folder is
`~/.config/millennium/music/`. Raw yt-dlp downloads are saved as
`<appid>.webm` or `<appid>.m4a`; when MP3 extraction succeeds, the file is
saved as `<appid>.mp3` instead. Delete the downloaded audio file to make the
plugin fetch that game's theme again. A `<appid>.meta.json` sidecar next to it
records where the file came from.

To correct a search result, create `<appid>.txt` in the same music folder and
put the exact search term you want yt-dlp to use in that file.

**Fetch and debug logs (Linux):** yt-dlp's own output is saved to
`~/.config/millennium/music/<appid>.fetch.log`. The plugin's own debug lines
are saved to `~/.config/millennium/game-theme-music-debug.log`.

While a download is running you will see a small status note in the
bottom-left corner of the library (searching / theme ready / failure reason).
Since v1.4.1 the same note follows the bundled yt-dlp / ffmpeg download and
update at a Steam start, and says how it ended - see
[Bundled tools](#bundled-tools). Since v1.6.0 the theme also follows the
window: minimize Steam (or close the watched window) and it fades out and
pauses; bring the window back on screen and it fades in where it left off.
and the plugin stays fully usable. If the download outlives the game
selection, the theme simply starts the next time you select that game.

Useful knobs (Steam Settings > Millennium > Game Theme Music):

| Setting               | Default   | Meaning                                        |
|-----------------------|-----------|------------------------------------------------|
| Fetch missing themes  | on        | Master switch for auto-download                |
| yt-dlp (primary)      | on        | Use the YouTube source                         |
| yt-dlp command        | `yt-dlp`  | Optional override: name or full path of your own yt-dlp; `yt-dlp` = bundled copy |
| Manage tools automatically | on        | Download a standalone yt-dlp and use it first    |
| Update yt-dlp at startup | on        | Run `yt-dlp -U` at every Steam start              |
| Download ffmpeg          | on        | Fetch ffmpeg for mp3 and pass it to yt-dlp        |
| Per-game themes         | per game  | Link, file, on/off and removal for single games - see below |

### Installing yt-dlp

**You do not have to install yt-dlp any more.** Since v1.4.0 the plugin
keeps its own standalone copy and prefers it (see
[Bundled tools](#bundled-tools)). Only if you turn *Manage tools
automatically* off - or delete the `bin` folder - is a system yt-dlp used.

The plugin looks for yt-dlp in this order: the *yt-dlp command* setting (if
you changed it from `yt-dlp`), the bundled copy in `<config>/bin`, then
`PATH`, `~/.local/bin/yt-dlp`, `/usr/local/bin/yt-dlp`, `/usr/bin/yt-dlp`,
`/opt/yt-dlp/yt-dlp`, and finally `python3 -m yt_dlp` - so a
`pip install --user yt-dlp` works even when Steam's environment does not
have `~/.local/bin` on PATH. It remembers the first one that answers.
A system install, if you want one:

- Arch/Artix: `sudo pacman -S yt-dlp`
- Debian/Ubuntu: `sudo apt install yt-dlp`
- Windows: `winget install yt-dlp.yt-dlp`
- Any platform with Python: `pip install yt-dlp` (a `--user` install is fine)

MP3 extraction needs `ffmpeg`. With *Download ffmpeg* on (default) the
plugin fetches a static ffmpeg into the same folder and hands it to yt-dlp with
`--ffmpeg-location` - nothing to install. With it off, yt-dlp uses an `ffmpeg`
on your PATH (`pacman -S ffmpeg`, `apt install ffmpeg`, ...). Without any
ffmpeg the plugin still works - it then keeps the raw downloaded stream
(`.m4a`/`.webm`), which Steam plays just fine.

### Bundled tools

A Millennium plugin often cannot run the `yt-dlp` that is installed for your
Linux user or system-wide (Steam's process environment is not your shell's), so
since **v1.4.0 the plugin fetches a standalone copy itself** - and the
`ffmpeg` that yt-dlp needs to convert to mp3, the same way:

| Tool    | Where it comes from                                                      | File in `<config>/bin/`   |
|---------|---------------------------------------------------------------------------|-----------------------------|
| yt-dlp  | official releases: `github.com/yt-dlp/yt-dlp/releases/latest`            | `yt-dlp` (`yt-dlp.exe`)    |
| ffmpeg  | static builds from `github.com/eugeneware/ffmpeg-static`                  | `ffmpeg` (`ffmpeg.exe`)    |

`<config>` is Millennium's data folder (`~/.config/millennium/` on Linux,
`<Millennium install>` on Windows).

**When it happens:** at every Steam start, in the background - plugin startup
and Steam are not delayed. A small helper script (`.tools.sh` / `.tools.bat` in
the `bin` folder) downloads whatever is missing and then runs `yt-dlp -U`,
which updates the bundled yt-dlp to the newest release (or reports that it is
up to date). If the GitHub API refuses the update check with *HTTP Error 403:
rate limit exceeded* - common on shared networks - the helper reads the newest
release tag from the `releases/latest` redirect and updates with
`yt-dlp --update-to <tag>` instead. Should the helper fail to reach
`github.com` at all, the file is downloaded through Millennium's own `http`
module as a fallback.

**While yt-dlp is still downloading** at a first start, auto-fetch waits for it
instead of failing (up to 15 minutes); the status note says so.

**What you see (v1.4.1):** the small status note in the bottom-left corner of
the library - the one that reports theme searches - follows the tool job
while it runs (the line is refreshed about every second and a half), for
example: `yt-dlp is being downloaded: 34% (13.4 MiB of 39.5 MiB)`, `yt-dlp
is being updated (yt-dlp -U)`, `yt-dlp is being updated to release
2026.12.12`, `the downloaded ffmpeg is being unpacked`, `checking the
downloaded yt-dlp`, or `yt-dlp is being downloaded through Millennium's http
module (12.4 MiB so far)` for the fallback. When the job ends the note says
how: green for *yt-dlp 2026.12.12 downloaded - themes can be fetched* or
*yt-dlp 2026.12.12 updated - themes can be fetched* (6 s), red with the
helper's reason when it failed (12 s), a short blue *yt-dlp 2026.12.12 is up
to date* after an update that found nothing new. A result note of a theme
search (*theme ready*, *no theme found for X - ...*) keeps its time: the
progress line waits until it faded. A job that ended before the library
window was up (a fast connection at a Steam start) is still reported once
when something was downloaded, updated or failed - only an up-to-date check
stays silent then. On Windows the note names the step only (`yt-dlp is being
downloaded`), since a batch file cannot easily read a percent.

**The buttons:** Steam Settings > Millennium > Game Theme Music has a
*Bundled tools* section with a line per tool (version, what the last job did,
or the reason it failed), an **Update yt-dlp** button (downloads or updates it
now - even with the startup update turned off) and an **Update ffmpeg** button
(downloads the newest build again). The lines follow the job (what the helper
is doing right now) and show its result.

| Setting (panel)             | Key               | Default | Meaning                                                     |
|-----------------------------|-------------------|---------|--------------------------------------------------------------|
| Manage tools automatically  | `manageTools`     | `true`  | Download the standalone yt-dlp and use it before a system one |
| Update yt-dlp at startup    | `ytdlpAutoUpdate` | `true`  | Run `yt-dlp -U` at every Steam start                         |
| Download ffmpeg             | `bundleFfmpeg`    | `true`  | Fetch ffmpeg too and pass it with `--ffmpeg-location`        |

With *Manage tools automatically* off, the bundled files are ignored and the
yt-dlp lookup below is used as before. With *Download ffmpeg* off, yt-dlp
uses an `ffmpeg` on your PATH.

Everything about a tool job is logged in `<config>/bin/.tools.log`. A download
that failed (no network, GitHub down) is retried at the next Steam start and
whenever a theme fetch needs yt-dlp (at most every two minutes). To start over,
delete the `bin` folder.

**Per-game search override:** put a one-line text file named `<appid>.txt`
(e.g. `57300.txt`) in the music folder containing the exact search term -
useful when the Steam name and the OST name don't match
(`Sonic Adventure DX` → `Sonic Adventure Dreamcast`).

**Legality:** auto-fetch downloads copyrighted music. It is meant for
personal use with games you own, exactly like ripping your own copy - please
respect the sites and rights holders, and disable it if in doubt.

### Per-game themes

Steam Settings > Millennium > Game Theme Music has a *Per-game themes*
section. Pick a game (leave the field empty for the one selected in your
library), then:

- **Theme from a link or path** - paste a YouTube or direct audio link and
  press *Set*: the link is remembered for that game (in the plugin's
  `games.json`) and downloaded with yt-dlp right away, replacing whatever the
  game had. Pasting the full path of a file on this PC (for example
  `/home/you/theme.mp3` or `C:\music\theme.mp3`) copies that file into
  the music folder at once.
- **Theme from a file** - pick an audio file with the file browser; it is
  read in the settings window, sent to the backend and copied into the music
  folder as `<appid>.<ext>`. If the file picker does not open in your
  client, paste the file's full path into the link field instead.
- **Theme music** - turn one game's music off. While it is off, selecting
  that game stays silent: no theme, no auto-fetch, and the note says why.
- the list under the fields (searchable by name or app id, 5, 10 or 15 per
  page) shows every game with a theme or per-game
  settings, each with its own on/off checkbox and a *Remove* button (deletes
  its track and its override). It replaces the old plain detected-tracks
  column: same files, plus everything per-game.

## Features

- **Console-style loop** - fades in, loops while selected, fades out on
  leave and on a game switch, and the next theme fades in on the silence
- **Auto-pause** - fades the theme out when you actually launch the game,
  because Steam's own menu music shouldn't fight your game's audio
- **Auto-fetch** - missing themes are searched and downloaded once per game
- **Bundled tools** - downloads a standalone `yt-dlp` and `ffmpeg` itself and
  runs `yt-dlp -U` at every Steam start
- **Mute hotkey** - default `Ctrl+Alt+M`, toggles the theme anywhere in Steam
- **Settings panel** - Steam Settings > Millennium > Game Theme Music
  (volume, fades, loop, hotkey, sources, track list, open music folder)
- Also editable by hand in `settings.json` (see below)

## Settings (`settings.json`)

The file lives in Millennium's config folder (`~/.config/millennium/` on
Linux, `<Millennium install>\` on Windows) and is created on first launch.
All keys are optional - missing or invalid values fall back to safe defaults.

| Key                 | Default      | Meaning                                              |
|---------------------|--------------|------------------------------------------------------|
| `volume`            | `0.3`        | Theme volume, `0.0` - `1.0`                          |
| `loop`              | `true`       | Keep looping while the game stays selected           |
| `fades`             | `true`       | Fade in / fade out                                    |
| `fadeInMs`          | `900`        | Fade-in duration (ms)                                 |
| `fadeOutMs`         | `1200`       | Fade-out duration (ms)                                |
| `autoPauseOnLaunch` | `true`       | Fade out when the selected game is running           |
| `resumeAfterGame`   | `false`      | Resume where it left off after you quit the game     |
| `hotkey`            | `Ctrl+Alt+M` | Mute/unmute hotkey (`Ctrl`, `Alt`, `Shift`, `Win` + key) |
| `debug`             | `false`      | Verbose logging in the Steam console                 |
| `autoFetch`         | `true`       | Search + download a missing theme automatically     |
| `fetchWithYtdlp`    | `true`       | Use yt-dlp / YouTube (the one source)                |
| `ytdlpCommand`      | `yt-dlp`     | yt-dlp binary name or full path                      |
| `manageTools`      | `true`       | Download a standalone yt-dlp into `<config>/bin` and use it first |
| `ytdlpAutoUpdate`   | `true`       | Run `yt-dlp -U` at every Steam start                 |
| `bundleFfmpeg`      | `true`       | Download ffmpeg too and pass it with `--ffmpeg-location` |

## Troubleshooting

- **The bundled yt-dlp / ffmpeg did not download?** The *Bundled tools* lines
  in the settings panel show the reason, details are in
  `<config>/bin/.tools.log`. Steam has to reach `github.com`; the *Update*
  buttons retry at once, and a failed download is also retried at the next
  Steam start. Delete the `bin` folder to start over.
- **Settings page says "Could not read the music folder (backend not
  running?)"?** That is the v1.1.0 registration bug - update to v1.2.0+. You
  can tell the backend itself is alive in the log by the line
  `GAME-THEME-MUSIC Game Theme Music loaded (...) - music folder: ...`.
- **No sound?** Check that the file is named exactly `<appid>.<ext>` (all
  digits, no extra text), the volume isn't 0, and the plugin is enabled in
  Settings > Millennium. The settings panel shows every detected track.
- **Nothing was auto-fetched?** Look at the small status note that appears
  in the bottom-left corner of the library when a game is selected - it shows
  the exact failure reason (also in the log lines, see below). Common causes:
  `yt-dlp` is not installed (the note tells you), YouTube rate-limits your IP
  (`Sign in to confirm you're not a bot`), or both sources came up empty
  because the game's Steam name matches no soundtrack (fix it with a
  `<appid>.txt` override file). A failed lookup is retried at most every 10
  minutes per game - delete the game's `<appid>.exit` marker file in the
  music folder if one is left behind, or just wait.
- **yt-dlp is installed but "not found"?** Steam's environment often lacks
  `~/.local/bin` on PATH. The plugin probes the usual paths itself (see
  [Installing yt-dlp](#installing-yt-dlp)); if it still fails, set the full
  path in the *yt-dlp command* setting, e.g.
  `/home/you/.local/bin/yt-dlp`.
- **yt-dlp says "Sign in to confirm you're not a bot"?** YouTube is
  rate-limiting your IP (common on VPNs and shared networks). Update yt-dlp
  first (`pip install -U yt-dlp`); if it persists, point the *yt-dlp command*
  setting at a small wrapper script that adds your browser's cookies, e.g.
  `#!/bin/sh\nexec yt-dlp --cookies-from-browser firefox "$@"`.
- **yt-dlp warns about a JavaScript runtime (deno)?** Recent yt-dlp versions
  prefer having `deno` installed for some YouTube streams. Downloads usually
  work anyway; install deno only if they don't.
- **Autoplay blocked notice in the log?** Some client builds require one user
  interaction before audio may start; click anything once and the theme starts.
- **Where are the logs?** Linux: `~/.local/state/millennium/logs/millennium.log`.
  Windows: `<Millennium install>\logs\millennium.log`. Frontend log: start
  Steam with the `-dev` flag and check the `SharedJSContext` target at
  `http://localhost:8080`.
- **"Cannot read properties of undefined (reading '__handleResponse')" in
  millennium.log?** That is a harmless Millennium internal race: a backend
  reply arrived just as a Steam window reloaded. The plugin now retries
  these calls on its own.
- **Huge files are slow?** Tracks are streamed in ~1 MB chunks; a 3-minute
  MP3 loads in well under a second, but 50 MB FLAC rips will feel it. Prefer
  MP3/OGG at a sane bitrate.

## Uninstall

Delete the `game-theme-music` folder from Millennium's plugins folder, and
(optionally) the downloaded themes in Millennium's `music` folder and the
bundled `yt-dlp` / `ffmpeg` in Millennium's `bin` folder. Restart Steam.

## How it works (for the curious)

The Lua backend serves the audio from disk in base64 chunks over Millennium's
RPC bridge. For auto-fetch it starts `yt-dlp` as a detached helper process
(its completion is detected via an exit-marker file); unknown game names are
resolved through the Steam store API. A per-game link set in the panel is
downloaded by the same yt-dlp job, used verbatim instead of a search term,
and a file picked in the panel travels the other way: the settings window
reads it, sends it in base64 chunks over the RPC bridge, and the backend
writes it into the music folder. The frontend polls the job status
every few seconds until the track is ready, and mirrors the state onto the
on-screen status note. The bundled `yt-dlp` / `ffmpeg` are kept current by a
detached helper script (`.tools.sh` / `.tools.bat`) started at plugin load: it
takes a lock, downloads what is missing, runs `yt-dlp -U`, and leaves its result
in `<config>/bin/.tools.result` for the backend and the settings panel; while
it runs, its progress is in `<config>/bin/.tools.progress`, one line at a
time, which the backend turns into the text of the status note.
The TypeScript frontend watches Steam's internal navigation state (the main
window's virtual location, plus a Big Picture router hook), loads the matching
track, and plays it through an `<audio>` element with a WebAudio fallback.
Running-game detection uses Steam's `SteamUIStore.RunningApps` /
`SteamClient.Apps` so the theme pauses when you actually play.

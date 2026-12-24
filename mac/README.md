# Deskmates (the macOS island)

<p align="center"><img src="../docs/images/open.gif" width="880" alt="Touch the island and it grows into a card"></p>

[繁體中文](README.zh-TW.md) · English

> This is Deskmates for the Mac; the Windows app lives one folder up. It used to be called KnightNotch: if you ran that, the first launch moves `~/.knightnotch` and your settings over by itself, Accessibility has to be allowed once more, and start-at-login needs `tools/login-item.sh` run again.

A little island at the top of your Mac. Pixel characters (or your own) walk along it. Hover and the island grows into a wide card with music, time, battery, what your AI agents are doing, a file tray, wallpapers, a pomodoro timer and your git repos.

On a Mac with a Dynamic Island it grows from the system island. On a notch Mac it grows from the notch. On screens without a notch it draws its own black island.

## What's inside

| | |
|---|---|
| **Home** | Now playing (click the cover to jump to the player or browser tab; two-finger scroll for volume and skipping), time, battery for all your devices, the AI list |
| **AI status** | One pixel character per Claude Code session: wandering = working, hopping with `!` = waiting for you (the list shows what it's asking), cheering = done. Click to jump to its terminal. Running GPT / Gemini reviews show up too, and any other agent can report with a command |
| **Tray** | Park files by dragging them onto the island; new screenshots land here; recent copied text on the side |
| **Shortcuts** | Drop an app from the Dock or Finder anywhere on the island to add it (dragging from the Dock needs Accessibility; files and folders go on this card itself), then click to open, or to get another window if it is a terminal that is already running; drag to reorder, hover and press ✕ to remove. "+" can also add a terminal: a click adds a desktop on the island's display and opens full screen there, a right click picks another display. Works with Terminal, Ghostty, iTerm2, WezTerm, kitty, Alacritty and Warp. Not tried yet: "+" with kitty, and with Warp while it is already open |
| **Pomodoro** | Ring countdown, focus / break lengths, today's rounds; characters stay still while you focus; finishing a focus pays coins for Mates |
| **Mates** | You and every AI agent are pixel characters: change outfits, build or draw your own (you can name it; to delete one, point at it on the outfit page and press the ✕), spend coins to recruit characters and furniture, collect achievements |
| **Room** | The little house your mates live in, in its own window: they walk around and show what they are doing in bubbles; pick a character up and drop it, double-click to follow one, press Edit to place furniture or change the land. When the pointer is not over the window it turns transparent and only the house stays on your desktop |
| **Git** | Every repo in your folders: yellow = changes, orange = unpushed, green = clean; click to open in GitHub Desktop |
| **Wallpaper** | Video and web wallpapers; rotation; depth maps add mouse parallax and click ripples |
| **Unity** | Your character tells you when a compile finishes or fails, when you enter Play mode and when a build is done. Play mode and a compile that went well need Unity's `com.unity.pipeline` package in the project, and the project in `~/Documents/GitHub` |

`⌃⌥Space` opens or closes the card from anywhere.

## Install

### Download

Needs macOS 14+; Apple silicon and Intel Macs both work.

1. Get `Deskmates-<version>-mac.dmg` from [Releases](https://github.com/crazyjimmy0623/deskmates/releases), open it, drag Deskmates onto the Applications folder beside it and open it from Applications. The same release also has a zip. If macOS blocks the first launch, open "Install Guide" in the DMG window (or the [steps on the website](https://sunscargames.com/deskmates/#mac)).
2. If macOS cannot verify the developer and you trust the download source, go to System Settings → Privacy & Security and choose Open Anyway for Deskmates. The included `INSTALL.txt` has the installation and permission steps.
3. To start it at login: the island's gear → General → Open at login. If you turned Deskmates off under System Settings → Login Items before, macOS wants it turned on there once.

After updating a downloaded build, macOS may ask for permission again. The gear → Permissions shows what the running copy has been allowed.

### Build it yourself

Needs macOS 14+ and the Command Line Tools (`xcode-select --install`).

```bash
tools/setup-signing.sh   # once: a local signing identity so permissions survive rebuilds
./build.sh
open build/Deskmates.app
tools/login-item.sh      # start at login, and again after a crash (undo: tools/login-item.sh remove, or the switch in settings)
```

Reading the island’s size, creating a desktop and sending media keys use Accessibility. When prompted, drag the app icon from the guide into the Accessibility list and turn on Deskmates in the list. If the entry is already enabled and the prompt persists, remove the old entry. Click Copy app path in the guide, click +, press ⇧⌘G and paste the path to add the running copy. Enable it and try the action again.

When controlling music or switching to a browser tab or an agent’s terminal, macOS may also ask to let Deskmates control that app. Open Automation from the island’s settings to change that choice.

Where the commands below say `Deskmates …` they mean `build/Deskmates.app/Contents/MacOS/Deskmates`; for the short name add an alias: `alias Deskmates="'$PWD/build/Deskmates.app/Contents/MacOS/Deskmates'"`.

On a Dynamic Island Mac, set System Settings → Menu Bar → "Automatically hide and show the menu bar" to **Always** for a seamless island. macOS outlines the island whenever the menu bar is visible, and no app can hide that.

## First launch

The first launch walks you through the permissions. After that, the ⚙ at the end of the tabs opens the **settings card**: language, accent colour (six ready-made ones, or mix your own on the colour pad next to them), the island style for screens without a notch, the shortcut, and sync between computers.

Each feature's switch sits on its own card, lit when on: screenshots to tray and clipboard history on the Tray card's title, quiet while focusing on Pomodoro, and Claude status on the AI card (turning it on installs the Claude Code hook for you; when that card is too narrow to show the switch, right-click its title).

**Layout** is separate from features: the card is a set of pages (one tab each in the top row), and every page holds a few elements — Music, Clock, Battery, AI, Tray, Shortcuts, Screenshot, Wallpaper, Pomodoro, Git, Mates. Pages are just empty boxes, so any element can go on any page; the card is the same width on every page and the elements stretch to fill it; an element draws its full view when it has the width and shrinks to a small card when it shares a page. Long-press anything (or use "Edit layout" in the settings card) and everything wiggles: tap the red ✕ to remove; drag left or right to reorder (you can keep dragging straight after the long press); hold an element over another tab to switch there and move it to that page, between two tabs (or onto the "+" at the end) to give it a page of its own there, or down to remove it; tabs drag the same way: hold one over another tab to merge the whole page into it, drop it between two to change the order, or drag it down to merge it into the current page; the page already shows the result while you drag, and nothing is saved until you let go; items not placed yet sit in the row below — tap or drag them up. Press Done to finish. The page that holds Mates gets a "Room" button attached to its tab.

Changes apply right away. Reopen it later from the ⚙ at the end of the tabs.

## Uninstall Deskmates on Mac

1. Open Deskmates from Applications. Click the gear, then Data → Uninstall Deskmates. If you already deleted the app, reinstall it to use the guide.
2. Choose what to keep. Characters, rooms, game progress and wallpapers are kept by default. Preferences are reset.
3. To revoke access, use the links to turn off Deskmates under Accessibility, Automation and Screen Recording. Remove any login item you added manually.
4. Click Continue and review the list. Check the confirmation box and click Move to Trash and quit. Sync and AI connections stop on this Mac. Cloud saves stay intact.

## Customize

Everything the settings card changes lives in `~/.deskmates/config.json`. Edit it for finer control (see `config.example.json`; restart after editing):

| Key | Default | What it does |
|---|---|---|
| `layout` | `[["music","clock","battery","ai"],["tray","shortcuts","shot"],["wallpaper"],["pomodoro"],["git"],["mates"]]` | The layout: one array per page, listing the elements on that page in order. Available: `music` `clock` `battery` `ai` `tray` `shortcuts` `shot` `wallpaper` `pomodoro` `git` `mates`, each in one place only (elements that do not fit on a page are left out). The old `pages` / `tabs` / `home` keys are still read and are replaced by `layout` the first time you edit the layout |
| `shortcuts` | `[]` | What the Shortcuts card holds, in order: paths of apps, files and folders (`~` works); `"terminal"` is the terminal (`"terminal:com.apple.Terminal"` names one) |
| `gitRoots` | `["~/Documents/GitHub"]` | Folders whose direct subfolders are scanned |
| `gitApp` | `"GitHub Desktop"` | App that opens a repo (falls back to Finder) |
| `hotkey` | `"ctrl+option+space"` | `ctrl` / `option` / `cmd` / `shift` + letter, digit or `space`; `""` turns it off |
| `screenshotsToTray` | `true` | Put new screenshots in the tray |
| `clipboardHistory` | `8` | Copied texts to keep (memory only; password managers are skipped); `0` turns it off |
| `pomodoroQuiet` | `true` | Characters stand still while you focus |
| `rememberTabMinutes` | `3` | Reopen on the last tab within this many minutes |
| `language` | system | `"en"` or `"zh"` |
| `islandStyle` | `"island"` | Screens without a notch: `"island"` floating pill, `"notch"` attached to the top edge |
| `theme` | `"amber"` | Accent colour (selected tab, buttons, progress): `"amber"` `"rose"` `"sky"` `"mint"` `"violet"` `"mono"`, or your own colour as `"#rrggbb"`; also in the settings card |
| `cardBack` | clear | Card background: leave it out for clear, `"frost"` for frosted, `"dark"` for dark, easier to read over a busy wallpaper; also in the settings card |
| `clockMate` | your character | Who stands next to the clock: a resident's id, or `"none"` for nobody; right-click the clock to choose |
| `name` | "You" | Your name (the tag over your character in the room), up to 12 characters |

### Your own character

Right-click the card → Character. Characters live in `~/.deskmates/characters/<name>/`, one folder of PNG frames per animation: `idle`, `walk`, `pet` (on hover) and `rest` (11 pm–6 am). Only `idle` is required. One pixel = one screen point.

Import from Aseprite or a horizontal sprite strip (no Aseprite install needed). For example, 16 px frames scaled 3×:

```bash
uv run --with pillow tools/import_frames.py Player_Idle.png idle --frame 16 --scale 3 --character Hero
uv run --with pillow tools/import_frames.py Player_Move.png walk --frame 16 --scale 3 --character Hero
```

### Wallpapers

The first tile is your own wallpaper: pick it to turn Deskmates wallpapers off and get yours back (Deskmates remembers it before changing the desktop; a moving or rotating macOS wallpaper is left alone underneath). The second is a pixel campfire.

Press "+ Add video" in the Wallpaper tab, or drag a video onto that tab. It's copied in, switched to, and gets a depth map for mouse parallax automatically (the first time downloads a ~50 MB model). Everything lives in `~/.deskmates/wallpaper/` (hidden; press ⌘⇧. in Finder); click one to switch:

- **Video:** any mp4 / mov, muted and looping under your desktop icons, paused when covered
- **Web:** a folder with an `index.html` (Wallpaper Engine web wallpapers work), `preview.jpg` as the thumbnail
- **Interactive:** put a `.depth.png` with the same name next to a video (a depth map, near = white) for parallax, a slow camera drift, click ripples and a soft glow around the cursor. Videos added with "Add video" get one automatically; for files you put in yourself run `Deskmates depth video.mp4`; a matching `.live.json` tunes the strength
- **Wallpaper Engine:** a live-wallpaper app sold on Steam (Windows only) whose [Workshop](https://steamcommunity.com/app/431960/workshop/) holds lots of community wallpapers. Only wallpapers Steam already subscribed to and downloaded on this computer are read (`~/Library/Application Support/Steam` and the libraries it lists); it never logs in to Steam or downloads anything. Copy one's link and press "Wallpaper Engine" in the Wallpaper tab: it converts and switches to it. Videos are copied, web wallpapers copied whole, scenes rendered to a looping video (needs `uv`, `ffmpeg` and the assets of Wallpaper Engine installed on this computer). One you haven't subscribed to opens its page in Steam. Wallpaper Engine itself is Windows-only, so a Mac usually has none of these files; this is mainly for wallpapers placed into a Steam library from elsewhere. Mouse interaction, audio response and clock text aren't supported. Other people's wallpapers are for your own use

  This one is experimental and at your own risk: Deskmates is not affiliated with or endorsed by Wallpaper Engine or Valve. The repo ships no Wallpaper Engine or Workshop assets; only what is already on your own computer is read.

## AI status

**Claude Code:** press Claude Code under Connections in the settings card (or "Claude status" on the AI tile). It backs up `~/.claude/settings.json` to `settings.json.deskmates.bak` before editing it. Needs `jq` (built in since macOS 15; otherwise `brew install jq`).

**Codex, Antigravity:** one click under Connections in the settings card. It edits their `hooks.json`, backs up the original to `hooks.json.deskmates-backup` the first time, and leaves other hooks alone. No Python or jq needed: the hook runs Deskmates itself. The first time, Codex asks whether to trust the new hooks: trust them in `/hooks`. Antigravity needs a restart.

**Other agents or scripts:** report with a command. They appear in the same list, labeled:

```bash
Deskmates status codex working "Reviewing the diff"
Deskmates status codex done
Deskmates status codex end      # remove from the list
```

## Make it talk

```bash
build/Deskmates.app/Contents/MacOS/Deskmates notify "Build finished!"
```

## Debugging

```bash
DESKMATES_PIN=1 build/Deskmates.app/Contents/MacOS/Deskmates        # keep the card open (also tray, git, settings…)
DESKMATES_NONOTCH=1 build/Deskmates.app/Contents/MacOS/Deskmates    # pretend there's no notch
```

If the login item is installed, stop it first with `launchctl bootout gui/$(id -u)/com.crazyjimmy0623.deskmates`, then run `tools/login-item.sh` again.

## Who made this

Made by Jimmy at Sunscar Games. We are working on a game, *Monster Meal Time* (怪物食光): <https://sunscargames.com>

The interface colours come from the [Resurrect 64](https://lospec.com/palette-list/resurrect-64) palette by Kerrie Lake.

## License

MIT

Album artwork is read with [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg (BSD-3). Its source and license are in `tools/mediaremote-adapter/`, and the license also ships inside the app.

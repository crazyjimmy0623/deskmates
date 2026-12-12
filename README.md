<div align="center">

<a href="https://sunscargames.com/deskmates/#trailer"><img src="docs/images/social-preview.png" width="880" alt="Watch the Deskmates trailer featuring Mia, Bunbun, Aman and Barto at home"></a>

# Deskmates

**Pixel buddies for your desktop**

Made in Taiwan by [Sunscar Games](https://sunscargames.com).<br>Free for Windows 10+ and macOS 14+.

[**Download for Windows and Mac**](https://github.com/crazyjimmy0623/deskmates/releases/latest) · [▶ Watch the trailer (0:51)](https://sunscargames.com/deskmates/#trailer) · [MP4 · 1080p](https://sunscargames.com/deskmates/media/trailer.mp4?v=52d3db11) · [Website](https://sunscargames.com/deskmates/) · [繁體中文](README.zh-TW.md)

[![Latest](https://img.shields.io/github/v/release/crazyjimmy0623/deskmates?include_prereleases&label=latest&color=fbb954)](https://github.com/crazyjimmy0623/deskmates/releases)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-1f1f24?logo=apple&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-1f1f24)
[![Code under MIT](https://img.shields.io/badge/code-MIT-1f1f24)](LICENSE)

[MIT licence for code](LICENSE) · [Art © Sunscar Games](#license). Do not extract, resell or redistribute artwork without permission.

</div>

## Your buddy follows along

Open a code editor and your buddy starts typing. Switch to a drawing app and out comes an easel. Step away for a while and your buddy nods off. Turn on Computer activity to use these animations without connecting an AI tool.

<p align="center"><img src="docs/images/swing.gif" width="760" alt="Drag a buddy and let go to toss them"></p>

## Build a home for your buddies

Start with a patch of grass, plant a tree and build a bedroom upstairs. Both platforms include five blueprints and room for up to six residents. [Try different houses, times and weather on the website](https://sunscargames.com/deskmates/#house).

<p align="center"><img src="docs/images/room.gif" width="760" alt="Building a cabin in the room editor"></p>

## Collect and design characters

Earn coins as you work and use them to recruit buddies or collect accessories and furniture. To make your own character, draw the front. Deskmates handles walking, jumping and napping.

<p align="center"><img src="docs/images/draw-to-island.gif" width="760" alt="Custom characters on the lawn"></p>

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/cheer.gif" width="100%" alt="Recruit"><br><b>Recruit</b><br>Spend coins on one draw or ten.</td>
<td width="50%" valign="top"><img src="docs/images/studio.gif" width="100%" alt="Character editor"><br><b>Character editor</b><br>Mix parts or draw your own.</td>
</tr>
</table>

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/wardrobe.gif" width="100%" alt="Wardrobe"><br><b>Wardrobe</b><br>Try hats, halos and sunglasses.</td>
<td width="50%" valign="top"><img src="docs/images/achievements.png" width="100%" alt="Achievements"><br><b>Achievements</b><br>Check your progress on each goal.</td>
</tr>
</table>

## AI task notifications

Each Claude Code, Codex or Antigravity session gets a buddy. When a task needs approval or finishes, your buddy lets you know. Open the panel to see which project it belongs to.

<p align="center"><img src="docs/images/done.gif" width="760" alt="Checking which project finished"></p>

## Tools at the top of your screen

Hover over the island to skip a song, set a focus timer or check your battery and Git projects. The tray holds your screenshots and recent clipboard entries.

<p align="center"><img src="docs/images/open.gif" width="760" alt="Playing music from the island"></p>

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/pomodoro.png" width="100%" alt="Focus timer"><br><b>Focus timer</b><br>Set focus and break lengths.</td>
<td width="50%" valign="top"><img src="docs/images/switch.gif" width="100%" alt="Layout"><br><b>Layout</b><br>Rearrange the clock, player and timer.</td>
</tr>
</table>

## Customise your desktop

On Windows, pull the island down to turn it into a floating ball. Hover over the ball to open the panel and toss it up to dock it again.

<p align="center"><img src="docs/images/orb.gif" width="760" alt="Opening the floating panel and docking it again"></p>

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/theme.gif" width="100%" alt="Theme colour"><br><b>Theme colour</b><br>Pick a preset or mix your own.</td>
<td width="50%" valign="top"><img src="docs/images/wallpaper.gif" width="100%" alt="Wallpaper"><br><b>Wallpaper</b><br>Switch from Neon City to the Monster Meal Time campfire.</td>
</tr>
</table>

## Download

[Windows and Mac installers](https://github.com/crazyjimmy0623/deskmates/releases/latest) · [itch.io](https://sunscargames.itch.io/deskmates) · Coming soon to Steam

- **Mac**: get `Deskmates-<version>-mac.zip` from [Releases](https://github.com/crazyjimmy0623/deskmates/releases), unzip it and drag `Deskmates.app` into Applications. How to get past the system warning on first launch, and how to set it up, is in the [Mac guide](mac/README.md#install).
- **Windows**: get `Deskmates-Setup-<version>.exe` from [Releases](https://github.com/crazyjimmy0623/deskmates/releases) and double-click it. It installs and opens by itself, no admin rights needed. The installer is not signed by Microsoft, so Windows may say "Windows protected your PC": press "More info → Run anyway".

## What the characters act out

| Source | What happens |
|---|---|
| Claude Code | Press "Connect" in settings. Every conversation you open adds one buddy. When you give it a task, your person walks over and talks to it |
| Computer activity | Looks at the app you are using: VS Code and Unity are coding, Photoshop and Aseprite are drawing, a browser is browsing, Spotify makes him dance. All of this can be changed in settings. When you leave the computer he goes to sleep |
| Pomodoro | Counts down while you focus, goes for coffee on breaks |
| Your own programs | Any program can control a buddy by POSTing to `http://127.0.0.1:47321/api/event` |
| Codex, Antigravity | Press "Connect" in settings. They walk around and jump up when they need you, just like Claude. The first time, Codex asks whether to trust the new hooks: trust them in `/hooks` |

### Privacy

Deskmates doesn't record what you type or look inside windows. This is everything it reads and everything it sends over the network:

- **Computer activity**: which app is in front, and how long since the keyboard or mouse moved.
- **AI buddies**: hooks in Claude Code, Codex and Antigravity send events to `127.0.0.1` on your own computer; nothing leaves it. To spot Codex and Gemini reviews running in the background, it reads those two programs' command lines.
- **Clipboard history**: when it's on, the last few things you copied, kept in memory only and gone when the app quits.
- **Screen**: the frosted-glass cards blur the patch of screen behind them, in memory only, never saved. Screenshots and recordings happen only when you press for one, and go to your Pictures and Videos folders.
- **Sync** (only if you turn it on): your save is encrypted with your sync code and uploaded to our server, `deskmates-sync.sunscargames.workers.dev`, which can't read it. It holds coins, the room, characters, your name and game settings, not which apps you use.
- **Depth model**: the first time a video wallpaper gets a depth map, Depth Anything V2 Small (about 50 MB) is downloaded from Hugging Face (hf-mirror.com if that can't be reached).
- **Wallpaper Engine**: only wallpapers you already subscribed to and that are on your computer are read; it never logs in to Steam.

Apart from sync, everything stays on your own computer. No ads, no usage tracking.

## Details

Click to open.

<details>
<summary><b>Make your own character</b></summary>

"✨ Character maker" in the buddy handbook has three ways:

- **Dress-up**: pick the head, hair, body, accessory and colours one by one, or press 🎲 if you can't decide. When you recruit a new character, the parts he wears (white helmet, space helmet, cape…) unlock too
- **Draw**: there is a body guide, and you can mirror left and right. Drawing the front is enough: walking, breathing, dozing and happy jumps move on their own. If you want more detail, add poses for walking, working, sleeping and being happy
- **Photo**: drag in a doll, a figure or a drawing. The background is removed and it is shrunk into pixels; touch it up a little and you're done

Press "Done" when it's ready. You, a resident or an AI buddy can wear it.

To give one to a friend, go to "💌 Friends" and turn the character into a character card, then copy it and paste it into LINE or Discord. If your friend drags the card onto their room, the character moves straight in; dragging it into "💌 Friends" only adds it to their friend collection. It still reads fine after a chat app has compressed the image.

Houses can be shared too: press "📸 Make a room card" in "💌 Friends". A friend who drags it onto their room comes over to visit, and presses "🏠 Go home" when done. If they have drawn all the parts, they can also pay to "build the same" (the current house is torn down for half its price back).

</details>

<details>
<summary><b>Modes</b></summary>

- **Taskbar**: characters stand right on the taskbar. Drag them, fling them, click once for status, double-click to pat their head
- **Room**: a little house in the bottom-right corner of the desktop; you can drag it elsewhere
- **Island** (Windows): a black capsule at the top centre of the screen with characters walking on both sides. Touch it with the mouse and it grows into a card with a clock, battery, what the AIs are doing, pomodoro, buddies and settings. Choose it under display mode in settings. You can also pull the island down into a ball and put it anywhere on the screen

The taskbar and the room each have a button to switch: the taskbar's is in the small toolbar at the bottom right, the room's is at the top right.

</details>

<details>
<summary><b>Build a house</b></summary>

When editing the room there are ready-made houses to pick: corner shop, cyber apartment, lakeside greenhouse, tropical beach hut, cosy forest cabin. If all the parts are unlocked and you have the coins, one press builds it. To do it yourself, build with blocks:

- Click the top of a block to stack upward, click a side to extend sideways, click bare ground to lay more land. There are bricks, grass, wooden decks, interiors, attics and pools
- Walls are yours to put up: pick one under "Walls" and click the edge of a floor; click it again to take it down. The glasshouse is a kind of wall
- Put stairs on the floor next to a raised platform and they connect by themselves; a spiral staircase needs only one cell
- Trees and bamboo are under "Plants", rocks under "Outdoor"; set a ring around the outside for a backdrop
- After pressing "Delete", whatever the mouse points at turns red; click to remove it

Foundations, railings and shadows appear on their own. Lighting follows the time of day, and you can choose the weather (rain, snow, cherry blossom, falling leaves).

Characters walk to the matching furniture, climbing stairs if they have to: the computer for coding, the server for commands, the bookshelf for reading files, the typewriter desk for writing docs, the counter bell when waiting for approval, and the sofa or bed when sleepy. Idle residents chat around the heated table, play guitar or put on a vinyl record.

</details>

<details>
<summary><b>Collecting</b></summary>

- **Coins**: you can only save them slowly by using your computer; they can't be bought. You get them when an AI finishes a task, from pomodoros, for keeping the app open (1 every 5 minutes), for staying in one app for 25 minutes, for daily check-in (more for longer streaks), for catching bugs and for opening parcels. You earn them without AI too
- **Recruit**: 10 🪙 a draw. Characters, accessories, furniture, plants, building materials, floors and walls can all come out. A duplicate refunds 3 🪙; drawing 10 at once guarantees at least one rare
- **Building**: everyone starts on the same 8×8 patch of grass. Dig squares of it away or lay more beside it, up to 16×16; each square past the first 64 costs 8 🪙. Blocks, stairs, furniture and plants cost coins; removing them refunds half
- **Collection, achievements, weekly record card**: the record card can be saved as an image to show others
- **Random events**: a bug crawls out when an AI hits an error, a parcel arrives when an AI finally finishes a long job, and a UFO flies past while Claude tidies its memory

</details>

<details>
<summary><b>Customising</b></summary>

- 11 characters and 8 accessories; AI buddies start as the rampage robot. The legendary characters can only be drawn: our own team member Cool Jimmy (white helmet, red cape), and Mia and Bunbun from Monster Meal Time
- Room editor: place furniture, paint floors, change walls, adjust heights
- Put your own assets in `%APPDATA%\Deskmates\custom\`:
  - `characters/<name>/`: PNG + JSON exported from Aseprite, with frame tags naming the actions (idle, walk, work, type, command, game, read, wait, done, sleep…)
  - `tiles/`: 16x16 PNGs, which the room editor's "Custom floor" can paint with directly

</details>

## Mac

On the Mac, Deskmates is an island living in the notch (written in Swift, code in `mac/`): characters walk on both sides of the island, it grows into a card when the mouse touches it, and the room, buddies, pomodoro and wallpapers are all in the card. Get a ready-made build from [Releases](https://github.com/crazyjimmy0623/deskmates/releases); for installing, building and settings see [`mac/README.md`](mac/README.md).

It reads and writes the same save format as Windows (`~/Library/Application Support/Deskmates/deskmates.json`), with the same items, characters and rules.

## Development

```
npm install
npm start              # run
npm run demo           # play the demo
npm run test-mode      # test mode: unlimited coins, everything unlocked, on a copy of the save (deskmates-test.json) that leaves the real one alone
npm run install-hooks  # install the Claude Code hooks (there is also a button in the settings window)
npm run preview -- chars out.png   # render a preview of characters or furniture (chars | lineup | minis | anim | fx | iso)
npm run dist           # package an installer at dist/Deskmates-Setup-<version>.exe
```

Launch flags: `--demo`, `--mode=room|strip`, `--open=settings|guild`. Set `DESKMATES_DEBUG=1` to print hook events and the window console.

```
src/main/        main process: actors (character state), progress (coins, achievements, recruiting), fx (random events),
                 focus (pomodoro), activity (foreground app detection: foreground.ps1 on Windows, foreground-mac.js on Mac), server (HTTP), windows (taskbar window), store
src/shared/      shared by the main process and the views: catalog (items, achievements), sprites (characters), iso (isometric room and furniture)
src/renderer/    strip (taskbar), room (room and editor), isle (the Windows island), settings, guild (buddy handbook)
mac/             the macOS island (Swift): the same Deskmates living in the notch; see mac/README.md for the guide and how to build
```

Windows (Electron, `src/`) and the macOS island (Swift, `mac/`) are two codebases for one product, reading and writing the same save format. `src/shared/` is the reference for the item list, character art and game rules; `mac/Sources/DeskCore` and `mac/Sources/DeskArt` are Swift versions written to match it, and the recorder in `mac/tools/deskart/` together with `deskart-check` compares what both sides draw, frame by frame. Change one side and the other has to follow.

All the art is drawn by code; there are no external assets. Everything is drawn on a double-resolution grid (characters 64x56, floor tiles 32x32 fine cells) with no black outlines: each part is edged with a darker step of its own colour. Characters are two heads tall: big head, flat face, dot eyes.

## About Sunscar Games

We’re a team of three in Taiwan. Mia and Bunbun in Deskmates come from our game Monster Meal Time. To help Mia find her way home, Bunbun takes the entire kitchen along on the back of a giant crab.

[Watch Monster Meal Time](https://sunscargames.com/deskmates/#studio) · [Wishlist on Steam](https://store.steampowered.com/app/5542590) · [Discord](https://discord.gg/Jk2nzcXU4P) · [Issues](https://github.com/crazyjimmy0623/deskmates/issues)

## Artwork and AI use

Sunscar Games directs, reviews and revises the art. We did not use AI image generators to make the pixel art in Deskmates. Mia and Bunbun come from the original Monster Meal Time Aseprite files. Code draws some characters, accessories and scenery from shapes, coordinates and palettes. We used AI coding tools, including for drawing and animation routines. We do not describe every pixel as hand-placed.

We generated the trailer music, *Deskmates Music Box*, with Suno Pro. The trailer is edited and uses scripted recruitment results to demonstrate the effects. Those results do not represent typical odds. The app can also estimate depth locally for live wallpapers. That model does not generate character art.

## License

The code is MIT. See [LICENSE](LICENSE). The MIT license does not cover the following, which are copyright Sunscar Games Co., Ltd., all rights reserved:

- **The pixel art**: how the characters, accessories, furniture, floors, walls and houses look. That includes the drawings made by the code in `src/shared/sprites.js`, `src/shared/iso.js` and `mac/Sources/DeskArt/`, the images in `docs/images/` and the files in `mac/art/`. You can run, read and change the code, but you may not use these designs in another app or sell them. Draw your own.
- **The name and icon**: "Deskmates" and the icon in `build/`. Forks are welcome under another name and icon.
- **Monster Meal Time**: its art (wallpapers, characters and so on). The wallpapers are not in this repo. The pixel versions of Mia and Bunbun are in `src/shared/sprites.js`, but the characters themselves are not MIT either.

### Fan creations

You are welcome to use Deskmates' characters and art in non-commercial work: streams, videos, screenshots, fan art, tutorials, and mods that run with Deskmates. Please credit Deskmates (Sunscar Games).

Please don't:

- Redistribute the game's art files, or pull the art out and pack it up.
- Use it in commercial products or merchandise, such as goods for sale, paid apps or NFTs.
- Make your work look official.

Ad revenue on your videos, or posting on a supporter platform like Patreon, is fine; what needs a license is selling things made from the art. This policy covers Deskmates' own art only. Mia and Bunbun from Monster Meal Time can appear in your Deskmates streams and screenshots, but fan works centred on them are not covered here. If you're unsure, ask on Discord. Sunscar Games may change this policy at any time.

Wallpaper Engine is a trademark of the Wallpaper Engine Team, and Deskmates is not affiliated with it. The wallpaper card only reads wallpapers you subscribed to in Wallpaper Engine and that are already on your computer; it never logs in to Steam or downloads anything for you. Those wallpapers belong to their creators. Claude, Codex, Gemini, Unity, Spotify and other names belong to their owners and are only used to say what works with Deskmates.

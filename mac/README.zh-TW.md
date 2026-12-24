# Deskmates（macOS 的島）

<p align="center"><img src="../docs/images/open.gif" width="880" alt="滑鼠碰到島，島就長成卡片"></p>

繁體中文 · [English](README.md)

> 這是 Deskmates 的 Mac 版，Windows 版在上一層資料夾。它以前叫 KnightNotch：用過舊版的話，第一次打開會自己把 `~/.knightnotch` 和設定搬過來，「輔助使用」要重新給一次，開機自動開要重跑一次 `tools/login-item.sh`。

Mac 上方的小島。像素小人（可以換成你的角色）在島兩邊走來走去；滑鼠碰一下，島長成一張寬卡片，放音樂、時間、電量、AI 在做什麼、檔案托盤、桌布、番茄鐘和 Git。

有動態島的 Mac 接在系統的島下面；只有瀏海的從瀏海長出來；沒有瀏海的螢幕自己畫一顆黑色的島。

## 有什麼

| | |
|---|---|
| **主頁** | 正在播的歌（點封面跳到播放的 app 或分頁；兩指上下滑調音量、左右滑切歌）、時間、所有裝置的電量、AI 清單 |
| **AI 狀態** | 每個 Claude Code 一隻小人：走來走去＝做事中、跳＋驚嘆號＝等你（清單寫出它在問什麼）、舉手＝做完。點一下跳到那個終端機。GPT／Gemini 複查在跑也會列出來，別的 AI 用指令回報 |
| **托盤** | 檔案拖到島上先放著；新截圖自動進來；右邊記最近複製的文字 |
| **捷徑** | 把常用的 App 從 Dock 或 Finder 拖到島上就會加進來（從 Dock 拖要開「輔助使用」；檔案、資料夾要放在這一格上），點一下打開；已經開著的終端機會多開一個視窗；拖著換順序，滑過去按 ✕ 拿掉。「＋」裡還能放終端機：點一下，在島的這個螢幕開一個新桌面、全螢幕打開；按右鍵選別的螢幕。支援 Mac 內建的終端機、Ghostty、iTerm2、WezTerm、kitty、Alacritty、Warp。還沒試過的：kitty 的「＋」，還有 Warp 已經開著時的「＋」 |
| **番茄鐘** | 大圈倒數、選專注／休息幾分、今天做完幾輪；專注時小人安靜；專注做完給夥伴的金幣 |
| **夥伴** | 你和每個 AI 都是一個像素角色：換裝、自己捏或自己畫一個（可以取名字；不要了在換裝頁指著它按叉叉刪掉）、用金幣招募新角色和家具、看成就 |
| **房間** | 夥伴住的小房子，開成自己的視窗：角色在裡面走動、做事時頭上冒泡泡；可以把角色抓起來放、點兩下跟著他、按「編輯」擺家具換地。滑鼠不在視窗上時視窗是透明的，只剩房子站在桌面上 |
| **Git** | 資料夾裡每個 repo：黃＝有改動、橘＝沒推、綠＝乾淨；點一下用 GitHub Desktop 開 |
| **桌布** | 影片、網頁桌布；輪播；有深度圖的會跟著滑鼠視差、點一下起漣漪 |
| **Unity** | 編好、沒編過、進 Play、Build 做完，小人會說。進 Play 和編好要專案裡裝了 Unity 的 `com.unity.pipeline` 套件，專案也要放在 `~/Documents/GitHub` 底下 |

快捷鍵 `⌃⌥Space` 隨時打開／收起卡片。

## 裝起來

### 下載現成的

需要 macOS 14 以上，M 系列和 Intel 的 Mac 都可以。

1. 到 [Releases](https://github.com/crazyjimmy0623/deskmates/releases) 下載 `Deskmates-<版本>-mac.dmg`，打開，把 Deskmates 拖進旁邊的「應用程式」，再從「應用程式」打開。也可以下載同一版的 zip，解開後一樣拖進「應用程式」。第一次打開被擋時，打開 DMG 視窗裡的「Install Guide」看動畫教學（[官網](https://sunscargames.com/deskmates/zh/#mac)也有）。
2. 若 macOS 提示無法驗證開發者，確認下載來源後，到「系統設定 → 隱私權與安全性」，在 Deskmates 旁按「強制打開」。壓縮檔內的 `INSTALL.txt` 有完整的安裝與權限步驟。
3. 想要開機自動開：島的齒輪 →「一般」→「開機時啟動」。以前在系統設定的「登入項目」關掉過 Deskmates 的話，macOS 會要你在那裡打開一次。

下載版更新後，macOS 可能會要求重新授權。齒輪 › 系統權限會顯示目前執行的這一份拿到了哪些權限。

### 自己編

需要 macOS 14 以上、命令列工具（`xcode-select --install`）。

```bash
tools/setup-signing.sh   # 只要一次：本機簽名，之後重編權限不會掉
./build.sh
open build/Deskmates.app
tools/login-item.sh      # 想要開機自動開、當掉自己重開（拿掉：tools/login-item.sh remove，或設定裡的開關）
```

讀島的大小、開新桌面和傳送媒體鍵會用到「輔助使用」。若提示需要權限，把引導視窗的 App 圖示拖進「輔助使用」清單，在清單中開啟 Deskmates。若清單裡的 Deskmates 已開啟仍無效，移除舊項目，按「複製 App 路徑」，再按清單的「＋」和 ⇧⌘G 貼上路徑，加入目前這份 App 並開啟權限。回到島上重試即可。

第一次控制音樂、跳到在播的瀏覽器分頁或 AI 的終端機時，macOS 會另行詢問是否允許 Deskmates 控制該 App。要調整先前的選擇，可以從島的齒輪設定打開「自動化」。

下面的指令寫 `Deskmates …` 的地方，指的是 `build/Deskmates.app/Contents/MacOS/Deskmates`；想直接打名字就設一個別名：`alias Deskmates="'$PWD/build/Deskmates.app/Contents/MacOS/Deskmates'"`。

有動態島的 Mac：把「系統設定 → 選單列 → 自動隱藏及顯示選單列」設成「永遠」，島和卡片才會完全接成一塊（選單列出現時系統會在島外描一圈灰框，app 擋不掉）。

## 第一次打開

第一次打開會先帶你設定權限。之後按分頁最後面的 ⚙ 打開**設定卡**：選語言、主題色（六個現成的，或在旁邊的調色盤自己調）、沒有瀏海時島的樣子、打開卡片的快捷鍵、跨電腦同步。

每個功能的開關在它自己那一格上，亮著＝開：截圖進托盤、剪貼簿紀錄在托盤的標題上，專注時小人安靜在番茄鐘，Claude 狀態在 AI 那一格（打開會自動裝好 Claude Code 的 hook；那一格太窄放不下開關時，在標題上按右鍵）。

**版面**跟功能分開：卡片是一頁一頁的（上面那排一頁一顆分頁），每一頁放幾個元素——音樂、時鐘、電量、AI、托盤、捷徑、截圖、桌布、番茄鐘、Git、夥伴。頁面只是空盒子，哪個元素放哪一頁隨你排；卡片每一頁都一樣寬，元素自己放大縮小補滿；元素夠寬時畫完整的樣子，跟別人擠一頁時縮成小卡。長按任何一塊（或設定卡的「編輯版面」）進編輯，全部會抖：按左上角的紅叉拿掉；拖著左右排順序（長按完不用放開就能拖）；元素拖到別的分頁上停一下＝切過去、搬到那一頁，拖到兩顆分頁中間（或最後的「＋」）＝自己變成那裡的一頁，拖到下面＝拿掉；分頁也能拖：拖到別的分頁上停一下＝整頁併過去，拖到兩顆中間＝換順序，拖下來＝併進現在這一頁；拖著時就會排成放下後的樣子，放開才算；還沒放上去的在下面那排，點一下或拖上去。按「完成」結束。有夥伴的那一頁，分頁左邊會接一顆「房間」。

改了馬上生效。之後從分頁最右邊的齒輪 ⚙ 再進來改。

## 如何在 Mac 解除安裝 Deskmates

1. 從「應用程式」打開 Deskmates，點齒輪 →「資料管理」→「解除安裝 Deskmates」。如果已經刪除 App，可先重新安裝，再使用引導。
2. 選擇要保留的資料。預設保留角色、房間、遊戲進度和桌布，清除個人設定。
3. 若要撤銷權限，請用視窗裡的捷徑，分別在「輔助使用」、「自動化」和「螢幕錄製」關閉 Deskmates。曾手動加入登入項目的話，也請將它移除。
4. 按「下一步」核對清單，勾選確認後按「移到垃圾桶並結束」。這台 Mac 會停止同步並中斷 AI 連接，雲端存檔會保留。

## 自訂

設定卡改的都存在 `~/.deskmates/config.json`，想細調可以直接改（範例：`config.example.json`，改完重開）：

| 項目 | 預設 | 做什麼 |
|---|---|---|
| `layout` | `[["music","clock","battery","ai"],["tray","shortcuts","shot"],["wallpaper"],["pomodoro"],["git"],["mates"]]` | 版面：一頁一個陣列，裡面是那一頁放的元素、照順序。能放的：`music` `clock` `battery` `ai` `tray` `shortcuts` `shot` `wallpaper` `pomodoro` `git` `mates`，每個只放一個地方（一頁放不下的不排）。以前的 `pages`／`tabs`／`home` 還讀得懂，改一次版面就換成 `layout` |
| `shortcuts` | `[]` | 捷徑那一格，照順序：App、檔案、資料夾的路徑（可以寫 `~`），`"terminal"` 是終端機（`"terminal:com.apple.Terminal"` 指定哪一個） |
| `gitRoots` | `["~/Documents/GitHub"]` | Git 分頁掃這些資料夾底下一層 |
| `gitApp` | `"GitHub Desktop"` | 點 repo 用哪個 app 開（沒裝就開 Finder） |
| `hotkey` | `"ctrl+option+space"` | `ctrl`／`option`／`cmd`／`shift` ＋ 字母、數字、`space`；`""` 關掉 |
| `screenshotsToTray` | `true` | 新截圖自動進托盤 |
| `clipboardHistory` | `8` | 記幾段複製的文字（只放記憶體；密碼管理員的不記）；`0` 關掉 |
| `pomodoroQuiet` | `true` | 專注時小人站著不亂跑 |
| `rememberTabMinutes` | `3` | 收起來幾分鐘內再打開，停在上次的分頁 |
| `language` | 跟系統 | `"zh"`、`"en"` |
| `islandStyle` | `"island"` | 沒有瀏海的螢幕：`"island"` 浮起來的膠囊、`"notch"` 貼著頂端 |
| `theme` | `"amber"` | 主題色（選到的分頁、按鈕、進度條）：`"amber"` `"rose"` `"sky"` `"mint"` `"violet"` `"mono"`，或自己的顏色 `"#rrggbb"`；設定卡也能點、能調 |
| `cardBack` | 清透 | 卡片背景：不寫是清透，`"frost"` 霧面、`"dark"` 深色，桌布很亂時字比較清楚；設定卡也能選 |
| `clockMate` | 你的角色 | 時間旁邊放誰：居民的 id，或 `"none"` 不放；在時間那格按右鍵就能選 |
| `name` | 「你」 | 你的名字（房間裡你頭上那塊牌子），最多 12 個字 |

### 換角色

右鍵卡片 →「換角色」。角色放在 `~/.deskmates/characters/<名字>/`，每個動作一個資料夾的 PNG：`idle` 平常、`walk` 走路、`pet` 被摸、`rest` 晚上 11 點到早上 6 點（後三個可以沒有）。一格像素＝螢幕一點。

從 Aseprite 或一長條格子圖匯入（不用裝 Aseprite）。例：一格 16 像素、放大 3 倍：

```bash
uv run --with pillow tools/import_frames.py Player_Idle.png idle --frame 16 --scale 3 --character 我的角色
uv run --with pillow tools/import_frames.py Player_Move.png walk --frame 16 --scale 3 --character 我的角色
```

### 換桌布

第一格是你自己的桌布：點它就關掉 Deskmates 的桌布、換回你原本的（換之前會先記下來；macOS 會動的、輪流換的桌布不會去動它，只蓋在上面）。第二格是像素營火。

在「桌布」分頁按「＋ 加影片」，或把影片直接拖到那一頁，就會放進去、換上，並自動做好深度圖（會跟著滑鼠動；第一次會下載約 50MB 的模型）。檔案都在 `~/.deskmates/wallpaper/`（隱藏資料夾，Finder 按 ⌘⇧. 看得到），點一下就換：

- **影片**：任何 mp4／mov，靜音循環放在桌面圖示下面，被視窗蓋滿時暫停
- **網頁**：一個資料夾裡有 `index.html`（Wallpaper Engine 的網頁桌布可以直接放），`preview.jpg` 當小圖
- **會跟滑鼠動**：影片旁邊放一張同名的 `.depth.png`（深度圖，近白遠黑），就有視差、鏡頭慢慢飄、點桌面起漣漪、滑鼠旁一團暖光。用「加影片」放進來的會自動做；自己放的用 `Deskmates depth 影片.mp4` 補做；同名 `.live.json` 可以調強弱
- **Wallpaper Engine**：Steam 上賣的動態桌布軟體（只有 Windows 版），[創意工坊](https://steamcommunity.com/app/431960/workshop/)有很多別人做的桌布。只讀這台電腦上 Steam 已經訂閱下載好的桌布（`~/Library/Application Support/Steam` 和它列的資料庫），不登入 Steam、不幫你下載。複製一張的網址，按桌布分頁的「Wallpaper Engine」，就會轉好、換上：影片直接放、網頁整包放、場景轉成循環影片（要 `uv`、`ffmpeg`，還要這台電腦上裝好的 Wallpaper Engine 的素材）。還沒訂閱的會在 Steam 打開它的頁面。Wallpaper Engine 本身只有 Windows 版，Mac 上通常沒有這些檔案，這一項主要給從別處放進 Steam 資料庫的桌布用。不支援滑鼠互動、聲音反應、時鐘文字；別人做的桌布只給自己用

  這一項是實驗功能，用不用自己決定：Deskmates 跟 Wallpaper Engine、Valve 沒有關係，也沒有得到他們的認可；repo 裡不附任何 Wallpaper Engine 或創意工坊的素材，只讀你自己電腦上已經有的。

## AI 狀態

**Claude Code**：設定卡「連接與同步」按 Claude Code（或 AI 那一格的「Claude 狀態」）就裝好了（改 `~/.claude/settings.json` 前會備份成 `settings.json.deskmates.bak`）。要 `jq`（macOS 15 以後內建，舊的 `brew install jq`）。

**Codex、Antigravity**：設定卡「連接與同步」按一下就裝好（改它們的 `hooks.json`，第一次改之前備份成 `hooks.json.deskmates-backup`，別人的 hook 不動）。不用 Python 也不用 jq：hook 跑的是 Deskmates 自己。Codex 第一次會問要不要信任新的 hook，在 `/hooks` 按信任；Antigravity 要重開才生效。

**其他 AI 或腳本**：用指令回報，會跟 Claude 列在同一張清單、標出是哪個：

```bash
Deskmates status codex working "幫忙複查"
Deskmates status codex done
Deskmates status codex end      # 從清單拿掉
```

## 叫小人說話

```bash
build/Deskmates.app/Contents/MacOS/Deskmates notify "編譯好了！"
```

## 除錯

```bash
DESKMATES_PIN=1 build/Deskmates.app/Contents/MacOS/Deskmates        # 卡片一直開著（也可以 tray、git、settings…）
DESKMATES_NONOTCH=1 build/Deskmates.app/Contents/MacOS/Deskmates    # 假裝沒有瀏海，看自己畫的島
```

裝了開機自動開的話先 `launchctl bootout gui/$(id -u)/com.crazyjimmy0623.deskmates`，看完再 `tools/login-item.sh`。

## 誰做的

隙陽 Sunscar Games 的吉米做的。我們正在做一款遊戲《怪物食光》，官網：<https://sunscargames.com>

介面的顏色從 [Resurrect 64](https://lospec.com/palette-list/resurrect-64) 調色盤（Kerrie Lake）挑的。

## 授權

MIT

音樂封面用 [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)（Jonas van den Berg，BSD-3）讀，原始碼和授權在 `tools/mediaremote-adapter/`，app 裡也附了一份授權。

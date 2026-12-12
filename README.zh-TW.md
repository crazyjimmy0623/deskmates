<div align="center">

<img src="build/icon.png" width="88" alt="Deskmates">

# Deskmates

**螢幕上方的功能島，住著陪你工作的像素夥伴**

常用的東西都收在島上，滑鼠碰一下就展開。<br>
你寫程式，小人就打字；Claude 在等你點頭，他就跳起來揮手叫你。

[![最新版](https://img.shields.io/github/v/release/crazyjimmy0623/deskmates?include_prereleases&label=%E6%9C%80%E6%96%B0%E7%89%88&color=fbb954)](https://github.com/crazyjimmy0623/deskmates/releases)
![macOS 14 以上](https://img.shields.io/badge/macOS-14%2B-1f1f24?logo=apple&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-1f1f24)
[![程式碼採 MIT 授權](https://img.shields.io/badge/code-MIT-1f1f24)](LICENSE)

**[美術 © 隙陽遊戲](#授權)** · MIT 僅適用於程式碼。未經授權請勿擷取、轉售或重新散布美術，包含程式繪製的圖像。詳見[粉絲創作規範](#粉絲創作)。

[到官網看預告片](https://deskmates-c3m.pages.dev/zh/#trailer)

由台灣獨立遊戲工作室 [**隙陽遊戲 Sunscar Games**](https://sunscargames.com) 製作<br>
我們也在做《怪物食光》，開著會走路的巨蟹餐車煮怪物料理：[**在 Steam 加入願望清單**](https://store.steampowered.com/app/5542590)

[**下載 Mac／Windows 版**](https://github.com/crazyjimmy0623/deskmates/releases/latest) · [itch.io](https://sunscargames.itch.io/deskmates) · [Discord](https://discord.gg/Jk2nzcXU4P) · [Mac 版說明](mac/README.zh-TW.md) · [English](README.md)

<img src="docs/images/open.gif" width="880" alt="滑鼠碰到島，島就長成卡片">

</div>

有動態島的 Mac，它接在系統的島下面；只有瀏海的，從瀏海長出來；沒有瀏海的螢幕和 Windows，它自己畫一座島（Windows 上還能拉下來變成一顆球）。滑鼠碰到就展開成卡片，兩邊住著像素夥伴，替你盯著 AI。

## 一、替你盯著 AI

Claude Code、Codex、Antigravity 每開一個對話，島旁邊就多一位夥伴，把它在做的事演出來：寫程式就打字，等你點頭就跳起來揮手，做完了跑出來跟你說。

<p align="center"><img src="docs/images/done.gif" width="720" alt="AI 做完事，它的小人從島旁邊跳出來說做完了，卡片上也列著"><br><b>AI 做完了會跟你說</b>　AI 在島後面做事，做完就跑出來跳一下說「做完了」；展開卡片看是哪個專案</p>

## 二、自己蓋的小房子

每個人都有一間自己蓋的小房子。房子、時間、天氣隨時換，燈光和天空跟著走；下面是五間現成的房子。Windows 版也能自己蓋：方塊、樓梯、地板、牆面一塊一塊放，放下去會冒出粒子。

<p align="center"><img src="docs/images/room.gif" width="520" alt="從島打開房間，空地上一間間房子自己拼起來，時間和天氣跟著換"><br><b>一塊一塊拼起來（Windows）</b>　點藍圖，房子自己從地基一路拼到家具；拉時間燈就亮、點天氣就下雪</p>

## 三、像素夥伴

你和每個 AI 都是一個小人，把你們在做的事演出來。用電腦存金幣，抽角色、配件和家具。

不用 AI 也能養：打開「電腦活動」，小人會跟著你用的程式換動作；也能邀最多 6 個居民住進房間。

<p align="center"><img src="docs/images/draw-to-island.gif" width="720" alt="自己畫一個角色，它就走到島旁邊"><br><b>自己畫</b>　只畫正面，按完成，它就走到島旁邊</p>

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/cheer.gif" alt="招募"><br><b>招募</b>　用電腦存金幣，抽新角色、配件、家具</td>
<td width="50%" valign="top"><img src="docs/images/studio.gif" alt="創角"><br><b>創角</b>　拼零件，或自己一格一格畫</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/images/wardrobe.png" alt="換裝"><br><b>換裝</b>　你和每個 AI 都是一個像素角色</td>
<td width="50%" valign="top"><img src="docs/images/achievements.png" alt="成就"><br><b>成就</b>　陪你工作，一邊慢慢解開</td>
</tr>
</table>

## 四、功能島

音樂、時鐘、托盤這些常用的東西都收在螢幕上方的島，平常只是一條黑膠囊，碰到才展開成卡片。

- **音樂**：封面、播放鍵，點封面跳回播歌的分頁
- **時鐘、電量、番茄鐘**
- **托盤**：截圖、剪貼簿紀錄，拖進拖出
- **桌布**：動態、影片桌布
- **Git**：列出每個專案的狀態
- **AI 狀態**：Claude Code、Codex、Antigravity 在做什麼、是不是在等你
- **主題色、同步**：六種主題色；一組同步碼讓幾台電腦共用設定和存檔

<p align="center"><img src="docs/images/orb.gif" width="600" alt="把島從頂部拉下來變成水滴，放哪都行，丟回頂部又變回島"><br><b>拉下來帶著走（Windows）</b>　島可以從頂部拉下來，變成一顆水滴放在螢幕任何地方；滑過去就展開，丟回頂部又變回島</p>

<p align="center"><img src="docs/images/switch.gif" width="640" alt="換桌布"><br><b>換桌布</b>　卡片是透明的玻璃，看得到後面的桌布（圖上的桌布是我們的遊戲《怪物食光》）</p>

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/pomodoro.png" alt="番茄鐘"><br><b>番茄鐘</b>　專注時倒數，休息時小人去喝咖啡</td>
<td width="50%" valign="top"><img src="docs/images/theme.gif" alt="主題色"><br><b>主題色</b>　六個現成的，也能自己調</td>
</tr>
</table>

## 下載

- **Mac**：到 [Releases](https://github.com/crazyjimmy0623/deskmates/releases) 下載 `Deskmates-<版本>-mac.zip`，解開，把 `Deskmates.app` 拖進「應用程式」。第一次打開怎麼過系統那一關、怎麼設定，看 [Mac 版說明](mac/README.zh-TW.md#裝起來)。
- **Windows**：到 [Releases](https://github.com/crazyjimmy0623/deskmates/releases) 下載 `Deskmates-Setup-<版本>.exe`，雙擊就裝好並自動打開，不用管理員權限。這個安裝檔沒有微軟的簽名，Windows 可能跳出「Windows 已保護您的電腦」：按「其他資訊 → 仍要執行」。

## 角色在演什麼

| 來源 | 會發生什麼 |
|---|---|
| Claude Code | 設定裡按「連上」。每開一個對話，就多一位夥伴。你交代事情時，你的小人會走過去跟他講 |
| 電腦活動 | 看你正在用的程式：VS Code、Unity 是寫程式，Photoshop、Aseprite 是畫畫，瀏覽器是上網，開 Spotify 就跳舞…這些在設定裡都能改。你離開電腦，他就去睡 |
| 番茄鐘 | 專注時倒數，休息時去喝咖啡 |
| 自己寫的程式 | 任何程式 POST 到 `http://127.0.0.1:47321/api/event` 都能控制一位夥伴 |
| Codex、Antigravity | 設定裡按「連上」就好，跟 Claude 一樣會走來走去、等你時跳起來。Codex 第一次會問要不要信任新的 hook，在 `/hooks` 按信任 |

### 隱私

不記你打了什麼字，也不看視窗裡的內容。下面是 Deskmates 會讀、會連網的全部：

- **電腦活動**：前景是哪個程式、鍵盤滑鼠多久沒動。
- **AI 夥伴**：Claude Code、Codex、Antigravity 的 hook 把事件送到你電腦上的 `127.0.0.1`，不會出去。為了認出背景跑的 Codex、Gemini 審查，會讀這兩種程式的命令列參數。
- **剪貼簿紀錄**：開著的話，記最近複製的幾筆，只放在記憶體，關掉 App 就沒了。
- **畫面**：卡片的毛玻璃要用到後面那塊螢幕畫面，只在記憶體裡模糊後顯示，不存檔。截圖、錄影只在你按下時做，存在你的「圖片」「影片」資料夾。
- **同步**（開了才有）：存檔用你的同步碼加密後上傳到我們的伺服器 `deskmates-sync.sunscargames.workers.dev`，伺服器解不開。傳的是金幣、房間、角色、名字和遊戲設定；你用哪些程式不會傳。
- **景深模型**：第一次做影片桌布的景深圖時，從 Hugging Face（連不上時用 hf-mirror.com）下載 Depth Anything V2 Small，大約 50MB。
- **Wallpaper Engine**：只讀你電腦上已經訂閱下載的桌布，不登入 Steam。

除了同步，其他東西都只存在你自己的電腦。沒有廣告，也不收集使用統計。

## 細節

點開看。

<details>
<summary><b>做自己的角色</b></summary>

夥伴手冊的「✨ 創角」有三種做法：

- **換裝**：頭、頭髮、身體、配件、顏色一樣一樣挑，懶得想就按 🎲。招募到新角色，他身上的零件（白盔、太空頭盔、披風…）也會跟著解鎖
- **畫畫**：有人形參考線，也能左右對稱。只畫正面就夠了，走路、呼吸、打瞌睡、開心跳都會自己動；想畫細一點，再補走路、工作、睡覺、開心的姿勢
- **照片**：娃娃、公仔或手繪圖拖進來，會自動去背、縮成像素，再稍微修一下就好

做好按「完成」，自己、居民或 AI 夥伴都能穿。

想送給朋友，就到「💌 朋友」把角色做成角色卡，複製後貼到 LINE 或 Discord。朋友把卡片拖到他的房間上，角色就會直接搬進去；拖到「💌 朋友」裡則只收進朋友圖鑑。圖被聊天軟體壓過也沒關係，一樣讀得出來。

房子也能分享：在「💌 朋友」按「📸 做成房間卡」，朋友把它拖到房間上就會過來參觀，看完按「🏠 回家」。零件都抽到的話，還能付錢「照著蓋」一間一樣的（現在的房子拆掉退一半）。

</details>

<details>
<summary><b>顯示模式</b></summary>

- **工作列**：角色直接站在工作列上。可以拖、可以甩，點一下看狀態，雙擊摸頭
- **房間**：桌面右下角的一間小房子，可以拖去別的地方
- **島**（Windows）：螢幕上方中間一顆黑膠囊，角色在它兩邊走；滑鼠碰到就長成卡片，有時鐘、電量、AI 在做什麼、番茄鐘、夥伴和設定。在設定的顯示模式裡選。也可以把島拉下來變成一顆球，放在螢幕任何地方

工作列和房間都有按鈕可以切換：工作列在右下角的小工具列，房間在右上角。

</details>

<details>
<summary><b>蓋房子</b></summary>

編輯房間時有現成的房子可以選：街角小店、賽博公寓、湖畔溫室、熱帶海邊小屋、森林溫馨木屋。零件都解鎖、金幣也夠，就能一鍵蓋好。想自己來的話，就用方塊拼：

- 點方塊頂面往上疊，點側面往旁邊接，點空地往外鋪地。有磚、草地、木平台、室內、閣樓和水池
- 牆自己蓋：在「牆」選一種牆，點地板的邊立起來，再點一次拆掉；玻璃溫室也是一種牆
- 樓梯放在高台旁邊的地板上，會自己接上去；旋轉樓梯只要一格就能繞上去
- 樹、竹子在「植物」，岩石在「戶外」，沿著外圍擺一圈就是背景
- 按「刪除」之後，滑鼠指到的東西會變紅，點下去就拆掉

地基、欄杆和影子會自己長出來。燈光跟著時間變，也能選天氣（雨、雪、櫻花、落葉）。

角色會走去對應的家具，要的話還會爬樓梯：寫程式坐電腦、下指令去伺服器、讀檔翻書櫃、寫文件去打字機書桌、等批准就去按櫃台鈴，睏了就躺沙發或床。居民閒著會圍著暖桌聊天、去彈吉他或放黑膠唱片。

</details>

<details>
<summary><b>收集</b></summary>

- **金幣**：只能靠用電腦慢慢存，不能花錢買。AI 做完一件事、番茄鐘、開著陪你（每 5 分鐘 1 枚）、同一個程式專心用滿 25 分鐘、每天簽到（連續越多天給越多）、抓 bug、拆包裹都有。不用 AI 也存得到
- **招募**：10 🪙 抽一次，角色、配件、家具、植物、建材、地板和牆面都抽得到。抽到重複的退 3 🪙；一次抽 10 個，至少有一個稀有的
- **蓋房子**：大家都從同一塊 8×8 草地開始。地可以一格一格挖掉，也能往外鋪，最大 16×16，超過 64 格的每格 8 🪙。方塊、樓梯、家具、植物都要花錢，拆掉退一半
- **圖鑑、成就、每週戰績卡**：戰績卡可以存成圖片給別人看
- **隨機事件**：AI 做事出錯會爬出一隻 bug，AI 忙了很久終於做完，會收到包裹，Claude 整理記憶的時候會有 UFO 飛過

</details>

<details>
<summary><b>自訂</b></summary>

- 11 種角色、8 種配件，AI 夥伴一開始是暴走機器人。傳說角色只能用抽的：我們團隊本人冷酷吉米（白盔紅披風），還有從《怪物食光》來的米亞和邦邦
- 房間編輯器：擺家具、塗地板、換牆面、調高度
- 自己的素材放進 `%APPDATA%\Deskmates\custom\`：
  - `characters/<名稱>/`：Aseprite 匯出的 PNG + JSON，用 frame tag 命名動作（idle、walk、work、type、command、game、read、wait、done、sleep…）
  - `tiles/`：16x16 PNG，房間編輯器的「自訂地板」可以直接塗

</details>

## Mac

Mac 上的 Deskmates 是住在瀏海裡的島（Swift 寫的，程式在 `mac/`）：角色在島兩邊走，滑鼠碰到島長成卡片，房間、夥伴、番茄鐘、桌布都在卡片裡。現成的在 [Releases](https://github.com/crazyjimmy0623/deskmates/releases) 下載；怎麼裝、怎麼編譯、怎麼設定看 `mac/README.zh-TW.md`。

跟 Windows 讀寫同一種存檔（`~/Library/Application Support/Deskmates/deskmates.json`），物品、角色、規則都是同一套。

## 開發

```
npm install
npm start              # 啟動
npm run demo           # 播放示範
npm run test-mode      # 測試模式：金幣無限、全部解鎖，玩的是存檔副本（deskmates-test.json），不影響正式存檔
npm run install-hooks  # 安裝 Claude Code hooks（設定視窗也有按鈕）
npm run preview -- chars out.png   # 輸出角色/家具預覽圖（chars | lineup | minis | anim | fx | iso）
npm run dist           # 打包成安裝檔 dist/Deskmates-Setup-<版本>.exe
```

啟動參數：`--demo`、`--mode=room|strip`、`--open=settings|guild`。設 `DESKMATES_DEBUG=1` 會印出 hook 事件和視窗 console。

```
src/main/        主程式：actors（角色狀態）、progress（金幣/成就/招募）、fx（隨機事件）、
                 focus（番茄鐘）、activity（前景程式偵測，Windows 用 foreground.ps1、Mac 用 foreground-mac.js）、server（HTTP）、windows（工作列視窗）、store
src/shared/      主程式和畫面共用：catalog（物品/成就）、sprites（角色）、iso（等角房間與家具）
src/renderer/    strip（工作列）、room（房間 + 編輯器）、isle（Windows 的動態島）、settings、guild（夥伴手冊）
mac/             macOS 的島（Swift）：住在瀏海裡的同一個 Deskmates，說明和編譯方式看 mac/README.zh-TW.md
```

Windows（Electron，`src/`）和 macOS 的島（Swift，`mac/`）是同一個產品的兩份程式，讀寫同一種存檔。物品清單、角色圖、遊戲規則以 `src/shared/` 為準，`mac/Sources/DeskCore`、`mac/Sources/DeskArt` 是照它寫的 Swift 版，`mac/tools/deskart/` 的錄製工具加上 `deskart-check` 會一格一格對照兩邊畫出來的一不一樣；改了其中一邊，另一邊要跟著改。

美術全部用程式畫，沒有外部素材。圖都畫在兩倍細的網格上（角色 64x56、地磚 32x32 細格），不描黑邊，每個部位用自己顏色深一階收邊。角色是兩頭身：大頭、扁臉、豆豆眼。

## 關於我們

Deskmates 是 [**隙陽遊戲 Sunscar Games**](https://sunscargames.com) 做的。我們是台灣的獨立遊戲工作室，正在做《怪物食光》（上面換桌布那張圖就是它）。

喜歡這些小人的話，也來看看我們的遊戲：

- **《怪物食光》**：經營一隻會走路的巨蟹餐車，在 2.5D 怪物世界裡抓怪物當食材、煮奇葩料理，一路追著移動的巨獸，送迷路的人類女孩回家。
  [**在 Steam 加入願望清單**](https://store.steampowered.com/app/5542590) · [官網](https://sunscargames.com) · [Discord](https://discord.gg/Jk2nzcXU4P)

有想法、抓到 bug，歡迎開 [Issue](https://github.com/crazyjimmy0623/deskmates/issues)。

## 美術與 AI 使用說明

隙陽遊戲負責美術方向、檢視和調整。我們沒有使用 AI 生圖工具製作 Deskmates 的像素美術。米亞和邦邦來自《怪物食光》的 Aseprite 原檔，部分角色、配件和場景由程式按照座標、形狀與色票繪製。開發時使用 AI 協助撰寫程式，包括繪圖與動畫程式，因此我們不把所有像素稱為手工逐點繪製。

預告片配樂《Deskmates Music Box》以 Suno Pro 生成。影片經過剪輯，招募結果是為展示效果而安排的範例，並不代表一般抽取機率。App 製作動態桌布時，可在本機用模型估算景深。這個功能不負責生成角色圖像。

## 授權

程式碼用 MIT，詳見 [LICENSE](LICENSE)。以下不適用 MIT，版權屬於隙陽遊戲股份有限公司，保留一切權利：

- **像素美術**：角色、配件、家具、地板、牆和房子的樣子，包括 `src/shared/sprites.js`、`src/shared/iso.js`、`mac/Sources/DeskArt/` 裡用程式畫出來的圖，`docs/images/` 的圖片和 `mac/art/` 的檔案。程式碼可以執行、閱讀、修改，但不能把這些圖樣用在別的 app 裡，也不能拿去賣，請畫你自己的。
- **名稱和圖示**：「Deskmates」這個名字和 `build/` 裡的圖示。歡迎 fork，但請換一個名字和圖示。
- **《怪物食光》**：它的美術（桌布、角色等）。桌布不在這個 repo 裡；米亞和邦邦的像素圖在 `src/shared/sprites.js` 裡，但角色本身一樣不適用 MIT。

### 粉絲創作

歡迎用 Deskmates 的角色和美術做非商業的創作：實況、影片、截圖、同人圖、教學，還有搭配 Deskmates 使用的 mod。請註明出自 Deskmates（隙陽遊戲）。

不可以：

- 重新散布遊戲的美術檔案，或把美術抽出來打包。
- 用在商業產品或周邊上，例如販售的商品、付費 app、NFT。
- 讓人以為你的作品是官方出品。

影片有廣告收入、或在 Patreon 之類的贊助平台發表沒有關係；需要授權的是販售「用這些美術做成的東西」。這份政策只涵蓋 Deskmates 自己的美術。《怪物食光》的米亞和邦邦可以出現在你的 Deskmates 實況和截圖裡，但這份政策不包含以她們為主角的二創。拿不準的話，歡迎來 Discord 問。隙陽遊戲保留隨時調整這份政策的權利。

Wallpaper Engine 是 Wallpaper Engine Team 的商標，Deskmates 跟它沒有任何關係。桌布卡片只讀你自己在 Wallpaper Engine 訂閱、已經下載到電腦上的桌布，不會登入 Steam 或幫你下載；那些桌布的版權屬於各自的作者。Claude、Codex、Gemini、Unity、Spotify 等名稱也都屬於各自的公司，這裡只用來說明支援哪些程式。

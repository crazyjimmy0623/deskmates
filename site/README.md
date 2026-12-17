# Deskmates 官網

官網已上線 [英文版](https://sunscargames.com/deskmates/) 和 [中文版](https://sunscargames.com/deskmates/zh/)（Cloudflare Pages，專案名 `deskmates`）。
英文版在 `/`，中文版在 `/zh/`，兩頁用 hreflang 互相標成中英文版。第一次進 `/` 而瀏覽器語言是中文的人會被帶到 `/zh/`；自己點過語言連結之後就記住，不再自動帶（記在 localStorage 的 `deskmates-lang`）。

小島在頁面最上面時，寬螢幕（941px 以上）會在進頁面後自己展開成一排分頁，分頁一個接一個跳出來；往下滑離開第一屏就收起來，時鐘換成正在看的那一區的名字，滑鼠移上去或點一下再展開。窄螢幕放不下那一排，在最上面也是收著的。點分頁跳過去時先標被點的那一區，因為最後幾區捲不到視窗最上面。

預告片的位置在第一屏下面的第一列。把 `trailer.mp4`（和當封面的 `trailer.jpg`）放進 `site/media/` 再打包就會播；沒有檔案時是一格 16:9 的空位，寫著還在做。

最下面的隙陽區塊照 sunscargames.com 的樣子做，跟頁面其他地方刻意不一樣：米色木板、一格 3px 的像素邊框、木框裡的圖、Steam 藍的木牌按鈕，四周是一片森林。字是遊戲和官網用的內海字體（NaikaiFont，SIL OFL），完整字型 38 MB 放在遊戲的 repo，這裡只留這個區塊用到的字：`fonts/Naikai.woff2`，授權在 `fonts/Naikai-OFL.txt`。`MonsterMealTime` repo 放在這個 repo 旁邊時，打包會自動重切；不在旁邊就用上次切好的，這時改了這區的字要記得在有遊戲 repo 的電腦上重新打包一次，不然新字會變成別的字型。

木板左上角的 logo 是 Google Drive「02_Logo」裡的 `SunScarGames_Lockup_Animated.gif`（太陽加「隙陽遊戲 SUNSCAR GAMES」）：去掉深藍底，太陽和中文字改成官網在米色底用的深藍 `#141a2e`，英文改深一點的灰藍，67 格排成每排 8 格存成 `media/sunscar.png`（一格 487×226）。捲到它時播一次，滑鼠移上去再播一次。

木板四周是一片森林裡的空地，照 sunscargames.com 自己畫頁面的方式做（`src/app.js`）：橫跨整頁的一片俯視草地，木板放在中間一圈土上，樹和灌木之間留出草地，上緣的樹冠伸進天空，木板前散落著矮樹叢。木板左上方是營地：帳篷、石頭圍起來的營火，米亞和邦邦在營火兩邊，旁邊一塊路牌（手機上路牌改掛在木板底部）。光線跟著頁面上的時間走，白天正常、傍晚偏暖、晚上偏藍，晚上營火會照亮周圍的地面。兩側的房子保留各自的造型，跟首頁共用時間、天氣和角色動畫，只有捲到附近時才繪製。房子不會遮住這片森林。樹、樹叢、草、花、香菇、石頭、帳篷是官網的素材（`media/meadow/`，從官網的 `ASSETS` 拿出來的 `env_*`），草地和土的顏色也用官網的。這些是《怪物食光》的美術，不適用 MIT。《怪物食光》的大圖直接用 Steam 商店頁的 header 圖，不放進這個 repo。Steam 換圖時網址會變，新網址在 `https://store.steampowered.com/api/appdetails?appids=5542590` 的 `header_image`，改 `src/strings.mjs` 的 `mmtArt`。米亞和邦邦用遊戲裡的 idle 動畫（`src/art/cast/`，不適用 MIT），畫成跟森林一樣的像素大小。

頁面頂端的房子和夥伴直接用遊戲本身的美術（`src/shared/` 的 `catalog.js`、`png.js`、`art.js`、`sprites.js`、`iso.js`，加上 `src/art/` 的圖，打包時複製進 `dist/app/`），所以遊戲改了房子或角色，重新打包官網就會跟著變。米亞和邦邦（`src/art/cast/`）是《怪物食光》的美術，不適用 MIT。

## 改網頁

| 檔案 | 是什麼 |
|---|---|
| `src/index.html` | 版面，`{{名稱}}` 是要填的字 |
| `src/strings.mjs` | 中英文所有的字和連結 |
| `src/style.css` | 樣式：整頁的背景是天空，跟著房子的時間和天氣變。上面是小島，房子站在天空上，下面是暖白色卡片，讓深色的產品畫面跳出來。膠囊形狀和彈性照小島自己的 `src/renderer/isle/isle.css` |
| `src/app.js` | 會動的東西：房子（五間用同一個放大倍數）、天空、整頁的雨雪花葉、兩側遠處的小房子、夥伴、小島選單、下載按鈕 |
| `src/marks.mjs` | 字旁邊的小圖：GitHub、Discord、itch.io、Steam、Windows、Apple 的標誌，範本裡寫 `{{mark_github}}` |
| `src/icons/` | 字旁邊的像素圖示，一個圖示一張 PNG，範本裡寫 `{{icon_lock}}`；黑色的像素換成旁邊文字的顏色 |
| `fonts/` | 隙陽區塊的內海字體（只有用到的字）和它的授權 |
| `media/meadow/` | 隙陽區塊那片森林的樹、草、花、石頭、帳篷（《怪物食光》的美術，從 sunscargames.com 拿的） |
| `media/` | 截圖影片（從 `docs/images` 的 GIF 轉的）、截圖（換裝、成就、番茄鐘，從 PNG 轉的）、圖示、分享預覽圖 |
| `build.mjs` | 打包到 `dist/` |

1. 改 `src/` 裡的檔案。
2. `node site/build.mjs` 會將 MP4 分成 4 MiB 的靜態檔，搭配 Pages Worker 處理進度拖曳與分段讀取。若使用一般靜態伺服器在本機預覽，請改用 `node site/build.mjs --static`。預設打包到 `site/dist/`。字型只留頁面上用到的字（要有 `uv`，沒有的話會整個字型檔複製過去，大約 1.3 MB 一個）。
3. 本機看：`cd site/dist && python3 -m http.server 8765`，開 http://127.0.0.1:8765/ 和 http://127.0.0.1:8765/zh/。
4. 宣傳短片由核准的 1080p 成片直接擷取，預設建置沿用 media/。--media 會從較低解析度的 GIF 重建並覆蓋短片，僅供沒有原始影片時使用。

下載按鈕會在頁面打開時問 GitHub 最新版的檔案，直接連到 Windows 的 `.exe` 和 Mac 的 `.dmg`（沒有 DMG 的版本連 `.zip`）；問不到的話就連到 Releases 頁面。Mac 的人看到的第一個按鈕是 Mac 版。

下載區下面是「Mac 第一次打開的步驟」（`#mac`）：用 Mac 看時預設展開，按了 Mac 下載鍵會捲到這裡。最上面是動畫教學 `src/mac-install.html`（仿 macOS 的畫面，游標示範每一步；打包成 `dist/mac-install.html`，用 iframe 放進來），DMG 裡的「Install Guide」也是同一個檔。下面是文字步驟，每一步可以配一張截圖：把 `media/mac-zh-1.png` 到 `mac-zh-4.png`（英文頁用 `mac-en-*.png`）放進去再打包就會出現。

## 上線

第一次：

1. `npx wrangler login`，用公司的 Cloudflare 帳號。
2. `npx wrangler pages project create deskmates --production-branch main`
3. 工作室網域由獨立的 Worker 轉送到 Pages。只在路由或 Worker 異動時執行 npx wrangler deploy --config site/studio-route/wrangler.toml。路由只涵蓋 /deskmates 和 /deskmates/*。

之後每次：

```
node site/build.mjs
npx wrangler pages deploy site/dist --project-name deskmates --branch main
```

這是另一個 Cloudflare Pages 專案，跟 sunscargames.com（怪物食光官網，`sunscargames` 專案）分開上傳，不會互相蓋掉。

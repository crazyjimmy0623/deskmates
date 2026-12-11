# Deskmates 官網

正式網址（還沒上線）：https://deskmates.sunscargames.com（Cloudflare Pages，專案名 `deskmates`）。
英文版在 `/`，中文版在 `/zh/`，兩頁用 hreflang 互相標成中英文版。第一次進 `/` 而瀏覽器語言是中文的人會被帶到 `/zh/`；自己點過語言連結之後就記住，不再自動帶（記在 localStorage 的 `deskmates-lang`）。

頁面頂端的房子和夥伴是遊戲自己的程式畫的（`src/shared/` 的 `catalog.js`、`sprites.js`、`iso.js`，打包時複製進 `dist/app/shared/`），所以遊戲改了房子或角色，重新打包官網就會跟著變。米亞和邦邦（`game-art.js`）是《怪物食光》的美術，不放進官網。

## 改網頁

| 檔案 | 是什麼 |
|---|---|
| `src/index.html` | 版面，`{{名稱}}` 是要填的字 |
| `src/strings.mjs` | 中英文所有的字和連結 |
| `src/style.css` | 樣式：整頁是一個桌面，天空是桌布，上面是小島，下面是小島展開的玻璃卡片。形狀、顏色、彈性都照小島自己的 `src/renderer/isle/isle.css` |
| `src/app.js` | 會動的東西：房子、天空、夥伴、小島選單、下載按鈕 |
| `src/demo/` | 網頁體驗版的假後台（見下面） |
| `media/` | 截圖影片（從 `docs/images` 的 GIF 轉的）、圖示、分享預覽圖 |
| `build.mjs` | 打包到 `dist/` |

1. 改 `src/` 裡的檔案。
2. `node site/build.mjs` 打包到 `site/dist/`。字型只留頁面上用到的字（要有 `uv`，沒有的話會整個字型檔複製過去，大約 1.3 MB 一個）。
3. 本機看：`cd site/dist && python3 -m http.server 8765`，開 http://127.0.0.1:8765/ 和 http://127.0.0.1:8765/zh/。
4. `docs/images` 的 GIF 換了的話：`node site/build.mjs --media` 重新轉影片（要有 `ffmpeg`，大約五分鐘）。

下載按鈕會在頁面打開時問 GitHub 最新版的檔案，直接連到 Windows 的 `.exe` 和 Mac 的 `.zip`；問不到的話就連到 Releases 頁面。Mac 的人看到的第一個按鈕是 Mac 版。

## 網頁體驗版

首頁按「在這裡玩玩看」，房子會換成 App 裡真的那個房間視窗（`src/renderer/room/`），可以蓋房子、招募、播一段假的 Claude Code 工作。網址後面加 `#play` 會直接進去。

做法是把 App 的程式原封不動搬來，只換掉跟電腦要東西的那一層：

| 檔案 | 是什麼 |
|---|---|
| `src/demo/bridge.js` | 代替 `src/preload.js`：給房間頁同一個 `desk`，改成跟 hub 講話 |
| `src/demo/hub.js` | 代替 `src/main/index.js`：一樣的接線，只留體驗版用得到的頻道 |
| `src/demo/main.js` | 讓 `src/main/` 的 `store`、`progress`、`actors`、`fx`、`focus`、`demo` 等在瀏覽器裡跑；存檔放在 localStorage 的 `deskmates-demo` |
| `src/demo/room.css` | 把房間視窗的紅黃綠燈和拉邊框藏起來 |

打包時 `build.mjs` 會把房間頁和它用到的檔案複製到 `dist/app/renderer/`，把 `src/main/` 那幾個模組包進 `dist/demo/main.js`。

App 改版後重新打包，體驗版就跟著變。有兩種情況打包會直接報錯，照訊息補就好：

- 房間頁 `index.html` 的寫法變了，找不到要換的那幾行。
- `src/main/` 的模組多 `require` 了體驗版沒有替身的東西（替身在 `src/demo/main.js`，清單在 `build.mjs` 的 `MAIN_GIVEN`）。

App 新增的頻道，hub 不認得的一律不回應，頁面不會壞，只是那個功能在體驗版沒反應。

體驗版沒有的：真的偵測你在用什麼程式（改成用按的）、接上 Claude Code、小島本身、畫角色、同步。家具和夥伴的名字只有中文，英文頁也是。

## 上線

第一次：

1. `npx wrangler login`，用公司的 Cloudflare 帳號。
2. `npx wrangler pages project create deskmates --production-branch main`
3. Cloudflare 後台 → Workers & Pages → `deskmates` → Custom domains，加上 `deskmates.sunscargames.com`（sunscargames.com 已經在同一個帳號，DNS 會自己設好）。

之後每次：

```
node site/build.mjs
npx wrangler pages deploy site/dist --project-name deskmates --branch main
```

這是另一個 Cloudflare Pages 專案，跟 sunscargames.com（怪物食光官網，`sunscargames` 專案）分開上傳，不會互相蓋掉。

# Deskmates 官網

正式網址（還沒上線）：https://deskmates.sunscargames.com（Cloudflare Pages，專案名 `deskmates`）。
英文版在 `/`，中文版在 `/zh/`，兩頁用 hreflang 互相標成中英文版。

頁面頂端的房子和夥伴是遊戲自己的程式畫的（`src/shared/` 的 `catalog.js`、`sprites.js`、`iso.js`，打包時複製進 `dist/game/`），所以遊戲改了房子或角色，重新打包官網就會跟著變。米亞和邦邦（`game-art.js`）是《怪物食光》的美術，不放進官網。

## 改網頁

| 檔案 | 是什麼 |
|---|---|
| `src/index.html` | 版面，`{{名稱}}` 是要填的字 |
| `src/strings.mjs` | 中英文所有的字和連結 |
| `src/style.css` | 樣式：整頁是一個桌面，天空是桌布，上面是小島，下面是小島展開的玻璃卡片。形狀、顏色、彈性都照小島自己的 `src/renderer/isle/isle.css` |
| `src/app.js` | 會動的東西：房子、天空、夥伴、小島選單、下載按鈕 |
| `media/` | 截圖影片（從 `docs/images` 的 GIF 轉的）、圖示、分享預覽圖 |
| `build.mjs` | 打包到 `dist/` |

1. 改 `src/` 裡的檔案。
2. `node site/build.mjs` 打包到 `site/dist/`。字型只留頁面上用到的字（要有 `uv`，沒有的話會整個字型檔複製過去，大約 1.3 MB 一個）。
3. 本機看：`cd site/dist && python3 -m http.server 8765`，開 http://127.0.0.1:8765/ 和 http://127.0.0.1:8765/zh/。
4. `docs/images` 的 GIF 換了的話：`node site/build.mjs --media` 重新轉影片（要有 `ffmpeg`，大約五分鐘）。

下載按鈕會在頁面打開時問 GitHub 最新版的檔案，直接連到 Windows 的 `.exe` 和 Mac 的 `.zip`；問不到的話就連到 Releases 頁面。Mac 的人看到的第一個按鈕是 Mac 版。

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

# Deskmates 同步伺服器

讓同一個同步碼的電腦（Windows、Mac 都可以）有同一份存檔。
一支 Cloudflare Worker 加一張 D1 資料表，免費方案就夠。

伺服器看不到存檔內容：存檔在玩家電腦上用同步碼鎖好才送出來，這裡只放一包打不開的東西。
每個請求都要帶從同步碼算出來的通行碼，這裡不存它，只認它算出來的 `id`。

## 放上去（一次）

需要一個免費的 Cloudflare 帳號。`wrangler.toml` 裡的 `database_id` 是現在這一份的；自己架的話換成 `d1 create` 印出來的那個。

```sh
cd sync-server
npx wrangler login
npx wrangler d1 create deskmates-sync        # 會印出 database_id，貼進 wrangler.toml
npx wrangler d1 execute deskmates-sync --remote --file schema.sql
npx wrangler deploy                          # 會印出網址，像 https://deskmates-sync.<帳號>.workers.dev
```

現在放在 `https://deskmates-sync.sunscargames.workers.dev`，兩邊的 app 已經指到它：

- `src/main/sync.js` 的 `SERVER`
- `mac/Sources/DeskCore/Sync.swift` 的 `defaultServer`

要換地方（自己架一份）就改這兩個；留空的話同步整個不出現，其他功能照常。

## 在自己電腦上試

```sh
cd sync-server
npx wrangler d1 execute deskmates-sync --local --file schema.sql
npx wrangler dev --local --port 8799 --var MIN_GAP_MS:200   # 測試用：同一份存檔兩次寫入只隔 0.2 秒
```

另一個視窗：

```sh
node sync-server/test.js                                    # 伺服器的規則＋假的幾台電腦跑真的 sync.js
cd mac && swift build && node tools/deskart/sync-check.js   # 假的 PC 和假的 Mac 互相開對方的存檔
DESKMATES_SYNC_URL=http://127.0.0.1:8799 npm start          # 實際開 Windows 版看設定頁
```

## 規則

- 一個同步碼一列：`id`（通行碼的雜湊，所以只知道 `id` 什麼都做不了）、`rev`（每寫一次加一）、鎖好的存檔、最後寫入時間。
- 寫入要說自己是從哪個 `rev` 開始改的；不是最新的那個，就拿回現在那一份（409）。app 會把兩邊各自多做的加在一起再傳一次（`src/main/sync-merge.js`、`mac/Sources/DeskCore/SyncMerge.swift`）。
- 同一份存檔兩次寫入至少隔 20 秒（app 自己是隔幾分鐘才傳一次）；一個位址一天最多開 10 份新存檔；一份最大約 400 KB。
- 一年沒人碰的存檔每天清一次。

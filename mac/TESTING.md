# 測試

## 自動的

```
tools/check-all.sh
```

一次跑完（要 Swift 6 以上：測試用 Swift Testing）：

- `swift test`：島的純計算。元素多寬、改版面（搬頁、新頁、拿掉、併頁）、拖著換位置的門檻、設定檔（新舊寫法）、彈簧、Claude 狀態檔。
- DeskArt／DeskCore 跟 Windows 的 JavaScript 逐筆對照：角色圖、金幣和進度、等角房間、房間編輯。要有 node。

## 用眼睛看的

改到島或卡片，交差前照這張走一遍。`DESKMATES_PIN` 讓卡片一直開著，不用動滑鼠：

```
launchctl setenv DESKMATES_PIN tray && ./build.sh     # 看完記得 launchctl unsetenv DESKMATES_PIN
```

| `DESKMATES_PIN` | 看什麼 |
|---|---|
| `1` | 卡片開著，第一頁 |
| `tray`、`wallpaper`、`pomodoro`、`git`、`room`、`mates` | 停在放著它的那一頁 |
| `settings` | 設定卡 |
| `layout` | 編輯版面 |
| `name` | 創角的名字那格 |
| `house` | 蓋房子的土地藍圖 |
| `draw` | 自己畫 |
| `cheer` | 招募頁演一次翻牌和慶祝（假的，不動存檔） |

### 手感（每次改到滑鼠、拖曳、彈簧都要試）

- 滑鼠靠近島：卡片長出來；離開：縮回黑條
- 快捷鍵（預設 ⌃⌥Space）開、收
- 編輯版面：長按進編輯、搬頁、拖到分頁那排變新頁、拖到下面拿掉、併頁、下面那排點一下、下面那排拖上來、點卡片外面結束
- 拖檔案到島：切到托盤
- 抓島邊的小人拖走、放開
- 四指上滑看所有空間：島藏起來
- 換螢幕（設定裡島跟著滑鼠）、鎖屏再解鎖、睡醒

### 系統的東西（自動測試碰不到）

- 設定 › 一般 › 開機時啟動：開、關，看系統設定的「登入時打開」有沒有跟著；登出再登入，Deskmates 只開一次、島沒有自己打開
- 開著時在 Finder 再點一次 Deskmates：島打開
- 桌布第一格「你的桌布」：換成營火、影片，再點回來，跟原本一樣（填滿的方式也一樣）；會動的 macOS 桌布一直都在
- Unity 故意寫錯一行：說「Unity 編譯失敗」，改好再說編譯好了

### 會變的數字（要馬上跟著變）

托盤數字、Git 數字、番茄鐘狀態、換語言、換主題色、Unity 狀態、音樂歌名和封面

## CPU 基準

`top -l 6 -s 2 -pid $(pgrep -x Deskmates) -stats pid,cpu`，看後面幾筆：

| 情況 | 一顆核心的 % |
|---|---|
| 收著、桌布房間在畫 | 約 10 |

# mediaremote-adapter

從 https://github.com/ungive/mediaremote-adapter 拿來的（commit 9e9dcbe，BSD-3，見 LICENSE），只留 build.sh 編 framework 要的檔，沒改內容。

系統只把「正在播放」的封面給蘋果簽名的程式。這個工具讓系統的 `/usr/bin/perl` 載入它的 framework，借 perl 的身份去讀。Deskmates 只拿來讀封面（`get`），在 `Readers/NowPlaying.swift`。

更新：換掉 `bin/`、`include/`、`src/` 和 LICENSE，再跑一次 `./build.sh`。

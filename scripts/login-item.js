#!/usr/bin/env node
// 開機（登入）自動開 Deskmates：在 HKCU\...\Run 寫一筆，跑這個資料夾裡的 electron.exe（照 mac/tools/login-item.sh）
// 用法：npm run login-item            裝好並馬上開
//       npm run login-item -- remove  拿掉（之後要自己開）
// 裝的是開發版（node_modules\electron + 這個資料夾）；裝了安裝檔的話，安裝版自己會管，不用跑這個。
// 名字跟 app 裡 app.setLoginItemSettings 用的一樣（AppUserModelId），兩邊看到的是同一筆。
const { execFileSync, spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

if (process.platform !== 'win32') {
  console.error('這是 Windows 用的；Mac 跑 mac/tools/login-item.sh');
  process.exit(1);
}

const KEY = 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run';
const NAME = 'com.crazyjimmy0623.deskmates';
const root = path.resolve(__dirname, '..');
const exe = path.join(root, 'node_modules', 'electron', 'dist', 'electron.exe');
const reg = (...args) => execFileSync('reg.exe', args, { stdio: ['ignore', 'pipe', 'pipe'] }).toString();

if (process.argv[2] === 'remove') {
  try { reg('delete', KEY, '/v', NAME, '/f'); } catch { /* 本來就沒有 */ }
  console.log('拿掉了：登入時不會自動開');
  process.exit(0);
}

if (!fs.existsSync(exe)) {
  console.error('找不到 electron.exe，先跑 npm install');
  process.exit(1);
}
reg('add', KEY, '/v', NAME, '/t', 'REG_SZ', '/d', `"${exe}" "${root}"`, '/f');
// 馬上開一隻：已經開著的話，新的這隻看到單一實例鎖會自己結束（只把島叫出來）
spawn(exe, [root], { cwd: root, detached: true, stdio: 'ignore' }).unref();
console.log(`裝好了：登入時自動開（${KEY}\\${NAME}）`);

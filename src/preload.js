// Bridge between the sandboxed pages and the main process. Only whitelisted channels pass.
const { contextBridge, ipcRenderer, webUtils } = require('electron');

const INVOKE = new Set([
  'init', 'settings:set', 'room:set', 'gacha:pull', 'gacha:gift', 'recruit:open', 'equip', 'fit', 'project:forget', 'chest:open', 'fx:test',
  'hooks:install', 'hooks:uninstall', 'agents:set',
  'autostart:get', 'autostart:set', 'app:quit', 'app:uninstall', 'app:reset', 'focus:toggle',
  'coins:spend', 'custom:save', 'homemade:remove',
  'creator:open', 'drawing:save', 'isle:cursor', 'isle:terminal', 'isle:displays', 'ai:focus', 'isle:menu', 'git:list', 'git:refresh', 'git:open', 'git:menu', 'media:get', 'media:cmd',
  'tray:get', 'tray:add', 'tray:open', 'tray:clear', 'tray:prune', 'clip:copy', 'clip:clear',
  'wallpaper:state', 'wallpaper:select', 'wallpaper:step', 'wallpaper:enable', 'wallpaper:carousel', 'wallpaper:engine', 'wallpaper:add', 'wallpaper:thumb', 'wallpaper:import', 'wallpaper:remove', 'wallpaper:campfire', 'room:win', 'settings:reveal', 'secret:try',
  'shot:take', 'shot:area', 'shot:rec', 'sync:state', 'sync:isle', 'carry:spot', 'carry:home',
  'shortcuts:get', 'shortcuts:check', 'shortcuts:open', 'shortcuts:save', 'shortcuts:drop', 'shortcuts:plus', 'shortcuts:menu',
]);
const SEND = new Set(['mouse:ignore', 'room:hide', 'room:drag', 'actor:menu', 'isle:room', 'isle:undock', 'isle:undock-drop', 'isle:docked', 'orb:gesture', 'orb:alert', 'orb:height', 'orb:glass', 'orb:badge', 'orb:shape', 'tray:drag', 'tray:menu', 'shot:picked', 'carry']);
const LISTEN = new Set(['actors', 'progress', 'settings', 'room', 'fx', 'dock:open', 'island', 'isle', 'power', 'git', 'media', 'tray', 'clips', 'wallpaper', 'sync', 'shot', 'carry', 'shortcuts']);

contextBridge.exposeInMainWorld('desk', {
  invoke: (channel, ...args) => (INVOKE.has(channel) ? ipcRenderer.invoke(channel, ...args) : Promise.reject(new Error(`blocked: ${channel}`))),
  send: (channel, ...args) => SEND.has(channel) && ipcRenderer.send(channel, ...args),
  on: (channel, cb) => LISTEN.has(channel) && ipcRenderer.on(channel, (_e, data) => cb(data)),
  // A dropped file's path on disk (File.path is gone in newer Electron).
  pathFor: (file) => webUtils.getPathForFile(file),
  pathForFile: (file) => webUtils.getPathForFile(file),
});

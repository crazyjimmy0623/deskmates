const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('creator', { request: data => ipcRenderer.invoke('creator:request', data) });

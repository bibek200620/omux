const { contextBridge, ipcRenderer } = require('electron');

function listen(channel, callback) {
  const handler = (_event, ...args) => callback(...args);
  ipcRenderer.on(channel, handler);
  return () => ipcRenderer.removeListener(channel, handler);
}

contextBridge.exposeInMainWorld('omux', Object.freeze({
  platform: process.platform,
  electronVersion: process.versions.electron,
  workspace: {
    load: () => ipcRenderer.invoke('workspace:read'),
    save: data => ipcRenderer.invoke('workspace:save', data),
    open: () => ipcRenderer.invoke('workspace:open')
  },
  preview: {
    open: address => ipcRenderer.invoke('preview:open', address),
    reload: () => ipcRenderer.invoke('preview:reload'),
    close: () => ipcRenderer.invoke('preview:close'),
    setBounds: rect => ipcRenderer.invoke('preview:bounds', rect),
    onStatus: callback => listen('preview:status', callback)
  },
  terminal: {
    wslProfiles: () => ipcRenderer.invoke('terminal:wsl-profiles'),
    start: options => ipcRenderer.invoke('terminal:start', options),
    write: (id, value) => ipcRenderer.invoke('terminal:write', id, value),
    resize: (id, cols, rows) => ipcRenderer.invoke('terminal:resize', id, cols, rows),
    confirmClose: ids => ipcRenderer.invoke('terminal:confirm-close', ids),
    close: id => ipcRenderer.invoke('terminal:close', id),
    onOutput: callback => listen('terminal:output', callback),
    onExit: callback => listen('terminal:exit', callback)
  }
}));

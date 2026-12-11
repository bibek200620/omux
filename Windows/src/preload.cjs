const { contextBridge } = require('electron');

// Static metadata only. Terminal IPC will be introduced with the ConPTY backend.
// Never expose require, ipcRenderer, filesystem access, or generic channel names.
contextBridge.exposeInMainWorld('omux', Object.freeze({
  platform: process.platform,
  electronVersion: process.versions.electron
}));

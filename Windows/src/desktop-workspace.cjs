const path = require('node:path');
const { APP_URL } = require('./assets.cjs');
const { MAX_PANES, isID, freshWorkspace, validateWorkspace, loadWorkspace, saveWorkspace } = require('./workspace.cjs');
const { isDirectory, terminalSessions } = require('./terminal.cjs');

function attachWorkspace({
  ipcMain, dialog, window, userData, preview, terminals = terminalSessions(window.webContents)
}) {
  const owner = window.webContents;
  const file = path.join(userData, 'workspace-v1.json');
  let workspace = loadWorkspace(file);
  let choosingFolder = false;
  let confirmingClose = false;
  let stopping = false;
  function stop() {
    stopping = true;
    return terminals.closeAll();
  }

  const handlers = {
    'preview:open': address => { if (!stopping) preview.open(address); },
    'preview:reload': () => { if (!stopping) preview.reload(); },
    'preview:close': () => preview.close(),
    'preview:bounds': rect => { if (!stopping) preview.setBounds(rect); },
    'workspace:read': () => workspace,
    'workspace:save': data => {
      if (data?.folder !== workspace.folder) return;
      const saved = validateWorkspace(data, workspace.folder);
      saveWorkspace(file, saved);
      workspace = saved;
    },
    'workspace:open': async () => {
      if (choosingFolder || confirmingClose || stopping) return null;
      choosingFolder = true;
      try {
        const options = { title: 'Open Project Folder', properties: ['openDirectory'] };
        if (workspace.folder && isDirectory(workspace.folder)) options.defaultPath = workspace.folder;
        const { canceled, filePaths } = await dialog.showOpenDialog(window, options);
        if (canceled || stopping || owner.isDestroyed()) return null;
        const [folder] = filePaths;
        if (!folder || !isDirectory(folder)) throw new Error('That folder is unavailable. Choose another folder.');
        if (folder === workspace.folder) return null;
        if (terminals.hasLive()) {
          const choice = await dialog.showMessageBox(window, {
            type: 'question', message: 'Open another project folder?',
            detail: 'Opening a different folder closes the current terminals.',
            buttons: ['Cancel', 'Open Folder'], cancelId: 0, defaultId: 0
          });
          if (choice.response !== 1 || stopping || owner.isDestroyed()) return null;
        }
        const next = freshWorkspace(folder);
        saveWorkspace(file, next);
        terminals.closeAll();
        workspace = next;
        return workspace;
      } finally {
        choosingFolder = false;
      }
    },
    'terminal:wsl-profiles': () => stopping ? [] : terminals.wslProfiles(),
    'terminal:start': request => {
      if (stopping) throw new Error('The workspace is closing.');
      return terminals.start(request, workspace.folder);
    },
    'terminal:write': (id, value) => terminals.write(id, value),
    'terminal:resize': (id, cols, rows) => terminals.resize(id, cols, rows),
    'terminal:confirm-close': async ids => {
      if (!Array.isArray(ids) || ids.length > MAX_PANES || !ids.every(isID)) {
        throw new Error('Invalid terminal close request.');
      }
      if (confirmingClose || choosingFolder || stopping || owner.isDestroyed()) return false;
      const count = new Set(ids.filter(terminals.isLive)).size;
      if (!count) return true;
      confirmingClose = true;
      try {
        const { response } = await dialog.showMessageBox(window, {
          type: 'question',
          message: count === 1 ? 'Close the running terminal?' : `Close ${count} running terminals?`,
          detail: 'Closing stops the shells and any commands running in them.',
          buttons: ['Cancel', 'Close'], cancelId: 0, defaultId: 0
        });
        return response === 1 && !stopping && !owner.isDestroyed();
      } finally {
        confirmingClose = false;
      }
    },
    'terminal:close': id => terminals.close(id)
  };
  for (const [channel, handler] of Object.entries(handlers)) {
    ipcMain.handle(channel, (event, ...args) => {
      if (event.sender !== owner || event.senderFrame !== owner.mainFrame || event.senderFrame?.url !== APP_URL) {
        throw new Error('This window cannot access the workspace.');
      }
      return handler(...args);
    });
  }
  window.once('closed', () => {
    stop();
    for (const channel of Object.keys(handlers)) ipcMain.removeHandler(channel);
  });
  owner.once('render-process-gone', stop);
  return stop;
}

module.exports = { attachWorkspace };

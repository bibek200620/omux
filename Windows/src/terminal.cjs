const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { MAX_PANES, isID, isProfile } = require('./workspace.cjs');

function resolveShell(profile, env = process.env, exists = fs.existsSync) {
  const systemRoot = env.SystemRoot || 'C:\\Windows';
  if (profile === 'cmd') {
    return { name: 'Command Prompt', file: path.win32.join(systemRoot, 'System32', 'cmd.exe'), args: ['/d'] };
  }
  const programFiles = env.ProgramW6432 || env.ProgramFiles || 'C:\\Program Files';
  const pwsh = path.win32.join(programFiles, 'PowerShell', '7', 'pwsh.exe');
  if (exists(pwsh)) return { name: 'PowerShell 7', file: pwsh, args: ['-NoLogo'] };
  return {
    name: 'Windows PowerShell',
    file: path.win32.join(systemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe'),
    args: ['-NoLogo']
  };
}

function isDirectory(folder) {
  try { return fs.statSync(folder).isDirectory(); } catch { return false; }
}

function validSize(cols, rows) {
  return Number.isInteger(cols) && cols >= 2 && cols <= 500 && Number.isInteger(rows) && rows >= 1 && rows <= 300;
}

function terminalSessions(owner, { spawn = (...args) => require('node-pty').spawn(...args), shell = resolveShell } = {}) {
  const live = new Map();
  const pendingExits = new Set();
  function close(id) {
    const entry = live.get(id);
    if (!entry) return;
    live.delete(id);
    try { entry.process.kill(); } catch (error) {
      console.error('[Omux terminal] Could not close terminal:', error.message);
    }
  }
  return {
    start(request, folder) {
      const { id, profile, cols, rows } = request ?? {};
      if (!isID(id) || live.has(id) || !isProfile(profile) || !validSize(cols, rows) || live.size >= MAX_PANES) {
        throw new Error('Invalid terminal session request.');
      }
      const cwd = folder ?? os.homedir();
      if (!isDirectory(cwd)) throw new Error('The project folder is unavailable. Choose Open Folder to continue.');
      const selected = shell(profile);
      const term = spawn(selected.file, selected.args, {
        name: 'xterm-256color', cwd, cols, rows, env: { ...process.env, TERM: 'xterm-256color' },
        useConpty: true, useConptyDll: true
      });
      const entry = { process: term, cols, rows };
      live.set(id, entry);
      const { promise: exited, resolve } = Promise.withResolvers();
      pendingExits.add(exited);
      const send = (event, value) => {
        if (live.get(id) === entry && !owner.isDestroyed()) owner.send(event, id, value);
      };
      try {
        term.onExit(({ exitCode }) => {
          try {
            send('terminal:exit', exitCode);
          } finally {
            if (live.get(id) === entry) live.delete(id);
            pendingExits.delete(exited);
            resolve();
          }
        });
        term.onData(data => send('terminal:output', data));
      } catch (error) {
        close(id);
        throw error;
      }
      return selected.name;
    },
    hasLive: () => live.size > 0,
    write(id, value) {
      if (typeof value !== 'string' || value.length > 64 * 1024) return;
      live.get(id)?.process.write(value);
    },
    resize(id, cols, rows) {
      const entry = live.get(id);
      if (!entry || !validSize(cols, rows) || (entry.cols === cols && entry.rows === rows)) return;
      entry.process.resize(cols, rows);
      entry.cols = cols;
      entry.rows = rows;
    },
    close,
    closeAll() {
      for (const id of live.keys()) close(id);
      return Promise.all(pendingExits);
    }
  };
}

module.exports = { isDirectory, resolveShell, terminalSessions };

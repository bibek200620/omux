const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { setImmediate: nextTurn } = require('node:timers/promises');
const { APP_URL } = require('../src/assets.cjs');
const { attachWorkspace } = require('../src/desktop-workspace.cjs');
const { resolveShell, terminalSessions } = require('../src/terminal.cjs');
const { freshWorkspace, validateWorkspace, loadWorkspace, saveWorkspace } = require('../src/workspace.cjs');

function temporary(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'Omux test é '));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  return dir;
}

test('shell profiles use system paths and prefer PowerShell 7', () => {
  const env = { SystemRoot: 'C:\\Windows', ProgramFiles: 'C:\\Program Files' };
  assert.deepEqual(resolveShell('powershell', env, () => true), {
    name: 'PowerShell 7', file: 'C:\\Program Files\\PowerShell\\7\\pwsh.exe', args: ['-NoLogo']
  });
  assert.match(resolveShell('powershell', env, () => false).file, /WindowsPowerShell\\v1\.0\\powershell\.exe$/);
  assert.equal(resolveShell('cmd', env).file, 'C:\\Windows\\System32\\cmd.exe');
});

test('terminal sessions isolate output and input, coalesce resize, and close independently', async t => {
  const folder = temporary(t);
  const events = [];
  const processes = [];
  const owner = { isDestroyed: () => false, send: (...args) => events.push(args) };
  const session = terminalSessions(owner, {
    spawn: (file, args, options) => {
      const calls = [];
      const terminal = {
        file, args, options, calls,
        onData: listener => { terminal.data = listener; },
        onExit: listener => { terminal.exit = listener; },
        write: input => calls.push(['write', input]),
        resize: (cols, rows) => calls.push(['resize', cols, rows]),
        kill: () => calls.push(['kill'])
      };
      processes.push(terminal);
      return terminal;
    }
  });
  const firstID = randomUUID();
  const secondID = randomUUID();
  session.start({ id: firstID, profile: 'powershell', cols: 80, rows: 24 }, folder);
  session.start({ id: secondID, profile: 'cmd', cols: 80, rows: 24 }, folder);
  const [first, second] = processes;
  assert.equal(first.options.cwd, folder);
  assert.equal(first.options.useConpty, true);
  assert.equal(first.options.useConptyDll, true);
  first.data('initial prompt');
  second.data('another prompt');
  session.write(secondID, 'echo test\r');
  session.resize(firstID, 100, 32);
  session.resize(firstID, 100, 32);
  session.resize(firstID, 0, 0);
  session.close(firstID);
  session.close(firstID);
  first.data('late output');
  session.write(firstID, 'ignored');
  second.exit({ exitCode: 7 });
  second.exit({ exitCode: 7 });
  first.exit({ exitCode: 1 });
  await session.closeAll();
  assert.deepEqual(first.calls, [['resize', 100, 32], ['kill']]);
  assert.deepEqual(second.calls, [['write', 'echo test\r']]);
  assert.deepEqual(events, [
    ['terminal:output', firstID, 'initial prompt'], ['terminal:output', secondID, 'another prompt'],
    ['terminal:exit', secondID, 7]
  ]);
  assert.equal(session.hasLive(), false);
});

test('workspace shutdown waits for all exits, including panes already closing', async t => {
  const ptys = [];
  const workspace = terminalSessions({
    isDestroyed: () => true,
    send: () => assert.fail('Shutdown must not send terminal events to a destroyed window.')
  }, {
    spawn() {
      const pty = { kills: 0, kill() { this.kills++; }, onExit(fn) { this.exit = fn; }, onData() {} };
      ptys.push(pty);
      return pty;
    }
  });
  const folder = temporary(t);
  const firstID = randomUUID();
  workspace.start({ id: firstID, profile: 'powershell', cols: 80, rows: 24 }, folder);
  workspace.start({ id: randomUUID(), profile: 'cmd', cols: 80, rows: 24 }, folder);
  workspace.close(firstID);
  let finished = false;
  const shutdown = workspace.closeAll().then(() => { finished = true; });
  const repeated = workspace.closeAll();

  assert.deepEqual(ptys.map(pty => pty.kills), [1, 1]);
  await nextTurn();
  assert.equal(finished, false);
  ptys[1].exit({ exitCode: 1 });
  await nextTurn();
  assert.equal(finished, false);
  ptys[0].exit({ exitCode: 1 });
  await Promise.all([shutdown, repeated]);
  assert.equal(finished, true);
});

test('rejects a missing project and an unknown terminal profile before spawning', t => {
  const root = temporary(t);
  const session = terminalSessions({}, { spawn: () => assert.fail('Unexpected shell launch') });
  const request = { id: randomUUID(), profile: 'powershell', cols: 80, rows: 24 };
  assert.throws(() => session.start(request, path.join(root, 'missing')), /project folder is unavailable/);
  assert.throws(() => session.start({ ...request, profile: 'foreign.exe' }, root), /Invalid terminal session/);
});

test('restores layout after saving and drops runtime metadata and malformed files', t => {
  const dir = temporary(t);
  const file = path.join(dir, 'workspace.json');
  const workspace = freshWorkspace(dir);
  const tab = workspace.tabs[0];
  const first = { ...tab.tree, output: 'private terminal output', pid: 123 };
  const second = { id: randomUUID(), profile: 'cmd' };
  tab.tree = { axis: 'rows', ratio: 0.6, first, second };
  tab.active = second.id;
  const clean = validateWorkspace(workspace, dir);
  saveWorkspace(file, clean);
  assert.deepEqual(loadWorkspace(file), clean);
  assert.doesNotMatch(fs.readFileSync(file, 'utf8'), /private terminal output|pid/);
  clean.tabs[0].tree.ratio = 0.55;
  saveWorkspace(file, clean);
  assert.equal(loadWorkspace(file).tabs[0].tree.ratio, 0.55);
  assert.deepEqual(fs.readdirSync(dir), ['workspace.json']);
  fs.writeFileSync(file, '{ malformed');
  const recovered = loadWorkspace(file);
  assert.equal(recovered.folder, null);
  assert.equal(recovered.tabs[0].tree.profile, 'powershell');
});

test('workspace IPC rejects other windows and frames and preserves state when the picker is cancelled', async t => {
  const dir = temporary(t);
  const handlers = new Map();
  const window = new EventEmitter();
  const frame = { url: APP_URL };
  const owner = Object.assign(new EventEmitter(), { mainFrame: frame, isDestroyed: () => false });
  window.webContents = owner;
  let previewAddress;
  let pickerResult = { canceled: true, filePaths: [] };
  const stop = attachWorkspace({
    ipcMain: { handle: (name, handler) => handlers.set(name, handler), removeHandler: name => handlers.delete(name) },
    dialog: { showOpenDialog: async () => pickerResult },
    preview: { open: address => { previewAddress = address; } },
    window, userData: dir
  });
  const event = { sender: owner, senderFrame: frame };
  const read = handlers.get('workspace:read');
  assert.throws(() => read({ sender: {}, senderFrame: frame }), /cannot access/);
  assert.throws(() => read({ sender: owner, senderFrame: { url: APP_URL } }), /cannot access/);
  const openPreview = handlers.get('preview:open');
  assert.throws(() => openPreview({ sender: {}, senderFrame: frame }, 'http://localhost:3000'), /cannot access/);
  assert.equal(previewAddress, undefined);
  openPreview(event, 'http://localhost:3000');
  assert.equal(previewAddress, 'http://localhost:3000');
  const original = read(event);
  assert.equal(await handlers.get('workspace:open')(event), null);
  assert.deepEqual(read(event), original);
  pickerResult = { canceled: false, filePaths: [dir] };
  assert.equal((await handlers.get('workspace:open')(event)).folder, dir);
  assert.equal(loadWorkspace(path.join(dir, 'workspace-v1.json')).folder, dir);
  await stop();
  assert.throws(() => handlers.get('terminal:start')(event, {}), /workspace is closing/);
  assert.equal(await handlers.get('workspace:open')(event), null);
  window.emit('closed');
  assert.equal(handlers.size, 0);
});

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
const { createWSLProfiles } = require('../src/wsl.cjs');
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
  await session.start({ id: firstID, profile: 'powershell', cols: 80, rows: 24 }, folder);
  await session.start({ id: secondID, profile: 'cmd', cols: 80, rows: 24 }, folder);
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
  await workspace.start({ id: firstID, profile: 'powershell', cols: 80, rows: 24 }, folder);
  await workspace.start({ id: randomUUID(), profile: 'cmd', cols: 80, rows: 24 }, folder);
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

test('rejects a missing project and an unknown terminal profile before spawning', async t => {
  const root = temporary(t);
  const session = terminalSessions({}, { spawn: () => assert.fail('Unexpected shell launch') });
  const request = { id: randomUUID(), profile: 'powershell', cols: 80, rows: 24 };
  await assert.rejects(session.start(request, path.join(root, 'missing')), /project folder is unavailable/);
  await assert.rejects(session.start({ ...request, profile: 'foreign.exe' }, root), /Invalid terminal session/);
});

test('WSL discovers Unicode distribution names and passes the distro and project as separate arguments', async () => {
  const calls = [];
  const folder = 'D:\\Project files\\préview';
  const distro = 'Custom Linux é';
  const wsl = createWSLProfiles({
    env: { SystemRoot: 'D:\\Windows' },
    async run(file, args, options) {
      calls.push({ file, args, options });
      return { stdout: args[0] === '--list'
        ? Buffer.from(`\uFEFFUbuntu\r\n${distro}\r\nUbuntu\r\n`, 'utf16le')
        : Buffer.from('/mnt/d/Project files/préview\n') };
    }
  });
  const profiles = wsl.profiles();
  assert.equal(wsl.profiles(), profiles);
  assert.deepEqual(await profiles, ['Ubuntu', distro]);
  const shell = await wsl.shell(distro, folder, new AbortController().signal);
  assert.equal(calls[0].file, 'D:\\Windows\\System32\\wsl.exe');
  assert.deepEqual(calls[0].args, ['--list', '--quiet']);
  assert.equal(calls[0].options.timeout, 5_000);
  assert.deepEqual(calls[2].args.slice(0, 7), ['--distribution', distro, '--cd', '~', '--exec', '/bin/sh', '-c']);
  assert.equal(calls[2].args.at(-1), folder);
  assert.deepEqual(shell.args, ['--distribution', distro, '--cd', '/mnt/d/Project files/préview']);
  assert.equal(shell.notice, '');
});

test('WSL handles missing installations and falls back to Linux home if the project cannot be opened', async () => {
  const signal = new AbortController().signal;
  const missing = createWSLProfiles({ async run() { throw new Error('ENOENT'); } });
  assert.deepEqual(await missing.profiles(), []);
  await assert.rejects(missing.shell('Ubuntu', null, signal), /distribution is unavailable/);
  const empty = createWSLProfiles({ async run() { return { stdout: Buffer.alloc(0) }; } });
  assert.deepEqual(await empty.profiles(), []);

  const wsl = createWSLProfiles({ async run(_file, args) {
    if (args[0] === '--list') return { stdout: Buffer.from('Ubuntu\n') };
    throw new Error('wslpath failed');
  } });
  const home = await wsl.shell('Ubuntu', null, signal);
  assert.deepEqual(home.args, ['--distribution', 'Ubuntu', '--cd', '~']);
  assert.equal(home.notice, '');
  const fallback = await wsl.shell('Ubuntu', 'C:\\unavailable', signal);
  assert.deepEqual(fallback.args, home.args);
  assert.match(fallback.notice, /Linux home folder/);
});

test('a pending WSL launch leaves local shells available and cannot spawn after closing its pane', async t => {
  const { promise, resolve } = Promise.withResolvers();
  const spawned = [];
  let signal;
  let onExit;
  const folder = temporary(t);
  const terminal = terminalSessions({}, {
    wsl: { shell(_name, _folder, value) { signal = value; return promise; } },
    spawn(file, args, options) {
      spawned.push({ file, args, options });
      return { onExit(callback) { onExit = callback; }, onData() {}, kill() {} };
    }
  });
  const id = randomUUID();
  const launch = terminal.start({ id, profile: 'wsl:Ubuntu', cols: 80, rows: 24 }, folder);
  await terminal.start({ id: randomUUID(), profile: 'cmd', cols: 80, rows: 24 }, folder);
  assert.match(spawned[0].file, /cmd\.exe$/i);
  terminal.close(id);
  assert.equal(signal.aborted, true);
  resolve({ file: 'wsl.exe', args: [] });
  assert.equal(await launch, null);
  assert.equal(spawned.length, 1);
  const shutdown = terminal.closeAll();
  onExit({ exitCode: 1 });
  await shutdown;
});

test('a WSL terminal starts ConPTY at the latest pane size and keeps the fallback notice', async () => {
  const { promise, resolve } = Promise.withResolvers();
  const calls = [];
  let onExit;
  const session = terminalSessions({}, {
    wsl: { shell: () => promise },
    spawn(file, args, options) {
      calls.push({ file, args, options });
      return { onExit(callback) { onExit = callback; }, onData() {}, kill() {} };
    }
  });
  const id = randomUUID();
  const start = session.start({ id, profile: 'wsl:Ubuntu', cols: 80, rows: 24 }, 'C:\\Project');
  session.resize(id, 100, 30);
  const args = ['--distribution', 'Ubuntu', '--cd', '~'];
  resolve({ name: 'WSL — Ubuntu', file: 'wsl.exe', args, notice: 'Started in the Linux home folder.' });
  assert.deepEqual(await start, { name: 'WSL — Ubuntu', notice: 'Started in the Linux home folder.' });
  const { file, args: passed, options } = calls[0];
  assert.equal(file, 'wsl.exe');
  assert.deepEqual(passed, args);
  assert.equal(options.cwd, os.homedir());
  assert.equal(options.useConpty, true);
  assert.deepEqual([options.cols, options.rows], [100, 30]);
  const shutdown = session.closeAll();
  onExit({ exitCode: 1 });
  await shutdown;
});

test('restores layout after saving and drops runtime metadata and malformed files', t => {
  const dir = temporary(t);
  const file = path.join(dir, 'workspace.json');
  const workspace = freshWorkspace(dir);
  const tab = workspace.tabs[0];
  const first = { ...tab.tree, output: 'private terminal output', pid: 123 };
  const second = { id: randomUUID(), profile: 'wsl:Custom Linux é' };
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

test('terminal close confirmation counts live sessions once and leaves cancelled or unrelated shells running', async t => {
  const dir = temporary(t);
  const handlers = new Map();
  const window = new EventEmitter();
  const frame = { url: APP_URL };
  const owner = Object.assign(new EventEmitter(), { mainFrame: frame, isDestroyed: () => false, send() {} });
  window.webContents = owner;
  const processes = [];
  const terminals = terminalSessions(owner, {
    spawn() {
      const process = {
        kills: 0,
        onData() {},
        onExit(callback) { this.exit = callback; },
        kill() { this.kills++; this.exit({ exitCode: 0 }); }
      };
      processes.push(process);
      return process;
    }
  });
  const prompts = [];
  let answer;
  const stop = attachWorkspace({
    ipcMain: { handle: (name, handler) => handlers.set(name, handler), removeHandler: name => handlers.delete(name) },
    dialog: {
      showMessageBox(parent, options) {
        assert.equal(parent, window);
        prompts.push(options);
        return new Promise(resolve => { answer = response => resolve({ response }); });
      }
    },
    window, userData: dir, terminals
  });
  const event = { sender: owner, senderFrame: frame };
  const start = handlers.get('terminal:start');
  const confirm = handlers.get('terminal:confirm-close');
  const close = handlers.get('terminal:close');
  const ids = Array.from({ length: 4 }, () => randomUUID());
  const [first, second, other, exited] = ids;
  for (const id of ids) await start(event, { id, profile: 'cmd', cols: 80, rows: 24 });
  processes[3].exit({ exitCode: 0 });

  assert.throws(() => confirm({ sender: {}, senderFrame: frame }, [first]), /cannot access/);
  await assert.rejects(confirm(event, ['invalid']), /Invalid terminal close request/);
  assert.equal(await confirm(event, [exited]), true);
  assert.equal(prompts.length, 0);

  const cancel = confirm(event, [first]);
  assert.equal(await confirm(event, [first]), false);
  assert.equal(prompts.length, 1);
  assert.deepEqual(prompts[0].buttons, ['Cancel', 'Close']);
  assert.equal(prompts[0].defaultId, 0);
  assert.equal(prompts[0].cancelId, 0);
  answer(0);
  assert.equal(await cancel, false);
  assert.ok(terminals.isLive(first));
  assert.ok(terminals.isLive(second));
  assert.deepEqual(processes.map(process => process.kills), [0, 0, 0, 0]);

  const approve = confirm(event, [first, second, first, exited]);
  assert.equal(prompts.length, 2);
  assert.equal(prompts[1].message, 'Close 2 running terminals?');
  processes[1].exit({ exitCode: 0 });
  answer(1);
  assert.equal(await approve, true);
  close(event, first);
  close(event, second);
  close(event, first);
  assert.deepEqual(processes.map(process => process.kills), [1, 0, 0, 0]);
  assert.ok(terminals.isLive(other));

  const pending = confirm(event, [other]);
  await stop();
  answer(1);
  assert.equal(await pending, false);
  assert.equal(processes[2].kills, 1);
});

const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');

function start() {
  if (process.platform !== 'win32' || process.arch !== 'x64') {
    throw new Error('This preview targets Windows 11 x64. Build checks can run on other platforms.');
  }
  const root = path.resolve(__dirname, '..');
  for (const name of ['main.cjs', 'assets.cjs', 'readiness.cjs', 'preload.cjs', 'index.html', 'renderer.js', 'styles.css', 'omux-icon.png']) {
    if (!fs.existsSync(path.join(root, 'dist', name))) throw new Error(`Missing dist/${name}. Run npm run build first.`);
  }
  let executable;
  try { executable = require('electron'); } catch {
    throw new Error('Electron is unavailable. Run npm ci with access to npm and GitHub release downloads.');
  }
  // An inherited Node-mode flag would run Electron as Node instead of opening a window.
  const env = { ...process.env };
  delete env.ELECTRON_RUN_AS_NODE;
  console.log(`[Omux launch] Starting Electron from ${executable}`);
  // This is the user-facing desktop app, so do not request a hidden Windows launch.
  const child = spawn(executable, [root], { cwd: root, env, stdio: 'inherit', windowsHide: false });
  child.once('spawn', () => console.log(`[Omux launch] Electron process ${child.pid} started; waiting for the desktop window.`));
  child.once('error', error => {
    console.error(`[Omux launch] Could not start Electron: ${error.message}`);
    process.exitCode = 1;
  });
  child.once('exit', (code, signal) => {
    if (signal || code !== 0) console.error(`[Omux launch] Electron stopped (${signal || code}). Check the startup error above.`);
    process.exitCode = code === 0 ? 0 : (code || 1);
  });
}

try { start(); } catch (error) {
  console.error(`[Omux launch] Failed: ${error.message}`);
  process.exitCode = 1;
}

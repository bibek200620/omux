const { app, BrowserWindow, WebContentsView, dialog, ipcMain, protocol, session } = require('electron');
const { readFile } = require('node:fs/promises');
const { setImmediate: nextTurn } = require('node:timers/promises');
const path = require('node:path');
const { APP_URL, CSP, assetForURL } = require('./assets.cjs');
const { READINESS_SCRIPT, READY_MARKER, assertDesktopReady } = require('./readiness.cjs');
const { attachWorkspace } = require('./desktop-workspace.cjs');
const { createLocalPreview } = require('./local-preview.cjs');

protocol.registerSchemesAsPrivileged([
  { scheme: 'omux', privileges: { standard: true, secure: true, supportFetchAPI: true } }
]);

app.setName('Omux');
app.setAppUserModelId('in.co.omni-x.omux');
app.setPath('userData', process.env.OMUX_USER_DATA_DIR || path.join(app.getPath('appData'), 'Omux'));
let window;
let stopWorkspace;
let quitting = false;
let failing = false;
let startupTimer;

console.log('[Omux startup] Main process loaded. Waiting for Electron readiness.');
startupTimer = setTimeout(() => failStartup('Wait for desktop startup', new Error('No ready window after 20 seconds. Include the startup output in your bug report.')), 20_000);
startupTimer.unref();

function failStartup(step, error) {
  if (failing) return;
  failing = true;
  clearTimeout(startupTimer);
  const recovery = app.isPackaged ? 'Reinstall the Windows preview and try again.' : 'Run npm run build and npm start again.';
  const message = `${step}: ${error.message || String(error)}\n\n${recovery}`;
  console.error(`[Omux startup] ${message}`);
  dialog.showErrorBox('Omux could not start', message);
  void quit(1);
}

async function quit(exitCode = 0) {
  if (quitting) return;
  quitting = true;
  if (stopWorkspace) {
    let timer;
    try {
      await Promise.race([
        stopWorkspace(),
        new Promise((_, reject) => {
          timer = setTimeout(() => reject(new Error('Terminals did not exit within 10 seconds.')), 10_000);
        })
      ]);
      // Let pending native exit callbacks run before Electron tears down Node.
      await nextTurn();
      console.log('[Omux shutdown] All terminals closed.');
    } catch (error) {
      console.error('[Omux shutdown]', error);
      exitCode = 1;
    } finally {
      clearTimeout(timer);
      stopWorkspace = undefined;
    }
  }
  if (exitCode) app.exit(exitCode);
  else app.quit();
}

async function openWindow() {
  console.log('[Omux startup] Electron ready. Configuring local assets.');
  session.defaultSession.setPermissionRequestHandler((_contents, _permission, callback) => callback(false));
  session.defaultSession.setPermissionCheckHandler(() => false);
  protocol.handle('omux', async request => {
    if (request.method !== 'GET') return new Response('Method not allowed', { status: 405 });
    const asset = assetForURL(request.url, __dirname);
    if (!asset) return new Response('Not found', { status: 404 });
    try {
      return new Response(await readFile(asset.file), {
        headers: { 'Content-Type': asset.type, 'Content-Security-Policy': CSP, 'X-Content-Type-Options': 'nosniff' }
      });
    } catch (error) {
      failStartup('Load bundled asset', error);
      return new Response('Bundled asset unavailable. Run npm run build.', { status: 500 });
    }
  });

  window = new BrowserWindow({
    title: 'Omux', width: 1120, height: 760, minWidth: 700, minHeight: 480,
    backgroundColor: '#111318', show: false, autoHideMenuBar: true,
    icon: path.join(__dirname, 'omux-icon.png'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'),
      sandbox: true, contextIsolation: true, nodeIntegration: false,
      webSecurity: true, webviewTag: false
    }
  });
  console.log('[Omux startup] Desktop window created. Loading bundled page.');
  window.setMenu(null);
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  window.webContents.on('will-navigate', event => event.preventDefault());
  window.webContents.on('will-redirect', event => event.preventDefault());
  const preview = createLocalPreview({ window, session, WebContentsView });
  stopWorkspace = attachWorkspace({ ipcMain, dialog, window, userData: app.getPath('userData'), preview });
  window.webContents.on('preload-error', (_event, _file, error) => failStartup('Load preload', error));
  window.webContents.on('render-process-gone', (_event, details) => failStartup('Run renderer', new Error(details.reason)));
  window.on('closed', () => { window = null; });
  await window.loadURL(APP_URL);
  if (!failing && window && !window.isDestroyed()) {
    try {
      assertDesktopReady(await window.webContents.executeJavaScript(READINESS_SCRIPT), process.versions.electron);
    } catch (error) {
      failStartup('Verify desktop contents', error);
      return;
    }
    if (failing || !window || window.isDestroyed()) return;
    window.show();
    window.focus();
    if (!window.isVisible()) {
      failStartup('Show desktop window', new Error('The native window is not visible.'));
      return;
    }
    clearTimeout(startupTimer);
    console.log('[Omux startup] Desktop page loaded; window shown.');
    console.log(READY_MARKER);
    if (process.env.OMUX_USER_DATA_DIR && process.argv.includes('--verify-preview')) {
      try {
        const localPreview = process.env.OMUX_VERIFY_RESTORE !== '1' &&
          await require('./local-preview-smoke.cjs').verifyLocalPreview(window);
        await require('./preview-smoke.cjs').verifyPreview(window, localPreview);
        window.close();
      } catch (error) {
        console.error('[Omux preview test]', error);
        await quit(1);
      }
    }
  }
}

app.whenReady().then(openWindow).catch(error => failStartup('Create desktop window', error));
app.on('window-all-closed', () => app.quit());
app.on('before-quit', event => {
  if (!stopWorkspace) return;
  event.preventDefault();
  void quit();
});

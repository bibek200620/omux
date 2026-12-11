'use strict';

const status = document.getElementById('status');
if (window.omux?.platform === 'win32' && window.omux.electronVersion) {
  status.textContent = 'Desktop preview ready.';
  document.getElementById('runtime').textContent = `Electron ${window.omux.electronVersion}`;
} else {
  status.textContent = 'Desktop initialization failed. Rebuild the app and check the launch output.';
}

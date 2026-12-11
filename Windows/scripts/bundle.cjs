const path = require('node:path');

function bundleFiles(root) {
  const app = [
    'local-preview.cjs', 'local-preview.js', 'local-preview-smoke.cjs',
    'main.cjs', 'assets.cjs', 'readiness.cjs', 'desktop-workspace.cjs', 'workspace.cjs', 'terminal.cjs',
    'wsl.cjs', 'preview-smoke.cjs', 'preload.cjs', 'index.html', 'renderer.js', 'styles.css'
  ];
  return {
    ...Object.fromEntries(app.map(name => [name, path.join(root, 'src', name)])),
    'omux-icon.png': path.resolve(root, '../docs/branding/omux-icon.png'),
    'xterm.js': path.join(root, 'node_modules/@xterm/xterm/lib/xterm.js'),
    'xterm.css': path.join(root, 'node_modules/@xterm/xterm/css/xterm.css'),
    'fit.js': path.join(root, 'node_modules/@xterm/addon-fit/lib/addon-fit.js'),
    'xterm-LICENSE': path.join(root, 'node_modules/@xterm/xterm/LICENSE'),
    'xterm-fit-LICENSE': path.join(root, 'node_modules/@xterm/addon-fit/LICENSE')
  };
}

module.exports = { bundleFiles };

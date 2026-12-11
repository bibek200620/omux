const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const files = ['main.cjs', 'assets.cjs', 'readiness.cjs', 'preload.cjs', 'index.html', 'renderer.js', 'styles.css'];
const artwork = path.resolve(root, '../docs/branding/omux-icon.png');

function build() {
  // Check all inputs before touching the previous build.
  for (const file of [...files.map(name => path.join(root, 'src', name)), artwork]) {
    if (!fs.statSync(file).isFile()) throw new Error(`Expected a file: ${file}`);
    if (/\.(cjs|js)$/.test(file)) {
      const result = spawnSync(process.execPath, ['--check', file], { encoding: 'utf8', windowsHide: true });
      if (result.status !== 0) throw new Error(`Check ${file}: ${result.stderr || result.error?.message}`);
    }
  }
  fs.mkdirSync(path.join(root, 'dist'), { recursive: true });
  for (const name of files) fs.copyFileSync(path.join(root, 'src', name), path.join(root, 'dist', name));
  fs.copyFileSync(artwork, path.join(root, 'dist', 'omux-icon.png'));
  console.log('[Omux build] Created Windows/dist with the local renderer and repository artwork.');
}

try { build(); } catch (error) {
  console.error(`[Omux build] Failed: ${error.message}`);
  process.exitCode = 1;
}

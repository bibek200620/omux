const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const root = path.resolve(__dirname, '..');

try {
  for (const folder of ['src', 'scripts', 'test']) {
    for (const file of fs.readdirSync(path.join(root, folder)).filter(name => /\.(cjs|js)$/.test(name))) {
      const result = spawnSync(process.execPath, ['--check', path.join(root, folder, file)], { encoding: 'utf8', windowsHide: true });
      if (result.status !== 0) throw new Error(result.stderr || result.error?.message);
    }
  }
  const pkg = require('../package.json');
  const lock = require('../package-lock.json');
  if (lock.name !== pkg.name || lock.version !== pkg.version || lock.packages[''].devDependencies.electron !== pkg.devDependencies.electron || lock.packages['node_modules/electron'].version !== pkg.devDependencies.electron) {
    throw new Error('package.json and package-lock.json disagree. Regenerate the lockfile with npm install.');
  }
  console.log('[Omux check] JavaScript syntax and Electron lockfile configuration passed.');
} catch (error) {
  console.error(`[Omux check] Failed: ${error.message}`);
  process.exitCode = 1;
}

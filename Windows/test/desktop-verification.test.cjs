const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { verifyResult, prepareCheckout } = require('../scripts/verify-desktop.cjs');
const { READY_MARKER: shown } = require('../src/readiness.cjs');

test('desktop verification requires a shown window, clean exit, and zero remaining processes', () => {
  assert.doesNotThrow(() => verifyResult(0, shown, []));
  assert.throws(() => verifyResult(1, shown, []), /exited with code/);
  assert.throws(() => verifyResult(0, '', []), /verified desktop/);
  assert.throws(() => verifyResult(0, 'Desktop page loaded; window shown.', []), /verified desktop/);
  assert.throws(() => verifyResult(0, shown, [123]), /processes remain/);
  assert.throws(() => verifyResult(0, shown, null), /invalid result/);
});

function checkoutFixture(t, populated = true) {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'omux clean verification '));
  t.after(() => fs.rmSync(temporary, { recursive: true, force: true }));
  const source = path.join(temporary, 'source');
  const destination = path.join(temporary, 'copy with spaces é');
  const files = {
    'Windows/package.json': '{"name":"fixture"}',
    'Windows/package-lock.json': '{"lockfileVersion":3}',
    'Windows/src/renderer.js': '// source fixture',
    'docs/dist-guide.md': 'keep similarly named files'
  };
  if (populated) Object.assign(files, {
    'Windows/node_modules/stale.txt': 'must not copy dependencies',
    'Windows/dist/stale.txt': 'must not copy old build',
    'nested/node_modules/stale.txt': 'nested dependency',
    'nested/dist/stale.txt': 'nested build'
  });
  for (const [name, content] of Object.entries(files)) {
    const target = path.join(source, name);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, content);
  }
  return { source, destination, files };
}

for (const populated of [true, false]) {
  test(`verification installs in the copy before building (${populated ? 'populated source' : 'fresh source'})`, t => {
    const { source, destination, files } = checkoutFixture(t, populated);
    const cwd = path.join(destination, 'Windows');
    const calls = [];
    const run = (command, args, options) => {
      assert.equal(options.cwd, cwd);
      calls.push({ command, args });
      if (calls.length === 1) {
        assert.deepEqual(args, process.platform === 'win32' ? ['/d', '/s', '/c', 'npm.cmd ci'] : ['ci']);
        for (const folder of ['Windows/node_modules', 'Windows/dist', 'nested/node_modules', 'nested/dist']) {
          assert.equal(fs.existsSync(path.join(destination, folder)), false, folder);
        }
        for (const name of ['Windows/package.json', 'Windows/package-lock.json', 'Windows/src/renderer.js', 'docs/dist-guide.md']) {
          assert.equal(fs.readFileSync(path.join(destination, name), 'utf8'), files[name]);
        }
        fs.mkdirSync(path.join(cwd, 'node_modules'));
        fs.writeFileSync(path.join(cwd, 'node_modules/fresh.txt'), 'new install');
      } else {
        assert.equal(command, process.execPath);
        assert.equal(args[0], path.join(cwd, 'scripts', calls.length === 2 ? 'check.cjs' : 'build.cjs'));
        assert.equal(fs.readFileSync(path.join(cwd, 'node_modules/fresh.txt'), 'utf8'), 'new install');
      }
      return { status: 0 };
    };
    assert.equal(prepareCheckout(source, destination, run), cwd);
    assert.equal(calls.length, 3);
    for (const [name, content] of Object.entries(files)) assert.equal(fs.readFileSync(path.join(source, name), 'utf8'), content);
  });
}

test('failed dependency installation prevents checks/build and cannot reuse stale output', t => {
  const { source, destination } = checkoutFixture(t);
  let calls = 0;
  assert.throws(() => prepareCheckout(source, destination, () => { calls++; return { status: 1 }; }), /npm ci failed: 1/);
  assert.equal(calls, 1);
  assert.equal(fs.existsSync(path.join(destination, 'Windows/dist')), false);
  assert.equal(fs.existsSync(path.join(destination, 'Windows/node_modules')), false);
});

test('an unavailable npm executable stops preparation', t => {
  const { source, destination } = checkoutFixture(t, false);
  assert.throws(() => prepareCheckout(source, destination, () => ({ status: null, error: new Error('ENOENT') })), /npm ci failed: ENOENT/);
  assert.equal(fs.existsSync(path.join(destination, 'Windows/dist')), false);
});

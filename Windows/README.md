# Omux for Windows

This is the first Windows desktop scaffold, tracked in [#42](https://github.com/bibek200620/omux/issues/42).
It opens one Omux-branded window with bundled local assets. Interactive shells arrive in #43 and #44;
this milestone does not run commands, open projects, or install a system-wide application.

## Requirements

- Windows 11 x64 and a standard user account. Administrator rights are not needed to build or launch.
- Node.js 22.12.0 or newer with npm (Node.js 24 LTS is recommended).
- A checkout of the complete repository, including `docs/branding/omux-icon.png`.
- Network access to the npm registry and Electron's GitHub release downloads during `npm ci`.

No WSL, Visual Studio, Python, Swift, or global Electron installation is needed for this milestone.
Electron is pinned in `package.json` and the npm v3 lockfile. Use `npm ci` to reproduce it.

## Install dependencies, build, and launch

From PowerShell at the repository root:

```powershell
Set-Location Windows
npm ci
npm run check
npm test
npm run build
npm start
```

If PowerShell's execution policy blocks `npm.ps1`, use `npm.cmd` in the commands above.
There is no need to change the machine's execution policy.

The build checks JavaScript syntax and copies the main process, preload, renderer,
and repository artwork into `Windows/dist`. No development server or remote assets are used.
Launch the app with `npm start`; the build must exist first. The window should say
**Desktop preview ready.** Close it using the standard window close button; the app exits.

The scaffold has no installer yet. Close Omux and delete the checkout to remove the source build.
The per-user application cache is in `%APPDATA%\Omux`; removing the checkout does not remove that cache.

## Verify on Windows 11 x64

For a guided check from a normal PowerShell window in `Windows`, run:

```powershell
node .\scripts\verify-desktop.cjs
```

It copies the checkout to a unique sibling path containing spaces and Unicode,
excluding `node_modules` and `dist` directories at every level. It runs `npm ci`
inside the copied `Windows` directory before checking, building, and launching.
You can start this helper directly from a fresh checkout without first installing
dependencies in the original. npm must be on PATH, and the copy needs access to
the npm registry and Electron downloads. Installation failure stops verification
before the build or launch. When the window is ready, close it with **X**.
It then checks the renderer readiness result, exit code, and remaining Electron processes for
that exact copy and saves `desktop-verification.json` beside it. The app verifies
the actual page URL, heading, ready text, decoded logo, stylesheet, preload metadata,
absence of exposed Node globals, and native window visibility before emitting the
readiness marker. A loaded page alone is insufficient. The report records source
SHA-256 hashes and compares built files and artwork to those sources. Each run uses
isolated app data under its copied checkout. A failed check
stops without recording a pass. The copied checkout is retained for inspection.

1. Use a fresh checkout with no `Windows/node_modules` or `Windows/dist`.
2. Record `winver`, `node --version`, `npm --version`, and `git rev-parse HEAD`.
3. Run the commands above as a standard user. Confirm one branded window opens, the logo loads,
   and **Desktop preview ready.** appears. Capture a screenshot without private information.
4. Close and relaunch the app twice. Confirm the processes started by the launch exit when the window closes.
5. Repeat from a checkout such as `C:\Users\you\Projects\Omux Windows é\omux`.
6. Record the exact commands, Windows version, expected and actual results, and screenshot in the PR.

`npm test` verifies build artifacts from an isolated path containing spaces and Unicode,
missing inputs, invalid JavaScript, asset restrictions, and main/preload behavior with test doubles.
These checks do not replace the actual Windows/Electron launch and close verification above.
The macOS build and Swift tests still require the macOS setup in [CONTRIBUTING.md](../CONTRIBUTING.md).

## Troubleshooting

| Failure | Next step |
| --- | --- |
| `npm` is not recognized | Install Node.js with npm, reopen PowerShell, and check the versions. |
| `npm ci` cannot download a package or Electron | Check registry/GitHub access and the npm log. Retry `npm ci`; do not disable TLS verification. |
| `[Omux check]` or `[Omux build] Failed` | Read the failing file or step. Restore missing repository files or fix the reported JavaScript, then rebuild. |
| `[Omux launch] Missing dist/...` | Run `npm run build` in `Windows`. |
| Electron is unavailable | Run `npm ci` successfully, including Electron's install step. |
| `Omux could not start` dialog | Record its named step and error; rebuild, retry, and include the details in a bug report if it persists. |

## Process boundaries

- `src/main.cjs` owns the desktop window and serves a fixed allowlist of bundled assets over `omux://app`.
- `src/preload.cjs` exposes static runtime metadata through `contextBridge`. It exposes no filesystem,
  command execution, or generic IPC API.
- `src/renderer.js`, HTML, and CSS run with sandboxing and context isolation enabled,
  Node integration disabled, a restrictive content security policy, and no network connections.
- Navigation, new windows, and permission requests are denied in this scaffold.

The ConPTY adapter belongs in the privileged main process in #43. Its future preload bridge must
validate the requesting window and session and expose only the specific terminal operations.

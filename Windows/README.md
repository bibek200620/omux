# Omux for Windows

Omux for Windows is a preview for Windows 11 x64. Open a local project folder,
then use PowerShell and Command Prompt in tabs or resizable panes. Omux restores
the project and layout with fresh shells the next time it opens.

## Download and install

1. Sign in to GitHub and open a passing [Build and test run](https://github.com/bibek200620/omux/actions/workflows/build.yml?query=branch%3Amain) with a **Windows x64 installer and terminal tests** job.
2. In **Artifacts**, download **omux-windows-x64-preview-…** and extract the ZIP.
3. Verify the installer with `Get-FileHash .\omux-windows-x64-*-setup.exe -Algorithm SHA256` and compare the result with `SHA256SUMS.txt`.
4. Run the versioned setup executable and open **Omux** from the Start menu.

The preview installer is unsigned. It installs for the current user and includes
Electron and the Windows terminal runtime. Node.js and administrator access are
only relevant to development tooling and are unnecessary for the installed app.
Use **Settings → Apps → Installed apps → Omux Windows Preview → Uninstall** to
remove it. Workspace metadata stays under `%APPDATA%\Omux`.

[Get the Android app on GitHub](https://github.com/bibek200620/Omnix-App/releases/latest)

## Start a workspace

- Use **Open Folder…** to select the starting directory. Opening a different
  folder closes the existing shells after confirmation.
- Choose **PowerShell** or **Command Prompt**, then use **New Tab**, **Split
  Right**, or **Split Down**. PowerShell uses the standard PowerShell 7
  installation when present and falls back to Windows PowerShell.
- Click a pane to focus it. Drag the divider or focus it and use the arrow keys
  to resize. Use `Ctrl+C` to interrupt the active command and `Ctrl+V` to paste.
- An exited pane keeps its output visible. Use **Restart Shell** to open a fresh
  shell. If a saved project folder is missing, use **Open Folder…** to recover.

## Build from source

Use Windows 11 x64, Node.js 22.12 or newer, and npm. From the repository root:

```powershell
Set-Location Windows
npm.cmd ci
npm.cmd run check
npm.cmd test
npm.cmd run build
npm.cmd start
```

The build bundles the renderer and artwork locally. To build an installer,
install NSIS 3.11 or newer and put `makensis` on PATH or set `MAKENSIS` to its
full path. Run `npm.cmd run package:windows` to create the setup executable
and checksum in `Windows/preview/`. This command can also build the Windows
installer from macOS with NSIS installed.

## Verify the preview

The Windows CI job installs the packaged app, exercises PowerShell input,
multiline paste, Command Prompt in a second pane, Ctrl+C, resizing, reopening
the saved layout, and uninstall. It uploads the download after those checks
pass. The artifact includes the checksum and a verification record with the
runner OS and commit. Run the same installer test from a disposable Windows
account with `pwsh -File ./scripts/test-installer.ps1` after packaging.

For the [clean Windows 11 check](https://github.com/bibek200620/omux/issues/56),
use a fresh x64 VM and a standard user. Install the artifact, launch from
Start, open a folder containing spaces and Unicode, and run independent
commands in a PowerShell and a Command Prompt pane. Reopen the app to verify
the layout and then uninstall from Windows Settings. Record the Windows
build and the workflow run.

`node .\scripts\verify-desktop.cjs` also checks a fresh source copy from a path
with spaces and Unicode. The desktop renderer runs sandboxed, and only the
privileged Electron process starts and owns the ConPTY sessions.

## Preview a local web app

Run your development server in a terminal, click **Web Preview**, enter its
HTTP or HTTPS URL, and click **Open**. The page opens beside the terminal.
Supported addresses use `localhost`, `127.0.0.1`, or `[::1]`. If the
server stops, restart it and click **Reload**. Click **Close** to give the
terminal the full workspace again.

The preview uses a separate browser session. It blocks off-loopback redirects,
new windows, and downloads. Assets served by the local development server can
use HTTP, HTTPS, or local WebSockets, and HTTPS uses standard certificate
validation.

The installer smoke test starts a local server, loads the preview from localhost
and a loopback IP, tests recovery after a restart, and verifies that a redirect
off the local machine is blocked. It also checks that the preview can close and
that its page has no terminal bridge.

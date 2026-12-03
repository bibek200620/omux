# omux

omux is a native macOS terminal workspace. The Windows sidebar lists open workspaces. Each workspace has its own folder and can contain independent shell, browser, and text-editor tabs.

## Build and run

Use macOS 14 or later with Swift 6.2 or later installed. Run these commands from the project directory.

```sh
./scripts/build-app.sh
open dist/omux.app
```

The first build fetches SwiftTerm through Swift Package Manager. Pass `release` to create an optimized local build. With Xcode selected, run `swift test --build-system native` for the desktop and session tests.

Set `OMUX_BUILD_OUTPUT` to stage a build alongside a running copy. For builds distributed outside the Mac App Store, set `OMUX_CODESIGN_IDENTITY` to your Developer ID Application identity and use the same signing team across releases so macOS can recognize the app across updates.

## Desktop controls

| Action | Shortcut |
| --- | --- |
| New macOS window | ⇧⌘N |
| New workspace in the current folder | ⌘N |
| Open a folder in a new workspace | ⌘O |
| Focus back | ⌘[ |
| Focus forward | ⌘] |
| Switch to workspace 1–9 | ⌘1–⌘9 |
| Toggle the Windows sidebar | ⌘B |
| Show terminal alerts | ⌘I |
| Open a terminal tab | ⌘T |
| Open a browser tab | ⇧⌘B |
| Command palette | ⇧⌘P |
| Search open terminals | ⌥⌘F |
| Edit workspace details | ⇧⌘R |
| Previous / next tab in the active pane | ⇧⌘[ / ⇧⌘] |
| Open browser in a right split | ⇧⌘L |
| Focus the browser address bar | ⌘L |
| Reload the browser page | ⌘R |
| Split to the right | ⌘D |
| Split down | ⇧⌘D |
| Resize focused pane | ⌃⇧H/J/K/L |
| Zoom focused pane | ⌥⌘Return |
| Close the active tab | ⇧⌘W |
| Reopen the most recently closed terminal | ⇧⌘T |
| Toggle the Files panel | ⇧⌘E |
| Save the active file | ⌘S |

Select a workspace in the Windows sidebar to switch to it. The active row is blue. Click **+** to open a new workspace and shell in the current folder, or use the adjacent menu to open a different folder. The arrows navigate your workspace history, and the bell shows terminal alerts.

The macOS menu bar includes terminal alerts under **Notifications**, workspace navigation under **History**, and a keyboard shortcut reference under **Help**.
Hold **⌘** on its own to reveal shortcut hints on the title bar and Windows sidebar. Release it to hide them.

The command palette searches app actions and open workspaces by name, description, or path. Use the arrow keys to select a result and Return to open it. The Windows sidebar menu offers search and compact rows alongside the grouped and attention views.

On quit, omux saves the workspace layout and detaches from running shells. Reopen omux to reattach to those shells and see their recent output. Closing a terminal tab keeps it available through **File → Reopen Closed Terminal**. Use **File → End Terminal Session** to stop the active shell. Live sessions last until the shell exits or the Mac restarts. To start in a specific directory, launch with `open dist/omux.app --args --workspace "$PWD"`.

Open the Files panel on the right to browse the active workspace folder. Its menu creates files or folders, toggles hidden items, and reveals the workspace in Finder. Right-click a directory to create items inside it. Click a UTF-8 text file to edit it in omux. Other files can open in their macOS default apps. Use **Refresh Files** to pick up changes made in a shell or another app. In **Git Changes**, right-click a diff line to add a comment and use **Review History** to see saved notes from previous revisions. **GitHub Review** lets you edit those notes and publish them as a review-level comment through your signed-in GitHub CLI.

Drag an image from Finder onto a local terminal running Codex, or paste a copied screenshot with **⌘V**. Omux sends the image as a terminal paste so the composer can attach it to the draft.

Drag across terminal text to select it, then press **⌘C** to copy. Hold **Option** while dragging to send the drag to a terminal program that uses mouse input.

The in-app browser uses WebKit, searches Google, and accepts local URLs such as `localhost:3000`. Use **Open in Google Chrome** to test the page in installed Chrome. The browser menu also offers **Inspect Page** and importing Netscape-format cookies for the current site into the active profile.

### Native windows and remote workspaces

Use **File → New Window** for a separate macOS window. Right-click a workspace and use **Move to Window** to transfer its panes and running shells. **History → Recently Closed** lists closed windows, workspaces and tabs. **Window → Task Manager** lists the shells in open windows and jumps to a selected terminal.

Use **File → Connect a Workspace** to open SSH, local tmux, or tmux over SSH. SSH uses the Mac’s OpenSSH configuration and host verification. After connecting, open **Files** to browse and edit remote UTF-8 text files or use **SSH Ports** to forward a remote loopback service to the Mac. tmux must be installed on the machine running the session. Choose **View → Mirror tmux Panes** after connecting to see the session’s windows and panes in the main area. The mirror supports splitting, focus, zoom, and live terminal input. **Show Standard Terminal** returns to the original tmux client. Remote mirrors use the SSH connection you already authenticated. [tmux control mode](https://github.com/tmux/tmux/wiki/Control-Mode)

### Local command line

With the updated Omux app open, run the bundled helper from the project directory.

~~~sh
./dist/omux.app/Contents/Helpers/omuxctl workspaces
./dist/omux.app/Contents/Helpers/omuxctl terminals
./dist/omux.app/Contents/Helpers/omuxctl open "$PWD"
./dist/omux.app/Contents/Helpers/omuxctl events
~~~

In new Omux shells, the app sets `OMUX_CTL` to the helper path and `OMUX_TERMINAL_ID` to the terminal ID. For example, run `"$OMUX_CTL" notify "$OMUX_TERMINAL_ID" "Build finished"` to add an alert. Use the helper’s `--help` output for screen, input, split, and status commands. The socket lives in the macOS user's private temporary directory.

Use `omuxctl browser list` to find tab IDs. Local web apps can be tested with the browser helper’s `inspect`, `click`, and `fill` commands. For build scripts, `omuxctl sidebar status build Compiling`, `omuxctl sidebar progress 0.5 Tests`, and `omuxctl sidebar log success "Build finished"` update the current workspace. Right-click its sidebar row to see **Build Status and Log**. Outside Omux, pass `--workspace <id>` to target a specific workspace.

`omuxctl hook-config <codex|claude>` prints lifecycle hook settings. `omuxctl hook-install <codex|claude> <settings.json>` merges the hooks into the JSON file you choose. **Notifications → Agent Inbox** supports resuming Codex, Claude Code, OpenCode, Pi, and Amp sessions by ID.

**Settings → Terminal → Import Profile** accepts Apple Terminal profiles, Ghostty configuration, and iTerm2 color presets. Omux imports supported ANSI colors, terminal text, background, cursor and selection colors, and available fixed-width fonts. **Settings → Shortcuts** supports remapping and two-step chords such as `ctrl+b, d` for the listed actions. [Ghostty configuration](https://ghostty.org/docs/config/reference/)

## Browser sign-in

For a local session, open **Account** and select **Sign In Locally with Chrome**. Approve the request on the local page. The session ends when you sign out or quit omux.

Open **Account** in the omux toolbar and select **Sign In with Omnix**. Finish with Google in Chrome and allow Chrome to reopen omux. omux exchanges the authorization code with Supabase and stores the account session in macOS Keychain.

The Omnix project is included in the app. If you use a custom Supabase project on the Mac, enable Google sign-in and register the redirect under **Supabase Project Settings**. [Google sign-in setup](https://supabase.com/docs/guides/auth/social-sign-in/auth-google) · [Redirect URLs](https://supabase.com/docs/guides/auth/redirect-urls)

## Connect using your Omnix account

1. On the Mac, open **Account** in omux and select **Sign In with Omnix**.
2. On the phone, select **Sign In with Omnix** and choose the same account. If one Mac is online, the phone connects automatically. If several Macs are online, choose one.
3. Select a terminal to view it, send a command, or reply to a prompt.

Both apps save the account session in their platform’s secure credential store. Quitting the app or temporarily losing the network preserves the saved sign-in. Choose **Sign Out** to remove it from that device. If the provider revokes a session, verify the account again to restore access.

### Access away from home

Set up and authorize Tailscale once on both devices. omux detects the Mac’s Tailscale address and publishes it to your account automatically, with local network addresses as fallback. Keep Tailscale active and the Mac awake with omux running and **Mobile Access** enabled. [Connect to devices with Tailscale](https://tailscale.com/docs/how-to/connect-to-devices)

### Add a device on another account

Open **Mobile Access** on the Mac and scan the QR code under **Add Another Device**, or paste its pairing link in the phone app. Choose **Local network** or **Tailscale** under **Networks** based on how the guest phone can reach this Mac. Keep the QR code private. Turning off Mobile Access or quitting omux revokes the sharing session.

### Phone previews

With Mobile Access on, start an HTTP dev server on your Mac. In the workspace’s listening ports menu, choose **Share port with paired phones**. On Android, open **Omnix Control → Phone previews** and choose the port to open it in your phone’s browser. The server can bind to Mac loopback. The connection uses your existing Omux pairing and works wherever that pairing is reachable.

Shared ports expire after 30 minutes. You can also stop sharing a port from the Mac’s ports menu. In Omnix Control, use **Phone previews → Stop preview** to close the phone’s local connection. Sites that use absolute URLs should use relative URLs for resources that need to stay in the preview.

### Mobile builds

- **Android**. Install `dist/omux-android.apk` on Android 8.0 or later. Build from source with `cd Android && ./gradlew :app:assembleDebug` using JDK 17 or later and Android SDK 36.
- **iPhone**. Open [OmuxMobile.xcodeproj](Mobile/OmuxMobile.xcodeproj) in Xcode 26 or later. Select your signing team and run the app on an iPhone with iOS 17 or later.

The Omnix Supabase project hosts the sign-in and private [device directory](supabase/migrations/20261203000000_omux_account_devices.sql). The Mac and phone exchange terminal traffic directly over the encrypted connection.

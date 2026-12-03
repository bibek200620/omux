# Omux

Omux is a native macOS terminal workspace. Keep a shell, a local web preview, and project files in one window. Pair an Android phone or iPhone to check a running terminal and answer prompts away from your Mac.

[Build for macOS](#build-for-macos) · [Connect a phone](#connect-a-phone) · [User guide](docs/user-guide.md) · [Contributing](CONTRIBUTING.md)

## See Omux in use

![Omux on macOS showing an Acme API terminal on the left and the local API response in a browser pane on the right](docs/screenshots/macos-workspace.jpg)

*An API running in a terminal beside its response in the built-in browser.*

<p>
  <img src="docs/screenshots/android-terminals.png" width="260" alt="Omux for Android showing terminals available on the paired Mac">
  <img src="docs/screenshots/android-terminal.png" width="260" alt="Omux for Android showing terminal output and the command input">
</p>

*The Android companion connected to the same demo workspace. Captured from the running macOS and Android apps using a local example project.*

## Build for macOS

Use macOS 14 or later and the Swift 6.2 toolchain or newer. Clone the repository and build the app.

```sh
git clone https://github.com/bibek200620/omux.git
cd omux
./scripts/build-app.sh
open dist/omux.app
```

Press **⌘T** for a new terminal, **⌘D** to split right, or **⇧⌘P** to find an action. The build fetches SwiftTerm through Swift Package Manager. See the [user guide](docs/user-guide.md#desktop-controls) for the full shortcut list, custom key bindings, and signed builds.

## What you can do

- Group projects into workspaces with terminal, browser, and editor tabs. Quit and reopen Omux to reattach to live shells and see recent output.
- Open local previews in WebKit or Chrome, edit files, and use SSH and tmux from the workspace.
- Review Git changes, see pull request status, and attach images to a local Codex session.
- Share selected development ports with paired phones and use the bundled `omuxctl` for workspace actions and notifications.

## Connect a phone

1. Build the [Android companion](Android/README.md) or the [iPhone companion](Mobile/README.md).
2. In Omux on the Mac, open **Mobile Access** and enable sharing.
3. Scan the pairing QR code or paste its link on the phone. You can also sign in to the same Omnix account on both devices for discovery.
4. Choose a running terminal. You can view its output and send input from the phone.

Use the same network for local pairing. For access away from home, connect both devices through a reachable private network such as Tailscale and keep the Mac awake with Omux running. Treat pairing links like passwords because they grant access to your terminals. See the [mobile access guide](docs/user-guide.md#connect-using-your-omnix-account).

## Project resources

- [User guide](docs/user-guide.md) for desktop controls, terminal restoration, mobile access, and CLI usage
- [Contributing](CONTRIBUTING.md) for the repository layout, builds, tests, and pull requests
- [Code of conduct](CODE_OF_CONDUCT.md) for community expectations and reporting
- [Security policy](SECURITY.md) for private vulnerability disclosure

Omux is available under the [MIT License](LICENSE). The desktop terminal uses [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).

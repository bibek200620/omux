<p align="center">
  <img src="docs/branding/omux-icon.png" width="108" height="108" alt="Omux app icon">
</p>

<h1 align="center">Omux</h1>

<p align="center">A native macOS terminal workspace with split panes, local web previews, and paired mobile access.</p>

<p align="center">
  <a href="https://github.com/bibek200620/omux/actions/workflows/build.yml"><img alt="Build and test workflow" src="https://github.com/bibek200620/omux/actions/workflows/build.yml/badge.svg?branch=main"></a>
  <a href="https://github.com/bibek200620/omux/releases"><img alt="Omux release version" src="https://img.shields.io/github/v/release/bibek200620/omux?include_prereleases"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

<p align="center">
  <a href="#get-started">Get started</a> ·
  <a href="#workflows">Workflows</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#build-and-release-automation">Build and release</a> ·
  <a href="#community">Community</a>
</p>

## Explore Omux

Keep a shell, the browser preview it serves, and the files you’re editing in one workspace. When you step away, open a paired Android phone or iPhone to see what’s running and respond to terminal prompts.

![Omux on macOS with the Acme API running in a terminal beside its response in the built-in browser](docs/screenshots/macos-workspace.jpg)

See the [macOS editor and Files panel](docs/user-guide.md#desktop-controls) in the user guide.

## Get started

| Platform | Download or build | Requirements |
| --- | --- | --- |
| macOS | [Download the preview ZIP](https://github.com/bibek200620/omux/releases/tag/v0.1.0) or build below | macOS 14+. The preview ZIP is Apple Silicon. |
| Android | [Download the debug APK](https://github.com/bibek200620/omux/releases/tag/v0.1.0) or [build from source](Android/README.md) | Android 8.0+ |
| iPhone | [Build and run the Xcode project](Mobile/README.md) | iOS 17+, compatible Xcode, and device signing |

The Mac preview uses ad-hoc signing and is not notarized. The APK uses a debug signature. [Release notes and checksums](https://github.com/bibek200620/omux/releases/tag/v0.1.0)

<details>
<summary>Build the Mac app from source</summary>

Install Swift 6.2 or later.

```sh
git clone https://github.com/bibek200620/omux.git
cd omux
./scripts/build-app.sh
open dist/omux.app
```

The build fetches SwiftTerm through Swift Package Manager. Use `./scripts/build-app.sh release` for an optimized build. See the [build and signing guide](docs/user-guide.md#build-and-run).

</details>

## Workflows

| What you want to do | How it works |
| --- | --- |
| Keep related work together | Open a workspace for a project, split the terminal with **⌘D**, and add browser or editor tabs. |
| Review a local web app | Run the server in a terminal, then open its localhost URL in the workspace browser. |
| Return to a running session | Quit and reopen Omux to reattach to a live shell and recover recent output. Sessions last until the shell exits or the Mac restarts. |
| Work on a remote project | Use **File → Connect a Workspace** for SSH, local tmux, or tmux over SSH. |
| Work with Git or Codex | Inspect changes and pull request status, or drop an image into a local Codex session. |
| Connect your own tools | Use `omuxctl` to list workspaces, control panes, or send a notification. |

[Desktop controls](docs/user-guide.md#desktop-controls) · [Native windows and remote workspaces](docs/user-guide.md#native-windows-and-remote-workspaces) · [Local command line](docs/user-guide.md#local-command-line)

### Connect a phone

1. On the Mac, open **Mobile Access** and enable sharing.
2. On the phone, scan the pairing QR code or paste its link. To discover your Mac through your account, sign in to the same Omnix account on both devices.
3. Select a terminal to read its output and send input.

<p align="center">
  <img src="docs/screenshots/android-terminals.png" width="240" alt="Android app listing the terminal on the paired Mac">
  <img src="docs/screenshots/android-terminal.png" width="240" alt="Android companion showing live terminal output and command input">
</p>

These screenshots show the Android app paired to the Mac workspace above. For access away from home, keep Omux running on an awake Mac and connect both devices through a reachable private network such as Tailscale. [Mobile access guide](docs/user-guide.md#connect-using-your-omnix-account)

## Architecture

```mermaid
flowchart LR
    Shell["Shell or CLI program"] <-->|"PTY input and output"| Host["Omux PTY helper"]
    Host <-->|"Live stream and replay"| Desktop["Omux on macOS"]
    Desktop <-->|"Local control socket"| CLI["omuxctl"]
    Desktop <-->|"Paired TLS · terminal input and output"| Phone["Android or iPhone"]
    Desktop -->|"Optional sign-in and device registration"| Directory["Omnix / Supabase"]
    Phone -->|"Optional account discovery"| Directory
```

Account discovery locates the Mac. The paired connection exchanges terminal traffic directly. Keep pairing links and QR codes private because a paired device can send commands.

| Component | Source |
| --- | --- |
| macOS workspace and terminal view | [Sources/Omux](Sources/Omux) |
| Persistent terminals and local controls | [Sources/OmuxPTY](Sources/OmuxPTY), [Sources/OmuxControl](Sources/OmuxControl) |
| Session transport and account integrations | [Sources/OmuxSessions](Sources/OmuxSessions), [Supabase](supabase) |
| Mobile companions | [Android](Android), [iPhone](Mobile) |

## Build and release automation

```mermaid
flowchart LR
    PR["Pull request or main update"] --> CI["Build and test"]
    CI --> Mac["Build and test macOS app"]
    CI --> APK["Build Android APK"]
    Tag["Version tag v*"] --> Pack["Package Mac ZIP and Android APK"]
    Pack --> Verify["Verify packages and compute SHA-256"]
    Verify --> Draft["Draft GitHub prerelease"]
    Draft --> Review["Maintainer reviews and publishes"]
```

| Workflow | Trigger | Output |
| --- | --- | --- |
| [Build and test](.github/workflows/build.yml) | Pull requests, pushes to `main`, or manual run | macOS test results and Android debug build status |
| [Package preview release](.github/workflows/release.yml) | A pushed `v*` tag | Apple Silicon ZIP, Android debug APK, and checksums on a draft prerelease |

## Community

- **Ask a question** in [GitHub Discussions Q&A](https://github.com/bibek200620/omux/discussions/14).
- **Propose a decision** in the [project decision log](https://github.com/bibek200620/omux/discussions/13). Include the problem, proposed behavior, trade-offs, and verification.
- **Pick an issue** from the [contributor backlog](https://github.com/bibek200620/omux/issues), including [good first issues](https://github.com/bibek200620/omux/labels/good%20first%20issue).
- **Send a patch** using the [contributing guide](CONTRIBUTING.md) and [code of conduct](CODE_OF_CONDUCT.md).
- **Report a vulnerability privately** using the [security policy](SECURITY.md).

## License and credits

Omux is available under the [MIT License](LICENSE). The macOS terminal uses [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).

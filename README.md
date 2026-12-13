# AgentControlKit

Control local [Codex](https://github.com/openai/codex) sessions from a Mac, an iPhone on the same network, a Windows machine, or a private Telegram chat.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-orange.svg)](Package.swift)
[![Platforms](https://img.shields.io/badge/platforms-macOS%20%7C%20iOS%20%7C%20Windows-lightgrey.svg)](#quick-start)

AgentControlKit is a Swift package and a set of host apps. The Mac app and the `agentcontrol` CLI share one runtime: a Codex backend, a Bonjour LAN gateway, Telegram long-polling, Keychain-backed tokens, and conversation backups. An iOS companion pairs with that gateway. Windows has its own CLI and WinForms client that speak Codex app-server directly.

The package does not vendor another product's UI or session store. A host implements `AgentControlBackend` and can plug in Codex today. The provider enum also names Claude; that runtime is not wired up yet. See [Relationship to Ping Island](#relationship-to-ping-island).

## Features

- **Mac control app.** SwiftUI shell for sessions, workspaces, the LAN gateway, Telegram, logs, and Codex conversation backups.
- **Shared CLI.** `agentcontrol` uses the same settings, Keychain items, and Application Support directory as the Mac app.
- **LAN companion.** Bonjour service `_agentcontrol._tcp`, a short-lived pairing code, then bearer-token HTTP and WebSocket on port `41731`.
- **iOS app.** Discovers the Mac, pairs, follows sessions, continues a conversation, and confirms session-wide approval with Face ID or Touch ID.
- **Telegram bridge.** Long-polling bot, private-chat allowlist, command router, attachment download, and per-session or per-project subscriptions.
- **Windows CLI and GUI.** `agentcontrol-win` and a .NET 9 WinForms app talk to Codex app-server over WebSocket. They do not embed the Mac runtime, LAN gateway, or Telegram poller.
- **Workspace git policy.** Read-only git is available to a paired device. Push, pull, and destructive git actions are classified and blocked unless the host policy allows them, and mutations require an explicit confirm flag.
- **Codex backups.** Snapshot backups of Codex conversation JSONL, with retention and restore into the local Codex session index.

## Architecture

```mermaid
flowchart LR
  subgraph clients [Clients]
    iOS[iOS companion]
    TG[Telegram private chat]
    WinCLI[Windows CLI]
    WinGUI[Windows WinForms]
  end

  subgraph mac [Mac host]
    App[Mac app and agentcontrol CLI]
    Bonjour["Bonjour _agentcontrol._tcp"]
    Gateway[LAN gateway :41731]
    Pair[Pairing store<br/>code, then bearer hash]
    Backend[Codex AgentControlBackend]
  end

  Codex[Codex app-server<br/>ws://127.0.0.1:1455]

  iOS -->|discover| Bonjour
  Bonjour --> Gateway
  iOS -->|1. pairing code<br/>2. Authorization bearer| Gateway
  Gateway --> Pair
  Gateway --> Backend
  App --> Gateway
  App --> Backend
  TG -->|Bot API long poll<br/>allowlisted user| App
  Backend --> Codex
  WinCLI -->|WebSocket JSON-RPC| Codex
  WinGUI -->|WebSocket JSON-RPC| Codex
```

`POST /v1/pair` is the only unauthenticated route. After pairing, the gateway requires `Authorization: Bearer` for sessions, messages, approvals, answers, client logs, and workspace git. `GET /v1/events` is the WebSocket stream of `session.updated`. `POST /v1/codex/sessions` remains as a compatibility alias of `POST /v1/agent/sessions`.

Windows clients never join this gateway. They open the Codex app-server WebSocket themselves.

## Security model

AgentControlKit assumes a **trusted local network** or a private overlay you already trust, such as Tailscale. It is not an internet-facing control plane.

| Boundary | What the code does |
| --- | --- |
| Discovery | The Mac gateway advertises `_agentcontrol._tcp` and puts its base URL in the Bonjour TXT record. Discovery does not authenticate the client. |
| Pairing | `POST /v1/pair` checks a 6-digit code. The window lasts 10 minutes, then the code is cleared. The code space is one million values. |
| Bearer token | A successful pair returns a 32-byte token. The Mac stores only the SHA-256 hash in `~/Library/Application Support/AgentControlMac/paired-devices.json`. Later requests must send `Authorization: Bearer`. Revoking a device deletes that hash. |
| Transport | The shipping LAN path is **HTTP, not TLS**. Anyone who can observe the network can read the pairing exchange, the bearer token, session text, and git output. `AgentControlSecureTransport` has pairing-payload models for a later handshake. The gateway still uses bearer tokens over HTTP. |
| iOS token storage | The companion stores the paired connection, including the bearer token, in the Keychain (`com.agentcontrolkit.companion` / `mac-connection`). Session-wide approval calls LocalAuthentication. |
| Mac secrets | The Telegram bot token and the Codex app-server token go to the Keychain (`com.agentcontrolkit.mac.telegram-control`, `com.agentcontrolkit.mac.codex-app-server`). A legacy UserDefaults copy of the bot token is copied into the Keychain and then removed. |
| Telegram | The poller accepts **private chats only**, and only from numeric user IDs on the allowlist. A leaked bot token lets someone else call the Bot API as that bot. |
| Git | Paired devices can request workspace git. Remote mutation and destructive actions are blocked by default. Every non-read-only action requires `confirm`. |
| Windows | The CLI and GUI do not store the app-server token. Pass it with `--token` or `AGENTCONTROL_CODEX_APP_SERVER_TOKEN` for that process. |
| Logs | Generating a pairing code writes the code into the Mac runtime log metadata. Treat `~/Library/Application Support/AgentControlMac` logs as sensitive. |

Practical consequences:

- Do not port-forward `41731` to the internet. Use the LAN, or a VPN whose members you trust.
- Treat a paired phone and an allowlisted Telegram account as operators of the local Codex process, including a full-access sandbox when that fallback is enabled.
- `AgentControlRelay` is a model module. There is no hosted relay and no APNs path in this repo.
- Nothing in this repository is a production multi-tenant service. Tokens, pairing files, and Codex transcripts stay on the machines you run.

## Screenshots

<!-- TODO(owner): this repo has app icons only. Add real captures before relying on the README as a portfolio page. Do not commit a live pairing code, bot token, or Telegram user id.

Suggested shots:

1. Mac app, session list and LAN gateway with a pairing code (redact the code, or regenerate it after the shot).
2. iPhone companion: discovered Mac, paired session, and an approval prompt.
3. Telegram private chat showing an allowlisted command and a session update (redact the bot username and your user id).
4. Windows WinForms session list and a new-task compose.
5. Optional GIF: Bonjour discovery, pairing, then a session update on the phone.
-->

No product screenshots are checked in yet. The images under `Sources/AgentControlMac/Resources` and `Sources/AgentControlCompanion/Assets.xcassets` are app icons.

## Quick start

Requirements: Swift 5.9 or newer. The Mac app and iOS companion need macOS 13+ / iOS 16+ and Xcode. The Windows GUI needs the .NET 9 Windows desktop SDK. Codex itself is a separate install.

### macOS app

```sh
./script/build_and_run.sh
```

The script builds the SwiftPM app, stages `dist/AgentControlMac.app`, and launches it. Defaults:

- Codex executable: `/Applications/Codex.app/Contents/Resources/codex` when present, otherwise a Homebrew or `PATH` `codex`.
- Model: `gpt-5.5` (change it in Settings).
- Runtime: local Codex app-server at `ws://127.0.0.1:1455`. The Mac app starts that endpoint when it is loopback.
- CLI fallback sandbox: `-s danger-full-access` when full-auto fallback is on, otherwise `-s workspace-write`.

### macOS CLI

```sh
./script/install_cli.sh
dist/bin/agentcontrol status
dist/bin/agentcontrol run --all
```

`install_cli.sh` signs the binary as `com.agentcontrolkit.agentcontrol` when an Apple Development identity exists, so Keychain survives rebuilds. `swift run agentcontrol` still works, but ad-hoc SwiftPM signatures can prompt Keychain again.

```sh
dist/bin/agentcontrol config get
dist/bin/agentcontrol config set --model gpt-5.5 --runtime-mode app-server
dist/bin/agentcontrol token set telegram <bot-token>
dist/bin/agentcontrol bridge pairing-code
dist/bin/agentcontrol sessions list
dist/bin/agentcontrol sessions start --cwd /path/to/project --prompt "Implement the next step"
dist/bin/agentcontrol backup all
dist/bin/agentcontrol logs --limit 20
```

Shared locations:

- UserDefaults suite: `com.agentcontrolkit.mac`
- Application Support: `~/Library/Application Support/AgentControlMac`
- Backups default to `~/Downloads/AgentControlCodexBackups`

`agentcontrol backup prune` moves expired snapshots to Trash. It does not permanently delete them.

### iOS companion

Simulator bundle:

```sh
./script/build_companion_app.sh iphonesimulator
```

Device bundle, then install with your own signing identity. The installer does not pick a device for you:

```sh
./script/build_companion_app.sh iphoneos
./script/agentcontrol-install-companion.sh --list-devices
./script/agentcontrol-install-companion.sh --device "iPhone"
```

Pairing:

1. Launch Agent Control on the Mac, start the LAN gateway, and generate a pairing code.
2. Launch the companion. Accept the local-network prompt so Bonjour can see `_agentcontrol._tcp`.
3. Pick the Mac, or enter `host:41731` yourself when the network isolates Bonjour.
4. Enter the pairing code. The phone stores the bearer token in the Keychain and then uses the Mac's Codex runtime.

### Windows CLI

On Windows, with Swift installed:

```powershell
swift build --product agentcontrol-win -c release
codex app-server --listen ws://127.0.0.1:1455
.build\release\agentcontrol-win.exe status
.build\release\agentcontrol-win.exe sessions list
.build\release\agentcontrol-win.exe sessions start --cwd C:\Users\me\project --prompt "Implement the next step"
```

```powershell
$env:AGENTCONTROL_CODEX_APP_SERVER_ENDPOINT = "ws://127.0.0.1:1455"
$env:AGENTCONTROL_CODEX_APP_SERVER_TOKEN = "<token>"
$env:AGENTCONTROL_CODEX_MODEL = "gpt-5.5"
```

The full command list is in [docs/windows-control-client.zh-CN.md](docs/windows-control-client.zh-CN.md). A Linux or macOS checkout can compile the same target with `swift build --product agentcontrol-win`. On Linux, the process still needs a libcurl that exports WebSocket symbols before `status` can open a socket.

### Windows GUI

```powershell
dotnet build WindowsGui\AgentControlWinGui\AgentControlWinGui.csproj -c Release
WindowsGui\AgentControlWinGui\bin\Release\net9.0-windows\AgentControlWinGui.exe
```

The window defaults to `ws://127.0.0.1:1455` and can start a local `codex app-server` from the toolbar. This project targets `net9.0-windows` and does not build on Linux.

### Library embed

```swift
import AgentControlCore
import AgentControlLAN
import AgentControlTelegram

let backend = InMemoryAgentControlBackend(
    workspaces: [AgentWorkspace(path: "/Users/example/project")]
)

let pairingStore = AgentPairingStore()
let code = await pairingStore.startPairingWindow()

let gateway = await AgentLocalNetworkGateway(
    backend: backend,
    pairingStore: pairingStore
)
try await gateway.start()

let telegram = TelegramControlService(
    token: "<bot-token>",
    allowedUserIDs: ["123456789"],
    backend: backend
)
telegram.start()
```

`123456789` and `<bot-token>` are placeholders. A real host should persist paired devices with `FilePairedDeviceStorage` or another store that keeps token hashes, and should broadcast session changes with `gateway.broadcastSessions(_:)`.

## Tests

On a Mac with Xcode:

```sh
swift test
swift build --product AgentControlMac
swift build --product agentcontrol
swift build --product agentcontrol-win
./script/install_cli.sh
xcodebuild -scheme AgentControlCompanion -configuration Debug -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO INFOPLIST_FILE=Sources/AgentControlCompanion/Info.plist GENERATE_INFOPLIST_FILE=NO build
```

Focused suites cover pairing, LAN request parsing, Telegram allowlist and command routing, Codex app-server framing, git safety policy, backup scheduling, and the Windows CLI parser.

## Relationship to Ping Island

[Ping Island](https://github.com/erha19/ping-island) is a separate macOS menu-bar app by [erha19](https://github.com/erha19). It is Apache-2.0. AgentControlKit is **not a fork of it** and does not include its source.

Both projects sit next to local coding agents. Ping Island is a notch and menu-bar surface for many agent clients. AgentControlKit is a control API: a Mac host, a LAN companion, Telegram, and a Windows client, aimed at Codex app-server. Early notes for this repo described pulling LAN and Telegram control ideas out of that product's structure. Those notes were planning documents. The implementation in this tree is a clean-room Swift package:

- `Package.swift` has no third-party dependencies.
- The tree does not contain Ping Island source, assets, icons, bundle identifiers, or its `SessionStore` / notch UI.
- Provider-neutral types (`AgentControlBackend`, `/v1/agent/sessions`) are this project's own contracts.

MIT is the right license for that tree. Apache-2.0 code was not copied in, so there is no Apache NOTICE to preserve. If a later change copies Apache-2.0 code from Ping Island or anywhere else, that code has to keep its copyright and license header, and the repo needs a `NOTICE` file. Do not relicense copied Apache code as MIT-only.

## Roadmap

Shipped here: Codex on the Mac host, LAN pairing, the iOS companion, Telegram allowlisted control, conversation backup and restore, a Windows CLI, and a Windows WinForms session window.

Not shipped, and not claimed as done:

- TLS, or the secure-pairing handshake sketched in `AgentControlSecureTransport`, on the live LAN gateway.
- A relay, APNs, or any off-LAN wake path. `AgentControlRelay` is types only.
- A Claude (or other non-Codex) `AgentControlBackend`. The enum case exists. The Mac and Windows hosts speak Codex.
- Windows parity with the Mac host: no LAN gateway, Telegram poller, Keychain, or backup UI on Windows.
- Product screenshots and a signed, notarized release. Build scripts sign with the local Apple Development identity when one is present.

## Author

Qingyi Zhao (Daniel). Source and issues: [github.com/zqy5608/AgentControlKit](https://github.com/zqy5608/AgentControlKit).

License: [MIT](LICENSE), copyright 2026 Qingyi Zhao.

# AGENTS.md

Contributor and coding-agent notes for this repository. This file describes module boundaries. It is not a product document; the README is.

## Independence

AgentControlKit is a standalone project. It is not a fork of [Ping Island](https://github.com/erha19/ping-island). Do not vendor that project's source, assets, bundle identifiers, or UI.

## Boundaries

- `Sources/AgentControlCore` owns provider-neutral models and backend contracts.
- `Sources/AgentControlLAN` owns local-network pairing, auth, HTTP/WebSocket routing, Bonjour discovery, and client APIs.
- `Sources/AgentControlTelegram` owns Telegram Bot API access, Telegram command parsing, subscriptions, attachments, and long-polling control.
- Host applications own the concrete agent runtime and implement `AgentControlBackend`.

## Verification

- On macOS, run `swift test`.
- If LAN behavior changes, include focused tests for request parsing, pairing, auth, and route payloads.
- If Telegram behavior changes, include focused tests for command parsing, allowlist behavior, callback parsing, and attachment mapping.
- Linux can build `agentcontrol-win` and the portable test targets `AgentControlCoreTests`, `AgentControlGitSafetyTests`, `AgentControlRelayTests`, and `AgentControlWindowsSupportTests`. A full `swift test` also compiles Mac, companion, LAN, Telegram, and secure-transport code, which imports Apple frameworks (`AppKit`, `SwiftUI`, `Network`, `CryptoKit`, `Darwin`, `Security`).

---
name: companion-installer
description: Install Agent Control Companion to a paired physical iPhone from the AgentControlKit repo. Use when the user asks Codex to install, reinstall, deploy, launch, or list devices for the iOS companion app.
---

# Agent Control Companion Installer

Use this skill when the task is to install the Agent Control iOS companion app onto a physical device from the `AgentControlKit` repository.

## Workflow

1. Run from the AgentControlKit repo root.
2. If the user did not name a device, use the first `available (paired)` physical device:

```bash
./script/agentcontrol-install-companion.sh
```

3. If the user named a device, pass either its CoreDevice UUID or a visible name substring:

```bash
./script/agentcontrol-install-companion.sh --device "iPhone"
```

4. To inspect devices without installing:

```bash
./script/agentcontrol-install-companion.sh --list-devices
```

5. If the user asks not to launch the app after installation:

```bash
./script/agentcontrol-install-companion.sh --no-launch
```

## Reporting

After the command finishes, report:

- selected device identifier or name
- installed bundle id
- installed build number
- whether the app launched
- any install or signing failure from `xcrun devicectl` or `codesign`

## Safety

- Do not delete DerivedData, app bundles, or device data as part of this skill unless the user explicitly asks.
- Do not commit or push as part of installation.
- If multiple devices are available and the user specified neither name nor identifier, the CLI selects the first available paired device.

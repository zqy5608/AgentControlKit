# AgentControl Windows 控制端

English quick start for the Windows CLI and WinForms app is in the repository README. This page is the detailed command reference. Example addresses such as `192.168.1.10` and `C:\Users\me` are placeholders.

本文档记录当前仓库新增的 Windows 版本边界。Windows 端先以 Swift 命令行程序 `agentcontrol-win` 交付，复用 `AgentControlCore` 和 `AgentControlCodex`，通过 Codex app-server WebSocket JSON-RPC 控制本机或远端 Codex 会话。

## 范围

- 包含：会话状态检查、会话列表、查看会话、启动会话、发送消息、批准、拒绝、回答问题。
- 不包含：macOS 菜单栏、Keychain、UserDefaults、备份 UI、Bonjour LAN 网关、Telegram 长轮询。
- 不依赖：`AgentControlMacRuntime`、AppKit、SwiftUI、Ping Island 状态。

这个边界是有意设计的：Windows 版本可以作为轻量控制端独立发布，macOS App 继续保留本机后台服务、备份、局域网和 Telegram 编排。

## 构建

在 Windows 安装 Swift 5.9 或更新版本后，在仓库根目录运行：

```powershell
swift build --product agentcontrol-win -c release
```

构建产物位于：

```text
.build\release\agentcontrol-win.exe
```

在 macOS/Linux 开发机上也可以先验证源码 target：

```sh
swift build --product agentcontrol-win
swift test --filter AgentControlWindowsSupportTests
```

## 运行前提

`agentcontrol-win` 不负责启动 Codex app-server。使用前需要先在 Windows 或可访问的机器上启动 Codex app-server，例如：

```powershell
codex app-server --listen ws://127.0.0.1:1455
```

如果 app-server 启用了 bearer token，把 token 传给命令行或环境变量。

## 环境变量

```powershell
$env:AGENTCONTROL_CODEX_APP_SERVER_ENDPOINT = "ws://127.0.0.1:1455"
$env:AGENTCONTROL_CODEX_APP_SERVER_TOKEN = "<token>"
$env:AGENTCONTROL_CODEX_MODEL = "gpt-5.5"
$env:AGENTCONTROL_CODEX_REASONING_EFFORT = "high"
$env:AGENTCONTROL_CODEX_FULL_AUTO = "true"
```

默认 endpoint 是 `ws://127.0.0.1:1455`。`AGENTCONTROL_CODEX_FULL_AUTO=false` 时，新会话会使用 workspace-write/on-request 类配置。

## 常用命令

```powershell
agentcontrol-win status
agentcontrol-win sessions list
agentcontrol-win sessions show <session-id> --limit 20
agentcontrol-win sessions start --cwd C:\Users\me\project --prompt "Implement the next step"
agentcontrol-win sessions send <session-id> --message "Continue"
agentcontrol-win sessions approve <session-id> --scope session
agentcontrol-win sessions deny <session-id> --reason "Not safe"
agentcontrol-win sessions answer <session-id> --answer question-id=value
```

也可以直接通过参数覆盖 endpoint 和 token：

```powershell
agentcontrol-win --endpoint ws://192.168.1.10:1455 --token <token> sessions list
```

## 当前限制

- Windows 端依赖 Codex app-server WebSocket transport；如果 Swift Windows toolchain 缺少对应 FoundationNetworking WebSocket 支持，需要升级 Swift toolchain。
- 已包含一个 Windows WinForms GUI。后续如果需要系统托盘、设置页、开机自启、凭据存储和通知，应继续放在独立 Windows runtime 内，不复用 macOS runtime。
- LAN 网关当前依赖 Apple `Network`/Bonjour 实现，不能直接作为 Windows target 构建。

## Windows GUI

仓库同时提供一个 Windows WinForms 图形界面，位于：

```text
WindowsGui\AgentControlWinGui
```

构建：

```powershell
dotnet build WindowsGui\AgentControlWinGui\AgentControlWinGui.csproj -c Release
```

运行：

```powershell
WindowsGui\AgentControlWinGui\bin\Release\net9.0-windows\AgentControlWinGui.exe
```

GUI 默认连接 `ws://127.0.0.1:1455`，可以查看会话列表、打开会话详情、发送新消息和启动新任务。如果本机 `codex app-server` 没有启动，界面顶部的 `Start Server` 按钮会尝试自动启动。

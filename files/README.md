# WhatsApp ⇄ Claude — free Baileys connection

Give Claude (Desktop / Code / Cowork) the ability to **send and read WhatsApp
messages** from *your own* number — for free, with no Green API and no
per-message cost. Your phone is paired as an extra **linked device** (exactly
like WhatsApp Web), and a tiny local daemon does the talking.

> You pair **your own** number. This package contains **no one else's
> credentials** — nothing is shared except the code.

## Requirements
- macOS **or** Windows 10/11
- **Node.js 20+** — macOS: `brew install node` · Windows: https://nodejs.org
  (check with `node -v`)
- The Claude Desktop app (for the `whatsapp` tools to appear)
- Your phone, to scan a QR once

## Install (the easy way)

**macOS:**
```bash
cd whatsapp-baileys-connect/files
bash install.sh
```

**Windows** (PowerShell):
```powershell
cd whatsapp-baileys-connect\files
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Either script will: check Node → install to `~/.whatsapp-mcp/` (Windows:
`%USERPROFILE%\.whatsapp-mcp\`) → open a QR for you to scan → set up the
always-on daemon → register the tools in Claude. Then **restart Claude Desktop**.

Scan the QR from: **WhatsApp → Settings → Linked Devices → Link a device.**

> The daemon stays up via **launchd** on macOS and a **Scheduled Task**
> (`WhatsAppMcpBridge`, runs at logon with a restart loop) on Windows.

## What you get (the tools)
- `whatsapp_send_message` — send text to a number/chat
- `whatsapp_send_media` — send an image/file
- `whatsapp_get_new_messages` — read messages received while the daemon was up
- `whatsapp_get_chat_info` — look up a chat
- `whatsapp_status` — connection status

## How it works
```
Claude tab ──► MCP shim (mcp/server.js, stateless) ──HTTP──► Bridge daemon ──► WhatsApp
                                                     :3100    (Baileys, owns the session)
```
The bridge owns the single Baileys session and runs under `launchd`
(`ai.whatsapp-mcp.bridge`, RunAtLoad + KeepAlive), so it survives reboots. The
shim is stateless — every Claude tab/conversation just calls the bridge over
loopback.

The bridge **never auto-replies**. It only acts on explicit tool calls.

## Ops — macOS
```bash
# health
curl -s -H "host: 127.0.0.1" http://127.0.0.1:3100/health

# restart
launchctl unload ~/Library/LaunchAgents/ai.whatsapp-mcp.bridge.plist
launchctl load   ~/Library/LaunchAgents/ai.whatsapp-mcp.bridge.plist

# logs
tail -f ~/.whatsapp-mcp/logs/bridge.out.log

# re-pair (only if logged out) — stop the daemon FIRST, or the two sockets
# fight over the creds (causes a 440 "conflict/replaced").
launchctl unload ~/Library/LaunchAgents/ai.whatsapp-mcp.bridge.plist
node ~/.whatsapp-mcp/bridge/pair.js --session ~/.whatsapp-mcp/session
launchctl load   ~/Library/LaunchAgents/ai.whatsapp-mcp.bridge.plist
```

## Ops — Windows (PowerShell)
```powershell
# health
Invoke-WebRequest -UseBasicParsing -Headers @{host='127.0.0.1'} http://127.0.0.1:3100/health

# restart
Stop-ScheduledTask  -TaskName WhatsAppMcpBridge
Start-ScheduledTask -TaskName WhatsAppMcpBridge

# stop running node processes if a restart loop is stuck
Get-CimInstance Win32_Process -Filter "name='node.exe'" | Where-Object { $_.CommandLine -like '*\.whatsapp-mcp\*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# re-pair (only if logged out) — stop the task FIRST so creds aren't contested.
Stop-ScheduledTask -TaskName WhatsAppMcpBridge
node "$env:USERPROFILE\.whatsapp-mcp\bridge\pair.js" --session "$env:USERPROFILE\.whatsapp-mcp\session"
Start-ScheduledTask -TaskName WhatsAppMcpBridge
```

## Notes & cautions
- **Unofficial bridge.** Baileys is not an official WhatsApp API. Use a number
  you're comfortable risking, avoid unsolicited bulk messaging, and don't blast
  cold outreach — that's how numbers get banned.
- `whatsapp_get_new_messages` drains a live queue: it returns messages received
  **while the daemon was running**, not old history.
- Default port is **3100**. If something else uses it, edit the plist + the
  `WA_BRIDGE_URL` in the Claude config.
- To reach this from the **cloud** (claude.ai) instead of the local Desktop app,
  you'd expose the bridge over a public HTTPS URL (Cloudflare Tunnel / VPS).
  Not needed for local Desktop use.

## Uninstall

**macOS:**
```bash
launchctl unload ~/Library/LaunchAgents/ai.whatsapp-mcp.bridge.plist
rm ~/Library/LaunchAgents/ai.whatsapp-mcp.bridge.plist
rm -rf ~/.whatsapp-mcp
# then remove the "whatsapp" entry from Claude's claude_desktop_config.json
```

**Windows (PowerShell):**
```powershell
Stop-ScheduledTask        -TaskName WhatsAppMcpBridge
Unregister-ScheduledTask  -TaskName WhatsAppMcpBridge -Confirm:$false
Remove-Item -Recurse -Force "$env:USERPROFILE\.whatsapp-mcp"
# then remove the "whatsapp" entry from %APPDATA%\Claude\claude_desktop_config.json
```

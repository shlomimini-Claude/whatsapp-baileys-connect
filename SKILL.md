---
name: whatsapp-baileys-connect
description: Connect WhatsApp to Claude for free using a standalone Baileys bridge. Use when the user wants to give Claude the ability to send and read WhatsApp messages from their own number without Green API or a paid WhatsApp API — i.e. "connect WhatsApp to Claude", "set up the WhatsApp bridge", "install WhatsApp MCP", "pair my WhatsApp", "חבר לי וואטסאפ לקלוד", "התקן את גשר הוואטסאפ". Works on macOS and Windows. Pairs the user's OWN number as a linked device.
---

# WhatsApp ⇄ Claude (Baileys) — installer skill

This skill installs a **free, standalone WhatsApp connection** for Claude
Desktop / Code. It pairs the **user's own** WhatsApp number as an extra linked
device (like WhatsApp Web) and runs a small local daemon that exposes
send/read tools to Claude. No Green API, no per-message cost.

**Platforms: macOS and Windows 10/11.** The bundled files live in `files/` next
to this SKILL.md: `bridge/`, `mcp/`, `templates/` (macOS launchd + config),
`install.sh` (macOS), `install.ps1` (Windows), and `README.md`.

## What this skill must never do
- **Never copy or transmit a `session/` directory** from one machine to another.
  Those are WhatsApp device credentials — sharing them hands over the account.
  Each user pairs their **own** number with a fresh QR scan.
- Never send unsolicited/bulk WhatsApp messages on the user's behalf. Baileys is
  unofficial; bulk cold outreach gets numbers banned. Only send when asked.

## How to run the install

Prefer the automated path. Walk the user through it; do not silently background
the QR step — they must scan it.

1. **Detect the OS** and pick the matching installer (`install.sh` for macOS,
   `install.ps1` for Windows).
2. **Locate the files.** They are in the `files/` folder beside this SKILL.md.
3. **Check prerequisites.** Run `node -v`. If missing or < 20, tell the user to
   install Node 20+ (macOS `brew install node`; Windows https://nodejs.org) and
   stop until that's fixed — Baileys needs Node 20+.
4. **Run the installer:**
   - macOS:
     ```bash
     bash <skill-dir>/files/install.sh
     ```
   - Windows (PowerShell):
     ```powershell
     powershell -ExecutionPolicy Bypass -File <skill-dir>\files\install.ps1
     ```
   It copies the bridge + MCP shim to `~/.whatsapp-mcp/` (Windows
   `%USERPROFILE%\.whatsapp-mcp\`), runs `npm install`, opens a QR image,
   installs the always-on daemon (launchd on macOS, a `WhatsAppMcpBridge`
   Scheduled Task on Windows), and registers the `whatsapp` MCP server in the
   Claude Desktop config (`~/Library/Application Support/Claude/…` on macOS,
   `%APPDATA%\Claude\…` on Windows).
5. **Pairing.** When the QR opens, tell the user to scan it on their phone:
   **WhatsApp → Settings → Linked Devices → Link a device.** Wait for the
   script to print `PAIRED`.
6. **Restart Claude Desktop** so it picks up the new MCP server.
7. **Verify:**
   - macOS: `curl -s -H "host: 127.0.0.1" http://127.0.0.1:3100/health`
   - Windows: `Invoke-WebRequest -UseBasicParsing -Headers @{host='127.0.0.1'} http://127.0.0.1:3100/health`

   Then confirm the tools exist: `whatsapp_send_message`, `whatsapp_send_media`,
   `whatsapp_get_new_messages`, `whatsapp_get_chat_info`, `whatsapp_status`.

## If the user prefers to do it by hand
Point them to `files/README.md` — it documents the same steps, ops commands
(restart, logs, re-pair), notes, and uninstall.

## Troubleshooting
- **Bridge won't respond / health is empty:** macOS — check
  `~/.whatsapp-mcp/logs/bridge.err.log`; usually a wrong Node path or busy port
  3100. Windows — run `run-bridge.cmd` directly in a terminal to see the error,
  or check that the `WhatsAppMcpBridge` Scheduled Task is running.
- **`440 conflict/replaced` or constant reconnects:** two processes share the
  same creds. Stop the daemon first (macOS `launchctl unload …`; Windows
  `Stop-ScheduledTask -TaskName WhatsAppMcpBridge`) before running `pair.js`,
  then start it again.
- **Tools don't appear in Claude:** the `whatsapp` entry didn't merge, or Claude
  wasn't restarted. Inspect `claude_desktop_config.json` → `mcpServers.whatsapp`
  (macOS `~/Library/Application Support/Claude/`, Windows `%APPDATA%\Claude\`).
- **Logged out:** re-pair — stop the daemon, run
  `node <base>/bridge/pair.js --session <base>/session`, start the daemon. Full
  per-OS commands are in `files/README.md`.
- **Windows: "running scripts is disabled":** launch with
  `powershell -ExecutionPolicy Bypass -File install.ps1`.

## Sharing this skill with someone else
Zip the whole `whatsapp-baileys-connect/` folder (it already excludes any
`session/` and `node_modules/`) and send it. The recipient drops it into their
skills folder (e.g. `~/.claude/skills/`) or just runs `files/install.sh`
directly. They pair their **own** number — nothing of yours travels with it.

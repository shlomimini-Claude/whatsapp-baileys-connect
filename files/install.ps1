# ─────────────────────────────────────────────────────────────────────────────
# WhatsApp <-> Claude (Baileys) — one-shot installer for Windows.
# Sets up a free, standalone WhatsApp connection for Claude Desktop by pairing
# YOUR phone as a linked device. No Green API, no per-message cost.
#
# What it does:
#   1. Verifies Node 20+ is installed.
#   2. Copies the bridge + MCP shim to %USERPROFILE%\.whatsapp-mcp\ and npm installs.
#   3. Pairs YOUR WhatsApp number via QR (one time).
#   4. Registers a Scheduled Task (at logon) that keeps the bridge running 24/7.
#   5. Registers the `whatsapp` MCP server in Claude Desktop's config.
#
# Run it from PowerShell:
#   powershell -ExecutionPolicy Bypass -File .\install.ps1
#
# Safe to re-run: it skips pairing if a session already exists.
# ─────────────────────────────────────────────────────────────────────────────
$ErrorActionPreference = 'Stop'

function Say($m)  { Write-Host "> $m"  -ForegroundColor Cyan }
function Ok($m)   { Write-Host "OK $m" -ForegroundColor Green }
function Warn($m) { Write-Host "!! $m" -ForegroundColor Yellow }
function Die($m)  { Write-Host "XX $m" -ForegroundColor Red; exit 1 }

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Base      = Join-Path $env:USERPROFILE '.whatsapp-mcp'
$TaskName  = 'WhatsAppMcpBridge'

# -- 1. Node ------------------------------------------------------------------
Say 'Checking for Node.js...'
$node = Get-Command node -ErrorAction SilentlyContinue
if (-not $node) { Die 'Node.js not found. Install Node 20+ from https://nodejs.org then re-run.' }
$NodePath  = $node.Source
$nodeMajor = [int]((& node -p 'process.versions.node.split(".")[0]'))
if ($nodeMajor -lt 20) { Die "Node $nodeMajor found, but Baileys needs Node 20+. Upgrade from https://nodejs.org." }
Ok "Node $(& node -v) at $NodePath"

# -- 2. Copy + install deps ---------------------------------------------------
Say "Installing bridge + MCP shim to $Base ..."
New-Item -ItemType Directory -Force -Path (Join-Path $Base 'logs') | Out-Null
Copy-Item -Recurse -Force (Join-Path $ScriptDir 'bridge') $Base
Copy-Item -Recurse -Force (Join-Path $ScriptDir 'mcp')    $Base
Push-Location (Join-Path $Base 'bridge'); & npm install --omit=dev --silent; if ($LASTEXITCODE) { Pop-Location; Die 'npm install failed in bridge\' }; Pop-Location
Push-Location (Join-Path $Base 'mcp');    & npm install --omit=dev --silent; if ($LASTEXITCODE) { Pop-Location; Die 'npm install failed in mcp\' }; Pop-Location
Ok 'Dependencies installed'

# -- 3. Pair (one time) — BEFORE starting the daemon so creds aren't contested -
$SessionDir = Join-Path $Base 'session'
if (Test-Path (Join-Path $SessionDir 'creds.json')) {
  Ok 'Existing WhatsApp session found — skipping pairing'
} else {
  Say 'Pairing WhatsApp. A QR image will open — scan it from your phone:'
  Write-Host '    WhatsApp -> Settings -> Linked Devices -> Link a device'
  Write-Host ''
  Push-Location (Join-Path $Base 'bridge')
  & node pair.js --session $SessionDir
  Pop-Location
  if (-not (Test-Path (Join-Path $SessionDir 'creds.json'))) { Die 'Pairing did not complete. Re-run this script to try again.' }
  Ok 'Paired'
}

# -- 4. Keep-alive daemon via Scheduled Task ----------------------------------
Say 'Installing the always-on daemon (Scheduled Task)...'
$CmdPath = Join-Path $Base 'run-bridge.cmd'
$VbsPath = Join-Path $Base 'run-bridge.vbs'
$BridgeJs = Join-Path $Base 'bridge\bridge.js'

# Restart loop: if the bridge ever exits, relaunch after 3s (KeepAlive equivalent).
$cmd = @"
@echo off
set WHATSAPP_MODE=bot
set WHATSAPP_ALLOWED_USERS=*
:loop
"$NodePath" "$BridgeJs" --port 3100 --session "$SessionDir"
timeout /t 3 /nobreak >nul
goto loop
"@
Set-Content -Path $CmdPath -Value $cmd -Encoding ASCII

# Hidden launcher so no console window pops up at logon.
$vbs = 'CreateObject("Wscript.Shell").Run """' + $CmdPath + '""", 0, False'
Set-Content -Path $VbsPath -Value $vbs -Encoding ASCII

$action   = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('"' + $VbsPath + '"')
$trigger  = New-ScheduledTaskTrigger -AtLogOn
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName
Ok 'Daemon registered and started'

# -- 5. Register MCP server in Claude config ----------------------------------
Say "Registering the 'whatsapp' MCP server in Claude Desktop..."
$CfgDir = Join-Path $env:APPDATA 'Claude'
$Cfg    = Join-Path $CfgDir 'claude_desktop_config.json'
New-Item -ItemType Directory -Force -Path $CfgDir | Out-Null
if (-not (Test-Path $Cfg)) { '{}' | Set-Content -Encoding utf8 $Cfg }
$env:WA_CFG    = $Cfg
$env:WA_NODE   = $NodePath
$env:WA_SERVER = Join-Path $Base 'mcp\server.js'
# Merge in JS so we don't clobber other MCP servers and quoting stays correct.
& node -e "const fs=require('fs');const p=process.env.WA_CFG;const c=JSON.parse(fs.readFileSync(p,'utf8'));c.mcpServers=c.mcpServers||{};c.mcpServers.whatsapp={command:process.env.WA_NODE,args:[process.env.WA_SERVER],env:{WA_BRIDGE_URL:'http://127.0.0.1:3100'}};fs.writeFileSync(p,JSON.stringify(c,null,2));"
if ($LASTEXITCODE) { Die 'Failed to update Claude config.' }
Ok 'Config updated'

# -- 6. Health check ----------------------------------------------------------
Start-Sleep -Seconds 3
Say 'Health check...'
try {
  $r = Invoke-WebRequest -UseBasicParsing -Headers @{ host = '127.0.0.1' } -Uri 'http://127.0.0.1:3100/health' -TimeoutSec 5
  if ($r.Content) { Ok 'Bridge is up on http://127.0.0.1:3100' } else { Warn 'Bridge responded but empty — give it ~10s and re-check.' }
} catch {
  Warn 'Bridge not responding yet — give it ~10s, then re-run the health check (see README).'
}

Write-Host ''
Ok 'Done. Restart Claude Desktop, then ask it to send a WhatsApp message.'
Write-Host '   Tools: whatsapp_send_message, whatsapp_send_media, whatsapp_get_new_messages, whatsapp_get_chat_info, whatsapp_status'

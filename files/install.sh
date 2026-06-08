#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# WhatsApp ⇄ Claude (Baileys) — one-shot installer for macOS.
# Sets up a free, standalone WhatsApp connection for Claude Desktop / Code by
# pairing YOUR phone as a linked device. No Green API, no per-message cost.
#
# What it does:
#   1. Verifies Node 20+ is installed.
#   2. Copies the bridge + MCP shim to ~/.whatsapp-mcp/ and runs `npm install`.
#   3. Pairs YOUR WhatsApp number via QR (one time).
#   4. Installs a launchd agent so the bridge stays up 24/7.
#   5. Registers the `whatsapp` MCP server in Claude Desktop's config.
#
# Safe to re-run: it skips pairing if a session already exists.
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/.whatsapp-mcp"
PLIST="$HOME/Library/LaunchAgents/ai.whatsapp-mcp.bridge.plist"
CFG="$HOME/Library/Application Support/Claude/claude_desktop_config.json"

say()  { printf "\033[1;36m▸ %s\033[0m\n" "$1"; }
ok()   { printf "\033[1;32m✓ %s\033[0m\n" "$1"; }
warn() { printf "\033[1;33m⚠ %s\033[0m\n" "$1"; }
die()  { printf "\033[1;31m✗ %s\033[0m\n" "$1" >&2; exit 1; }

# ── 1. Node ──────────────────────────────────────────────────────────────────
say "Checking for Node.js…"
NODE_BIN="$(command -v node || true)"
[ -n "$NODE_BIN" ] || die "Node.js not found. Install Node 20+ first:  brew install node"
NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]')"
[ "$NODE_MAJOR" -ge 20 ] || die "Node $NODE_MAJOR found, but Baileys needs Node 20+. Upgrade:  brew upgrade node"
NODE_DIR="$(dirname "$NODE_BIN")"
ok "Node $(node -v) at $NODE_BIN"

# ── 2. Copy + install deps ───────────────────────────────────────────────────
say "Installing bridge + MCP shim to $DEST …"
mkdir -p "$DEST/logs"
cp -R "$SCRIPT_DIR/bridge" "$DEST/"
cp -R "$SCRIPT_DIR/mcp"    "$DEST/"
( cd "$DEST/bridge" && npm install --omit=dev --silent ) || die "npm install failed in bridge/"
( cd "$DEST/mcp"    && npm install --omit=dev --silent ) || die "npm install failed in mcp/"
ok "Dependencies installed"

# ── 3. Pair (one time) ───────────────────────────────────────────────────────
if [ -f "$DEST/session/creds.json" ]; then
  ok "Existing WhatsApp session found — skipping pairing"
else
  say "Pairing WhatsApp. A QR image will open — scan it from your phone:"
  echo "    WhatsApp → Settings → Linked Devices → Link a device"
  echo ""
  # Make sure no daemon is fighting for the creds during pairing.
  launchctl unload "$PLIST" 2>/dev/null || true
  ( cd "$DEST/bridge" && node pair.js --session "$DEST/session" )
  [ -f "$DEST/session/creds.json" ] || die "Pairing did not complete. Re-run this script to try again."
  ok "Paired"
fi

# ── 4. launchd agent ─────────────────────────────────────────────────────────
say "Installing the always-on daemon (launchd)…"
mkdir -p "$HOME/Library/LaunchAgents"
sed -e "s#__HOME__#$HOME#g" \
    -e "s#__NODE__#$NODE_BIN#g" \
    -e "s#__NODE_DIR__#$NODE_DIR#g" \
    "$SCRIPT_DIR/templates/bridge.plist.template" > "$PLIST"
launchctl unload "$PLIST" 2>/dev/null || true
launchctl load   "$PLIST"
ok "Daemon loaded"

# ── 5. Register MCP server in Claude config ──────────────────────────────────
say "Registering the 'whatsapp' MCP server in Claude Desktop…"
mkdir -p "$(dirname "$CFG")"
[ -f "$CFG" ] || echo '{}' > "$CFG"
ENTRY="$(sed -e "s#__HOME__#$HOME#g" -e "s#__NODE__#$NODE_BIN#g" "$SCRIPT_DIR/templates/config-entry.json")"
# Merge with node (always present) so we don't clobber other MCP servers.
WA_ENTRY="$ENTRY" node -e '
  const fs=require("fs"), p=process.env.CFG;
  const cfg=JSON.parse(fs.readFileSync(p,"utf8"));
  const add=JSON.parse(process.env.WA_ENTRY);
  cfg.mcpServers=cfg.mcpServers||{};
  Object.assign(cfg.mcpServers, add);
  fs.writeFileSync(p, JSON.stringify(cfg,null,2));
' CFG="$CFG"
ok "Config updated"

# ── 6. Health check ──────────────────────────────────────────────────────────
sleep 2
say "Health check…"
if curl -s -H "host: 127.0.0.1" http://127.0.0.1:3100/health | grep -q .; then
  ok "Bridge is up on http://127.0.0.1:3100"
else
  warn "Bridge not responding yet — give it ~10s, then:  curl -s -H 'host: 127.0.0.1' http://127.0.0.1:3100/health"
fi

echo ""
ok "Done. Restart Claude Desktop, then ask it to send a WhatsApp message."
echo "   Tools available: whatsapp_send_message · whatsapp_send_media · whatsapp_get_new_messages · whatsapp_get_chat_info · whatsapp_status"

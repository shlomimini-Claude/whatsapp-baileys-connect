#!/usr/bin/env node
/**
 * One-time WhatsApp pairing for the standalone Baileys bridge.
 *
 * Connects to WhatsApp, renders the linking QR as a PNG (and opens it so it can
 * be scanned from screen), saves credentials to the session dir, then exits.
 * This registers a NEW, independent linked device on YOUR number — scan it from
 * the phone whose WhatsApp you want Claude to drive.
 *
 * Usage: node pair.js [--session <dir>]
 */
import { makeWASocket, useMultiFileAuthState, fetchLatestBaileysVersion, DisconnectReason } from '@whiskeysockets/baileys';
import { Boom } from '@hapi/boom';
import pino from 'pino';
import path from 'path';
import { mkdirSync } from 'fs';
import { execFile } from 'child_process';
import QRCode from 'qrcode';
import qrTerminal from 'qrcode-terminal';

const HOME_DIR = process.env.HOME || process.env.USERPROFILE || '~';
const args = process.argv.slice(2);
const sIdx = args.indexOf('--session');
const SESSION_DIR = sIdx !== -1 && args[sIdx + 1]
  ? args[sIdx + 1]
  : path.join(HOME_DIR, '.whatsapp-mcp', 'session');
const QR_PNG = path.join(HOME_DIR, '.whatsapp-mcp', 'qr.png');

// Open a file with the OS default viewer (cross-platform).
function openFile(p) {
  if (process.platform === 'darwin') execFile('open', [p], () => {});
  else if (process.platform === 'win32') execFile('cmd', ['/c', 'start', '', p], () => {});
  else execFile('xdg-open', [p], () => {});
}

mkdirSync(SESSION_DIR, { recursive: true });
const logger = pino({ level: 'silent' });
let opened = false;

async function start() {
  const { state, saveCreds } = await useMultiFileAuthState(SESSION_DIR);
  const { version } = await fetchLatestBaileysVersion();
  const sock = makeWASocket({
    version,
    auth: state,
    logger,
    printQRInTerminal: false,
    browser: ['WhatsApp MCP', 'Chrome', '120.0'],
    syncFullHistory: false,
    markOnlineOnConnect: false,
  });

  sock.ev.on('creds.update', saveCreds);

  sock.ev.on('connection.update', async (u) => {
    const { connection, lastDisconnect, qr } = u;
    if (qr) {
      // ASCII fallback (in case PNG can't be opened)
      qrTerminal.generate(qr, { small: true });
      await QRCode.toFile(QR_PNG, qr, { width: 512, margin: 2 });
      console.log(`\n🖼  QR saved to: ${QR_PNG}`);
      if (!opened) {
        opened = true;
        openFile(QR_PNG);
        console.log('📂 Opened the QR — scan it from YOUR WhatsApp phone:');
        console.log('   WhatsApp → Settings → Linked Devices → Link a device\n');
      }
    }
    if (connection === 'close') {
      const reason = new Boom(lastDisconnect?.error)?.output?.statusCode;
      if (reason === DisconnectReason.loggedOut) {
        console.log('❌ Logged out.'); process.exit(1);
      }
      if (reason === 515) { console.log('↻ restart requested, reconnecting...'); setTimeout(start, 1000); }
      else { console.log(`⚠️ closed (${reason}), retrying...`); setTimeout(start, 3000); }
    } else if (connection === 'open') {
      const me = sock.user?.id || '';
      const num = me.replace(/:.*/, '');
      console.log(`\n✅ PAIRED. Connected as: ${num} (${sock.user?.name || ''})`);
      console.log('   Credentials saved. You can close the QR image now.');
      setTimeout(() => process.exit(0), 2500);
    }
  });
}

start();

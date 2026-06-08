#!/usr/bin/env node
/**
 * WhatsApp MCP shim
 *
 * A thin, stateless MCP (stdio) server that exposes the local Baileys bridge
 * (send/read WhatsApp from the paired number) to Claude Desktop and
 * Claude Code. It owns no WhatsApp session — it only makes loopback HTTP calls
 * to the bridge daemon, so multiple instances (Code tab + Cowork tab) can run
 * at once without conflicting over the single Baileys session.
 *
 * The bridge daemon owns the session and runs under launchd.
 */
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { z } from 'zod';

const BRIDGE_URL = (process.env.WA_BRIDGE_URL || 'http://127.0.0.1:3100').replace(/\/$/, '');

// --- helpers ---------------------------------------------------------------

/**
 * Resolve a user-supplied recipient into a WhatsApp JID.
 *  - Already a JID (contains '@')      -> used as-is
 *  - Group id ending in '@g.us'        -> used as-is
 *  - Israeli local "05XXXXXXXX"        -> 972 + rest  (e.g. 0501234567 -> 972501234567@s.whatsapp.net)
 *  - International digits "9725..."     -> <digits>@s.whatsapp.net
 */
function resolveJid(to) {
  const raw = String(to || '').trim();
  if (!raw) throw new Error('recipient "to" is required');
  if (raw.includes('@')) return raw; // already a JID (DM or @g.us group)
  let digits = raw.replace(/[^\d]/g, '');
  if (digits.startsWith('00')) digits = digits.slice(2);
  if (digits.startsWith('0') && digits.length === 10) digits = '972' + digits.slice(1); // IL local -> intl
  if (!digits) throw new Error(`could not parse recipient: ${to}`);
  return `${digits}@s.whatsapp.net`;
}

async function bridge(method, route, body) {
  let resp;
  try {
    resp = await fetch(`${BRIDGE_URL}${route}`, {
      method,
      headers: { 'content-type': 'application/json', host: '127.0.0.1' },
      body: body ? JSON.stringify(body) : undefined,
    });
  } catch (e) {
    throw new Error(
      `WhatsApp bridge unreachable at ${BRIDGE_URL} (${e.message}). ` +
      `Is the bridge daemon running? Check: launchctl list | grep whatsapp-mcp`,
    );
  }
  const text = await resp.text();
  let data;
  try { data = text ? JSON.parse(text) : {}; } catch { data = { raw: text }; }
  if (!resp.ok) {
    throw new Error(data?.error || `bridge ${route} returned HTTP ${resp.status}`);
  }
  return data;
}

function ok(obj) {
  return { content: [{ type: 'text', text: JSON.stringify(obj, null, 2) }] };
}

// --- server ----------------------------------------------------------------

const server = new McpServer({ name: 'whatsapp', version: '1.0.0' });

server.tool(
  'whatsapp_send_message',
  'Send a WhatsApp text message from the paired number. ' +
  '`to` accepts an international number (e.g. 972501234567), an Israeli local number ' +
  '(0501234567 → auto-converted to 972…), or a full JID / group id ending in @g.us. ' +
  'Long messages are split automatically.',
  {
    to: z.string().describe('Recipient: phone number or WhatsApp JID / @g.us group id'),
    message: z.string().describe('Message text to send'),
    replyTo: z.string().optional().describe('Optional message id to reply to'),
  },
  async ({ to, message, replyTo }) => {
    const chatId = resolveJid(to);
    const res = await bridge('POST', '/send', { chatId, message, replyTo });
    return ok({ sent: true, to: chatId, messageId: res.messageId, messageIds: res.messageIds });
  },
);

server.tool(
  'whatsapp_send_media',
  'Send a local file (image, video, audio/voice note, or document) over WhatsApp ' +
  'from the shared number. The file must already exist on this machine.',
  {
    to: z.string().describe('Recipient: phone number or WhatsApp JID / @g.us group id'),
    filePath: z.string().describe('Absolute path to a local file to send'),
    caption: z.string().optional().describe('Optional caption (image/video/document)'),
    mediaType: z.enum(['image', 'video', 'audio', 'document']).optional()
      .describe('Optional; inferred from the file extension if omitted'),
    fileName: z.string().optional().describe('Optional display file name for documents'),
  },
  async ({ to, filePath, caption, mediaType, fileName }) => {
    const chatId = resolveJid(to);
    const res = await bridge('POST', '/send-media', { chatId, filePath, caption, mediaType, fileName });
    return ok({ sent: true, to: chatId, messageId: res.messageId });
  },
);

server.tool(
  'whatsapp_get_new_messages',
  'Drain and return WhatsApp messages received since the last call (incoming queue). ' +
  'This returns only NEW messages that arrived while the bridge was running — it does ' +
  'not fetch old chat history. Each call empties the queue.',
  {},
  async () => {
    const msgs = await bridge('GET', '/messages');
    return ok({ count: Array.isArray(msgs) ? msgs.length : 0, messages: msgs });
  },
);

server.tool(
  'whatsapp_get_chat_info',
  'Get basic info for a chat or group by its WhatsApp id (name, isGroup, participants for groups).',
  {
    chatId: z.string().describe('Full WhatsApp JID, e.g. 972501234567@s.whatsapp.net or <id>@g.us'),
  },
  async ({ chatId }) => ok(await bridge('GET', `/chat/${encodeURIComponent(chatId)}`)),
);

server.tool(
  'whatsapp_status',
  'Check the WhatsApp bridge connection status (connected/disconnected, queue length, uptime).',
  {},
  async () => ok(await bridge('GET', '/health')),
);

const transport = new StdioServerTransport();
await server.connect(transport);
console.error(`[whatsapp-mcp] shim connected, bridge=${BRIDGE_URL}`);

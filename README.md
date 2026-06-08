# WhatsApp ⇄ Claude — free Baileys connection

Give **Claude** (Desktop / Code / Cowork) the ability to **send and read WhatsApp
messages** from *your own* number — for free. Your phone is paired as an extra
**linked device** (just like WhatsApp Web), and a tiny local daemon talks to Claude.

> Standalone connection built on the open-source **Baileys** library. No paid
> service and no WhatsApp Business API. You pair **your own** number — this repo
> contains no one's credentials.

---

## עברית — מדריך מהיר

**מה זה?** חבילה שמחברת את Claude לוואטסאפ — קלוד יכול לשלוח ולקרוא הודעות וואטסאפ מהמספר שלכם. בחינם, מבוסס ספריית הקוד הפתוח **Baileys** (לא Green API, לא שירות בתשלום).

**דרישות:** macOS או Windows 10/11 · Node.js 20+ · אפליקציית Claude Desktop · הטלפון שלכם לסריקת QR פעם אחת.

**התקנה ב-3 צעדים:**

1. שכפלו או הורידו את הריפו:
   ```bash
   git clone https://github.com/shlomimini-Claude/whatsapp-baileys-connect.git
   cd whatsapp-baileys-connect
   ```
2. הריצו את המתקין מתוך `files/`:
   - **Mac:** `bash files/install.sh`
   - **Windows (PowerShell):** `powershell -ExecutionPolicy Bypass -File .\files\install.ps1`
3. ייפתח QR — סרקו אותו מהטלפון (וואטסאפ → מכשירים מקושרים → קישור מכשיר). הפעילו מחדש את Claude Desktop. זהו!

---

## What you get (Claude tools)

| Tool | Does |
|---|---|
| `whatsapp_send_message` | send a text message |
| `whatsapp_send_media` | send an image / file |
| `whatsapp_get_new_messages` | read messages received while the daemon was up |
| `whatsapp_get_chat_info` | look up a chat |
| `whatsapp_status` | connection status |

The installer does everything: installs dependencies, pairs your number, sets up
an always-on daemon (**launchd** on macOS, a `WhatsAppMcpBridge` **Scheduled
Task** on Windows), and registers the `whatsapp` MCP server in Claude Desktop.

## How it works

```
Claude tab ──► MCP shim (stateless) ──HTTP──► Bridge daemon ──► WhatsApp
                                      :3100   (Baileys, owns the session)
```

The bridge owns the single Baileys session and never auto-replies — it only acts
on explicit tool calls.

## ⚠️ Please read

- **Unofficial bridge.** Baileys is not an official WhatsApp API. Use a number
  you're comfortable risking. **Don't do bulk messaging or cold outreach** — that
  gets numbers banned. Personal / light work use is great.
- `whatsapp_get_new_messages` drains a live queue — it returns messages received
  **while the daemon was running**, not old history.

## Docs

Full setup, ops (restart / re-pair / logs), troubleshooting, and uninstall live in
[`files/README.md`](files/README.md). The Claude skill manifest is [`SKILL.md`](SKILL.md).

## License

[MIT](LICENSE). Built on [Baileys](https://github.com/WhiskeySockets/Baileys).

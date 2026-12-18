# Server API the app uses

Everything goes to your inbox's origin with the Cloudflare Access service token headers `CF-Access-Client-Id` and `CF-Access-Client-Secret`. Access answers a refused token with a redirect to its login page; the app treats that as "not allowed".

## Upstream Agentic Inbox

| Use | Request |
|---|---|
| Server and addresses | `GET /api/v1/config` |
| Mailboxes | `GET /api/v1/mailboxes` |
| Conversations of a folder | `GET /api/v1/mailboxes/:mailbox/emails?folder=inbox&threaded=true` |
| Drafts | `GET /api/v1/mailboxes/:mailbox/emails?folder=draft` |
| A conversation | `GET /api/v1/mailboxes/:mailbox/threads/:thread` |
| A message | `GET /api/v1/mailboxes/:mailbox/emails/:id` |
| Mark read | `POST …/threads/:thread/read`, `PUT …/emails/:id` `{ read }` |
| Move | `POST …/emails/:id/move` `{ folderId }` |
| Delete | `DELETE …/emails/:id` |
| Reply | `POST …/emails/:id/reply` `{ to, from, subject, html, text }` |
| New mail | `POST …/emails` `{ to, from, subject, html, text }` |
| Save a draft | `POST …/drafts` `{ to, subject, body, in_reply_to, thread_id, draft_id }` |
| Search | `GET …/search?query=` |
| Attachment | `GET …/emails/:id/attachments/:attachment` |

## Extensions

A server that offers these says so in `GET /api/v1/config`:

```json
{ "capabilities": { "draftNotes": true, "revise": true, "push": true } }
```

### Draft notes (`draftNotes`)

Drafts returned by `GET …/emails/:id` and `GET …/threads/:thread` may carry:

```json
"agent": {
  "notes": ["Prices from the 2027 rate card, unchanged"],
  "injection_scan": "passed",
  "verifier": "clean",
  "previous_text": null,
  "instruction": null,
  "revision": 1
}
```

`verifier` is `clean` when the server's draft verifier left the text as written and `cleaned` when it removed agent text. Threaded list rows may carry `from_header`, the From header as received, for the sender's name; a name outside ASCII comes RFC 2047 encoded, as in `=?UTF-8?B?…?= <a@example.com>`, and the client decodes it.

### Revise (`revise`)

`POST /api/v1/mailboxes/:mailbox/drafts/:id/revise` `{ "instruction": "shorter" }` rewrites the draft in place and answers `{ id, text, previous_text, agent }`. `409` means the thread failed the prompt injection scan.

### Push (`push`)

`POST /api/v1/mailboxes/:mailbox/push-devices` `{ "token": "<hex>", "environment": "production" | "sandbox" }` registers the device on a mailbox; `DELETE …/push-devices/:token` removes it. Alerts carry the sender as `title`, the subject as `subtitle`, a `loc-key` of `push.draft_ready` or `push.new_mail`, and `mailbox`, `thread`, `email` and, for a drafted reply, `draft` at the top level.

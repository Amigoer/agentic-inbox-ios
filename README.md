# Agentic Inbox for iOS

A native SwiftUI client for [Agentic Inbox](https://github.com/cloudflare/agentic-inbox), the email inbox that runs on your own Cloudflare account. Read your mail, review the replies the agent drafted, have it rewrite one, and send from your own domain.

The app is stateless: it talks to your Worker's REST API through Cloudflare Access with a service token, keeps the token in the Keychain, and stores no mail of its own. There is no other server.

## What it does

- **Inbox, Drafts and Sent** across all your addresses, or one at a time.
- **Replies waiting for you**: the drafts the agent wrote sit in a bar over the tab bar until you send or discard them.
- **Review a draft**: edit the text, see what the agent based it on and what the server's checks found, and ask the agent to rewrite it ("shorter", "more formal", anything).
- **Write new mail** from any of your addresses, or have the agent write it from one line.
- **Push notifications** for new mail and drafted replies.
- **Face ID** before the mail shows.

Requires iOS 26.

## Server

Works with any Agentic Inbox deployment for reading, drafts and sending. Three features need a server that offers them, and the app hides them where it does not: the agent's notes on drafts, rewriting a draft on request, and push. [docs/server-api.md](docs/server-api.md) describes what the app expects; `GET /api/v1/config` announces it in `capabilities`.

## Connecting

1. In Cloudflare Zero Trust, create a **service token**.
2. In the Access application that protects your inbox, add a policy with the **Service Auth** action that includes that token.
3. Open the app and enter your inbox's address with the token's Client ID and Client Secret.

## Building

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set your `DEVELOPMENT_TEAM`, and `APP_BUNDLE_ID` if you build your own copy. Git ignores that file.
2. Open `AgenticInbox.xcodeproj` and run the `AgenticInbox` scheme.

The simulator needs no signing. A Debug build with nothing in its Keychain connects on launch when `AGENTIC_INBOX_SERVER`, `AGENTIC_INBOX_CLIENT_ID` and `AGENTIC_INBOX_CLIENT_SECRET` are in its environment; `xcrun simctl launch` passes each one set as `SIMCTL_CHILD_AGENTIC_INBOX_…`. Push needs a device, the Push Notifications capability on your App ID, and your server set up with an APNs key for the same bundle id.

## License

MIT. See [LICENSE](LICENSE).

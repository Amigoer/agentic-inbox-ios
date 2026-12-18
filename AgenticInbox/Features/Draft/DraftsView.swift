import SwiftUI

/// Every draft in view: the replies the agent drafted first, then messages you started.
struct DraftsView: View {
  @Environment(AppModel.self) private var app

  private var drafts: [Email] {
    app.drafts.filter { app.scopedMailboxes.contains($0.mailbox) }
      .sorted { ($0.inReplyTo != nil ? 0 : 1, $1.sentAt) < ($1.inReplyTo != nil ? 0 : 1, $0.sentAt) }
  }

  private var subtitle: String {
    if !app.pendingReplies.isEmpty {
      return String(localized: "\(app.pendingReplies.count) replies drafted, waiting for you to send")
    }
    return drafts.isEmpty ? String(localized: "Nothing waits for you") : String(localized: "\(drafts.count) drafts")
  }

  var body: some View {
    List {
      VStack(alignment: .leading, spacing: 2) {
        Text("Drafts")
          .font(.system(size: 26, weight: .semibold))
          .foregroundStyle(Palette.ink)
        Text(subtitle)
          .font(.system(size: 13))
          .foregroundStyle(Palette.secondary)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 6)
      .listRowInsets(EdgeInsets())
      .listRowSeparator(.hidden)
      .listRowBackground(Palette.page)

      ForEach(drafts) { draft in
        Button {
          app.reviewing = DraftRef(mailbox: draft.mailbox, draft: draft.id)
        } label: {
          DraftRow(draft: draft, name: app.recipientName(of: draft), showMailbox: app.scope == nil && app.mailboxes.count > 1)
        }
        .buttonStyle(RowButtonStyle())
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Palette.page)
        .swipeActions {
          Button(role: .destructive) {
            Task { await app.discard(draft: draft) }
          } label: {
            Label("Discard", systemImage: "trash")
          }
        }
      }
      if drafts.isEmpty {
        ContentUnavailableView("No drafts", systemImage: "pencil.line")
          .listRowSeparator(.hidden)
          .listRowBackground(Palette.page)
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Palette.page)
    .refreshable { await app.refreshDrafts() }
    .toolbar {
      ToolbarItem(placement: .topBarLeading) { ScopeMenu() }
    }
  }
}

struct DraftRow: View {
  let draft: Email
  let name: String
  var showMailbox = false

  private var isReply: Bool { draft.inReplyTo != nil }

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Avatar(name: name, waiting: isReply).padding(.top, 2)
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 8) {
          Text(name)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
          Spacer(minLength: 4)
          Text(When.short(draft.sentAt))
            .font(.system(size: 13))
            .foregroundStyle(Palette.faint)
        }
        Text(draft.subject.isEmpty ? String(localized: "(No subject)") : draft.subject)
          .font(.system(size: 15))
          .foregroundStyle(Palette.ink)
          .lineLimit(1)
        HStack(spacing: 6) {
          if isReply {
            Label {
              Text("Waiting for you")
            } icon: {
              Image(systemName: "sparkle").foregroundStyle(Palette.orange)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Palette.orangeText)
            .fixedSize()
          }
          Text(HTMLText.plain(draft.snippet ?? draft.body ?? "", limit: 120))
            .font(.system(size: 13))
            .foregroundStyle(Palette.secondary)
            .lineLimit(1)
          Spacer(minLength: 0)
          if showMailbox { Pill(text: "\(draft.mailbox.split(separator: "@").first ?? "")@") }
        }
        .padding(.top, 1)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 9)
  }
}

import QuickLook
import SwiftUI

/// A conversation: earlier messages folded to a line, the newest open, and at the bottom the
/// reply the agent drafted, or a button to write one.
struct ThreadView: View {
  let ref: ThreadRef
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @State private var messages: [Email] = []
  @State private var expanded: Set<String> = []
  @State private var failure: String?
  @State private var preview: URL?

  private var mail: [Email] { messages.filter { !$0.isDraft } }
  private var draft: Email? { messages.last { $0.isDraft && $0.inReplyTo != nil } }
  private var subject: String { mail.first?.subject ?? ref.subject }
  /// The newest message someone else wrote: what a reply answers.
  private var lastInbound: Email? { mail.last { !$0.isSent } }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Text(subject.isEmpty ? String(localized: "(No subject)") : subject)
          .font(.system(size: 22, weight: .semibold))
          .foregroundStyle(Palette.ink)
          .padding(.horizontal, 20)
          .padding(.top, 8)
        HStack(spacing: 6) {
          Pill(text: ref.mailbox)
          if mail.count > 1 { Pill(text: String(localized: "\(mail.count) messages")) }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 8)

        if let failure { ErrorLine(message: failure).padding(20) }

        ForEach(Array(mail.enumerated()), id: \.element.id) { index, message in
          let isLast = index == mail.count - 1
          if isLast || expanded.contains(message.id) {
            if index > 0 { Divider().overlay(Palette.strongLine).padding(.horizontal, 20).padding(.vertical, 4) }
            MessageView(message: message, mailbox: ref.mailbox, preview: $preview)
              .onTapGesture { if !isLast { expanded.remove(message.id) } }
          } else {
            FoldedMessage(message: message)
              .onTapGesture { withAnimation(.snappy) { _ = expanded.insert(message.id) } }
          }
        }
        Color.clear.frame(height: 180)
      }
    }
    .background(Palette.page)
    .scrollEdgeEffectStyle(.soft, for: .top)
    .safeAreaInset(edge: .bottom) { bottom }
    .navigationTitle(senderTitle)
    .navigationSubtitle(ref.mailbox)
    .toolbarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          Task { await moveAll(to: .archive) }
        } label: {
          Image(systemName: "archivebox")
        }
        .accessibilityLabel("Archive")
      }
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Button {
            Task { await markUnread() }
          } label: {
            Label("Mark as unread", systemImage: "envelope.badge")
          }
          Button(role: .destructive) {
            Task { await moveAll(to: .trash) }
          } label: {
            Label("Move to Trash", systemImage: "trash")
          }
        } label: {
          Image(systemName: "ellipsis")
        }
      }
    }
    .task { await load() }
    .refreshable { await load() }
    .onChange(of: app.reviewing) { old, new in
      // Back from reviewing: the draft may be sent, rewritten or gone.
      if old != nil, new == nil { Task { await load() } }
    }
    .quickLookPreview($preview)
  }

  private var senderTitle: String {
    lastInbound?.senderName ?? mail.first?.senderName ?? ""
  }

  @ViewBuilder
  private var bottom: some View {
    if let draft {
      DraftDock(draft: draft) {
        app.reviewing = DraftRef(mailbox: ref.mailbox, draft: draft.id)
      } writeOwn: {
        reply(prefill: draft.replyText)
      }
      .padding(.horizontal, 12)
      .padding(.bottom, 6)
    } else if lastInbound != nil {
      HStack(spacing: 10) {
        Button {
          reply(prefill: "")
        } label: {
          Label("Reply", systemImage: "arrowshape.turn.up.left")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(TintedButtonStyle())
      }
      .padding(12)
      .glassEffect(.regular, in: Capsule())
      .padding(.horizontal, 16)
      .padding(.bottom, 6)
    }
  }

  private func reply(prefill: String) {
    guard let original = lastInbound else { return }
    let subject = original.subject.lowercased().hasPrefix("re:") ? original.subject : "Re: \(original.subject)"
    app.composing = ComposeRequest(
      mailbox: ref.mailbox, to: original.sender, subject: subject, body: prefill, inReplyTo: original.id,
      threadId: original.threadId)
  }

  private func load() async {
    guard let api = app.api else { return }
    do {
      messages = try await api.thread(ref.mailbox, id: ref.thread)
      failure = nil
      if mail.contains(where: { !$0.read }) { await app.markRead(ref) }
    } catch {
      failure = error.localizedDescription
    }
  }

  private func moveAll(to folder: Folder) async {
    guard let api = app.api else { return }
    do {
      for message in mail where message.folderId == Folder.inbox.rawValue {
        try await api.move(ref.mailbox, id: message.id, to: folder)
      }
      await app.refresh(.inbox)
      dismiss()
    } catch {
      failure = error.localizedDescription
    }
  }

  private func markUnread() async {
    guard let api = app.api, let last = lastInbound else { return }
    try? await api.setRead(ref.mailbox, id: last.id, read: false)
    await app.refresh(.inbox)
    dismiss()
  }
}

/// An earlier message as one line: who, when, how it starts.
struct FoldedMessage: View {
  let message: Email

  var body: some View {
    HStack(spacing: 12) {
      Avatar(name: message.isSent ? String(localized: "You") : message.senderName, size: 32)
      VStack(alignment: .leading, spacing: 1) {
        HStack {
          Text(message.isSent ? String(localized: "You") : message.senderName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.ink)
          Spacer()
          Text(When.short(message.sentAt))
            .font(.system(size: 13))
            .foregroundStyle(Palette.faint)
        }
        Text(HTMLText.plain(message.body ?? "", limit: 120))
          .font(.system(size: 14))
          .foregroundStyle(Palette.secondary)
          .lineLimit(1)
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 10)
    .contentShape(Rectangle())
  }
}

/// A message read in full: its header, its text, the quoted part on request, its attachments.
struct MessageView: View {
  let message: Email
  let mailbox: String
  @Binding var preview: URL?
  @Environment(AppModel.self) private var app
  @State private var showingQuote = false
  @State private var opening: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top, spacing: 12) {
        Avatar(name: message.isSent ? String(localized: "You") : message.senderName)
        VStack(alignment: .leading, spacing: 1) {
          Text(message.isSent ? String(localized: "You") : message.senderName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Palette.ink)
          Text("\(message.sender) → \(message.recipient)")
            .font(.system(size: 13))
            .foregroundStyle(Palette.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
        }
        Spacer(minLength: 4)
        Text(When.short(message.sentAt))
          .font(.system(size: 13))
          .foregroundStyle(Palette.faint)
      }
      Text(message.replyText)
        .font(.system(size: 16))
        .lineSpacing(5)
        .foregroundStyle(Palette.text)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
      let quoted = message.quotedText
      if !quoted.isEmpty {
        Button {
          withAnimation(.snappy) { showingQuote.toggle() }
        } label: {
          Text("···")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Palette.secondary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Palette.sunken, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showingQuote ? "Hide quoted text" : "Show quoted text")
        if showingQuote {
          Text(quoted)
            .font(.system(size: 14))
            .foregroundStyle(Palette.secondary)
            .padding(.leading, 12)
            .textSelection(.enabled)
        }
      }
      ForEach(message.attachments ?? []) { attachment in
        Button {
          Task { await open(attachment) }
        } label: {
          AttachmentChip(attachment: attachment, busy: opening == attachment.id)
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
  }

  private func open(_ attachment: Attachment) async {
    guard let api = app.api else { return }
    opening = attachment.id
    defer { opening = nil }
    guard let data = try? await api.attachment(mailbox, email: message.id, attachment: attachment.id) else { return }
    let folder = FileManager.default.temporaryDirectory.appending(path: attachment.id, directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: attachment.filename)
    if (try? data.write(to: file)) != nil { preview = file }
  }
}

struct AttachmentChip: View {
  let attachment: Attachment
  var busy = false

  var body: some View {
    HStack(spacing: 12) {
      ZStack {
        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.sunken)
        if busy {
          ProgressView()
        } else {
          Image(systemName: icon).foregroundStyle(Palette.secondary)
        }
      }
      .frame(width: 36, height: 36)
      VStack(alignment: .leading, spacing: 1) {
        Text(attachment.filename)
          .font(.system(size: 14, weight: .medium))
          .foregroundStyle(Palette.ink)
          .lineLimit(1)
          .truncationMode(.middle)
        Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.size), countStyle: .file))
          .font(.system(size: 12))
          .foregroundStyle(Palette.faint)
      }
      Spacer(minLength: 0)
    }
    .padding(10)
    .frame(maxWidth: 260)
    .cardBackground(radius: 14)
  }

  private var icon: String {
    if attachment.mimetype.hasPrefix("image/") { return "photo" }
    if attachment.mimetype == "application/pdf" { return "doc.richtext" }
    return "doc"
  }
}

/// The reply the agent drafted, at the bottom of its conversation.
struct DraftDock: View {
  let draft: Email
  var review: () -> Void
  var writeOwn: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: "sparkle").foregroundStyle(Palette.orange)
        Text("Agent drafted a reply")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(Palette.ink)
        Spacer()
        Text(When.short(draft.sentAt))
          .font(.system(size: 13))
          .foregroundStyle(Palette.faint)
      }
      Text(draft.replyText)
        .font(.system(size: 14))
        .foregroundStyle(Palette.secondary)
        .lineLimit(2)
        .padding(.horizontal, 2)
      HStack(spacing: 8) {
        Button(action: writeOwn) {
          Label("Write my own", systemImage: "pencil")
        }
        .buttonStyle(OutlineButtonStyle())
        Button(action: review) {
          Text("Review and send").frame(maxWidth: .infinity)
        }
        .buttonStyle(TintedButtonStyle())
      }
      .padding(.top, 4)
    }
    .padding(14)
    .waitingGlass(radius: 28)
  }
}

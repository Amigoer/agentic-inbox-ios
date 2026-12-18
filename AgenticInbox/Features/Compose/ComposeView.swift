import SwiftUI

/// A new message or your own reply. From is one of the server's addresses (fixed for a reply,
/// which goes out from the mailbox it answers); the agent can write or rewrite the text on request.
struct ComposeView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @State private var request: ComposeRequest
  @State private var instruction = ""
  @State private var working: Work?
  @State private var failure: String?
  @State private var draftId: String?
  @State private var confirmingClose = false
  @FocusState private var focus: Field?

  enum Work { case sending, writing, saving }
  enum Field { case to, subject, body, instruction }

  init(request: ComposeRequest) {
    _request = State(initialValue: request)
  }

  private var isReply: Bool { request.inReplyTo != nil }
  private var recipients: [String] { Addresses.split(request.to) }
  private var canSend: Bool {
    !recipients.isEmpty && !request.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && working == nil
  }
  private var hasContent: Bool {
    !request.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          row("To") {
            TextField("name@example.com", text: $request.to)
              .focused($focus, equals: .to)
              .keyboardType(.emailAddress)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
          }
          row("From") {
            if isReply {
              Text(request.mailbox).foregroundStyle(Palette.ink)
            } else {
              Menu {
                Picker("From", selection: $request.mailbox) {
                  ForEach(app.mailboxes) { box in
                    Text(box.address).tag(box.address)
                  }
                }
              } label: {
                HStack(spacing: 4) {
                  Text(request.mailbox).foregroundStyle(Palette.ink)
                  Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.faint)
                }
              }
            }
          }
          row("Subject") {
            TextField("Subject", text: $request.subject)
              .focused($focus, equals: .subject)
          }
          TextEditor(text: $request.body)
            .focused($focus, equals: .body)
            .font(.system(size: 16))
            .lineSpacing(5)
            .foregroundStyle(Palette.ink)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .frame(minHeight: 260)
            .padding(.horizontal, 15)
            .padding(.top, 10)
            .overlay {
              if working == .writing {
                ProgressView("Writing…")
                  .padding(16)
                  .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
              }
            }
          if let failure { ErrorLine(message: failure).padding(.horizontal, 20).padding(.top, 10) }
          Color.clear.frame(height: 120)
        }
      }
      .background(Palette.page)
      .scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom) {
        if app.config?.canRevise == true { assistBar }
      }
      .navigationTitle(isReply ? "Reply" : "New message")
      .toolbarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            if hasContent { confirmingClose = true } else { Task { await closeWithoutSaving() } }
          } label: {
            Image(systemName: "xmark")
          }
          .accessibilityLabel("Close")
          .confirmationDialog("Keep this message?", isPresented: $confirmingClose) {
            Button("Save as draft") { Task { await saveAndClose() } }
            Button("Delete", role: .destructive) { Task { await closeWithoutSaving() } }
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            Task { await send() }
          } label: {
            if working == .sending { ProgressView() } else { Image(systemName: "arrow.up") }
          }
          .buttonStyle(.glassProminent)
          .tint(Palette.blue)
          .disabled(!canSend)
          .accessibilityLabel("Send")
        }
      }
      .onAppear {
        if request.mailbox.isEmpty { request.mailbox = app.mailboxes.first?.address ?? "" }
        focus = request.to.isEmpty ? .to : .body
      }
    }
    .interactiveDismissDisabled(hasContent)
  }

  private func row<Content: View>(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
    HStack(spacing: 10) {
      Text(label)
        .foregroundStyle(Palette.faint)
        .frame(width: 60, alignment: .leading)
      content()
      Spacer(minLength: 0)
    }
    .font(.system(size: 15))
    .padding(.horizontal, 20)
    .frame(minHeight: 48)
    .overlay(alignment: .bottom) { Rectangle().fill(Palette.strongLine).frame(height: 0.5) }
  }

  private var assistBar: some View {
    HStack(spacing: 10) {
      Image(systemName: "sparkle").foregroundStyle(Palette.orange)
      TextField(
        hasContent ? "Ask the agent to change it" : "Ask the agent to write it, like “decline politely”",
        text: $instruction, axis: .vertical
      )
      .focused($focus, equals: .instruction)
      .lineLimit(1...4)
      .submitLabel(.send)
      .onSubmit { Task { await write() } }
      if !instruction.isEmpty {
        Button {
          Task { await write() }
        } label: {
          Image(systemName: "arrow.up.circle.fill").font(.system(size: 28))
        }
        .disabled(working != nil || recipients.isEmpty)
        .accessibilityLabel("Write")
      }
    }
    .font(.system(size: 16))
    .padding(.leading, 16)
    .padding(.trailing, 8)
    .frame(minHeight: 52)
    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    .padding(.horizontal, 12)
    .padding(.bottom, 8)
  }

  // MARK: Work

  /// Saves the message as a draft on the server, keeping one draft as it changes.
  @discardableResult
  private func saveDraft() async throws -> String {
    guard let api = app.api else { throw APIError.unreadable }
    let saved = try await api.saveDraft(
      request.mailbox, to: recipients.joined(separator: ", "), subject: request.subject,
      html: HTMLText.html(fromText: request.body), inReplyTo: request.inReplyTo, threadId: request.threadId,
      replacing: draftId)
    draftId = saved.id
    return saved.id
  }

  /// Has the agent write the message, or rewrite it, from the instruction.
  private func write() async {
    let asked = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !asked.isEmpty, working == nil, let api = app.api else { return }
    if recipients.isEmpty {
      failure = String(localized: "Add who it goes to first.")
      return
    }
    focus = nil
    working = .writing
    defer { working = nil }
    do {
      let id = try await saveDraft()
      let wording = hasContent ? asked : String(localized: "Write this email: \(asked)")
      let result = try await api.revise(request.mailbox, draft: id, instruction: wording)
      request.body = result.text
      instruction = ""
      failure = nil
    } catch {
      failure = error.localizedDescription
    }
  }

  private func send() async {
    guard let api = app.api, canSend else { return }
    focus = nil
    working = .sending
    defer { working = nil }
    let text = request.body
    let html = HTMLText.html(fromText: text)
    do {
      if let original = request.inReplyTo {
        try await api.reply(request.mailbox, to: original, recipients: recipients, subject: request.subject, html: html, text: text)
      } else {
        try await api.sendNew(request.mailbox, recipients: recipients, subject: request.subject, html: html, text: text)
      }
      if let draftId { try? await api.delete(request.mailbox, id: draftId) }
      await app.refreshDrafts()
      dismiss()
    } catch {
      failure = error.localizedDescription
    }
  }

  private func saveAndClose() async {
    working = .saving
    defer { working = nil }
    do {
      try await saveDraft()
      await app.refreshDrafts()
      dismiss()
    } catch {
      failure = error.localizedDescription
    }
  }

  private func closeWithoutSaving() async {
    if let draftId, let api = app.api { try? await api.delete(request.mailbox, id: draftId) }
    await app.refreshDrafts()
    dismiss()
  }
}

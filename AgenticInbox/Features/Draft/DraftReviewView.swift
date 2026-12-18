import SwiftUI

/// Review a drafted reply: who it goes to and from, the text to edit, what the agent based it on
/// and what the checks found, and at the bottom a line to have the agent rewrite it. Nothing is
/// sent until you tap Send.
struct DraftReviewView: View {
  let ref: DraftRef
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @State private var draft: Email?
  @State private var text = ""
  @State private var savedText = ""
  @State private var notes: DraftNotes?
  @State private var instruction = ""
  @State private var working: Work?
  @State private var failure: String?
  @State private var undo: String?
  @State private var showingPrevious = false
  @FocusState private var focus: Field?

  enum Work { case loading, sending, revising, saving }
  enum Field { case body, instruction }

  private var edited: Bool { text != savedText }
  private var position: (Int, Int)? {
    let pending = app.pendingReplies
    guard pending.count > 1, let index = pending.firstIndex(where: { $0.id == ref.draft }) else { return nil }
    return (index + 1, pending.count)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          if let draft {
            field("To") {
              Text(app.recipientName(of: draft))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .foregroundStyle(Palette.blue)
                .background(Palette.blueTint, in: Capsule())
              Text(draft.recipient)
                .foregroundStyle(Palette.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            }
            field("From") {
              Text(draft.mailbox).foregroundStyle(Palette.ink)
            }
            TextEditor(text: $text)
              .focused($focus, equals: .body)
              .font(.system(size: 16))
              .lineSpacing(5)
              .foregroundStyle(Palette.ink)
              .scrollContentBackground(.hidden)
              .scrollDisabled(true)
              .frame(minHeight: 220)
              .padding(.horizontal, 15)
              .padding(.top, 10)
              .overlay {
                if working == .revising {
                  ProgressView("Rewriting…")
                    .padding(16)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
                }
              }
            if let undo {
              HStack(spacing: 10) {
                Image(systemName: "sparkle").foregroundStyle(Palette.orange)
                Text("Rewritten as you asked")
                  .font(.system(size: 13))
                  .foregroundStyle(Palette.secondary)
                Spacer()
                Button("Undo") {
                  text = undo
                  self.undo = nil
                }
                .font(.system(size: 13, weight: .semibold))
              }
              .padding(.horizontal, 20)
              .padding(.top, 4)
            }
            if let notes { NotesCard(notes: notes, isReply: draft.inReplyTo != nil, showingPrevious: $showingPrevious).padding(.horizontal, 16).padding(.top, 12) }
            if let failure { ErrorLine(message: failure).padding(.horizontal, 20).padding(.top, 12) }
          } else if working == .loading {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
          } else if let failure {
            ErrorLine(message: failure).padding(20)
          }
          Color.clear.frame(height: 160)
        }
      }
      .background(Palette.page)
      .scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom) {
        if app.config?.canRevise == true, draft != nil { reviseBar }
      }
      .navigationTitle(title)
      .navigationSubtitle(position.map { String(localized: "\($0.0) of \($0.1)") } ?? "")
      .toolbarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            Task { await close() }
          } label: {
            Image(systemName: "xmark")
          }
          .accessibilityLabel("Close")
        }
        ToolbarItem(placement: .topBarTrailing) {
          Menu {
            Button(role: .destructive) {
              Task { await discard() }
            } label: {
              Label("Discard draft", systemImage: "trash")
            }
          } label: {
            Image(systemName: "ellipsis")
          }
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .confirmationAction) {
          Button {
            Task { await send() }
          } label: {
            if working == .sending { ProgressView() } else { Image(systemName: "arrow.up") }
          }
          .buttonStyle(.glassProminent)
          .tint(Palette.blue)
          .disabled(draft == nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || working != nil)
          .accessibilityLabel("Send")
        }
      }
    }
    .presentationDragIndicator(.visible)
    .interactiveDismissDisabled(edited)
    .task(id: ref) { await load() }
  }

  private var title: String {
    guard let draft else { return "" }
    guard draft.inReplyTo != nil else { return draft.subject.isEmpty ? String(localized: "New message") : draft.subject }
    return String(localized: "Reply to \(app.recipientName(of: draft))")
  }

  private func field<Content: View>(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
    HStack(spacing: 10) {
      Text(label)
        .foregroundStyle(Palette.faint)
        .frame(width: 52, alignment: .leading)
      content()
      Spacer(minLength: 0)
    }
    .font(.system(size: 15))
    .padding(.horizontal, 20)
    .frame(minHeight: 48)
    .overlay(alignment: .bottom) { Rectangle().fill(Palette.strongLine).frame(height: 0.5) }
  }

  // MARK: Revise

  private var reviseBar: some View {
    VStack(spacing: 10) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(suggestions, id: \.self) { suggestion in
            Button(suggestion) { Task { await revise(suggestion) } }
              .buttonStyle(.glass)
              .disabled(working != nil)
          }
        }
        .padding(.horizontal, 16)
      }
      HStack(spacing: 10) {
        Image(systemName: "sparkle").foregroundStyle(Palette.orange)
        TextField("Ask the agent to change it, like “shorter”", text: $instruction, axis: .vertical)
          .focused($focus, equals: .instruction)
          .lineLimit(1...4)
          .submitLabel(.send)
          .onSubmit { Task { await revise(instruction) } }
        if !instruction.isEmpty {
          Button {
            Task { await revise(instruction) }
          } label: {
            Image(systemName: "arrow.up.circle.fill").font(.system(size: 28))
          }
          .disabled(working != nil)
          .accessibilityLabel("Rewrite")
        }
      }
      .font(.system(size: 16))
      .padding(.leading, 16)
      .padding(.trailing, 8)
      .frame(minHeight: 52)
      .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
      .padding(.horizontal, 12)
    }
    .padding(.bottom, 8)
  }

  private var suggestions: [String] {
    [
      String(localized: "Shorter"), String(localized: "More formal"), String(localized: "Friendlier"),
      String(localized: "In Chinese"), String(localized: "In English"),
    ]
  }

  // MARK: Work

  private func load() async {
    guard let api = app.api else { return }
    working = .loading
    defer { if working == .loading { working = nil } }
    do {
      let fresh = try await api.email(ref.mailbox, id: ref.draft)
      draft = fresh
      text = fresh.replyText
      savedText = text
      notes = fresh.agent
      undo = nil
      failure = nil
    } catch {
      failure = error.localizedDescription
    }
  }

  /// Keeps what was typed on the server, so the agent rewrites what you see.
  private func saveIfEdited() async throws {
    guard edited, let current = draft else { return }
    working = .saving
    let fresh = try await app.save(draft: current, text: text)
    draft = fresh
    savedText = text
    notes = fresh.agent ?? notes
  }

  private func revise(_ request: String) async {
    let request = request.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !request.isEmpty, working == nil else { return }
    focus = nil
    do {
      try await saveIfEdited()
      guard let current = draft else { return }
      working = .revising
      let result = try await app.revise(draft: current, instruction: request)
      undo = text
      text = result.text
      savedText = result.text
      notes = result.agent
      instruction = ""
      failure = nil
      // The draft keeps its id; reload it so the quoted part and date are current.
      if let api = app.api, let fresh = try? await api.email(ref.mailbox, id: ref.draft) { draft = fresh }
    } catch {
      failure = error.localizedDescription
    }
    working = nil
  }

  private func send() async {
    guard let current = draft else { return }
    focus = nil
    working = .sending
    do {
      try await app.send(draft: current, text: text)
      working = nil
      if app.pendingReplies.isEmpty {
        dismiss()
      } else {
        app.openNextPendingReply(after: current.id)
      }
    } catch {
      failure = error.localizedDescription
      working = nil
    }
  }

  private func discard() async {
    guard let current = draft else { return }
    await app.discard(draft: current)
    dismiss()
  }

  private func close() async {
    if edited {
      do { try await saveIfEdited() } catch { failure = error.localizedDescription; working = nil; return }
    }
    working = nil
    dismiss()
  }
}

/// What the agent based the draft on, and the two checks the server ran.
struct NotesCard: View {
  let notes: DraftNotes
  /// Whether the draft answers a message, which the injection scan reads.
  let isReply: Bool
  @Binding var showingPrevious: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label {
        Text(notes.revision > 1 ? "What the agent changed" : "What the agent based it on")
      } icon: {
        Image(systemName: "sparkle").foregroundStyle(Palette.orange)
      }
      .font(.system(size: 13, weight: .semibold))
      .foregroundStyle(Palette.secondary)
      if notes.notes.isEmpty {
        Text("The agent gave no notes for this draft.")
          .font(.system(size: 14))
          .foregroundStyle(Palette.faint)
      }
      ForEach(notes.notes, id: \.self) { note in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Circle().fill(Palette.faint).frame(width: 4, height: 4).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
          Text(note).font(.system(size: 14)).foregroundStyle(Palette.text)
        }
      }
      if let instruction = notes.instruction, notes.revision > 1 {
        Text("You asked: “\(instruction)”")
          .font(.system(size: 13))
          .foregroundStyle(Palette.secondary)
      }
      Divider().overlay(Palette.line)
      HStack(spacing: 14) {
        // A new message has no mail of anyone else's to scan.
        if isReply || notes.injectionScan == "passed" {
          check(passed: notes.injectionScan == "passed", passedText: "Injection scan passed", missingText: "Not scanned")
        }
        if let verifier = notes.verifier {
          check(
            passed: true, passedText: verifier == "cleaned" ? "Verifier removed agent text" : "Verifier: as written",
            missingText: "")
        }
      }
      if let previous = notes.previousText, notes.revision > 1 {
        DisclosureGroup(isExpanded: $showingPrevious) {
          Text(previous)
            .font(.system(size: 14))
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
            .textSelection(.enabled)
        } label: {
          Text("Previous version")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Palette.secondary)
        }
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardBackground(radius: 18)
  }

  private func check(passed: Bool, passedText: LocalizedStringKey, missingText: LocalizedStringKey) -> some View {
    Label {
      Text(passed ? passedText : missingText)
    } icon: {
      Image(systemName: passed ? "checkmark.circle" : "minus.circle")
        .foregroundStyle(passed ? Palette.green : Palette.faint)
    }
    .font(.system(size: 13))
    .foregroundStyle(Palette.secondary)
  }
}

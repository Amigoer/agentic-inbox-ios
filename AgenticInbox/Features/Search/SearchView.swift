import SwiftUI

/// Searches the mailboxes in view, as you type.
struct SearchView: View {
  @Binding var path: [ThreadRef]
  @Environment(AppModel.self) private var app
  @State private var query = ""
  @State private var results: [ThreadSummary] = []
  @State private var searching = false
  @State private var failure: String?

  var body: some View {
    List {
      if let failure {
        ErrorLine(message: failure).listRowSeparator(.hidden).listRowBackground(Palette.page)
      }
      ForEach(results) { row in
        Button {
          path.append(ThreadRef(mailbox: row.mailbox, thread: row.conversationId, subject: row.subject))
        } label: {
          ThreadRow(row: row, folder: Folder(rawValue: row.folderId ?? "") ?? .inbox, showMailbox: app.scope == nil)
        }
        .buttonStyle(RowButtonStyle())
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Palette.page)
      }
      if results.isEmpty, !query.isEmpty, !searching {
        ContentUnavailableView.search(text: query)
          .listRowSeparator(.hidden)
          .listRowBackground(Palette.page)
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Palette.page)
    .navigationTitle("Search")
    .toolbarTitleDisplayMode(.inline)
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Sender, subject or words")
    .task(id: query) {
      let text = query.trimmingCharacters(in: .whitespaces)
      guard text.count >= 2 else {
        results = []
        return
      }
      try? await Task.sleep(for: .milliseconds(300))
      guard !Task.isCancelled else { return }
      await search(text)
    }
  }

  private func search(_ text: String) async {
    guard let api = app.api else { return }
    searching = true
    defer { searching = false }
    var rows: [ThreadSummary] = []
    var error: String?
    for box in app.scopedMailboxes {
      do { rows += try await api.search(box, query: text) } catch let failed { error = failed.localizedDescription }
    }
    guard !Task.isCancelled else { return }
    // One row per conversation, the newest message of it.
    var seen = Set<String>()
    results = rows.sorted { $0.sentAt > $1.sentAt }.filter { seen.insert("\($0.mailbox)/\($0.conversationId)").inserted }
    failure = error
  }
}

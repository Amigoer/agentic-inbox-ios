import SwiftUI

/// A folder's conversations, newest first, in sections by day. The Inbox opens with how many are
/// unread and how many replies wait for you; the rows are flat, without separators.
struct FolderView: View {
  let folder: Folder
  @Binding var path: [ThreadRef]
  @Environment(AppModel.self) private var app
  @State private var filter: Filter = .all
  @State private var showingSettings = false
  @State private var showingSearch = false

  enum Filter { case all, unread, drafted }

  private var rows: [ThreadSummary] {
    let all = app.list(folder)
    switch filter {
    case .all: return all
    case .unread: return all.filter { $0.unread > 0 }
    case .drafted: return all.filter { $0.hasDraft == true }
    }
  }

  /// Rows grouped by day, the groups in the rows' order.
  private var sections: [(title: String, rows: [ThreadSummary])] {
    var result: [(title: String, rows: [ThreadSummary])] = []
    for row in rows {
      let title = When.section(row.sentAt)
      if let last = result.indices.last, result[last].title == title {
        result[last].rows.append(row)
      } else {
        result.append((title, [row]))
      }
    }
    return result
  }

  var body: some View {
    List {
      header
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Palette.page)
      if let error = app.error {
        ErrorLine(message: error)
          .listRowSeparator(.hidden)
          .listRowBackground(Palette.page)
      }
      ForEach(sections, id: \.title) { section in
        Section {
          ForEach(section.rows) { row in
            Button {
              path.append(ThreadRef(mailbox: row.mailbox, thread: row.conversationId, subject: row.subject))
            } label: {
              ThreadRow(row: row, folder: folder, showMailbox: app.scope == nil && app.mailboxes.count > 1)
            }
            .buttonStyle(RowButtonStyle())
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Palette.page)
            .swipeActions(edge: .trailing) {
              Button(role: .destructive) {
                Task { await app.trash(row) }
              } label: {
                Label("Trash", systemImage: "trash")
              }
              if folder == .inbox {
                Button {
                  Task { await app.archive(row) }
                } label: {
                  Label("Archive", systemImage: "archivebox")
                }
                .tint(Palette.blue)
              }
            }
          }
        } header: {
          Text(section.title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Palette.faint)
            .textCase(nil)
        }
        .listSectionSeparator(.hidden)
      }
      if rows.isEmpty, !app.loading.contains(folder) {
        ContentUnavailableView(emptyTitle, systemImage: folder == .sent ? "paperplane" : "tray")
          .listRowSeparator(.hidden)
          .listRowBackground(Palette.page)
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Palette.page)
    .refreshable {
      await app.refresh(folder)
      await app.refreshDrafts()
    }
    .task {
      if app.list(folder).isEmpty { await app.refresh(folder) }
    }
    .toolbar { toolbar }
    .navigationDestination(isPresented: $showingSettings) { SettingsView() }
    .navigationDestination(isPresented: $showingSearch) { SearchView(path: $path) }
  }

  // MARK: Header

  private var header: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(headline)
          .font(.system(size: 26, weight: .semibold))
          .foregroundStyle(Palette.ink)
        Text(subline)
          .font(.system(size: 13))
          .foregroundStyle(Palette.secondary)
      }
      .padding(.horizontal, 20)
      if folder == .inbox {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            Chip(title: "All", selected: filter == .all) { filter = .all }
            Chip(title: "Unread", selected: filter == .unread) { filter = .unread }
            Chip(title: "Drafted", count: app.list(.inbox).filter { $0.hasDraft == true }.count, selected: filter == .drafted) {
              filter = .drafted
            }
          }
          .padding(.horizontal, 16)
        }
      }
    }
    .padding(.top, 4)
    .padding(.bottom, 6)
  }

  private var headline: String {
    switch folder {
    case .inbox:
      let unread = app.unreadCount
      return unread == 0 ? String(localized: "Inbox") : String(localized: "\(unread) unread")
    case .sent: return String(localized: "Sent")
    default: return folder.rawValue.capitalized
    }
  }

  private var subline: String {
    let waiting = app.pendingReplies.count
    switch folder {
    case .inbox:
      if waiting > 0 { return String(localized: "\(waiting) replies drafted, waiting for you to send") }
      return app.loading.contains(.inbox) ? String(localized: "Checking for mail…") : String(localized: "Nothing waits for you")
    default:
      return String(localized: "\(app.list(folder).count) conversations")
    }
  }

  private var emptyTitle: LocalizedStringKey {
    switch (folder, filter) {
    case (.inbox, .unread): "Nothing unread"
    case (.inbox, .drafted): "No drafted replies"
    case (.sent, _): "Nothing sent yet"
    default: "No mail"
    }
  }

  // MARK: Toolbar

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      Button {
        showingSettings = true
      } label: {
        Image(systemName: "person.crop.circle")
      }
      .accessibilityLabel("Mailboxes and settings")
    }
    ToolbarSpacer(.fixed, placement: .topBarLeading)
    ToolbarItem(placement: .topBarLeading) {
      ScopeMenu()
    }
    ToolbarItem(placement: .topBarTrailing) {
      Button {
        showingSearch = true
      } label: {
        Image(systemName: "magnifyingglass")
      }
      .accessibilityLabel("Search")
    }
  }
}

/// The mailbox in view: all of them, or one.
struct ScopeMenu: View {
  @Environment(AppModel.self) private var app

  var body: some View {
    Menu {
      Picker(
        "Mailbox",
        selection: Binding(
          get: { app.scope ?? "" },
          set: { value in Task { await app.setScope(value.isEmpty ? nil : value) } })
      ) {
        Label("All mailboxes", systemImage: "tray.2").tag("")
        ForEach(app.mailboxes) { box in
          Label(box.address, systemImage: "at").tag(box.address)
        }
      }
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "at")
        Text(app.scope.map { "\($0.split(separator: "@").first ?? "")@" } ?? String(localized: "All mailboxes"))
          .fontWeight(.semibold)
        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
      }
      .font(.system(size: 15))
      .foregroundStyle(Palette.ink)
      .padding(.horizontal, 4)
    }
  }
}

/// A row fills gray while pressed, as a list row does.
struct RowButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .contentShape(Rectangle())
      .background(configuration.isPressed ? Palette.pressed : .clear)
  }
}

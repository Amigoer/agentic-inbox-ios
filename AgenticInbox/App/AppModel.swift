import Observation
import SwiftUI
import UIKit
import UserNotifications

/// A conversation to open: which mailbox, which thread.
struct ThreadRef: Hashable, Identifiable {
  var mailbox: String
  var thread: String
  var subject: String = ""
  var id: String { "\(mailbox)/\(thread)" }
}

/// A draft to review.
struct DraftRef: Hashable, Identifiable {
  var mailbox: String
  var draft: String
  var id: String { "\(mailbox)/\(draft)" }
}

/// What a new message starts from.
struct ComposeRequest: Identifiable {
  let id = UUID()
  var mailbox: String
  var to: String = ""
  var subject: String = ""
  var body: String = ""
  /// The email being answered, for a reply.
  var inReplyTo: String?
  var threadId: String?
}

enum AppTab: Hashable {
  case inbox, drafts, sent, compose
}

/// The app's state: the connection, the mailboxes in view, the lists, and what is open.
@Observable
final class AppModel {
  enum Phase { case starting, setup, ready }

  var phase: Phase = .starting
  private(set) var api: InboxAPI?
  private(set) var config: ServerConfig?
  private(set) var mailboxes: [Mailbox] = []

  /// The one mailbox in view, or nil for all of them.
  var scope: String? {
    didSet { UserDefaults.standard.set(scope, forKey: "scope") }
  }

  private(set) var lists: [Folder: [ThreadSummary]] = [:]
  private(set) var drafts: [Email] = []
  private(set) var loading: Set<Folder> = []
  var error: String?

  var tab: AppTab = .inbox
  var inboxPath: [ThreadRef] = []
  var sentPath: [ThreadRef] = []
  var reviewing: DraftRef?
  var composing: ComposeRequest?

  /// Face ID before the mail shows; on unless turned off in Settings.
  var lockEnabled: Bool = UserDefaults.standard.object(forKey: "lockEnabled") as? Bool ?? true {
    didSet { UserDefaults.standard.set(lockEnabled, forKey: "lockEnabled") }
  }
  var locked = false

  private(set) var pushToken: String?
  var notificationsAllowed: Bool?

  init() {
    scope = UserDefaults.standard.string(forKey: "scope")
  }

  // MARK: Connection

  func start() async {
    guard let credentials = Keychain.load() else {
      #if DEBUG
        // Simulator runs can connect from the launch environment instead of the setup screen.
        if let credentials = Credentials.fromEnvironment(), (try? await connect(credentials)) != nil { return }
      #endif
      phase = .setup
      return
    }
    api = InboxAPI(credentials: credentials)
    locked = lockEnabled
    phase = .ready
    await reloadServer()
  }

  /// Checks the server and the token, and keeps them once both answer.
  func connect(_ credentials: Credentials) async throws {
    let candidate = InboxAPI(credentials: credentials)
    let config = try await candidate.config()
    let boxes = try await candidate.mailboxes()
    Keychain.save(credentials)
    api = candidate
    self.config = config
    mailboxes = boxes.sorted { $0.address < $1.address }
    if let scope, !mailboxes.contains(where: { $0.address == scope }) { self.scope = nil }
    phase = .ready
    await refreshAll()
    await requestNotifications()
  }

  func disconnect() async {
    if let token = pushToken, let api {
      for box in mailboxes { try? await api.unregisterPush(box.address, token: token) }
    }
    Keychain.delete()
    api = nil
    config = nil
    mailboxes = []
    lists = [:]
    drafts = []
    inboxPath = []
    sentPath = []
    scope = nil
    phase = .setup
  }

  private func reloadServer() async {
    guard let api else { return }
    do {
      config = try await api.config()
      mailboxes = try await api.mailboxes().sorted { $0.address < $1.address }
      if let scope, !mailboxes.contains(where: { $0.address == scope }) { self.scope = nil }
      error = nil
    } catch {
      self.error = error.localizedDescription
    }
    await refreshAll()
    await requestNotifications()
  }

  // MARK: Lists

  /// The addresses in view.
  var scopedMailboxes: [String] {
    if let scope { return [scope] }
    return mailboxes.map(\.address)
  }

  func list(_ folder: Folder) -> [ThreadSummary] { lists[folder] ?? [] }

  var unreadCount: Int { list(.inbox).reduce(0) { $0 + $1.unread } }

  /// The address new mail comes from when no mailbox is chosen: the first the server lists.
  var defaultSender: String {
    let addresses = Set(mailboxes.map(\.address))
    return config?.emailAddresses.first(where: addresses.contains) ?? mailboxes.first?.address ?? ""
  }

  /// Drafts that answer a message, newest first: the replies waiting for you.
  var pendingReplies: [Email] {
    drafts.filter { $0.inReplyTo != nil && scopedMailboxes.contains($0.mailbox) }.sorted { $0.sentAt > $1.sentAt }
  }

  /// Who a draft answers, by the name the inbox shows for that conversation.
  func recipientName(of draft: Email) -> String {
    if let row = list(.inbox).first(where: { $0.mailbox == draft.mailbox && $0.conversationId == draft.threadId }) {
      return row.senderName
    }
    return Addresses.displayName(header: nil, address: draft.recipients.first ?? draft.recipient)
  }

  func draft(answering thread: String, in mailbox: String) -> Email? {
    drafts.first { $0.mailbox == mailbox && $0.threadId == thread && $0.inReplyTo != nil }
  }

  func refreshAll() async {
    async let inbox: Void = refresh(.inbox)
    async let drafts: Void = refreshDrafts()
    _ = await (inbox, drafts)
  }

  func refresh(_ folder: Folder) async {
    guard let api else { return }
    loading.insert(folder)
    defer { loading.remove(folder) }
    let boxes = scopedMailboxes
    var rows: [ThreadSummary] = []
    var failure: String?
    await withTaskGroup(of: Result<[ThreadSummary], Error>.self) { group in
      for box in boxes {
        group.addTask {
          do { return .success(try await api.threads(box, folder: folder)) } catch { return .failure(error) }
        }
      }
      for await result in group {
        switch result {
        case .success(let part): rows += part
        case .failure(let error): failure = error.localizedDescription
        }
      }
    }
    lists[folder] = rows.sorted { $0.sentAt > $1.sentAt }
    error = failure
  }

  func refreshDrafts() async {
    guard let api else { return }
    let boxes = mailboxes.map(\.address)
    var rows: [Email] = []
    await withTaskGroup(of: [Email].self) { group in
      for box in boxes {
        group.addTask { (try? await api.emails(box, folder: .draft)) ?? [] }
      }
      for await part in group { rows += part }
    }
    drafts = rows.sorted { $0.sentAt > $1.sentAt }
  }

  func setScope(_ mailbox: String?) async {
    scope = mailbox
    lists = [:]
    await refresh(.inbox)
  }

  // MARK: Actions

  func archive(_ row: ThreadSummary) async {
    await move(row, to: .archive)
  }

  func trash(_ row: ThreadSummary) async {
    await move(row, to: .trash)
  }

  private func move(_ row: ThreadSummary, to folder: Folder) async {
    guard let api else { return }
    // Moving a conversation moves every message of it that sits in the list's folder.
    let source = Folder(rawValue: row.folderId ?? "") ?? .inbox
    lists[source]?.removeAll { $0.id == row.id }
    do {
      let messages = try await api.thread(row.mailbox, id: row.conversationId)
      for message in messages where message.folderId == source.rawValue {
        try await api.move(row.mailbox, id: message.id, to: folder)
      }
    } catch {
      self.error = error.localizedDescription
      await refresh(source)
    }
  }

  func markRead(_ ref: ThreadRef) async {
    guard let api else { return }
    try? await api.markThreadRead(ref.mailbox, thread: ref.thread)
    for (folder, rows) in lists {
      lists[folder] = rows.map { row in
        guard row.mailbox == ref.mailbox, row.conversationId == ref.thread else { return row }
        var read = row
        read.read = true
        read.threadUnreadCount = 0
        return read
      }
    }
  }

  /// Sends a draft as written in the app, then removes the draft.
  func send(draft: Email, text: String) async throws {
    guard let api else { return }
    let quoted = HTMLText.splitQuote(draft.body ?? "").quoted
    let html = HTMLText.html(fromText: text) + quoted
    let recipients = draft.recipients
    if let original = draft.inReplyTo {
      try await api.reply(draft.mailbox, to: original, recipients: recipients, subject: draft.subject, html: html, text: text)
    } else {
      try await api.sendNew(draft.mailbox, recipients: recipients, subject: draft.subject, html: html, text: text)
    }
    try? await api.delete(draft.mailbox, id: draft.id)
    drafts.removeAll { $0.id == draft.id }
    Task { await refresh(.inbox) }
  }

  func discard(draft: Email) async {
    guard let api else { return }
    drafts.removeAll { $0.id == draft.id }
    try? await api.delete(draft.mailbox, id: draft.id)
  }

  /// Saves text typed into a draft; the server gives it a new id and keeps the agent's notes.
  func save(draft: Email, text: String) async throws -> Email {
    guard let api else { return draft }
    let quoted = HTMLText.splitQuote(draft.body ?? "").quoted
    let saved = try await api.saveDraft(
      draft.mailbox, to: draft.recipient, subject: draft.subject, html: HTMLText.html(fromText: text) + quoted,
      inReplyTo: draft.inReplyTo, threadId: draft.threadId, replacing: draft.id)
    let fresh = try await api.email(draft.mailbox, id: saved.id)
    drafts.removeAll { $0.id == draft.id }
    drafts.insert(fresh, at: 0)
    return fresh
  }

  func revise(draft: Email, instruction: String) async throws -> ReviseResult {
    guard let api else { throw APIError.unreadable }
    return try await api.revise(draft.mailbox, draft: draft.id, instruction: instruction)
  }

  func openNextPendingReply(after draft: String) {
    reviewing = pendingReplies.first { $0.id != draft }.map { DraftRef(mailbox: $0.mailbox, draft: $0.id) }
  }

  // MARK: Push

  func requestNotifications() async {
    guard config?.canPush == true else { return }
    let center = UNUserNotificationCenter.current()
    let allowed = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    notificationsAllowed = allowed
    if allowed { UIApplication.shared.registerForRemoteNotifications() }
  }

  func didRegister(deviceToken: Data) async {
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    pushToken = token
    guard let api, config?.canPush == true else { return }
    #if DEBUG
      let sandbox = true
    #else
      let sandbox = false
    #endif
    for box in mailboxes {
      try? await api.registerPush(box.address, token: token, sandbox: sandbox)
    }
  }

  /// Opens what a tapped notification is about.
  func open(notification userInfo: [String: String]) {
    guard let mailbox = userInfo["mailbox"], let thread = userInfo["thread"] else { return }
    tab = .inbox
    if let draft = userInfo["draft"] {
      reviewing = DraftRef(mailbox: mailbox, draft: draft)
    }
    inboxPath = [ThreadRef(mailbox: mailbox, thread: thread)]
    Task { await refreshAll() }
  }
}

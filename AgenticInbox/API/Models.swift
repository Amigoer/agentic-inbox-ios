import Foundation

/// What `GET /api/v1/config` says about the server.
struct ServerConfig: Decodable, Equatable {
  var domains: [String]
  var emailAddresses: [String]
  /// Present on servers that offer more than the upstream API; missing means none of it.
  var capabilities: Capabilities?

  struct Capabilities: Decodable, Equatable {
    var draftNotes: Bool?
    var revise: Bool?
    var push: Bool?
  }

  var canRevise: Bool { capabilities?.revise == true }
  var canPush: Bool { capabilities?.push == true }
}

struct Mailbox: Decodable, Identifiable, Hashable {
  var id: String
  var email: String?

  var address: String { email ?? id }
  /// The part before the @, which is how a mailbox is named in tight places.
  var shortName: String { address.split(separator: "@").first.map(String.init) ?? address }
}

enum Folder: String, CaseIterable, Identifiable, Codable {
  case inbox, sent, draft, archive, trash, spam
  var id: String { rawValue }
}

/// One conversation as the threaded list returns it: its newest message in the folder, plus counts.
struct ThreadSummary: Decodable, Identifiable, Hashable {
  var id: String
  var subject: String
  var sender: String
  var recipient: String
  var date: String
  var read: Bool
  var starred: Bool
  var threadId: String?
  var folderId: String?
  var inReplyTo: String?
  var snippet: String?
  var fromHeader: String?
  var threadCount: Int?
  var threadUnreadCount: Int?
  var needsReply: Bool?
  var hasDraft: Bool?

  /// The mailbox it was listed from; set by the client, not sent by the server.
  var mailbox: String = ""

  enum CodingKeys: String, CodingKey {
    case id, subject, sender, recipient, date, read, starred, threadId, folderId, inReplyTo, snippet,
      fromHeader, threadCount, threadUnreadCount, needsReply, hasDraft
  }

  var conversationId: String { threadId ?? id }
  var count: Int { threadCount ?? 1 }
  var unread: Int { threadUnreadCount ?? (read ? 0 : 1) }
  var sentAt: Date { Dates.parse(date) }
  var senderName: String { Addresses.displayName(header: fromHeader, address: sender) }
  var preview: String { HTMLText.plain(snippet ?? "", limit: 160) }
}

struct ThreadPage: Decodable {
  var emails: [ThreadSummary]
  var totalCount: Int?
}

struct Attachment: Decodable, Identifiable, Hashable {
  var id: String
  var emailId: String
  var filename: String
  var mimetype: String
  var size: Int
}

/// What the agent based a draft on, and what the server's checks found.
struct DraftNotes: Decodable, Hashable {
  var notes: [String]
  /// "passed" when the mail it answers, and its thread, passed the prompt injection scan.
  var injectionScan: String?
  /// "clean" when the verifier left the draft as written, "cleaned" when it removed agent text.
  var verifier: String?
  var previousText: String?
  var instruction: String?
  var revision: Int
}

struct Email: Decodable, Identifiable, Hashable {
  var id: String
  var folderId: String?
  var subject: String
  var sender: String
  var recipient: String
  var cc: String?
  var bcc: String?
  var date: String
  var read: Bool
  var starred: Bool
  var body: String?
  var inReplyTo: String?
  var threadId: String?
  var messageId: String?
  var rawHeaders: String?
  var attachments: [Attachment]?
  var agent: DraftNotes?
  /// The start of the body, on list answers that leave the body out.
  var snippet: String?

  /// The mailbox it came from; set by the client, not sent by the server.
  var mailbox: String = ""

  enum CodingKeys: String, CodingKey {
    case id, folderId, subject, sender, recipient, cc, bcc, date, read, starred, body, inReplyTo, threadId,
      messageId, rawHeaders, attachments, agent, snippet
  }

  var sentAt: Date { Dates.parse(date) }
  var conversationId: String { threadId ?? id }
  /// The written part of the body as text, without the quoted earlier message.
  var replyText: String { textParts.reply }
  var quotedText: String { textParts.quoted }
  /// The written part and the quoted earlier message, as text. A draft is split only at its quote
  /// block, since everything above that block is what gets sent.
  private var textParts: (reply: String, quoted: String) {
    let html = body ?? snippet ?? ""
    let split = HTMLText.splitQuote(html)
    if !split.quoted.isEmpty || isDraft { return (HTMLText.plain(split.reply), HTMLText.plain(split.quoted)) }
    return HTMLText.splitTextQuote(HTMLText.plain(html))
  }
  var recipients: [String] { Addresses.split(recipient) }
  var isDraft: Bool { folderId == Folder.draft.rawValue }
  var isSent: Bool { folderId == Folder.sent.rawValue }
  var senderName: String { Addresses.displayName(header: header("from"), address: sender) }

  /// A header as received, from the stored list of `{ key, value }`.
  func header(_ name: String) -> String? {
    guard let data = rawHeaders?.data(using: .utf8),
      let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    else { return nil }
    return list.first { ($0["key"] as? String)?.lowercased() == name }?["value"] as? String
  }
}

struct ReviseResult: Decodable {
  var id: String
  var text: String
  var previousText: String
  var agent: DraftNotes
}

struct SavedDraft: Decodable {
  var id: String
}

/// The API's error answers carry `{ "error": "..." }`.
struct ErrorBody: Decodable {
  var error: String
}

enum Dates {
  nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()
  nonisolated(unsafe) private static let plain = ISO8601DateFormatter()

  static func parse(_ text: String) -> Date {
    fractional.date(from: text) ?? plain.date(from: text) ?? .distantPast
  }
}

enum Addresses {
  /// The sender's name from a From header such as `"Mara Lindqvist" <mara@example.com>`, or a
  /// readable form of the address when there is none.
  static func displayName(header: String?, address: String) -> String {
    if let header, let open = header.firstIndex(of: "<") {
      let quoted = header[..<open].trimmingCharacters(in: .whitespaces)
        .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
      let name = MIMEWords.decode(quoted)
        .trimmingCharacters(in: .whitespaces)
        .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        .trimmingCharacters(in: .whitespaces)
      if !name.isEmpty { return name }
    }
    let local = address.split(separator: "@").first.map(String.init) ?? address
    return local.isEmpty ? address : local
  }

  /// Initials for an avatar: two Latin letters, or the first character otherwise.
  static func initials(_ name: String) -> String {
    let words = name.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" || $0 == "-" })
    guard let first = words.first?.first else { return "?" }
    if first.isASCII, words.count > 1, let second = words[1].first, second.isASCII {
      return "\(first)\(second)".uppercased()
    }
    return String(first).uppercased()
  }

  /// Addresses typed in a field, split on commas, semicolons and spaces.
  static func split(_ text: String) -> [String] {
    text.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " || $0 == "\n" })
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { $0.contains("@") }
  }
}

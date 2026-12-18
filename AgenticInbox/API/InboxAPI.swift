import Foundation

enum APIError: LocalizedError, Equatable {
  /// Access turned the request away: the token is wrong, expired or not allowed.
  case unauthorized
  case server(status: Int, message: String)
  case unreadable
  case offline(String)

  var errorDescription: String? {
    switch self {
    case .unauthorized:
      String(localized: "Cloudflare Access turned the app away. Check the service token.")
    case .server(_, let message): message
    case .unreadable: String(localized: "The server answered something the app could not read.")
    case .offline(let message): message
    }
  }
}

/// Stops Access's redirect to its login page, so a refused token shows as refused.
nonisolated final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
  // The completion-handler form: the async form of this method crashes the Swift 6.4 compiler.
  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

/// The Agentic Inbox REST API, reached through Cloudflare Access with a service token.
struct InboxAPI {
  let credentials: Credentials
  private let session: URLSession

  init(credentials: Credentials) {
    self.credentials = credentials
    let configuration = URLSessionConfiguration.default
    configuration.timeoutIntervalForRequest = 30
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
  }

  private static let decoder: JSONDecoder = {
    let d = JSONDecoder()
    d.keyDecodingStrategy = .convertFromSnakeCase
    return d
  }()

  private static func path(_ mailbox: String) -> String {
    "/api/v1/mailboxes/\(mailbox.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? mailbox)"
  }

  // MARK: Transport

  private func request(
    _ method: String, _ path: String, query: [String: String] = [:], body: [String: Any]? = nil
  ) async throws -> Data {
    var parts = URLComponents(url: credentials.server, resolvingAgainstBaseURL: false)!
    parts.percentEncodedPath = path
    if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
    var request = URLRequest(url: parts.url!)
    request.httpMethod = method
    request.setValue(credentials.clientId, forHTTPHeaderField: "CF-Access-Client-Id")
    request.setValue(credentials.clientSecret, forHTTPHeaderField: "CF-Access-Client-Secret")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
    }
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch {
      throw APIError.offline(error.localizedDescription)
    }
    guard let http = response as? HTTPURLResponse else { throw APIError.unreadable }
    switch http.statusCode {
    case 200..<300:
      // Access answers a refused token with its HTML login page.
      if (http.value(forHTTPHeaderField: "Content-Type") ?? "").contains("text/html") { throw APIError.unauthorized }
      return data
    case 300..<400, 401, 403: throw APIError.unauthorized
    default:
      let message = (try? Self.decoder.decode(ErrorBody.self, from: data))?.error
        ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
      throw APIError.server(status: http.statusCode, message: message)
    }
  }

  private func get<T: Decodable>(_ type: T.Type, _ path: String, query: [String: String] = [:]) async throws -> T {
    let data = try await request("GET", path, query: query)
    do { return try Self.decoder.decode(T.self, from: data) } catch { throw APIError.unreadable }
  }

  private func send<T: Decodable>(_ type: T.Type, _ method: String, _ path: String, body: [String: Any]?) async throws -> T {
    let data = try await request(method, path, body: body)
    do { return try Self.decoder.decode(T.self, from: data) } catch { throw APIError.unreadable }
  }

  // MARK: Server and mailboxes

  func config() async throws -> ServerConfig { try await get(ServerConfig.self, "/api/v1/config") }

  func mailboxes() async throws -> [Mailbox] { try await get([Mailbox].self, "/api/v1/mailboxes") }

  // MARK: Mail

  func threads(_ mailbox: String, folder: Folder, page: Int = 1, limit: Int = 50) async throws -> [ThreadSummary] {
    let result = try await get(
      ThreadPage.self, "\(Self.path(mailbox))/emails",
      query: ["folder": folder.rawValue, "threaded": "true", "page": "\(page)", "limit": "\(limit)"])
    return result.emails.map { var row = $0; row.mailbox = mailbox; return row }
  }

  /// Every message of a folder, newest first, without threading; used for drafts.
  func emails(_ mailbox: String, folder: Folder, limit: Int = 100) async throws -> [Email] {
    let page = try await get(EmailPage.self, "\(Self.path(mailbox))/emails", query: ["folder": folder.rawValue, "limit": "\(limit)"])
    return page.emails.map { var row = $0; row.mailbox = mailbox; return row }
  }

  func thread(_ mailbox: String, id: String) async throws -> [Email] {
    let rows = try await get([Email].self, "\(Self.path(mailbox))/threads/\(id.urlPathEscaped)")
    return rows.map { var row = $0; row.mailbox = mailbox; return row }
  }

  func email(_ mailbox: String, id: String) async throws -> Email {
    var row = try await get(Email.self, "\(Self.path(mailbox))/emails/\(id.urlPathEscaped)")
    row.mailbox = mailbox
    return row
  }

  func markThreadRead(_ mailbox: String, thread: String) async throws {
    _ = try await request("POST", "\(Self.path(mailbox))/threads/\(thread.urlPathEscaped)/read")
  }

  func setRead(_ mailbox: String, id: String, read: Bool) async throws {
    _ = try await request("PUT", "\(Self.path(mailbox))/emails/\(id.urlPathEscaped)", body: ["read": read])
  }

  func move(_ mailbox: String, id: String, to folder: Folder) async throws {
    _ = try await request("POST", "\(Self.path(mailbox))/emails/\(id.urlPathEscaped)/move", body: ["folderId": folder.rawValue])
  }

  func delete(_ mailbox: String, id: String) async throws {
    _ = try await request("DELETE", "\(Self.path(mailbox))/emails/\(id.urlPathEscaped)")
  }

  func search(_ mailbox: String, query: String) async throws -> [ThreadSummary] {
    let page = try await get(ThreadPage.self, "\(Self.path(mailbox))/search", query: ["query": query, "limit": "50"])
    return page.emails.map { var row = $0; row.mailbox = mailbox; return row }
  }

  func attachment(_ mailbox: String, email: String, attachment: String) async throws -> Data {
    try await request("GET", "\(Self.path(mailbox))/emails/\(email.urlPathEscaped)/attachments/\(attachment.urlPathEscaped)")
  }

  // MARK: Sending and drafts

  /// Answers the email `original` from the mailbox; the server threads it.
  func reply(_ mailbox: String, to original: String, recipients: [String], subject: String, html: String, text: String) async throws {
    _ = try await request(
      "POST", "\(Self.path(mailbox))/emails/\(original.urlPathEscaped)/reply",
      body: ["to": recipients, "from": mailbox, "subject": subject, "html": html, "text": text])
  }

  func sendNew(_ mailbox: String, recipients: [String], subject: String, html: String, text: String) async throws {
    _ = try await request(
      "POST", "\(Self.path(mailbox))/emails",
      body: ["to": recipients, "from": mailbox, "subject": subject, "html": html, "text": text])
  }

  /// Saves a draft; with `replacing`, the old draft goes and its notes carry over to the new one.
  func saveDraft(
    _ mailbox: String, to: String, subject: String, html: String, inReplyTo: String?, threadId: String?, replacing: String?
  ) async throws -> SavedDraft {
    var body: [String: Any] = ["to": to, "subject": subject, "body": html]
    if let inReplyTo { body["in_reply_to"] = inReplyTo }
    if let threadId { body["thread_id"] = threadId }
    if let replacing { body["draft_id"] = replacing }
    return try await send(SavedDraft.self, "POST", "\(Self.path(mailbox))/drafts", body: body)
  }

  func revise(_ mailbox: String, draft: String, instruction: String) async throws -> ReviseResult {
    try await send(
      ReviseResult.self, "POST", "\(Self.path(mailbox))/drafts/\(draft.urlPathEscaped)/revise",
      body: ["instruction": instruction])
  }

  // MARK: Push

  func registerPush(_ mailbox: String, token: String, sandbox: Bool) async throws {
    _ = try await request(
      "POST", "\(Self.path(mailbox))/push-devices", body: ["token": token, "environment": sandbox ? "sandbox" : "production"])
  }

  func unregisterPush(_ mailbox: String, token: String) async throws {
    _ = try await request("DELETE", "\(Self.path(mailbox))/push-devices/\(token)")
  }
}

struct EmailPage: Decodable {
  var emails: [Email]
}

extension String {
  var urlPathEscaped: String {
    addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? self
  }
}

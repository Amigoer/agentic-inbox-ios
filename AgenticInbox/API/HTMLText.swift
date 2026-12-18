import Foundation

/// Mail bodies are HTML. The app reads them as text: it keeps paragraphs and line breaks, drops
/// markup, styles and scripts, and keeps the quoted part of a reply apart.
enum HTMLText {
  /// The text of an HTML body, paragraphs kept, optionally cut to one line of `limit` characters.
  static func plain(_ html: String, limit: Int? = nil) -> String {
    var text = html
    // The last two patterns drop what a cut-off snippet leaves open at its end: a style block
    // or comment that never closes, and a tag cut in the middle.
    for pattern in [
      "(?is)<(style|script|head|title)[^>]*>.*?</\\1>", "(?is)<!--.*?-->",
      "(?is)<(style|script|head|title)\\b.*$", "(?s)<!--.*$", "<[A-Za-z/!][^>]*$",
    ] {
      text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
    }
    text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
    text = text.replacingOccurrences(
      of: "(?i)</(p|div|li|tr|h[1-6]|blockquote)>", with: "\n\n", options: .regularExpression)
    text = text.replacingOccurrences(of: "(?i)<li[^>]*>", with: "• ", options: .regularExpression)
    text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    text = decodeEntities(text)
    text = text.replacingOccurrences(of: "[ \\t\\u{00A0}]+", with: " ", options: .regularExpression)
    text = text.replacingOccurrences(of: " *\\n *", with: "\n", options: .regularExpression)
    text = text.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let limit else { return text }
    let line = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    return line.count > limit ? String(line.prefix(limit)) : line
  }

  /// Text split at the header a mail program writes above a quoted message, such as
  /// "On Mon, Dec 14, … wrote:" or "于 … 写道:", for mail that quotes as plain text.
  static func splitTextQuote(_ text: String) -> (reply: String, quoted: String) {
    let lines = text.components(separatedBy: "\n")
    let trimmed = lines.map { $0.trimmingCharacters(in: .whitespaces) }
    func matches(_ line: String, _ pattern: String) -> Bool {
      line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    var cut: Int?
    for (index, line) in trimmed.enumerated() where index > 0 {
      if matches(line, "^-{2,}\\s*(original message|forwarded message|原始邮件|转发的邮件)\\s*-{2,}$") {
        cut = index
      } else if matches(line, "(wrote|写道)\\s*[:：]$") {
        // The header may wrap: start it at the "On …" or "于 …" line up to three lines above.
        let first = (max(1, index - 3)...index).first { matches(trimmed[$0], "^(on|于|在)\\s") }
        cut = first ?? index
      } else if matches(line, "^(from|发件人)\\s*[:：]"),
        trimmed[(index + 1)..<min(trimmed.count, index + 3)].contains(where: {
          matches($0, "^(sent|date|发送时间|时间|日期)\\s*[:：]")
        })
      {
        cut = index
      }
      if cut != nil { break }
    }
    guard let cut else { return (text, "") }
    let reply = lines[..<cut].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !reply.isEmpty else { return (text, "") }
    return (reply, lines[cut...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
  }

  /// The body split into what was written and the quoted earlier message, when there is one.
  static func splitQuote(_ html: String) -> (reply: String, quoted: String) {
    let markers = [
      "<blockquote", "<div class=\"gmail_quote", "<div class=\"moz-cite-prefix",
      "<div id=\"appendonsend", "<div class=\"yahoo_quoted",
    ]
    let lower = html.lowercased()
    let cut = markers.compactMap { lower.range(of: $0.lowercased())?.lowerBound }.min()
    guard let cut else { return (html, "") }
    let offset = lower.distance(from: lower.startIndex, to: cut)
    let index = html.index(html.startIndex, offsetBy: offset)
    return (String(html[..<index]), String(html[index...]))
  }

  /// HTML for text typed in the app, the way the server writes drafts.
  static func html(fromText text: String) -> String {
    guard !text.isEmpty else { return "" }
    let escaped = text
      .replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "'", with: "&#39;")
      .replacingOccurrences(of: "\n", with: "<br>")
    return "<div style=\"white-space:pre-wrap\">\(escaped)</div>"
  }

  private static let entities: [String: String] = [
    "&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
    "&mdash;": "—", "&ndash;": "–", "&hellip;": "…", "&rsquo;": "’", "&lsquo;": "‘", "&rdquo;": "”",
    "&ldquo;": "“", "&copy;": "©", "&reg;": "®", "&trade;": "™", "&middot;": "·", "&bull;": "•",
  ]

  private static func decodeEntities(_ text: String) -> String {
    guard text.contains("&") else { return text }
    var out = text
    for (entity, value) in entities where out.contains(entity) {
      out = out.replacingOccurrences(of: entity, with: value)
    }
    // Numeric references, decimal and hex.
    let regex = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);")
    guard let regex else { return out }
    let ns = out as NSString
    var result = ""
    var last = 0
    for match in regex.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
      result += ns.substring(with: NSRange(location: last, length: match.range.location - last))
      let hex = ns.substring(with: match.range(at: 1)) == "x"
      let digits = ns.substring(with: match.range(at: 2))
      if let code = UInt32(digits, radix: hex ? 16 : 10), let scalar = Unicode.Scalar(code) {
        result.append(Character(scalar))
      } else {
        result += ns.substring(with: match.range)
      }
      last = match.range.location + match.range.length
    }
    result += ns.substring(from: last)
    return result
  }
}

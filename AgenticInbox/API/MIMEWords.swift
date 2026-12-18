import CoreFoundation
import Foundation

/// Decodes RFC 2047 encoded words, such as `=?UTF-8?B?5ZC05oC7?=`, which raw headers carry for
/// names outside ASCII.
enum MIMEWords {
  static func decode(_ text: String) -> String {
    guard text.contains("=?") else { return text }
    let pattern = #"=\?([^?\s]+)\?([BbQq])\?([^?\s]*)\?="#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
    let source = text as NSString
    let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
    guard !matches.isEmpty else { return text }

    var output = ""
    var cursor = 0
    // Bytes of adjacent words in one charset are joined before decoding, since a character may
    // be split across two words.
    var pending = Data()
    var pendingCharset = ""

    func flush() {
      guard !pending.isEmpty else { return }
      output += string(from: pending, charset: pendingCharset)
      pending.removeAll()
    }

    for match in matches {
      let gap = source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
      // Whitespace between two encoded words is not part of the text.
      if !(cursor > 0 && !pending.isEmpty && gap.allSatisfy(\.isWhitespace)) {
        flush()
        output += gap
      }
      let charset = source.substring(with: match.range(at: 1))
        .split(separator: "*").first.map(String.init) ?? "utf-8"
      let encoding = source.substring(with: match.range(at: 2)).uppercased()
      let payload = source.substring(with: match.range(at: 3))
      guard let bytes = encoding == "B" ? base64(payload) : quotedPrintable(payload) else {
        flush()
        output += source.substring(with: match.range)
        cursor = match.range.location + match.range.length
        continue
      }
      if charset.lowercased() != pendingCharset.lowercased() { flush() }
      pendingCharset = charset
      pending.append(bytes)
      cursor = match.range.location + match.range.length
    }
    flush()
    output += source.substring(from: cursor)
    return output
  }

  private static func base64(_ payload: String) -> Data? {
    var padded = payload
    let remainder = padded.count % 4
    if remainder > 0 { padded += String(repeating: "=", count: 4 - remainder) }
    return Data(base64Encoded: padded)
  }

  private static func quotedPrintable(_ payload: String) -> Data? {
    var bytes = [UInt8]()
    var index = payload.utf8.startIndex
    let utf8 = payload.utf8
    while index < utf8.endIndex {
      let byte = utf8[index]
      if byte == UInt8(ascii: "_") {
        bytes.append(UInt8(ascii: " "))
      } else if byte == UInt8(ascii: "="),
        let high = utf8.index(index, offsetBy: 1, limitedBy: utf8.endIndex), high < utf8.endIndex,
        let low = utf8.index(index, offsetBy: 2, limitedBy: utf8.endIndex), low < utf8.endIndex,
        let value = UInt8(String(decoding: [utf8[high], utf8[low]], as: UTF8.self), radix: 16)
      {
        bytes.append(value)
        index = low
      } else {
        bytes.append(byte)
      }
      index = utf8.index(after: index)
    }
    return Data(bytes)
  }

  private static func string(from data: Data, charset: String) -> String {
    let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
    if cfEncoding != kCFStringEncodingInvalidId {
      let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
      if let text = String(data: data, encoding: encoding) { return text }
    }
    return String(decoding: data, as: UTF8.self)
  }
}

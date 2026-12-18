import SwiftUI

/// One conversation: who, when, the subject, and one line that says the most pressing thing about
/// it, a drafted reply first.
struct ThreadRow: View {
  let row: ThreadSummary
  let folder: Folder
  var showMailbox = false

  private var unread: Bool { row.unread > 0 && folder == .inbox }
  private var drafted: Bool { row.hasDraft == true && folder == .inbox }
  private var name: String {
    folder == .sent ? Addresses.displayName(header: nil, address: row.recipient) : row.senderName
  }

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Avatar(name: name, waiting: drafted)
        .padding(.top, 2)
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 8) {
          Text(name)
            .font(.system(size: 16, weight: unread ? .semibold : .medium))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
          if row.count > 1 {
            Text("\(row.count)")
              .font(.system(size: 13))
              .foregroundStyle(Palette.faint)
          }
          Spacer(minLength: 4)
          if unread {
            Circle().fill(Palette.blue).frame(width: 8, height: 8)
          }
          Text(When.short(row.sentAt))
            .font(.system(size: 13))
            .foregroundStyle(Palette.faint)
        }
        Text(row.subject.isEmpty ? String(localized: "(No subject)") : row.subject)
          .font(.system(size: 15))
          .foregroundStyle(unread ? Palette.ink : Palette.text)
          .lineLimit(1)
        HStack(spacing: 6) {
          if drafted {
            Label {
              Text("Reply drafted")
            } icon: {
              Image(systemName: "sparkle").foregroundStyle(Palette.orange)
            }
            .labelStyle(.titleAndIcon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Palette.orangeText)
            .fixedSize()
          }
          Text(row.preview)
            .font(.system(size: 13))
            .foregroundStyle(Palette.secondary)
            .lineLimit(1)
          Spacer(minLength: 0)
          if showMailbox {
            Pill(text: "\(row.mailbox.split(separator: "@").first ?? "")@")
          }
        }
        .padding(.top, 1)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 9)
    .accessibilityElement(children: .combine)
  }
}

import SwiftUI

/// Shows the request bar over the tab bar while replies wait for you.
struct RequestBarAccessory: ViewModifier {
  let shown: Bool

  func body(content: Content) -> some View {
    if #available(iOS 26.1, *) {
      content.tabViewBottomAccessory(isEnabled: shown) { RequestBar() }
    } else {
      content
    }
  }
}

/// The replies the agent drafted and you have not sent: who they answer, and one tap to review
/// the first. Small once the tab bar is minimized.
struct RequestBar: View {
  @Environment(AppModel.self) private var app
  @Environment(\.tabViewBottomAccessoryPlacement) private var placement

  var body: some View {
    let items = app.pendingReplies
    let inline = placement == .inline
    Button {
      if let first = items.first { app.reviewing = DraftRef(mailbox: first.mailbox, draft: first.id) }
    } label: {
      HStack(spacing: 10) {
        WaitingDot(size: 9)
        if !inline {
          HStack(spacing: -10) {
            ForEach(items.prefix(3)) { draft in
              Avatar(name: app.recipientName(of: draft), size: 30)
                .overlay(Circle().strokeBorder(Palette.page, lineWidth: 2))
            }
          }
        }
        VStack(alignment: .leading, spacing: 0) {
          Text("\(items.count) replies waiting for you")
            .font(.system(size: inline ? 14 : 15, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
          if !inline {
            Text(items.prefix(3).map { app.recipientName(of: $0) }.joined(separator: " · "))
              .font(.system(size: 13))
              .foregroundStyle(Palette.secondary)
              .lineLimit(1)
          }
        }
        Spacer(minLength: 4)
        if !inline {
          Text("Review")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.blue)
        }
      }
      .padding(.leading, inline ? 10 : 14)
      .padding(.trailing, inline ? 12 : 18)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .overlay {
      Capsule(style: .continuous).strokeBorder(Palette.orangeRing, lineWidth: 1).allowsHitTesting(false)
    }
  }
}

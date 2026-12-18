import SwiftUI

/// A neutral circle with initials; an orange dot on its corner when a reply waits for you.
struct Avatar: View {
  var name: String
  var size: CGFloat = 40
  var waiting = false

  var body: some View {
    Text(Addresses.initials(name))
      .font(.system(size: size * 0.35, weight: .semibold))
      .foregroundStyle(Palette.avatarText)
      .frame(width: size, height: size)
      .background(Palette.avatar, in: Circle())
      .overlay(alignment: .topTrailing) {
        if waiting { WaitingDot(size: size * 0.3).offset(x: 1, y: -1) }
      }
      .accessibilityHidden(true)
  }
}

/// Fox orange with a soft halo: something waits for you.
struct WaitingDot: View {
  var size: CGFloat = 12

  var body: some View {
    Circle()
      .fill(Palette.orange)
      .frame(width: size, height: size)
      .overlay(Circle().strokeBorder(Palette.page, lineWidth: 2))
      .background(Circle().fill(Palette.orange.opacity(0.18)).padding(-3))
  }
}

/// A small gray label such as the mailbox a row came to.
struct Pill: View {
  var text: String

  var body: some View {
    Text(text)
      .font(.system(size: 12))
      .foregroundStyle(Palette.secondary)
      .lineLimit(1)
      .padding(.horizontal, 7)
      .frame(height: 20)
      .background(Palette.sunken, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.line, lineWidth: 0.5))
  }
}

/// A filter chip: outlined, filled gray once chosen.
struct Chip: View {
  var title: LocalizedStringKey
  var count: Int? = nil
  var selected: Bool
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        Text(title)
        if let count, count > 0 {
          Text("\(count)").foregroundStyle(Palette.orangeText).fontWeight(.semibold)
        }
      }
      .font(.system(size: 14, weight: selected ? .semibold : .regular))
      .foregroundStyle(selected ? Palette.ink : Palette.text)
      .padding(.horizontal, 13)
      .frame(height: 32)
      .background(selected ? Palette.pressed : .clear, in: Capsule())
      .overlay(Capsule().strokeBorder(selected ? .clear : Palette.strongLine, lineWidth: 0.5))
    }
    .buttonStyle(.plain)
  }
}

/// The main action: control blue, light tint, never a solid block.
struct TintedButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 15, weight: .semibold))
      .foregroundStyle(Palette.blue)
      .padding(.horizontal, 16)
      .frame(minHeight: 44)
      .background(Palette.blueTint.opacity(configuration.isPressed ? 1.6 : 1), in: Capsule())
      .opacity(isEnabled ? 1 : 0.45)
  }
}

/// A plain outlined button beside the main one.
struct OutlineButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 15, weight: .semibold))
      .foregroundStyle(Palette.ink)
      .padding(.horizontal, 16)
      .frame(minHeight: 44)
      .background(configuration.isPressed ? Palette.pressed : Palette.card, in: Capsule())
      .overlay(Capsule().strokeBorder(Palette.strongLine, lineWidth: 0.5))
  }
}

/// The soft square switch, blue when on, white thumb.
struct SoftSwitch: View {
  @Binding var isOn: Bool

  var body: some View {
    let track = RoundedRectangle(cornerRadius: 8, style: .continuous)
    Button {
      withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { isOn.toggle() }
    } label: {
      track
        .fill(isOn ? Palette.switchOn : Palette.switchOff)
        .frame(width: 42, height: 26)
        .overlay(alignment: isOn ? .trailing : .leading) {
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(.white)
            .frame(width: 20, height: 20)
            .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
            .padding(3)
        }
    }
    .buttonStyle(.plain)
    .sensoryFeedback(.selection, trigger: isOn)
    .accessibilityRepresentation { Toggle("", isOn: $isOn) }
  }
}

/// A capsule of the system glass with a thin orange ring: what waits for you.
struct WaitingGlass: ViewModifier {
  var radius: CGFloat

  func body(content: Content) -> some View {
    content
      .glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: radius, style: .continuous)
          .strokeBorder(Palette.orangeRing, lineWidth: 1)
          .allowsHitTesting(false))
  }
}

extension View {
  func waitingGlass(radius: CGFloat = 28) -> some View { modifier(WaitingGlass(radius: radius)) }

  /// A row of a grouped list, on a white card with a hairline.
  func cardBackground(radius: CGFloat = 22) -> some View {
    background(Palette.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.line, lineWidth: 0.5))
  }
}

/// An error line in the failure color, with its icon.
struct ErrorLine: View {
  var message: String

  var body: some View {
    Label {
      Text(message).foregroundStyle(Palette.text)
    } icon: {
      Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Palette.red)
    }
    .font(.system(size: 14))
  }
}

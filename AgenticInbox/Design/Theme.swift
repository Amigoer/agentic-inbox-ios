import SwiftUI
import UIKit

/// The palette: neutral surfaces and ink, color only for state. Control blue is for choices and
/// the main action, fox orange for what waits on you, green for done.
enum Palette {
  static let page = dynamic(0xFFFFFF, 0x141416)
  static let grouped = dynamic(0xF6F6F7, 0x141416)
  static let card = dynamic(0xFFFFFF, 0x212124)
  static let sunken = dynamic(0xF4F4F5, 0x1C1C1F)
  static let pressed = dynamic(0xEDEDEF, 0x2A2A2E)
  static let ink = dynamic(0x1F1F1F, 0xF2F2F3)
  static let text = dynamic(0x2B2B2B, 0xDEDEE0)
  static let secondary = dynamic(0x5C5C5C, 0xA1A1A6)
  static let faint = dynamic(0x9A9A9A, 0x6E6E73)
  static let line = dynamic(0x000000, 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.08)
  static let strongLine = dynamic(0x000000, 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.12)
  static let blue = dynamic(0x0060E2, 0x4D9BFF)
  static let blueTint = dynamic(0x0060E2, 0x4D9BFF, lightAlpha: 0.09, darkAlpha: 0.15)
  static let orange = Color(hex: 0xF2581B)
  static let orangeText = dynamic(0xD9480F, 0xFF7A45)
  static let orangeRing = dynamic(0xF2581B, 0xF2581B, lightAlpha: 0.38, darkAlpha: 0.5)
  static let green = dynamic(0x1F9D55, 0x3CC47A)
  static let red = dynamic(0xD93B30, 0xFF6B61)
  static let switchOn = dynamic(0x3C85E9, 0x4D8DFF)
  static let switchOff = dynamic(0xD5DAE1, 0x3A424D)
  static let avatar = dynamic(0xEEEEF0, 0x2C2C30)
  static let avatarText = dynamic(0x3A3A3C, 0xD8D8DC)

  private static func dynamic(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
    Color(
      uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: darkAlpha) : UIColor(hex: light, alpha: lightAlpha)
      })
  }
}

extension UIColor {
  convenience init(hex: UInt32, alpha: CGFloat = 1) {
    self.init(
      red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
  }
}

extension Color {
  init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

/// Dates as a mail list says them: the time today, "Yesterday", the weekday this week, else the date.
enum When {
  static func short(_ date: Date, now: Date = .now) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
    if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
    if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day,
      days < 7
    {
      return date.formatted(.dateTime.weekday(.wide))
    }
    if calendar.isDate(date, equalTo: now, toGranularity: .year) {
      return date.formatted(.dateTime.month(.abbreviated).day())
    }
    return date.formatted(date: .numeric, time: .omitted)
  }

  /// The section a row falls in.
  static func section(_ date: Date, now: Date = .now) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return String(localized: "Today") }
    if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
    if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day,
      days < 7
    {
      return String(localized: "This week")
    }
    if calendar.isDate(date, equalTo: now, toGranularity: .month) { return String(localized: "This month") }
    return date.formatted(.dateTime.year().month(.wide))
  }

  static func full(_ date: Date) -> String {
    date.formatted(date: .abbreviated, time: .shortened)
  }
}

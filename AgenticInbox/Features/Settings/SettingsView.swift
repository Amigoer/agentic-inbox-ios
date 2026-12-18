import SwiftUI

/// The server and its token, the mailboxes to look at, and this iPhone's lock and notifications.
struct SettingsView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openURL) private var openURL
  @State private var confirmingDisconnect = false

  var body: some View {
    @Bindable var app = app
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        server
        footnote("The service token is kept in this iPhone's Keychain. Your mail stays on your own Worker; the app keeps nothing.")

        groupTitle("Mailboxes")
        VStack(spacing: 0) {
          mailboxRow(nil, title: String(localized: "All mailboxes"), subtitle: nil, icon: "tray.2", count: allUnread)
          ForEach(app.mailboxes) { box in
            Divider().overlay(Palette.strongLine).padding(.leading, 56)
            mailboxRow(box.address, title: box.address, subtitle: draftLine(box.address), icon: "at", count: nil)
          }
        }
        .cardBackground()
        .padding(.horizontal, 16)

        groupTitle("Agent")
        VStack(alignment: .leading, spacing: 8) {
          capability("Drafts replies with its reasons", on: app.config?.capabilities?.draftNotes == true)
          capability("Rewrites a draft when you ask", on: app.config?.canRevise == true)
          capability("Tells this iPhone about new mail", on: app.config?.canPush == true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .padding(.horizontal, 16)
        footnote("The agent only drafts. Every message leaves when you tap Send on this iPhone.")

        groupTitle("This iPhone")
        VStack(spacing: 0) {
          HStack(spacing: 12) {
            icon("faceid")
            Text("Unlock with Face ID").font(.system(size: 16)).foregroundStyle(Palette.ink)
            Spacer()
            SoftSwitch(isOn: $app.lockEnabled)
          }
          .padding(.horizontal, 14)
          .frame(minHeight: 52)
          Divider().overlay(Palette.strongLine).padding(.leading, 56)
          Button {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
          } label: {
            HStack(spacing: 12) {
              icon("bell")
              Text("Notifications").font(.system(size: 16)).foregroundStyle(Palette.ink)
              Spacer()
              Text(notificationState).font(.system(size: 15)).foregroundStyle(Palette.secondary)
              Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.faint)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
        .cardBackground()
        .padding(.horizontal, 16)

        Button(role: .destructive) {
          confirmingDisconnect = true
        } label: {
          Text("Disconnect this iPhone")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Palette.red)
            .frame(maxWidth: .infinity, minHeight: 52)
            .cardBackground()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 28)
        .confirmationDialog("Disconnect this iPhone?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
          Button("Disconnect", role: .destructive) { Task { await app.disconnect() } }
        } message: {
          Text("The token is removed from this iPhone. Your mail stays on the server.")
        }

        Text(version)
          .font(.system(size: 12))
          .foregroundStyle(Palette.faint)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 24)
      }
    }
    .background(Palette.grouped)
    .navigationTitle("Mailboxes and settings")
    .toolbarTitleDisplayMode(.inline)
  }

  // MARK: Parts

  private var server: some View {
    HStack(spacing: 12) {
      Image(systemName: "cloud")
        .font(.system(size: 20))
        .foregroundStyle(Palette.ink)
        .frame(width: 44, height: 44)
        .background(Palette.sunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      VStack(alignment: .leading, spacing: 2) {
        Text(app.api?.credentials.server.host() ?? "")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(Palette.ink)
        HStack(spacing: 6) {
          Circle().fill(app.config == nil ? Palette.red : Palette.green).frame(width: 8, height: 8)
          Text(app.config == nil ? String(localized: "Not reached") : String(localized: "Connected · Cloudflare Access"))
            .font(.system(size: 13))
            .foregroundStyle(Palette.secondary)
        }
      }
      Spacer()
    }
    .padding(14)
    .cardBackground()
    .padding(.horizontal, 16)
    .padding(.top, 8)
  }

  private var allUnread: Int? {
    app.scope == nil ? app.unreadCount : nil
  }

  private func draftLine(_ mailbox: String) -> String? {
    let count = app.drafts.filter { $0.mailbox == mailbox && $0.inReplyTo != nil }.count
    return count > 0 ? String(localized: "\(count) replies waiting for you") : nil
  }

  private func mailboxRow(_ mailbox: String?, title: String, subtitle: String?, icon name: String, count: Int?) -> some View {
    Button {
      Task { await app.setScope(mailbox) }
    } label: {
      HStack(spacing: 12) {
        icon(name)
        VStack(alignment: .leading, spacing: 1) {
          Text(title).font(.system(size: 16)).foregroundStyle(Palette.ink).lineLimit(1)
          if let subtitle {
            Text(subtitle).font(.system(size: 13)).foregroundStyle(Palette.orangeText)
          }
        }
        Spacer()
        if let count, count > 0 {
          Text("\(count)").font(.system(size: 15)).foregroundStyle(Palette.secondary)
        }
        if app.scope == mailbox {
          Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.blue)
        }
      }
      .padding(.horizontal, 14)
      .frame(minHeight: 52)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private func icon(_ name: String) -> some View {
    Image(systemName: name)
      .font(.system(size: 15))
      .foregroundStyle(Palette.secondary)
      .frame(width: 30, height: 30)
      .background(Palette.sunken, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
  }

  private func capability(_ title: LocalizedStringKey, on: Bool) -> some View {
    Label {
      Text(title).foregroundStyle(on ? Palette.ink : Palette.faint)
    } icon: {
      Image(systemName: on ? "checkmark.circle.fill" : "minus.circle")
        .foregroundStyle(on ? Palette.green : Palette.faint)
    }
    .font(.system(size: 15))
  }

  private func groupTitle(_ title: LocalizedStringKey) -> some View {
    Text(title)
      .font(.system(size: 13, weight: .medium))
      .foregroundStyle(Palette.secondary)
      .padding(.horizontal, 36)
      .padding(.top, 22)
      .padding(.bottom, 6)
  }

  private func footnote(_ text: LocalizedStringKey) -> some View {
    Text(text)
      .font(.system(size: 13))
      .foregroundStyle(Palette.secondary)
      .padding(.horizontal, 36)
      .padding(.top, 8)
  }

  private var notificationState: String {
    guard app.config?.canPush == true else { return String(localized: "Not on this server") }
    switch app.notificationsAllowed {
    case true?: return String(localized: "On")
    case false?: return String(localized: "Off")
    case nil: return ""
    }
  }

  private var version: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String ?? ""
    let build = info?["CFBundleVersion"] as? String ?? ""
    return "Agentic Inbox \(short) (\(build))"
  }
}

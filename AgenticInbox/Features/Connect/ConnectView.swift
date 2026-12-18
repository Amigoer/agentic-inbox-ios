import SwiftUI

/// First run: the address of your Agentic Inbox and the Cloudflare Access service token that lets
/// this app through. Nothing is kept until the server answers with both.
struct ConnectView: View {
  @Environment(AppModel.self) private var app
  @State private var server = ""
  @State private var clientId = ""
  @State private var clientSecret = ""
  @State private var connecting = false
  @State private var failure: String?
  @FocusState private var focus: Field?

  enum Field { case server, clientId, clientSecret }

  private var credentials: Credentials? {
    guard let url = Credentials.serverURL(from: server) else { return nil }
    let id = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
    let secret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !id.isEmpty, !secret.isEmpty else { return nil }
    return Credentials(server: url, clientId: id, clientSecret: secret)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Image(systemName: "tray.and.arrow.down")
          .font(.system(size: 30, weight: .regular))
          .foregroundStyle(Palette.ink)
          .frame(width: 64, height: 64)
          .background(Palette.sunken, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
          .padding(.top, 40)
        Text("Connect your inbox")
          .font(.system(size: 28, weight: .semibold))
          .foregroundStyle(Palette.ink)
          .padding(.top, 20)
        Text("Your own Agentic Inbox on Cloudflare: read your mail, review what the agent drafted and send it from your domain.")
          .font(.system(size: 16))
          .foregroundStyle(Palette.secondary)
          .padding(.top, 8)

        VStack(spacing: 0) {
          input("Server", text: $server, prompt: "mail.example.com", field: .server, secure: false)
          Divider().overlay(Palette.strongLine).padding(.leading, 16)
          input("Client ID", text: $clientId, prompt: "…access", field: .clientId, secure: false)
          Divider().overlay(Palette.strongLine).padding(.leading, 16)
          input("Client Secret", text: $clientSecret, prompt: "", field: .clientSecret, secure: true)
        }
        .cardBackground()
        .padding(.top, 28)

        Text("In Cloudflare Zero Trust, create a service token and allow it in the Access application that guards your inbox with a Service Auth policy. The token is kept in this iPhone's Keychain.")
          .font(.system(size: 13))
          .foregroundStyle(Palette.secondary)
          .padding(.horizontal, 4)
          .padding(.top, 10)

        if let failure { ErrorLine(message: failure).padding(.top, 16) }

        Button {
          Task { await connect() }
        } label: {
          HStack {
            if connecting { ProgressView() }
            Text(connecting ? "Connecting…" : "Connect")
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(TintedButtonStyle())
        .disabled(credentials == nil || connecting)
        .padding(.top, 24)
      }
      .padding(.horizontal, 24)
    }
    .background(Palette.page)
    .scrollDismissesKeyboard(.interactively)
  }

  private func input(_ label: LocalizedStringKey, text: Binding<String>, prompt: String, field: Field, secure: Bool) -> some View {
    HStack(spacing: 12) {
      Text(label)
        .font(.system(size: 15))
        .foregroundStyle(Palette.ink)
        .frame(width: 104, alignment: .leading)
      Group {
        if secure {
          SecureField(prompt, text: text)
        } else {
          TextField(prompt, text: text)
            .keyboardType(field == .server ? .URL : .asciiCapable)
        }
      }
      .font(.system(size: 15))
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      .focused($focus, equals: field)
      .submitLabel(field == .clientSecret ? .go : .next)
      .onSubmit {
        switch field {
        case .server: focus = .clientId
        case .clientId: focus = .clientSecret
        case .clientSecret: Task { await connect() }
        }
      }
    }
    .padding(.horizontal, 16)
    .frame(minHeight: 52)
  }

  private func connect() async {
    guard let credentials, !connecting else { return }
    focus = nil
    connecting = true
    defer { connecting = false }
    do {
      try await app.connect(credentials)
      failure = nil
    } catch {
      failure = error.localizedDescription
    }
  }
}

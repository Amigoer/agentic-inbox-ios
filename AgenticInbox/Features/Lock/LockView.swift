import LocalAuthentication
import SwiftUI

/// Covers the mail until Face ID (or the passcode) says it is you.
struct LockView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.scenePhase) private var scenePhase
  @State private var failed = false

  var body: some View {
    ZStack {
      Palette.page.ignoresSafeArea()
      VStack(spacing: 16) {
        Image(systemName: "lock.fill")
          .font(.system(size: 34))
          .foregroundStyle(Palette.secondary)
        Text("Inbox is locked")
          .font(.system(size: 20, weight: .semibold))
          .foregroundStyle(Palette.ink)
        Button("Unlock") { Task { await unlock() } }
          .buttonStyle(TintedButtonStyle())
        if failed {
          Text("Not unlocked. Try again.")
            .font(.system(size: 13))
            .foregroundStyle(Palette.secondary)
        }
      }
    }
    .task(id: scenePhase) {
      if scenePhase == .active { await unlock() }
    }
  }

  private func unlock() async {
    let context = LAContext()
    var error: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
      // No passcode on the device: nothing to unlock with.
      app.locked = false
      return
    }
    do {
      let ok = try await context.evaluatePolicy(
        .deviceOwnerAuthentication, localizedReason: String(localized: "Unlock your mail"))
      if ok {
        app.locked = false
        await app.refreshAll()
      }
    } catch {
      failed = true
    }
  }
}

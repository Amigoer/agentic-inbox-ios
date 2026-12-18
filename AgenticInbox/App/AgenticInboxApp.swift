import SwiftUI
import UIKit
import UserNotifications

@main
struct AgenticInboxApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @State private var app = AppModel()
  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(app)
        .task {
          delegate.app = app
          await app.start()
        }
        .onChange(of: scenePhase) { _, phase in
          // Locks on leaving, so the app switcher and the next open show nothing.
          if phase == .background, app.lockEnabled, app.phase == .ready { app.locked = true }
          if phase == .active, app.phase == .ready, !app.locked { Task { await app.refreshAll() } }
        }
    }
  }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  var app: AppModel?

  func application(
    _ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return true
  }

  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    Task { await app?.didRegister(deviceToken: deviceToken) }
  }

  func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    app?.notificationsAllowed = false
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    await MainActor.run { _ = Task { await self.app?.refreshAll() } }
    return [.banner, .sound, .list]
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
    let info = response.notification.request.content.userInfo
    let payload = info.reduce(into: [String: String]()) { result, pair in
      if let key = pair.key as? String, let value = pair.value as? String { result[key] = value }
    }
    await MainActor.run { self.app?.open(notification: payload) }
  }
}

/// Setup until the app is connected; the tabs after; Face ID over them while locked.
struct RootView: View {
  @Environment(AppModel.self) private var app

  var body: some View {
    @Bindable var app = app
    Group {
      switch app.phase {
      case .starting: Palette.page.ignoresSafeArea()
      case .setup: ConnectView()
      case .ready: MainTabs()
      }
    }
    .overlay {
      if app.locked { LockView().transition(.opacity) }
    }
    .animation(.easeOut(duration: 0.2), value: app.locked)
    .tint(Palette.blue)
  }
}

/// Inbox, Drafts and Sent, and Compose as the separate round button that never stays chosen.
struct MainTabs: View {
  @Environment(AppModel.self) private var app
  @State private var previous: AppTab = .inbox

  var body: some View {
    @Bindable var app = app
    TabView(selection: $app.tab) {
      SwiftUI.Tab(value: AppTab.inbox) {
        NavigationStack(path: $app.inboxPath) {
          FolderView(folder: .inbox, path: $app.inboxPath)
            .navigationDestination(for: ThreadRef.self) { ThreadView(ref: $0) }
        }
      } label: {
        Label("Inbox", systemImage: "tray")
      }
      SwiftUI.Tab(value: AppTab.drafts) {
        NavigationStack { DraftsView() }
      } label: {
        Label("Drafts", systemImage: "pencil.line")
      }
      SwiftUI.Tab(value: AppTab.sent) {
        NavigationStack(path: $app.sentPath) {
          FolderView(folder: .sent, path: $app.sentPath)
            .navigationDestination(for: ThreadRef.self) { ThreadView(ref: $0) }
        }
      } label: {
        Label("Sent", systemImage: "paperplane")
      }
      SwiftUI.Tab(value: AppTab.compose, role: Self.roundButton) {
        Color.clear
      } label: {
        Label("New message", systemImage: "square.and.pencil")
      }
    }
    .tabBarMinimizeBehavior(.onScrollDown)
    .modifier(RequestBarAccessory(shown: !app.pendingReplies.isEmpty))
    .onChange(of: app.tab) { old, new in
      if new == .compose {
        // Compose opens a sheet; the tab bar goes back to where it was on the next turn.
        let mailbox = app.scope ?? app.defaultSender
        app.composing = ComposeRequest(mailbox: mailbox)
        DispatchQueue.main.async { app.tab = old }
      }
    }
    .sheet(item: $app.reviewing) { ref in
      DraftReviewView(ref: ref)
    }
    .sheet(item: $app.composing) { request in
      ComposeView(request: request)
    }
  }

  /// The role that sets New message apart as the round button beside the bar: iOS 27 has a
  /// role for it, and iOS 26 does the same for a search tab.
  private static var roundButton: TabRole {
    #if compiler(>=6.4)
      if #available(iOS 27.0, *) { return .prominent }
    #endif
    return .search
  }
}

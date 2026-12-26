import CloudKit
import SwiftUI
import UIKit

@main
struct BeanieApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    init() {
        Quick.log = { Store.live.quickLog($0) }
        Quick.openFeed = { Store.live.wantsFeed = true }
    }

    var body: some Scene {
        WindowGroup {
            RootView().environment(Store.live)
        }
    }
}

extension Store {
    /// The app's one store. SwiftUI puts its own object in `UIApplication.shared.delegate`, so the
    /// scene delegate can't reach it through there.
    static let live: Store = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-sample") { return .sample() }
        #endif
        // Unit tests make their own stores; the app hosting them must not touch the real log.
        return Store(inMemory: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil)
    }()
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        application.registerForRemoteNotifications()
        let title = UIFont.preferredFont(forTextStyle: .largeTitle).fontDescriptor
        if let rounded = title.withDesign(.rounded)?.withSymbolicTraits(.traitBold) {
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFont(descriptor: rounded, size: 0), .foregroundColor: UIColor.ink]
        }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

/// Receives invite links, whether they open the app or find it already running.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let invite = options.cloudKitShareMetadata { accept(invite) }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        accept(metadata)
    }

    private func accept(_ invite: CKShare.Metadata) {
        Task { await Store.live.accept(invite) }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var store = store
        Group {
            if store.cannotOpen {
                ContentUnavailableView("Couldn’t open the log", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text("Your entries are still here. Make sure this \(Store.device) has free storage, then close and reopen the app."))
            } else if let joining = store.joining {
                WaitingView(message: "Opening \(joining.title)", giveUp: "Not now") { store.stopJoining() }
            } else if store.isCheckingCloud {
                WaitingView(message: "Looking for your log in iCloud", giveUp: "Start a new log") { store.stopChecking() }
            } else if store.baby == nil {
                WelcomeView()
            } else if store.myName.isEmpty, store.isAskingAccount {
                WaitingView(message: "Opening \(store.logTitle)", giveUp: "Enter my name") { store.isAskingAccount = false }
            } else if store.myName.isEmpty {
                NameView()
            } else {
                HomeView()
            }
        }
        .fontDesign(.rounded)
        .foregroundStyle(.ink)
        .alert("Something went wrong", isPresented: Binding { store.problem != nil } set: { if !$0 { store.problem = nil } }) {
            Button("OK") {}
        } message: {
            Text(store.problem ?? "")
        }
    }
}

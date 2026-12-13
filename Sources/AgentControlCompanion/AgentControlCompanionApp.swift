#if os(iOS)
import SwiftUI

@main
struct AgentControlCompanionApp: App {
    init() {
        CompanionInstallState.resetKeychainAfterFreshInstallIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

private enum CompanionInstallState {
    private static let didResetKeychainAfterInstallKey = "companion.install.didResetKeychainAfterInstall.v1"

    static func resetKeychainAfterFreshInstallIfNeeded(
        defaults: UserDefaults = .standard,
        credentialStore: CompanionCredentialStore = CompanionCredentialStore()
    ) {
        guard !defaults.bool(forKey: didResetKeychainAfterInstallKey) else { return }
        credentialStore.clear()
        defaults.set(true, forKey: didResetKeychainAfterInstallKey)
    }
}
#endif

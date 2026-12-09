import AccountKit
import AppConfigKit
import BillingKit
import DataKit
import ShellKit
import SwiftUI
import UXKit

/// One container for the services the app already builds. It is passed explicitly
/// to screens that need more than one of them, instead of adding a new property to
/// every view.
@MainActor
struct AppEnvironment {
    let config: AppConfig
    let account: AccountService
    let billing: BillingService
    let store: LocalStore?
    let sync: SyncEngine?
    let router: Router
    let network: NetworkMonitor
}

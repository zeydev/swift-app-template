import Foundation

#if canImport(WidgetKit)
import WidgetKit
#endif

public extension Bundle {
    /// The App Group named in Info.plist. Both the app and the widget extension
    /// carry the same value, because each bundle is a separate process.
    var appGroupID: String? {
        object(forInfoDictionaryKey: "AppGroupID") as? String
    }
}

/// The app side of the widget: write the snapshot, then ask WidgetKit to reload.
///
/// Call it after any change the widget should reflect. A widget cannot fetch on
/// its own, so this is the only thing that keeps it current while the app runs.
public enum WidgetBridge {
    /// Throws `SharedStoreError.missingAppGroup` when the App Group is not
    /// configured, which is a setup mistake worth failing loudly in debug.
    public static func publish(_ snapshot: WidgetSnapshot, appGroup: String?) throws {
        guard let store = SharedStore(appGroup: appGroup) else {
            throw SharedStoreError.missingAppGroup
        }
        try store.write(snapshot)
        reload()
    }

    public static func clear(appGroup: String?) {
        SharedStore(appGroup: appGroup)?.clear()
        reload()
    }

    private static func reload() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}

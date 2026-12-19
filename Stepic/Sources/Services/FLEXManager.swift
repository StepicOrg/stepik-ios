import Foundation

#if DEBUG
import FLEX
#endif

enum FLEXManager {
    static func setup() {
        #if DEBUG
        FLEX.FLEXManager.shared.isNetworkDebuggingEnabled = true

        if LaunchArguments.flexShowExplorerOnLaunch {
            FLEX.FLEXManager.shared.showExplorer()
        }
        #endif
    }

    static func toggleExplorer() {
        #if DEBUG
        FLEX.FLEXManager.shared.toggleExplorer()
        #endif
    }

    static func makeMenuViewController() -> UIViewController? {
        #if DEBUG
        return FLEX.FLEXGlobalsViewController()
        #else
        return nil
        #endif
    }
}

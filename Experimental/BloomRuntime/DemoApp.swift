import SwiftUI

// Purpose-built app target. Only this file and the shared BloomRuntime view are linked.
@main struct BloomRuntimeDemo: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                BloomRuntimeView()
                    .tint(.purple)
            }
        }
    }
}

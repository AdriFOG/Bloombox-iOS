// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import NikaidoKit

@main
struct NikaidoStudioDemoApp: App {
    var body: some Scene {
        WindowGroup {
            NikaidoStudioView()
                .preferredColorScheme(.dark)
        }
    }
}

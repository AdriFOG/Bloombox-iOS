// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import NikaidoKit

@main
struct NikaidoStudioDemoApp: App {
    @StateObject private var provider = NikaidoDemoProvider()

    var body: some Scene {
        WindowGroup {
            NikaidoStudioView(bridge: provider.bridge)
                .preferredColorScheme(.dark)
        }
    }
}

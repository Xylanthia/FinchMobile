import SwiftUI

struct RootTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            // OSINT + cyber intel (identity, address/county records, plate, cyber, web3, network).
            EngageView()
                .tabItem { Label("Engage", systemImage: "magnifyingglass") }

            VaultView()
                .tabItem { Label("Vault", systemImage: "lock.doc") }

            CommandHubView()
                .tabItem { Label("Command", systemImage: "square.grid.2x2") }
        }
        .background(FinchTheme.background.ignoresSafeArea())
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive {
                app.vaultManager.wipeKeyOnBackground()
            }
        }
    }
}

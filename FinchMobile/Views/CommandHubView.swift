import SwiftUI

struct CommandHubView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            List {
                Section("Working") {
                    NavigationLink("Settings") { SettingsView() }
                    NavigationLink("Forensic log") { ForensicReplayView() }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FinchTheme.background)
            .navigationTitle("COMMAND")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

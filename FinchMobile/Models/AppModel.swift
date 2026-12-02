import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    var engageQuery: String = ""
    var selectedPipeline: PipelineKind = .auto
    var reportContainer = ReportContainer()
    var isEngaging: Bool = false
    var statusMessage: String = ""
    var showPersistSheet: Bool = false

    let glassPipeline = GlassFabricPipeline()
    let vaultManager = VaultManager()
    let settings = SettingsStore()
    let osintEngine = OsintEngine()
    var caseSeeds: [CaseSeed] = []
    var lastKind: PipelineKind = .auto

    let consent = ConsentGate()
    let forensic = ForensicLogger()

    init() {
        forensic.record(category: "system", summary: "Finch Mobile 3.2 (build 54 — OSINT + cyber intel) boot")
    }

    func clearEphemeral() {
        reportContainer.clear()
        glassPipeline.reset()
        osintEngine.reset()
        caseSeeds = []
        lastKind = .auto
        statusMessage = ""
    }
}

@Observable
final class ReportContainer {
    var glassReport: GlassFabricReport?
    var osint: OsintReport?
    var title: String = ""
    var createdAt: Date = Date()

    var isEmpty: Bool {
        glassReport == nil && osint == nil
    }

    func clear() {
        glassReport = nil
        osint = nil
        title = ""
        createdAt = Date()
    }

    func encodeJSON() throws -> Data {
        let envelope = PersistEnvelope(
            title: title.isEmpty ? "Glass Fabric \(ISO8601DateFormatter().string(from: createdAt))" : title,
            createdAt: createdAt,
            glass: glassReport,
            osint: osint
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(envelope)
    }
}

struct PersistEnvelope: Codable {
    var title: String
    var createdAt: Date
    var glass: GlassFabricReport?
    var osint: OsintReport?
}

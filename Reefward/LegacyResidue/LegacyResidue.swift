import Foundation

struct LegacyResidueReport: Equatable, Sendable {
    struct SharedConfigHint: Equatable, Sendable, Identifiable {
        let id: String
        let host: AgentHost
        let path: String
        let manualCleanupSteps: String
    }

    let hasRemovablePiArtifacts: Bool
    let removablePiPaths: [String]
    let unrecognizedPiExtensionPath: String?
    let sharedConfigHints: [SharedConfigHint]

    var isEmpty: Bool {
        !hasRemovablePiArtifacts && removablePiPaths.isEmpty &&
            unrecognizedPiExtensionPath == nil && sharedConfigHints.isEmpty
    }
}

protocol LegacyResidueHandling: Sendable {
    func inspect(homeDirectory: URL) -> LegacyResidueReport
    func uninstallLegacyPiArtifacts(homeDirectory: URL) throws -> LegacyResidueReport
}

struct FileSystemLegacyResidueHandler: LegacyResidueHandling {
    enum Unavailable: LocalizedError {
        case notImplemented

        var errorDescription: String? { "当前构建尚未实现旧扩展卸载。请使用支持卸载的 Reefward 版本。" }
    }

    func inspect(homeDirectory: URL) -> LegacyResidueReport {
        LegacyResidueReport(
            hasRemovablePiArtifacts: false,
            removablePiPaths: [],
            unrecognizedPiExtensionPath: nil,
            sharedConfigHints: []
        )
    }

    func uninstallLegacyPiArtifacts(homeDirectory: URL) throws -> LegacyResidueReport {
        throw Unavailable.notImplemented
    }
}

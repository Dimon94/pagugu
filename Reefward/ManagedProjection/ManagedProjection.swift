import Foundation

struct TakeoverReplacedInstallation: Equatable, Sendable {
    let asFoundPath: String
    let affectedHosts: Set<AgentHost>
    let isSharedAgentsRoot: Bool
}

struct TakeoverPreview: Equatable, Sendable {
    let skillIdentity: SkillIdentity
    let displayName: String
    let upstreamCheckoutCanonicalPath: String
    let directorySlug: String
    let targetLevelsByHost: [AgentHost: ExposureLevel]
    let targetProjectionPathsByHost: [AgentHost: String]
    let replacedPersonalInstallations: [TakeoverReplacedInstallation]

    var touchesSharedAgentsRoot: Bool {
        replacedPersonalInstallations.contains(where: \.isSharedAgentsRoot)
    }
}

struct DesiredManagedSkill: Equatable, Sendable {
    let identity: SkillIdentity
    let upstreamCheckoutCanonicalPath: String
    let upstreamSkillCanonicalPath: String
    let directorySlug: String
    let levelsByHost: [AgentHost: ExposureLevel]
}

struct HostProjectionConflict: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        case unmanagedTargetExists
        case foreignManagedIdentity
        case upstreamMissing
        case invalidSlug
        case ioFailure(String)
    }

    let skillIdentity: SkillIdentity
    let host: AgentHost
    let targetPath: String
    let reason: Reason

    var recoverySuggestion: String {
        switch reason {
        case .unmanagedTargetExists:
            return "目标路径已有安装。请处理该安装后重试同步。"
        case .foreignManagedIdentity:
            return "目标路径属于其他受管技能。请处理同名冲突后重试同步。"
        case .upstreamMissing:
            return "上游目录未找到。请恢复该目录后重试同步。"
        case .invalidSlug:
            return "投影目录名无效。请使用有效目录名后重试同步。"
        case .ioFailure(let detail):
            return "同步失败。\(detail) 请检查目标路径与权限后重试。"
        }
    }
}

struct ReconciliationReport: Equatable, Sendable {
    let writeOperationsCount: Int
    let indexedCountByHost: [AgentHost: Int]
    let conflicts: [HostProjectionConflict]
}

protocol ProjectionReconciling: Sendable {
    func previewTakeover(
        entry: SkillDirectoryEntry,
        existingClaims: [VisibilityClaim],
        homeDirectory: URL
    ) throws -> TakeoverPreview

    func executeTakeover(
        preview: TakeoverPreview,
        desiredSkills: [DesiredManagedSkill],
        homeDirectory: URL
    ) throws -> ReconciliationReport

    func reconcile(
        desiredSkills: [DesiredManagedSkill],
        homeDirectory: URL
    ) throws -> ReconciliationReport
}

struct FileSystemProjectionReconciler: ProjectionReconciling {
    enum Unavailable: LocalizedError {
        case notImplemented

        var errorDescription: String? { "当前构建尚未实现受管投影。请使用支持受管投影的 Reefward 版本。" }
    }

    func previewTakeover(
        entry: SkillDirectoryEntry,
        existingClaims: [VisibilityClaim],
        homeDirectory: URL
    ) throws -> TakeoverPreview {
        throw Unavailable.notImplemented
    }

    func executeTakeover(
        preview: TakeoverPreview,
        desiredSkills: [DesiredManagedSkill],
        homeDirectory: URL
    ) throws -> ReconciliationReport {
        throw Unavailable.notImplemented
    }

    func reconcile(
        desiredSkills: [DesiredManagedSkill],
        homeDirectory: URL
    ) throws -> ReconciliationReport {
        throw Unavailable.notImplemented
    }
}

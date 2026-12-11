import Darwin
import Foundation

struct TakeoverReplacedInstallation: Equatable, Sendable {
    let asFoundPath: String
    let affectedHosts: Set<AgentHost>
    let confirmedSharedLink: ManagedSkillRecord.ConfirmedSharedLink?

    var isSharedAgentsRoot: Bool { confirmedSharedLink != nil }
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

    var confirmedSharedLinks: [ManagedSkillRecord.ConfirmedSharedLink] {
        replacedPersonalInstallations.compactMap(\.confirmedSharedLink)
    }
}

struct DesiredManagedSkill: Equatable, Sendable {
    let identity: SkillIdentity
    let upstreamCheckoutCanonicalPath: String
    let upstreamSkillCanonicalPath: String
    let directorySlug: String
    let levelsByHost: [AgentHost: ExposureLevel]
    let actualSourceKey: SkillSourceKey?
    let confirmedSharedLinks: [ManagedSkillRecord.ConfirmedSharedLink]
}

struct HostProjectionConflict: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        case unmanagedTargetExists
        case foreignManagedIdentity
        case upstreamMissing
        case upstreamSourceMismatch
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
        case .upstreamSourceMismatch:
            return "上游来源与接管记录不一致或无法确认。请恢复原来源后重试同步。"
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
    private enum TakeoverError: String, LocalizedError {
        case unresolvedSource = "无法确认技能的上游检出。请绑定有效来源或恢复上游后重试接管。"
        case invalidSlug = "投影目录名无效。请使用有效目录名后重试接管。"
        case changedConfirmation = "接管目标已变化。请重新查看接管预览并确认。"
        var errorDescription: String? { rawValue }
    }

    func previewTakeover(
        entry: SkillDirectoryEntry,
        existingClaims: [VisibilityClaim],
        homeDirectory: URL
    ) throws -> TakeoverPreview {
        let disk = ProjectionDisk(home: homeDirectory)
        guard let checkout = disk.upstreamCheckout(for: entry.id, skill: entry.canonicalPath) else {
            throw TakeoverError.unresolvedSource
        }
        let slug = (entry.canonicalPath as NSString).lastPathComponent
        guard ProjectionDisk.isValidSlug(slug) else { throw TakeoverError.invalidSlug }
        var levels = disk.roots.mapValues { _ in ExposureLevel.defaultManaged }
        for claim in existingClaims where levels[claim.host] != nil &&
            claim.skillSourceKey == entry.id.sourceKey.registryValue &&
            claim.repositoryRelativePath == entry.id.repositoryRelativePath {
            levels[claim.host] = claim.exposureLevel
        }
        let installations = try Set(entry.installations.filter {
            $0.scope == .personal && $0.projectionType == .symlink
        }.map(\.asFoundPath)).sorted().compactMap { path -> TakeoverReplacedInstallation? in
            guard let hosts = disk.personalHosts(for: path) else { return nil }
            if hosts.count > 1 {
                guard let link = try disk.sharedLink(at: path, pointingTo: entry.canonicalPath) else { return nil }
                return TakeoverReplacedInstallation(asFoundPath: path, affectedHosts: hosts, confirmedSharedLink: link)
            }
            guard try disk.pointsToUpstream(path, upstream: entry.canonicalPath) else { return nil }
            return TakeoverReplacedInstallation(asFoundPath: path, affectedHosts: hosts, confirmedSharedLink: nil)
        }
        return TakeoverPreview(
            skillIdentity: entry.id, displayName: entry.displayName,
            upstreamCheckoutCanonicalPath: checkout, directorySlug: slug, targetLevelsByHost: levels,
            targetProjectionPathsByHost: disk.roots.mapValues { $0.appendingPathComponent(slug).path },
            replacedPersonalInstallations: installations
        )
    }

    func executeTakeover(
        preview: TakeoverPreview,
        desiredSkills: [DesiredManagedSkill],
        homeDirectory: URL
    ) throws -> ReconciliationReport {
        var disk = ProjectionDisk(home: homeDirectory, checkoutPaths: desiredSkills.map(\.upstreamCheckoutCanonicalPath))
        guard let skill = desiredSkills.first(where: { $0.identity == preview.skillIdentity }),
              skill.directorySlug == preview.directorySlug,
              skill.upstreamCheckoutCanonicalPath == preview.upstreamCheckoutCanonicalPath,
              disk.roots.mapValues({ $0.appendingPathComponent(skill.directorySlug).path }) == preview.targetProjectionPathsByHost,
              disk.roots.keys.allSatisfy({ skill.levelsByHost[$0] == preview.targetLevelsByHost[$0] }) else {
            throw TakeoverError.changedConfirmation
        }
        let replacements = Set(preview.replacedPersonalInstallations.filter { !$0.isSharedAgentsRoot }.map(\.asFoundPath))
        return try disk.reconcile(desiredSkills, takeover: skill, replacing: replacements, sharedLinks: preview.confirmedSharedLinks)
    }

    func reconcile(desiredSkills: [DesiredManagedSkill], homeDirectory: URL) throws -> ReconciliationReport {
        var disk = ProjectionDisk(home: homeDirectory, checkoutPaths: desiredSkills.map(\.upstreamCheckoutCanonicalPath))
        return try disk.reconcile(desiredSkills)
    }
}

private struct ProjectionDisk {
    private static let indexName = ManagedOwnershipMarker.skillIndexDirectoryName
    private static let indexSkill = """
        ---
        name: reefward-skill-index
        description: 在当前宿主按需查找由 Reefward 管理的技能。
        ---
        打开同目录的 catalog.tsv，按名称和描述查找适合当前任务的技能。
        找到后读取 skill_md_path 指向的 SKILL.md，按其中的说明操作。
        """
    private static let implicitPolicy = "policy:\n  allow_implicit_invocation: false\n"
    private static let markerVersion = 1
    private enum Entry {
        case file(Data), link(String), directory([String: Entry])
    }
    private struct Blocked: Error { let reason: HostProjectionConflict.Reason }

    private let home: URL
    private let checkoutPaths: [String]
    let roots: [AgentHost: URL]
    private let fm = FileManager.default
    private var writes = 0

    init(home: URL, checkoutPaths: [String] = []) {
        self.home = home.standardizedFileURL
        self.checkoutPaths = checkoutPaths.map { Discovery.resolveCanonical($0).lowercased() }
        roots = Dictionary(uniqueKeysWithValues: HostProfiles.all.compactMap { profile in
            profile.verificationStatus.managedTargetRootRelativePath.map { (profile.host, home.standardizedFileURL.appendingPathComponent($0)) }
        })
    }

    static func isValidSlug(_ slug: String) -> Bool {
        !slug.isEmpty && slug != "." && slug != ".." && !slug.contains("/") && !slug.utf8.contains(0) &&
            slug.caseInsensitiveCompare(indexName) != .orderedSame
    }

    func upstreamCheckout(for identity: SkillIdentity, skill: String) -> String? {
        guard skill.hasPrefix("/"), skill == Discovery.resolveCanonical(skill),
              let checkout = Discovery.enclosingWorkTreeRoot(of: skill),
              skill == (checkout as NSString).appendingPathComponent(identity.repositoryRelativePath),
              fm.fileExists(atPath: (skill as NSString).appendingPathComponent("SKILL.md")) else { return nil }
        if case .localPath(let key) = identity.sourceKey, key != checkout { return nil }
        return checkout
    }

    func personalHosts(for path: String) -> Set<AgentHost>? {
        guard path.hasPrefix("/"), (path as NSString).standardizingPath == path else { return nil }
        let hosts = Set(HostProfiles.all.compactMap { profile in
            profile.personalRootRelativePaths.contains { path.hasPrefix(home.appendingPathComponent($0).path + "/") }
                ? profile.host : nil
        })
        return hosts.isDisjoint(with: roots.keys) ? nil : hosts
    }
    func pointsToUpstream(_ path: String, upstream: String) throws -> Bool {
        try itemType(URL(fileURLWithPath: path)) == .typeSymbolicLink && Discovery.resolveCanonical(path) == upstream
    }

    func sharedLink(at path: String, pointingTo upstream: String) throws -> ManagedSkillRecord.ConfirmedSharedLink? {
        var metadata = stat()
        guard lstat(path, &metadata) == 0 else {
            if errno == ENOENT { return nil }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard metadata.st_mode & S_IFMT == S_IFLNK, Discovery.resolveCanonical(path) == upstream else { return nil }
        return .init(path: path, device: metadata.st_dev, inode: metadata.st_ino,
                     creationSeconds: metadata.st_birthtimespec.tv_sec, creationNanoseconds: metadata.st_birthtimespec.tv_nsec)
    }

    mutating func reconcile(
        _ desired: [DesiredManagedSkill], takeover: DesiredManagedSkill? = nil, replacing: Set<String> = [],
        sharedLinks: [ManagedSkillRecord.ConfirmedSharedLink] = []
    ) throws -> ReconciliationReport {
        var conflicts: [HostProjectionConflict] = []
        var counts: [AgentHost: Int] = [:]
        let ordered = desired.sorted { $0.directorySlug < $1.directorySlug }
        for (host, root) in roots.sorted(by: { $0.key < $1.key }) {
            let hostSkills = ordered.filter { $0.levelsByHost[host] != nil }
            let index = root.appendingPathComponent(Self.indexName)
            do {
                try checkDirectoryPath(root)
            } catch {
                counts[host] = 0
                conflicts.append(contentsOf: hostSkills.map { conflict($0, host, root.appendingPathComponent($0.directorySlug), error) })
                continue
            }
            var indexed: [(DesiredManagedSkill, String)] = []
            var preserveIndexed: [DesiredManagedSkill] = []
            for skill in hostSkills {
                let target = root.appendingPathComponent(skill.directorySlug)
                let mayReplace = takeover == skill && replacing.contains(target.path)
                do {
                    if let row = try project(skill, host: host, target: target, mayReplace: mayReplace) {
                        indexed.append((skill, row))
                    }
                } catch {
                    conflicts.append(conflict(skill, host, target, error))
                    if (error as? Blocked)?.reason == .upstreamSourceMismatch { preserveIndexed.append(skill) }
                }
            }
            do {
                counts[host] = try syncIndex(host: host, target: index, indexed: indexed, preserving: preserveIndexed)
            } catch {
                counts[host] = 0
                let affected = indexed.isEmpty ? Array(hostSkills.prefix(1)) : indexed.map(\.0)
                if affected.isEmpty { throw error }
                conflicts.append(contentsOf: affected.map { conflict($0, host, index, error) })
            }
        }

        for skill in ordered where !conflicts.contains(where: { $0.skillIdentity == skill.identity }) {
            for confirmation in skill == takeover ? sharedLinks : skill.confirmedSharedLinks {
                guard let hosts = personalHosts(for: confirmation.path), hosts.count > 1,
                      let host = hosts.intersection(roots.keys).sorted().first else { continue }
                let link = URL(fileURLWithPath: confirmation.path)
                do {
                    try checkDirectoryPath(link.deletingLastPathComponent())
                    try checkOutsideCheckouts(link)
                    if try sharedLink(at: confirmation.path, pointingTo: skill.upstreamSkillCanonicalPath) == confirmation {
                        try remove(link)
                    }
                } catch {
                    conflicts.append(conflict(skill, host, link, error))
                }
            }
        }
        if let takeover, !conflicts.contains(where: { $0.skillIdentity == takeover.identity }) {
            for path in replacing.sorted() {
                guard let hosts = personalHosts(for: path),
                      let host = hosts.intersection(roots.keys).sorted().first else { continue }
                let link = URL(fileURLWithPath: path)
                do {
                    try checkDirectoryPath(link.deletingLastPathComponent())
                    try checkOutsideCheckouts(link)
                    if try pointsToUpstream(path, upstream: takeover.upstreamSkillCanonicalPath) { try remove(link) }
                } catch {
                    conflicts.append(conflict(takeover, host, link, error))
                }
            }
        }
        return ReconciliationReport(writeOperationsCount: writes, indexedCountByHost: counts, conflicts: conflicts)
    }

    private mutating func project(
        _ skill: DesiredManagedSkill, host: AgentHost, target: URL, mayReplace: Bool
    ) throws -> String? {
        guard Self.isValidSlug(skill.directorySlug) else { throw Blocked(reason: .invalidSlug) }
        guard upstreamCheckout(for: skill.identity, skill: skill.upstreamSkillCanonicalPath) == skill.upstreamCheckoutCanonicalPath
        else { throw Blocked(reason: .upstreamMissing) }
        guard skill.actualSourceKey == skill.identity.sourceKey else { throw Blocked(reason: .upstreamSourceMismatch) }
        try checkOutsideCheckouts(target)
        let level = skill.levelsByHost[host]!
        let marker = Self.marker(host: host, skill: skill)
        let confirmedUpstream = mayReplace ? skill.upstreamSkillCanonicalPath : nil
        if level == .disabled {
            if try itemType(target) != nil,
               !(try confirmedUpstream.map { try pointsToUpstream(target.path, upstream: $0) } ?? false) {
                try requireOwnership(of: target, matching: marker)
                try remove(target)
            }
            return nil
        }
        let source = URL(fileURLWithPath: skill.upstreamSkillCanonicalPath)
        let markdown = try SkillMarkdown(at: source.appendingPathComponent("SKILL.md"))
        var entries = try resourceLinks(in: source, excluding: ["SKILL.md", "agents", ManagedOwnershipMarker.fileName, ".git"])
        let upstreamAgents = source.appendingPathComponent("agents")
        var agents = fm.fileExists(atPath: upstreamAgents.path)
            ? try resourceLinks(in: upstreamAgents, excluding: ["openai.yaml"]) : [:]
        if level != .direct { agents["openai.yaml"] = .file(Data(Self.implicitPolicy.utf8)) }
        if !agents.isEmpty { entries["agents"] = .directory(agents) }
        entries["SKILL.md"] = .file(markdown.rendered(setting: "disable-model-invocation", to: level == .direct ? nil : "true"))
        entries[ManagedOwnershipMarker.fileName] = try markerFile(marker)
        try install(entries, at: target, owner: marker, replacingLinkTo: confirmedUpstream)
        guard level == .indexed else { return nil }
        return [markdown.name ?? skill.directorySlug, markdown.description, target.appendingPathComponent("SKILL.md").path]
            .map(Self.catalogField)
            .joined(separator: "\t") + "\n"
    }

    private static func catalogField(_ value: String) -> String {
        value.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: "\t"))).joined(separator: " ")
    }

    private mutating func syncIndex(
        host: AgentHost, target: URL, indexed: [(DesiredManagedSkill, String)], preserving blocked: [DesiredManagedSkill]
    ) throws -> Int {
        let marker = Self.marker(host: host, skill: nil)
        let catalog = target.appendingPathComponent("catalog.tsv")
        var rowsBySlug = Dictionary(uniqueKeysWithValues: indexed.map { ($0.0.directorySlug, $0.1) })
        if !blocked.isEmpty, try readMarker(at: target) == marker, try itemType(catalog) == .typeRegular {
            let root = target.deletingLastPathComponent()
            let slugsByPath = Dictionary(blocked.map { skill in
                (Self.catalogField(root.appendingPathComponent(skill.directorySlug).appendingPathComponent("SKILL.md").path),
                 skill.directorySlug)
            }, uniquingKeysWith: { first, _ in first })
            let existing = try String(contentsOf: catalog, encoding: .utf8)
            for row in existing.split(separator: "\n").dropFirst() {
                guard let path = row.split(separator: "\t", omittingEmptySubsequences: false).last,
                      let slug = slugsByPath[String(path)], rowsBySlug[slug] == nil else { continue }
                rowsBySlug[slug] = String(row) + "\n"
            }
        }
        if rowsBySlug.isEmpty, try readMarker(at: target) != marker { return 0 }
        try checkOutsideCheckouts(target)
        if rowsBySlug.isEmpty {
            try remove(target)
            return 0
        }
        let rows = rowsBySlug.keys.sorted().compactMap { rowsBySlug[$0] }.joined()
        try install([
            ManagedOwnershipMarker.fileName: try markerFile(marker),
            "SKILL.md": .file(Data(Self.indexSkill.utf8)),
            "catalog.tsv": .file(Data(("name\tdescription\tskill_md_path\n" + rows).utf8))
        ], at: target, owner: marker)
        return rowsBySlug.count
    }

    private static func marker(host: AgentHost, skill: DesiredManagedSkill?) -> ManagedOwnershipMarker {
        ManagedOwnershipMarker(
            schemaVersion: markerVersion, kind: skill == nil ? .skillIndex : .skillProjection, host: host,
            skillSourceKey: skill?.identity.sourceKey.registryValue, repositoryRelativePath: skill?.identity.repositoryRelativePath,
            upstreamCheckoutCanonicalPath: skill?.upstreamCheckoutCanonicalPath
        )
    }

    private func requireOwnership(of target: URL, matching expected: ManagedOwnershipMarker) throws {
        guard let actual = try readMarker(at: target), actual.schemaVersion == Self.markerVersion else {
            throw Blocked(reason: .unmanagedTargetExists)
        }
        let matches = expected.kind == .skillIndex ? actual == expected :
            actual.kind == expected.kind && actual.host == expected.host &&
            actual.skillSourceKey == expected.skillSourceKey && actual.repositoryRelativePath == expected.repositoryRelativePath &&
            actual.upstreamCheckoutCanonicalPath?.hasPrefix("/") == true
        guard matches else { throw Blocked(reason: .foreignManagedIdentity) }
    }

    private func readMarker(at target: URL) throws -> ManagedOwnershipMarker? {
        let marker = target.appendingPathComponent(ManagedOwnershipMarker.fileName)
        guard try itemType(target) == .typeDirectory, try itemType(marker) == .typeRegular else { return nil }
        let bytes = try Data(contentsOf: marker)
        return try? JSONDecoder().decode(ManagedOwnershipMarker.self, from: bytes)
    }
    private func markerFile(_ marker: ManagedOwnershipMarker) throws -> Entry {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return .file(try encoder.encode(marker))
    }

    private func checkDirectoryPath(_ directory: URL) throws {
        var current = home
        for component in directory.pathComponents.dropFirst(home.pathComponents.count) {
            current.appendPathComponent(component)
            guard let type = try itemType(current) else { return }
            guard type == .typeDirectory else { throw Blocked(reason: .unmanagedTargetExists) }
        }
    }
    private func checkOutsideCheckouts(_ target: URL) throws {
        let path = (Discovery.resolveCanonical(home.path) + target.path.dropFirst(home.path.count)).lowercased()
        guard !checkoutPaths.contains(where: { checkout in
            path == checkout || path.hasPrefix(checkout + "/") || checkout.hasPrefix(path + "/")
        }) else { throw Blocked(reason: .unmanagedTargetExists) }
    }

    private func itemType(_ path: URL) throws -> FileAttributeType? {
        do {
            return try fm.attributesOfItem(atPath: path.path)[.type] as? FileAttributeType
        } catch let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code) {
            return nil
        }
    }

    private func resourceLinks(in directory: URL, excluding reserved: Set<String>) throws -> [String: Entry] {
        try Dictionary(uniqueKeysWithValues: fm.contentsOfDirectory(atPath: directory.path)
            .filter { name in !reserved.contains { name.caseInsensitiveCompare($0) == .orderedSame } }
            .map { ($0, .link(directory.appendingPathComponent($0).path)) })
    }

    private mutating func install(
        _ entries: [String: Entry], at target: URL, owner: ManagedOwnershipMarker, replacingLinkTo upstream: String? = nil
    ) throws {
        let replacing = try upstream.map { try pointsToUpstream(target.path, upstream: $0) } ?? false
        if try itemType(target) != nil, !replacing {
            try requireOwnership(of: target, matching: owner)
            try syncDirectory(target, entries: entries)
            return
        }
        let staging = target.deletingLastPathComponent().appendingPathComponent(".reefward-\(UUID().uuidString)")
        defer {
            if (try? itemType(staging)) != nil { try? remove(staging) }
        }
        try syncDirectory(staging, entries: entries)
        if replacing, let upstream {
            guard try pointsToUpstream(target.path, upstream: upstream) else { throw Blocked(reason: .unmanagedTargetExists) }
            guard renamex_np(staging.path, target.path, UInt32(RENAME_SWAP)) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            writes += 1
            return try remove(staging)
        }
        try fm.moveItem(at: staging, to: target)
        writes += 1
    }

    private mutating func syncDirectory(_ directory: URL, entries: [String: Entry]) throws {
        if try itemType(directory) != .typeDirectory {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            writes += 1
        }
        let obsolete = try fm.contentsOfDirectory(atPath: directory.path).filter { entries[$0] == nil }
        for name in obsolete { try remove(directory.appendingPathComponent(name)) }
        for (name, entry) in entries.sorted(by: { $0.key < $1.key }) {
            let path = directory.appendingPathComponent(name)
            let type = try itemType(path)
            switch entry {
            case .file(let bytes):
                if type == .typeRegular {
                    if try Data(contentsOf: path) == bytes { continue }
                } else if type != nil {
                    try remove(path)
                }
                try bytes.write(to: path, options: .atomic)
                writes += 1
            case .link(let destination):
                if type == .typeSymbolicLink, try fm.destinationOfSymbolicLink(atPath: path.path) == destination { continue }
                if type != nil { try remove(path) }
                try fm.createSymbolicLink(atPath: path.path, withDestinationPath: destination)
                writes += 1
            case .directory(let children):
                if let type, type != .typeDirectory { try remove(path) }
                try syncDirectory(path, entries: children)
            }
        }
    }

    private mutating func remove(_ path: URL) throws {
        try fm.removeItem(at: path)
        writes += 1
    }
    private func conflict(_ skill: DesiredManagedSkill, _ host: AgentHost, _ path: URL, _ error: Error) -> HostProjectionConflict {
        HostProjectionConflict(
            skillIdentity: skill.identity, host: host, targetPath: path.path,
            reason: (error as? Blocked)?.reason ?? .ioFailure(error.localizedDescription)
        )
    }
}

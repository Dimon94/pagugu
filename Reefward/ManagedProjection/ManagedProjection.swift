import Darwin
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
            guard let hosts = disk.personalHosts(for: path),
                  try disk.pointsToUpstream(path, upstream: entry.canonicalPath) else { return nil }
            return TakeoverReplacedInstallation(asFoundPath: path, affectedHosts: hosts, isSharedAgentsRoot: hosts.count > 1)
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
        let replacements = Set(preview.replacedPersonalInstallations.map(\.asFoundPath))
        return try disk.reconcile(desiredSkills, takeover: skill, replacing: replacements)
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

    mutating func reconcile(
        _ desired: [DesiredManagedSkill], takeover: DesiredManagedSkill? = nil, replacing: Set<String> = []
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
            for skill in hostSkills {
                let target = root.appendingPathComponent(skill.directorySlug)
                let mayReplace = takeover == skill && replacing.contains(target.path)
                do {
                    if let row = try project(skill, host: host, target: target, mayReplace: mayReplace) {
                        indexed.append((skill, row))
                    }
                } catch {
                    conflicts.append(conflict(skill, host, target, error))
                }
            }
            do {
                try syncIndex(host: host, target: index, rows: indexed.map(\.1))
                counts[host] = indexed.count
            } catch {
                counts[host] = 0
                let affected = indexed.isEmpty ? Array(hostSkills.prefix(1)) : indexed.map(\.0)
                if affected.isEmpty { throw error }
                conflicts.append(contentsOf: affected.map { conflict($0, host, index, error) })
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
        entries["SKILL.md"] = .file(markdown.rendered(isolated: level != .direct))
        entries[ManagedOwnershipMarker.fileName] = try markerFile(marker)
        try install(entries, at: target, owner: marker, replacingLinkTo: confirmedUpstream)
        guard level == .indexed else { return nil }
        return [markdown.name ?? skill.directorySlug, markdown.description, target.appendingPathComponent("SKILL.md").path]
            .map { $0.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: "\t"))).joined(separator: " ") }
            .joined(separator: "\t") + "\n"
    }

    private mutating func syncIndex(host: AgentHost, target: URL, rows: [String]) throws {
        let marker = Self.marker(host: host, skill: nil)
        if rows.isEmpty, try readMarker(at: target) != marker { return }
        try checkOutsideCheckouts(target)
        if rows.isEmpty { return try remove(target) }
        try install([
            ManagedOwnershipMarker.fileName: try markerFile(marker),
            "SKILL.md": .file(Data(Self.indexSkill.utf8)),
            "catalog.tsv": .file(Data(("name\tdescription\tskill_md_path\n" + rows.joined()).utf8))
        ], at: target, owner: marker)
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

private struct SkillMarkdown {
    let name: String?
    let description: String
    private let frontmatter: [String]
    private let body: Substring
    private let indent: String
    init(at path: URL) throws {
        let content = try String(contentsOf: path, encoding: .utf8)
        let lines = content.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let delimiter: (Substring) -> Bool = { $0.trimmingCharacters(in: .whitespaces) == "---" }
        guard let first = lines.first, delimiter(first), let closing = lines.dropFirst().firstIndex(where: delimiter) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: path.path])
        }
        let header = lines[1..<closing].map(String.init)
        let fields = header.enumerated().compactMap { offset, line in
            line.wholeMatch(of: #/^( *)([a-zA-Z0-9_-]+|"[^"]+"|'[^']+') *: *(.*)$/#).map {
                (offset: offset, indent: String($0.1), key: $0.2.trimmingCharacters(in: CharacterSet(charactersIn: "\"'")), value: String($0.3))
            }
        }
        let indent = fields.map(\.indent).min() ?? ""
        self.indent = indent
        let rootFields = fields.filter { $0.indent == indent }
        func scalar(_ key: String) -> String? {
            guard let field = rootFields.first(where: { $0.key == key }) else { return nil }
            let value = field.value.trimmingCharacters(in: .whitespaces)
            if value.first == ">" || value.first == "|" {
                return header[(field.offset + 1)...].prefix { $0.hasPrefix(indent + " ") }
                    .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            }
            if value.first == "'", value.last == "'" {
                return value.dropFirst().dropLast().replacingOccurrences(of: "''", with: "'")
            }
            if value.first == "\"", let quoted = try? JSONDecoder().decode(String.self, from: Data(value.utf8)) { return quoted }
            return value.isEmpty ? nil : value.components(separatedBy: " #")[0]
        }
        name = scalar("name")
        guard let description = scalar("description"), !description.isEmpty else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: path.path])
        }
        self.description = description
        var excluded = IndexSet()
        for field in rootFields where field.key == "disable-model-invocation" {
            let end = header[(field.offset + 1)...].prefix { $0.hasPrefix(indent + " ") }.endIndex
            excluded.insert(integersIn: field.offset..<end)
        }
        frontmatter = header.enumerated().compactMap { excluded.contains($0.offset) ? nil : $0.element }
        body = content[lines[closing].endIndex...]
    }
    func rendered(isolated: Bool) -> Data {
        let header = frontmatter + (isolated ? [indent + "disable-model-invocation: true"] : [])
        return Data(("---\n" + header.joined(separator: "\n") + "\n---" + body).utf8)
    }
}

import Foundation

// L3 COORD: Reefward/Identity/SkillDirectory.swift
// POS: Identity 模块（纯函数，ADR-0009 §2）。owns 按 Skill Identity 聚合 Installation、
//      按 Skill Source 分组目录（Variant F：来源仓库行 + 无仓库可归行）、
//      同一 remote 多检出及其 Skill 成员清单、受管投影归因、接管和来源映射的只读呈现。
// TEST: repo://ReefwardTests/IdentityTests.swift、repo://ReefwardTests/DiscoveryPiRootsTests.swift。
// IN: ScanResult + 实时 Git Fact + Registry 的来源映射与接管记录。
// OUT: SkillDirectoryContents（Skill Read Model 消费）。

enum SkillDirectory {
    private struct SourceAccumulator {
        var checkoutsByPath: [String: SkillSourceCheckout] = [:]
        var entriesByIdentity: [SkillIdentity: SkillDirectoryEntry] = [:]
        var skillIdentitiesByCheckoutPath: [String: Set<SkillIdentity>] = [:]
    }

    /// 将 Discovery Scan 聚合为 Variant F 目录。Git Fact 只决定 Source Key；
    /// 映射只把复制 Installation 投影到既有 Skill Identity，不改变来源或检出事实。
    /// 受管标记连接同一物理检出的 Skill，接管状态来自 Registry 记录。
    static func contents(
        from result: ScanResult,
        gitFactsByCheckoutPath: [String: CheckoutGitFacts] = [:],
        mappings: [String: SourceMappingRecord] = [:],
        managedRecords: [ManagedSkillRecord] = []
    ) -> SkillDirectoryContents {
        var byCanonical: [String: (skill: DiscoveredSkill, installations: [SkillInstallation])] = [:]
        let recordPairs = managedRecords.compactMap { record in
            SkillSourceKey(registryValue: record.skillSourceKey).map { key in
                (SkillIdentity(sourceKey: key, repositoryRelativePath: record.repositoryRelativePath), record)
            }
        }
        let recordsByIdentity = Dictionary(recordPairs, uniquingKeysWith: { first, _ in first })

        for skill in result.skills {
            let scope: HostSkillScope = skill.origin == .personalSkillRoot ? .personal : .project
            let hosts = HostProfiles.hosts(for: skill.asFoundPath, scope: scope)
            let producesInstallation = skill.origin == .personalSkillRoot
                || (skill.origin == .projectScanRoot && !hosts.isEmpty)
            if var existing = byCanonical[skill.canonicalPath] {
                if producesInstallation {
                    existing.installations.append(installation(for: skill, hosts: hosts, scope: scope))
                }
                byCanonical[skill.canonicalPath] = existing
            } else {
                byCanonical[skill.canonicalPath] = (
                    skill: skill,
                    installations: producesInstallation ? [installation(for: skill, hosts: hosts, scope: scope)] : []
                )
            }
        }

        var sourcesByKey: [SkillSourceKey: SourceAccumulator] = [:]
        var unattributedByGroup: [String: (name: String, representativeCanonical: String, installations: [SkillInstallation])] = [:]

        for (canonicalPath, value) in byCanonical {
            guard value.skill.managedMarker == nil, let root = value.skill.repositoryRootPath else { continue }
            let key = sourceKey(checkoutPath: root, facts: gitFactsByCheckoutPath[root])
            let relativePath = canonicalPath == root
                ? ""
                : String(canonicalPath.dropFirst(root.count + 1))
            let identity = SkillIdentity(sourceKey: key, repositoryRelativePath: relativePath)
            let installations = value.installations.sorted { $0.asFoundPath < $1.asFoundPath }
            var source = sourcesByKey[key] ?? SourceAccumulator()
            source.checkoutsByPath[root] = SkillSourceCheckout(canonicalPath: root)
            source.skillIdentitiesByCheckoutPath[root, default: []].insert(identity)
            if let existing = source.entriesByIdentity[identity] {
                source.entriesByIdentity[identity] = SkillDirectoryEntry(
                    id: identity,
                    displayName: existing.displayName,
                    canonicalPath: min(existing.canonicalPath, canonicalPath),
                    installations: (existing.installations + installations).sorted { $0.asFoundPath < $1.asFoundPath },
                    managedRecord: existing.managedRecord
                )
            } else {
                source.entriesByIdentity[identity] = SkillDirectoryEntry(
                    id: identity,
                    displayName: value.skill.name,
                    canonicalPath: canonicalPath,
                    installations: installations,
                    managedRecord: recordsByIdentity[identity]
                )
            }
            sourcesByKey[key] = source
        }

        let copyPaths = Set(byCanonical.compactMap { path, value in
            value.skill.repositoryRootPath == nil && value.installations.contains { $0.projectionType == .copy }
                ? path
                : nil
        })
        let candidateRoots = result.candidateSourceRoots.union(result.skills.compactMap(\.repositoryRootPath))
        let discoveredSourceKeys = Set(candidateRoots.map {
            sourceKey(checkoutPath: $0, facts: gitFactsByCheckoutPath[$0])
        })
        let discoveredSkillIdentities = Set(sourcesByKey.values.flatMap { $0.entriesByIdentity.keys })
        var projectionsByPath: [String: SourceMappingProjection] = [:]
        for (path, record) in mappings {
            guard let key = SkillSourceKey(registryValue: record.skillSourceKey) else { continue }
            let identity = SkillIdentity(sourceKey: key, repositoryRelativePath: record.repositoryRelativePath)
            projectionsByPath[path] = SourceMappingProjection(
                installationCanonicalPath: path,
                targetIdentity: identity,
                validity: SourceMappingEvaluator.evaluate(
                    installationCanonicalPath: path,
                    targetIdentity: identity,
                    scanOutcome: result.outcome,
                    copyInstallationPaths: copyPaths,
                    discoveredSourceKeys: discoveredSourceKeys,
                    discoveredSkillIdentities: discoveredSkillIdentities
                )
            )
        }

        for (canonicalPath, value) in byCanonical
        where value.skill.repositoryRootPath == nil || value.skill.managedMarker != nil {
            let projection = projectionsByPath[canonicalPath]
            let installations = value.installations
                .map { $0.projectionType == .copy ? installation($0, sourceMapping: projection) : $0 }
                .sorted { $0.asFoundPath < $1.asFoundPath }

            let target: SkillIdentity?
            if let marker = value.skill.managedMarker {
                target = managedTarget(for: marker, sourcesByKey: sourcesByKey)
            } else {
                target = projection?.validity == .valid ? projection?.targetIdentity : nil
            }

            if let target, var source = sourcesByKey[target.sourceKey],
               let entry = source.entriesByIdentity[target] {
                source.entriesByIdentity[target] = SkillDirectoryEntry(
                    id: entry.id,
                    displayName: entry.displayName,
                    canonicalPath: entry.canonicalPath,
                    installations: (entry.installations + installations).sorted { $0.asFoundPath < $1.asFoundPath },
                    managedRecord: entry.managedRecord
                )
                sourcesByKey[target.sourceKey] = source
            } else {
                let mergeable = !installations.isEmpty
                let groupKey = (mergeable ? value.skill.contentFingerprint : nil).map { "sha256:" + $0 } ?? canonicalPath
                if var group = unattributedByGroup[groupKey] {
                    group.installations.append(contentsOf: installations)
                    group.representativeCanonical = min(group.representativeCanonical, canonicalPath)
                    unattributedByGroup[groupKey] = group
                } else {
                    unattributedByGroup[groupKey] = (
                        name: value.skill.name,
                        representativeCanonical: canonicalPath,
                        installations: installations
                    )
                }
            }
        }

        let sources = sourcesByKey.map { key, source in
            SkillSourceItem(
                id: key,
                displayName: (key.displayString as NSString).lastPathComponent,
                skills: source.entriesByIdentity.values.sorted {
                    $0.id.repositoryRelativePath != $1.id.repositoryRelativePath
                        ? $0.id.repositoryRelativePath < $1.id.repositoryRelativePath
                        : $0.displayName < $1.displayName
                },
                checkouts: source.checkoutsByPath.values.sorted { $0.canonicalPath < $1.canonicalPath },
                checkoutSkillInventories: source.skillIdentitiesByCheckoutPath.map { path, identities in
                    CheckoutSkillInventory(
                        checkoutCanonicalPath: path,
                        skillIdentities: identities.sorted {
                            $0.repositoryRelativePath < $1.repositoryRelativePath
                        }
                    )
                }.sorted { $0.checkoutCanonicalPath < $1.checkoutCanonicalPath }
            )
        }
        .sorted {
            $0.displayName != $1.displayName
                ? $0.displayName < $1.displayName
                : $0.id.displayString < $1.id.displayString
        }

        let unattributed = unattributedByGroup.map { groupKey, group in
            UnattributedInstallationItem(
                id: groupKey,
                displayName: group.name,
                canonicalPath: group.representativeCanonical,
                installations: group.installations.sorted { $0.asFoundPath < $1.asFoundPath }
            )
        }
        .sorted {
            $0.displayName != $1.displayName
                ? $0.displayName < $1.displayName
                : $0.id < $1.id
        }

        return SkillDirectoryContents(
            sources: sources,
            unattributedInstallations: unattributed,
            mappingTargets: sources.flatMap(\.skills),
            invalidMappings: projectionsByPath.values
                .filter { if case .invalid = $0.validity { return true }; return false }
                .sorted { $0.installationCanonicalPath < $1.installationCanonicalPath }
        )
    }

    private static func managedTarget(
        for marker: ManagedOwnershipMarker,
        sourcesByKey: [SkillSourceKey: SourceAccumulator]
    ) -> SkillIdentity? {
        guard let keyValue = marker.skillSourceKey, let key = SkillSourceKey(registryValue: keyValue),
              let relative = marker.repositoryRelativePath, let checkout = marker.upstreamCheckoutCanonicalPath else {
            return nil
        }
        let identity = SkillIdentity(sourceKey: key, repositoryRelativePath: relative)
        return sourcesByKey[key]?.skillIdentitiesByCheckoutPath[checkout]?.contains(identity) == true
            ? identity : nil
    }

    private static func installation(
        for skill: DiscoveredSkill,
        hosts: Set<AgentHost>,
        scope: HostSkillScope
    ) -> SkillInstallation {
        SkillInstallation(
            asFoundPath: skill.asFoundPath,
            canonicalPath: skill.canonicalPath,
            hosts: hosts,
            scope: scope,
            projectionType: projectionType(of: skill),
            sourceMapping: nil
        )
    }

    private static func installation(
        _ installation: SkillInstallation,
        sourceMapping: SourceMappingProjection?
    ) -> SkillInstallation {
        SkillInstallation(
            asFoundPath: installation.asFoundPath,
            canonicalPath: installation.canonicalPath,
            hosts: installation.hosts,
            scope: installation.scope,
            projectionType: installation.projectionType,
            sourceMapping: sourceMapping
        )
    }

    /// 有可用 origin 时升级为规范化 remote key；否则保持 checkout path key。
    private static func sourceKey(
        checkoutPath: String,
        facts: CheckoutGitFacts?
    ) -> SkillSourceKey {
        guard facts?.inspectionFailure == nil,
              let remoteURL = facts?.originRemoteURL,
              let remoteKey = SkillSourceKey.normalize(remoteURL: remoteURL) else {
            return .localPath(checkoutPath)
        }
        return remoteKey
    }

    /// L4 IN: `asFoundPath` 保留发现入口形式，`canonicalPath` 已完全解析；`repositoryRootPath` 表示工作树归因。
    /// OUT: `/var` 与 `/private/var` 系统别名视为同一路径；其他路径差异保持软链接投影。
    /// INVARIANT: 系统路径别名不得伪造软链接，真实 Skill 软链接不得降级为仓库本体或复制。
    /// TEST: repo://ReefwardTests/IdentityTests.swift `testContentsAggregatesInstallationsAcrossRootsForSameSkill`。
    private static func projectionType(of skill: DiscoveredSkill) -> ProjectionType {
        if skill.managedMarker?.kind == .skillProjection { return .managed }
        let expanded = (skill.asFoundPath as NSString).expandingTildeInPath
        // macOS runner 可能以 /var 暴露路径，而 Canonical Path 使用同一目录的 /private/var 形式。
        // 只归一该系统别名；解析任意 as-found 软链接会抹掉 Projection Type 事实。
        let usesVarAlias = expanded == "/var" || expanded.hasPrefix("/var/")
        let matchesCanonicalPath = expanded == skill.canonicalPath
            || (usesVarAlias && "/private\(expanded)" == skill.canonicalPath)
        if !matchesCanonicalPath { return .symlink }
        return skill.repositoryRootPath != nil ? .repositorySelf : .copy
    }
}

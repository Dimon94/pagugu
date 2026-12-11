import XCTest
@testable import Reefward

final class DiscoveryPiRootsTests: XCTestCase {
    private var temporaryDirectory: URL!
    private let fileManager = FileManager.default

    override func setUp() {
        super.setUp()
        temporaryDirectory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! fileManager.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fileManager.removeItem(at: temporaryDirectory)
        super.tearDown()
    }

    func testDefaultPersonalRootsIncludePiAntigravityAndSharedAgentsRoots() {
        let roots = Set(Discovery.personalSkillRoots)

        XCTAssertTrue(roots.contains(("~/.pi/agent/skills" as NSString).expandingTildeInPath))
        XCTAssertTrue(roots.contains(("~/.agents/skills" as NSString).expandingTildeInPath))
        XCTAssertTrue(roots.contains(("~/.gemini/config/skills" as NSString).expandingTildeInPath))
        XCTAssertEqual(roots.count, 5)
        XCTAssertEqual(Set(HostProfiles.all.map(\.host)), Set(AgentHost.allCases))
        XCTAssertEqual(Set(AgentHost.allCases), [.claude, .codex, .pi, .antigravity])
        XCTAssertTrue(HostProfiles.pi.projectRootRelativePaths.isEmpty)
        XCTAssertTrue(
            HostProfiles.hosts(for: "~/Code/repo/.pi/agent/skills/pi-only", scope: .project).isEmpty,
            "Pi 当前没有 Project Skill Root，不能复用 Personal Root 规则"
        )
    }

    func testPiAntigravityAndSharedRootsProduceCorrectHostInstallations() throws {
        let piRoot = temporaryDirectory.appendingPathComponent("home/.pi/agent/skills")
        let sharedRoot = temporaryDirectory.appendingPathComponent("home/.agents/skills")
        let antigravityRoot = temporaryDirectory.appendingPathComponent("home/.gemini/config/skills")
        try writeSkill(at: antigravityRoot.appendingPathComponent("antigravity-only"), name: "antigravity-only")
        try writeSkill(at: piRoot.appendingPathComponent("pi-only"), name: "pi-only")
        try writeSkill(at: sharedRoot.appendingPathComponent("shared"), name: "shared")

        let result = Discovery.scanPersonalRoots([piRoot.path, sharedRoot.path, antigravityRoot.path])
        let contents = SkillDirectory.contents(from: result)
        let itemsByName = Dictionary(uniqueKeysWithValues: contents.unattributedInstallations.map {
            ($0.displayName, $0)
        })

        XCTAssertEqual(itemsByName["pi-only"]?.hosts, [.pi])
        XCTAssertEqual(itemsByName["antigravity-only"]?.hosts, [.antigravity])
        XCTAssertEqual(itemsByName["shared"]?.hosts, [.codex, .pi, .antigravity])
    }

    func testFourHostDiscoveryAndExplicitMappingLeaveInstallationsUntouched() throws {
        let home = temporaryDirectory.appendingPathComponent("home")
        let project = temporaryDirectory.appendingPathComponent("project")
        let checkout = try makeCheckout()
        let upstream = checkout.appendingPathComponent("skills/example")
        let linkedPaths = [
            ".claude/skills/example": Set([AgentHost.claude]),
            ".gemini/config/skills/example": [.antigravity],
            ".agents/skills/example": [.codex, .pi, .antigravity],
        ]
        for path in linkedPaths.keys {
            let link = home.appendingPathComponent(path)
            try fileManager.createDirectory(
                at: link.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try fileManager.createSymbolicLink(at: link, withDestinationURL: upstream)
        }
        let copy = home.appendingPathComponent(".codex/skills/copied")
        try writeSkill(at: copy, name: "copied")
        let copyMarkdown = copy.appendingPathComponent("SKILL.md")
        let copyBytes = try Data(contentsOf: copyMarkdown)
        let sourceMarkdown = upstream.appendingPathComponent("SKILL.md")
        let sourceBytes = try Data(contentsOf: sourceMarkdown)
        let projectCopy = project.appendingPathComponent(".agents/skills/example")
        try writeSkill(at: projectCopy, name: "example")

        let roots = HostProfiles.personalSkillRoots(homeDirectory: home)
        let result = Discovery.scanAll(personalRoots: roots, projectRoots: [project.path])
        XCTAssertEqual(result.outcome, .complete)
        XCTAssertEqual(result.skills.first { $0.asFoundPath == copy.path }?.description, "Discovery test")
        let contents = SkillDirectory.contents(from: result)
        let entry = try XCTUnwrap(contents.sources.first?.skills.first)
        XCTAssertEqual(entry.hosts, Set(AgentHost.allCases))
        XCTAssertNil(entry.managedRecord)
        XCTAssertEqual(entry.installations.count, linkedPaths.count)
        for (path, hosts) in linkedPaths {
            let installation = entry.installations.first { $0.asFoundPath == home.appendingPathComponent(path).path }
            XCTAssertEqual(installation?.hosts, hosts)
            XCTAssertEqual(installation?.projectionType, .symlink)
        }
        let canonicalCopy = Discovery.resolveCanonical(copy.path)
        let unattributed = try XCTUnwrap(contents.unattributedInstallations.first { $0.canonicalPath == canonicalCopy })
        XCTAssertEqual(unattributed.installations.first?.projectionType, .copy)

        let projectInstallation = try XCTUnwrap(contents.unattributedInstallations
            .flatMap(\.installations).first { $0.asFoundPath == projectCopy.path })
        XCTAssertEqual(projectInstallation.hosts, [.codex, .antigravity])
        let candidates = [entry.installations, [projectInstallation]].enumerated().map { index, installations in
            NameCollisionCandidate(
                id: String(index),
                frontmatterName: entry.displayName,
                installationDirectoryName: "example",
                locations: Set(installations.flatMap { installation in
                    installation.hosts.map { HostSkillLocation(host: $0, scope: installation.scope) }
                })
            )
        }
        XCTAssertTrue(NameCollisionEngine.groups(from: candidates).first?.diagnostics.contains(
            CollisionDiagnostic(host: .antigravity, kind: .ambiguous)
        ) == true)

        let mapped = SkillDirectory.contents(from: result, mappings: [
            canonicalCopy: SourceMappingRecord(
                skillSourceKey: entry.id.sourceKey.registryValue,
                repositoryRelativePath: entry.id.repositoryRelativePath
            ),
        ])
        XCTAssertFalse(mapped.unattributedInstallations.contains { $0.canonicalPath == canonicalCopy })
        let mappedEntry = try XCTUnwrap(mapped.sources.first?.skills.first)
        XCTAssertEqual(mappedEntry.id, entry.id)
        XCTAssertNil(mappedEntry.managedRecord)
        let mappedInstallation = try XCTUnwrap(mappedEntry.installations.first { $0.canonicalPath == canonicalCopy })
        XCTAssertTrue(mappedInstallation.isManuallyMapped)
        XCTAssertEqual(mappedInstallation.projectionType, .copy)
        XCTAssertEqual(try Data(contentsOf: copyMarkdown), copyBytes)
        XCTAssertEqual(try Data(contentsOf: sourceMarkdown), sourceBytes)
        for path in linkedPaths.keys {
            XCTAssertEqual(
                try fileManager.destinationOfSymbolicLink(atPath: home.appendingPathComponent(path).path),
                upstream.path
            )
        }
    }

    func testOnlyVerifiedHostsExposeDedicatedManagedTargets() {
        let writableRoots = HostProfiles.all.compactMap { profile in
            profile.verificationStatus.managedTargetRootRelativePath.map { (profile.host, $0) }
        }
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: writableRoots), [
            .claude: ".claude/skills",
            .codex: ".codex/skills",
            .pi: ".pi/agent/skills",
        ])
        XCTAssertEqual(Set(HostProfiles.all.filter { $0.verificationStatus.isWritable }.map(\.host)), [
            .claude, .codex, .pi,
        ])
        let antigravity = HostProfiles.antigravity.verificationStatus
        XCTAssertEqual(antigravity, .unverified(lockReason: "运行时未证实 — 已锁定只读"))
        XCTAssertNil(antigravity.managedTargetRootRelativePath)
    }

    @MainActor
    func testManagedProjectionRetainsUpstreamOutsideScanRootsAndSkipsOnlyOwnedIndex() async throws {
        let checkout = try makeCheckout()
        let root = temporaryDirectory.appendingPathComponent("home/.codex/skills")
        let projection = root.appendingPathComponent("projected")
        try writeSkill(at: projection, name: "projected")
        let checkoutPath = Discovery.resolveCanonical(checkout.path)
        let source = "github.com/fixture/skills"
        let marker = ManagedOwnershipMarker(
            schemaVersion: 1, kind: .skillProjection, host: .codex, skillSourceKey: source,
            repositoryRelativePath: "skills/example", upstreamCheckoutCanonicalPath: checkoutPath
        )
        try writeMarker(marker, at: projection)
        let index = root.appendingPathComponent(ManagedOwnershipMarker.skillIndexDirectoryName)
        try writeSkill(at: index, name: "index")
        try writeMarker(ManagedOwnershipMarker(
            schemaVersion: 1, kind: .skillIndex, host: .codex, skillSourceKey: nil,
            repositoryRelativePath: nil, upstreamCheckoutCanonicalPath: nil
        ), at: index)
        let unownedIndex = temporaryDirectory.appendingPathComponent("home/.claude/skills")
            .appendingPathComponent(ManagedOwnershipMarker.skillIndexDirectoryName)
        try writeSkill(at: unownedIndex, name: "user-owned")

        let result = Discovery.scanAll(
            personalRoots: [root.path, unownedIndex.deletingLastPathComponent().path], projectRoots: []
        )
        XCTAssertEqual(result.outcome, .complete)
        XCTAssertEqual(result.candidateSourceRoots, [checkoutPath])
        XCTAssertEqual(result.skills.first { $0.asFoundPath == projection.path }?.managedMarker, marker)
        XCTAssertFalse(result.skills.contains { $0.asFoundPath == index.path })
        XCTAssertTrue(result.skills.contains { $0.asFoundPath == unownedIndex.path })
        let facts = await GitClient().inspectCheckout(at: checkoutPath, scope: .localOnly)
        XCTAssertNil(facts.inspectionFailure)
        let record = ManagedSkillRecord(
            skillSourceKey: source, repositoryRelativePath: "skills/example",
            upstreamCheckoutCanonicalPath: checkoutPath, directorySlug: "projected"
        )
        let contents = SkillDirectory.contents(
            from: result, gitFactsByCheckoutPath: [checkoutPath: facts], managedRecords: [record]
        )
        let entry = try XCTUnwrap(contents.sources.first?.skills.first)
        XCTAssertEqual(entry.id, SkillIdentity(sourceKey: .remoteURL(source), repositoryRelativePath: "skills/example"))
        XCTAssertEqual(entry.canonicalPath, checkoutPath + "/skills/example")
        XCTAssertEqual(entry.displayName, "example")
        XCTAssertEqual(entry.managedRecord, record)
        XCTAssertEqual(entry.installations.map(\.projectionType), [.managed])
        XCTAssertEqual(entry.hosts, [.codex])
        XCTAssertEqual(contents.unattributedInstallations.map(\.displayName), ["user-owned"])

        try fileManager.removeItem(at: checkout.appendingPathComponent("skills/example"))
        let missingSkill = Discovery.scanAll(personalRoots: [root.path], projectRoots: [])
        XCTAssertEqual(missingSkill.candidateSourceRoots, [checkoutPath])
        let missingContents = SkillDirectory.contents(
            from: missingSkill, gitFactsByCheckoutPath: [checkoutPath: facts], managedRecords: [record]
        )
        XCTAssertTrue(missingContents.sources.isEmpty)
        XCTAssertTrue(missingContents.unattributedInstallations.isEmpty)

        try writeMarker(ManagedOwnershipMarker(
            schemaVersion: 1, kind: .skillProjection, host: .codex, skillSourceKey: "github.com/foreign/skills",
            repositoryRelativePath: "skills/example", upstreamCheckoutCanonicalPath: checkoutPath
        ), at: projection)
        let foreign = SkillDirectory.contents(
            from: Discovery.scanAll(personalRoots: [root.path], projectRoots: []),
            gitFactsByCheckoutPath: [checkoutPath: facts], managedRecords: [record]
        )
        XCTAssertTrue(foreign.sources.isEmpty)
        XCTAssertEqual(foreign.unattributedInstallations.first?.installations.first?.projectionType, .managed)

        try fileManager.removeItem(at: projection.appendingPathComponent("SKILL.md"))
        let incomplete = Discovery.scanAll(personalRoots: [root.path], projectRoots: [])
        XCTAssertEqual(incomplete.outcome, .partial)
        XCTAssertEqual(incomplete.candidateSourceRoots, [checkoutPath])
    }

    func testMalformedAndIncompleteMarkersMakeScanPartial() throws {
        let root = temporaryDirectory.appendingPathComponent("home/.codex/skills")
        let invalidJSON = root.appendingPathComponent("invalid-json")
        let incompleteMarker = root.appendingPathComponent("missing-source")
        try writeSkill(at: invalidJSON, name: "invalid-json")
        try writeSkill(at: incompleteMarker, name: "missing-source")
        let invalidJSONMarker = invalidJSON.appendingPathComponent(ManagedOwnershipMarker.fileName)
        try Data("{".utf8).write(to: invalidJSONMarker)
        try writeMarker(ManagedOwnershipMarker(
            schemaVersion: 1, kind: .skillProjection, host: .codex, skillSourceKey: nil,
            repositoryRelativePath: "skills/example", upstreamCheckoutCanonicalPath: temporaryDirectory.path
        ), at: incompleteMarker)

        let result = Discovery.scanAll(personalRoots: [root.path], projectRoots: [])
        XCTAssertEqual(result.outcome, .partial)
        XCTAssertEqual(Set(result.issues.map(\.path)), [
            invalidJSONMarker.path, incompleteMarker.appendingPathComponent(ManagedOwnershipMarker.fileName).path,
        ])
        XCTAssertTrue(result.skills.isEmpty)
        XCTAssertTrue(SkillDirectory.contents(from: result).unattributedInstallations.isEmpty)
    }

    private func makeCheckout() throws -> URL {
        let checkout = temporaryDirectory.appendingPathComponent("checkout")
        try writeSkill(at: checkout.appendingPathComponent("skills/example"), name: "example")
        try git(["init", "--quiet"], at: checkout)
        try git(["remote", "add", "origin", "https://github.com/fixture/skills.git"], at: checkout)
        try git(["add", "skills/example/SKILL.md"], at: checkout)
        try git([
            "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
            "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null",
            "commit", "--quiet", "-m", "Add example skill",
        ], at: checkout)
        return checkout
    }

    private func git(_ arguments: [String], at checkout: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.currentDirectoryURL = checkout
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "git \(arguments)")
    }

    private func writeMarker(_ marker: ManagedOwnershipMarker, at directory: URL) throws {
        try JSONEncoder().encode(marker).write(to: directory.appendingPathComponent(ManagedOwnershipMarker.fileName))
    }

    private func writeSkill(at directory: URL, name: String) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try "---\nname: \(name)\ndescription: Discovery test\n---\n".write(
            to: directory.appendingPathComponent("SKILL.md"),
            atomically: true,
            encoding: .utf8
        )
    }
}

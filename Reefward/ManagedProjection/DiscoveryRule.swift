import Darwin
import Foundation

struct DiscoveryRuleImpact: Equatable, Sendable {
    let file: URL
    let instruction: String

    init?(profile: HostProfile, home: URL) {
        guard let rule = profile.discoveryRuleRelativePath,
              let root = profile.verificationStatus.managedTargetRootRelativePath else { return nil }
        file = home.appendingPathComponent(rule)
        let index = home.appendingPathComponent(root)
            .appendingPathComponent(ManagedOwnershipMarker.skillIndexDirectoryName).appendingPathComponent("SKILL.md")
        instruction = "需要为当前任务查找已有技能时，先读取\(index.path)，再按索引查找。"
    }
}

enum DiscoveryRule {
    struct Conflict: Error {}

    private enum Origin: String, CaseIterable {
        case created, appended

        var opening: String { "<!-- reefward:skill-discovery:\(rawValue) -->" }
        var separator: String { self == .appended ? "\n\n" : "" }
    }

    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let mode: mode_t
        let changedSeconds: Int
        let changedNanoseconds: Int

        init(_ value: stat) throws {
            guard value.st_mode & S_IFMT == S_IFREG else { throw Conflict() }
            device = value.st_dev
            inode = value.st_ino
            mode = value.st_mode & 0o7777
            changedSeconds = value.st_ctimespec.tv_sec
            changedNanoseconds = value.st_ctimespec.tv_nsec
        }

        static func at(_ file: URL) throws -> Self? {
            var value = stat()
            guard lstat(file.path, &value) == 0 else {
                if errno == ENOENT { return nil }
                throw posixError()
            }
            return try Self(value)
        }
    }

    private static let marker = Data("<!-- reefward:skill-discovery".utf8)
    private static let closing = "<!-- reefward:skill-discovery:end -->"

    static func reconcile(_ impact: DiscoveryRuleImpact, wantsRule: Bool) throws -> Bool {
        let file = impact.file
        let stamp = try Stamp.at(file)
        let original = if stamp != nil { try read(file, matching: stamp) } else { Data() }
        let replacement: Data?
        if let first = original.range(of: marker) {
            guard let origin = Origin.allCases.first(where: {
                original[first.lowerBound...].starts(with: Data($0.opening.utf8))
            }) else { throw Conflict() }
            let managed = block(impact, origin: origin)
            let separatorSize = origin.separator.utf8.count
            guard first.lowerBound >= separatorSize else { throw Conflict() }
            let start = first.lowerBound - separatorSize
            guard original[start...].starts(with: managed),
                  original[(start + managed.count)...].range(of: marker) == nil else { throw Conflict() }
            if wantsRule {
                guard try Stamp.at(file) == stamp else { throw Conflict() }
                return false
            }
            var body = original
            body.removeSubrange(start..<(start + managed.count))
            replacement = origin == .created && body.isEmpty ? nil : body
        } else {
            guard wantsRule else { return false }
            replacement = original + block(impact, origin: stamp == nil ? .created : .appended)
        }

        if let replacement {
            let staging = file.deletingLastPathComponent().appendingPathComponent(".reefward-\(UUID().uuidString)")
            let fd = open(staging.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            guard fd >= 0 else { throw posixError() }
            defer { try? FileManager.default.removeItem(at: staging) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? handle.close() }
            try handle.write(contentsOf: replacement)
            if let stamp, fchmod(fd, stamp.mode) != 0 { throw posixError() }
            if stamp != nil {
                guard copyfile(file.path, staging.path, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_NOFOLLOW_SRC)) == 0
                else {
                    if try Stamp.at(file) != stamp { throw Conflict() }
                    throw posixError()
                }
            }
            guard try Stamp.at(file) == stamp else { throw Conflict() }
            let flags = stamp == nil ? UInt32(RENAME_EXCL) : 0
            guard renamex_np(staging.path, file.path, flags) == 0 else {
                if errno == EEXIST { throw Conflict() }
                throw posixError()
            }
        } else {
            guard try Stamp.at(file) == stamp else { throw Conflict() }
            guard unlink(file.path) == 0 else { throw posixError() }
        }
        return true
    }

    private static func block(_ impact: DiscoveryRuleImpact, origin: Origin) -> Data {
        Data("\(origin.separator)\(origin.opening)\n\(impact.instruction)\n\(closing)\n".utf8)
    }

    private static func read(_ file: URL, matching expected: Stamp?) throws -> Data {
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else {
            if errno == ENOENT || errno == ELOOP { throw Conflict() }
            throw posixError()
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var value = stat()
        guard fstat(fd, &value) == 0 else { throw posixError() }
        guard try Stamp(value) == expected else { throw Conflict() }
        return try handle.readToEnd() ?? Data()
    }

    private static func posixError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}

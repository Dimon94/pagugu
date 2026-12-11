import Darwin
import Foundation

@main
enum SkillSearch {
    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count == 2 else { invalidQuery() }
        let query = arguments[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { invalidQuery() }

        let rows: [SkillIndexRow]
        do {
            let index = URL(fileURLWithPath: "index.json", isDirectory: false)
            rows = try JSONDecoder().decode([SkillIndexRow].self, from: Data(contentsOf: index))
        } catch {
            fail("无法读取或解析当前目录的 index.json。请在 Reefward 中重新生成此宿主的技能索引。", status: 1)
        }

        for row in search(query, in: rows) {
            print(row.skill_md_path)
        }
    }

    private static func search(_ query: String, in rows: [SkillIndexRow]) -> [SkillIndexRow] {
        let options: String.CompareOptions = [.caseInsensitive, .literal]
        let matches = rows.compactMap { row -> (rank: Int, row: SkillIndexRow)? in
            if row.name.compare(query, options: options) == .orderedSame { return (0, row) }
            if row.name.range(of: query, options: options) != nil { return (1, row) }
            if row.description.range(of: query, options: options) != nil { return (2, row) }
            return nil
        }
        return matches.sorted { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            return lhs.row.skill_md_path.utf8.lexicographicallyPrecedes(rhs.row.skill_md_path.utf8)
        }.prefix(5).map(\.row)
    }

    private static func invalidQuery() -> Never {
        fail("请在技能索引目录使用 ./search '关键词'，传入一个非空关键词。", status: 2)
    }

    private static func fail(_ message: String, status: Int32) -> Never {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(status)
    }
}

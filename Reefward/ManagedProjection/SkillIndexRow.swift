import Foundation

struct SkillIndexRow: Codable {
    let name: String
    let description: String
    let skill_md_path: String
}

extension SkillIndexRow {
    init(from decoder: any Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        name = try row.decode(String.self, forKey: .name)
        description = try row.decode(String.self, forKey: .description)
        skill_md_path = try row.decode(String.self, forKey: .skill_md_path)
        guard skill_md_path.hasPrefix("/"), skill_md_path.rangeOfCharacter(from: .newlines) == nil else {
            throw DecodingError.dataCorruptedError(
                forKey: .skill_md_path, in: row, debugDescription: "技能路径必须是单行绝对路径。"
            )
        }
    }
}

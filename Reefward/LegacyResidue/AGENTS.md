# LegacyResidue 模块合同（L2）

- `LegacyResidue.swift` 定义 `LegacyResidueReport` 与 `LegacyResidueHandling`。`inspect(homeDirectory:)` 只读报告旧 Pi 扩展、独占配置及其备份，以及 Claude Code 和 Codex 的共享配置残留与手动清理步骤。
- `uninstallLegacyPiArtifacts(homeDirectory:)` 在用户发起时重新核实 Reefward 或 Pagugu 版本标识，只移除对应的 Pi 独占文件与腾空目录。未核实的路径进入只读报告。归属边界见 repo://docs/adr/0012-unified-managed-projection-and-static-skill-index.md §4。
- 测试入口为 repo://ReefwardTests/LegacyResidueTests.swift。

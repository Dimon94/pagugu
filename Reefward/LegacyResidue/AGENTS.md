# LegacyResidue 模块合同（L2）

- `LegacyResidue.swift` 定义 `LegacyResidueReport` 与 `LegacyResidueHandling`。`FileSystemLegacyResidueHandler.inspect(homeDirectory:)` 当前返回空报告，卸载入口显式抛出未实现错误。#74 接入磁盘探测及显式卸载。
- 目标行为按 repo://docs/adr/0012-unified-managed-projection-and-static-skill-index.md。共享配置仅提供只读提示。清理权限限于经核实的旧 Pi 独占残留。
- 测试入口为 repo://ReefwardTests/LegacyResidueTests.swift。

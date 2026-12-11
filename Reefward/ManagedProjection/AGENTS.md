# ManagedProjection 模块合同（L2）

- `ProjectionReconciling` 提供只读接管预览、确认接管和调和同步。生产入口由 `FileSystemProjectionReconciler` 实现。宿主写入范围由 HostProfile 决定，期望态来自 Registry。
- 上游检出只读。调和只增删改本宿主的同身份受管投影和归属明确的静态索引。接管先完成投影，再移除预览中确认且仍指向同一上游的个人根软链接。
- 按需搜索与仅手动同时生成 frontmatter 和逐技能 `agents/openai.yaml` 隔离标记。静态 `catalog.tsv` 只收录成功调和的按需搜索投影。索引元技能的名称和描述恒定。
- `SkillIndexRow.swift` 定义 App 与内置查询工具共用的索引行。CLI 进程合同见 repo://Reefward/CLI/AGENTS.md。
- 专属目标冲突或上游缺失时保留该目标并返回恢复指引。上游来源无法确认时保留投影和现有索引条目。文件字节、链接目标和目录成员一致时，重复调和零写入。
- 约束见 repo://docs/adr/0012-unified-managed-projection-and-static-skill-index.md。验收入口见 repo://ReefwardTests/ManagedProjectionTests.swift。

## `ManagedProjection.swift` 文件合同（L3）

- `ProjectionReconciling` 接收已归因的 Skill、已确认的接管影响、Registry 期望态、实际 Git 来源键和 Home 路径。投影和索引调和要求实际上游来源键与接管身份一致。返回逐宿主冲突、索引条目数和实际写操作数。
- 同路径接管先在目标根生成完整投影，复核旧链接目标后原子交换。共享根旧链接在本技能投影与索引成功调和后，按已确认的路径、原链接文件身份和实时上游目标复核并移除。
- 受管标记保存宿主、产物类型和上游检出锚点。冲突时保留目标路径，恢复上游或移除冲突后可重跑调和。

# 统一受管投影与静态技能索引

Status: accepted

Related: [Epic #70](https://github.com/Dimon94/reefward/issues/70)、[Spec #71](https://github.com/Dimon94/reefward/issues/71)、[双视图实证 #68](https://github.com/Dimon94/reefward/issues/68)、[旧写通道退出 #69](https://github.com/Dimon94/reefward/issues/69)、repo://docs/adr/0008-app-registry-persistence-contract.md

## Context

宿主私有配置和 Pi 扩展的生效方式会随运行时变化。长尾技能需要按需发现，首轮提示词前缀需要保持稳定。控制面调控必须保留上游检出的原始内容和 Git 更新资格。

## Decision

### 1. 专属个人根承载受管投影

Host Profile 持有受管写入资格和唯一目标根。Claude Code 写 `~/.claude/skills`，Codex 写 `~/.codex/skills`，Pi 写 `~/.pi/agent/skills`。共享根 `~/.agents/skills` 供 Codex、Pi 与 Antigravity 发现。受管写入以三处专属根为边界，上游检出始终只读。

已有身份的安装由用户点击「交给 Reefward 接管」发起。预览披露档位、迁入路径以及共享根旧链移除对各宿主的影响。取消保持零写入，确认后先写成功受管投影，再移除已确认且仍关联同一上游的个人安装。来源不明的安装先绑定有效来源。项目安装及上游检出均保留。

### 2. 路线 B 统一四档

| 档位 | 宿主投影 | 静态技能索引 |
| --- | --- | --- |
| 常驻自动 `direct` | 薄 `SKILL.md` 与兄弟资源软链接，允许隐式发现与原生显式调用 | 排除 |
| 按需搜索 `indexed`（默认） | 原生显式调用，使用双原语屏蔽隐式曝光 | 收录 |
| 仅手动 `manualOnly` | 原生显式调用，使用双原语屏蔽隐式曝光 | 排除 |
| 停用 `disabled` | 移除本身份的受管投影 | 排除 |

双原语分别写入生成的 `SKILL.md` frontmatter `disable-model-invocation: true` 和逐 Skill 的 `agents/openai.yaml` 中 `policy.allow_implicit_invocation: false`。上游兄弟资源通过软链接访问。

每个有「按需搜索」条目的已验证宿主生成 `reefward-skill-index`。元 Skill 的名称与描述为编译期常数。UTF-8 `catalog.tsv` 按目录名升序写入 `name`、`description`、`skill_md_path` 三列，将字段中的制表符和换行净化为单行。最后一个索引条目移除时，调和同步移除有 Reefward 所有权标记的索引。查询读取静态文件，所需常驻进程数为零。

### 3. 接管记录与调和同步

Registry v3 持有显式接管记录与逐 Skill、逐宿主的可见性主张。接管记录保留来源键、仓内相对路径、上游检出 canonical 路径和投影目录名。全部宿主停用时仍保留接管关系。

`.reefward-managed.json` 标识投影或索引的归属。调和同步只更新属于该宿主与该身份的受管产物。无标记或异源目标保持原状并报告冲突。上游缺失时保留现有投影。相同的文件字节、链接目标和目录成员对应零写操作。安全更新成功后调和同步下游产物。

### 4. 迁移与旧残留退出

Registry v1/v2 迁移保留单份迁移前原字节，原子替换前比对原文件。损坏、版本非法、未来版本或提交前字节漂移均进入受限恢复。迁移后接管列表为空。v2 档位依次映射 `fullyExposed → direct`、`nameOnly → indexed`、`explicitOnly → manualOnly`、`fullyDisabled → disabled`。

旧宿主配置读写器与内置 Pi 扩展退出应用。启动与重扫只读检测磁盘残留，Claude Code 与 Codex 的共享配置和备份只提供手动清理步骤。「卸载旧扩展」只处理经 Reefward 归属核实的 Pi 独占文件，保留未知归属的扩展。

### 5. 未证实宿主的解锁门槛

Antigravity 的个人根为 `~/.gemini/config/skills` 与 `~/.agents/skills`，项目根为 `.agents/skills`。它只参与发现及同名诊断，并显示「运行时未证实 — 已锁定只读」。解锁需要通过 `cua-driver` 驱动 T3 Code 的真实登录态，保存四项可复核证据。

1. A1 证明 Agent 能通过技能索引正向发现按需技能。
2. A2 证明仅手动技能在模型初始请求和索引中零出现。
3. A3 证明人类可通过宿主原生显式入口调用按需及仅手动技能。
4. A4 证明上游检出零污染，且相同期望态下二次调和零写操作。

## Consequences

已验证宿主共用四档语义与静态索引，接管记录支持重建下游投影。Reefward 负责目标路径的所有权与调和结果。当前交付状态见 repo://docs/architecture/current-system-map.md。

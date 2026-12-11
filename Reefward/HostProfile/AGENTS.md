# HostProfile 模块合同（L2）

- `HostProfile.swift` 定义四个 `AgentHost`、逐宿主 `SkillIndexMode`、四档 `ExposureLevel`、`HostVerificationStatus`、`HostSkillScope`、`HostProfile` 与 `HostProfiles`。宿主与档位 rawValue 是 Registry v3 的编码值。默认接管档位为 `indexed`。
- `NameCollision.swift` 定义 `HostSkillLocation`、`NameCollisionCandidate`、`NameCollisionGroup`、`CollisionDiagnostic` 和 `NameCollisionEngine`。引擎按 trim 与大小写折叠名称聚合，目录名可补缺失名称。Claude Code 的个人技能遮蔽同名项目技能，其他三个宿主诊断为歧义共存。
- 测试见 repo://ReefwardTests/DiscoveryPiRootsTests.swift、repo://ReefwardTests/NameCollisionTests.swift 和 repo://ReefwardTests/IdentityTests.swift。

## `HostProfile.swift` 文件合同（L3）

- `HostProfiles.personalSkillRoots()` 派生个人扫描根，`hosts(for:scope:)` 按宿主档案归因。共享根只用于发现。
- `HostVerificationStatus` 只为已验证宿主提供专属受管目标根。Claude Code、Codex 与 Pi 已验证。Antigravity 在个人与项目根参与发现，`.unverified` 档案只保存锁定原因。

# AppModel 模块合同（L2）

`AppModel` 是 @MainActor composition root。启动先载入 Registry，再扫描、读取 Git 事实并发布 Skill Read Model。受限恢复阻断业务。宿主发现和同名裁决归 HostProfile，主张写入归 Registry，运行步骤归 Git 和 Runs。

- `AppModel.swift` 提供扫描、Project Scan Root、来源映射、Check Run、Update Run、审计历史和受限恢复入口。旧调用面入口已移除。#76 接入接管与调和同步编排。
- `activeRun` 统一管理 Check/Update 互斥和禁用原因。多检出更新选择仅当次生效。取消或失败后，目标检出必须重新检查才可消费成功观察。更新成功后保留结果并刷新发现。post-verify 事实仅在同次刷新且仍匹配实时 Git 身份与状态时使用。
- `SkillReadModel.swift` 提供目录、映射、扫描结果、逐检出卡片、同名诊断与目录状态排序。审计投影只服务「最近活动」。`RegistryResetting` 由生产 `AppRegistry` 实现，测试可注入失败。重置成功发布保留的原文件路径。

测试见 repo://ReefwardTests/AppModelTests.swift、repo://ReefwardTests/AppModelCollisionTests.swift 和 repo://ReefwardTests/ReefwardTests.swift。

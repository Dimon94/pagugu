<module>
模块职责：Registry 串行变更 Project Scan Root、来源映射、逐检出观察单槽、显式接管记录和可见性主张，并提供当前状态投影。
不拥有：registry.json 物理 IO、宿主文件写入、Discovery Scan、Skill Read Model、Check Run 编排或来源映射有效性裁决。
公开入口：`AppRegistry.load()`、Project Scan Root CRUD、`sourceMappings()`、来源映射 CRUD、`checkoutObservations()`、`recordCheckoutObservation(_:)`、`managedSkills()`、`visibilityClaims()`、`upsertManagedSkill(_:initialClaims:)`、`setVisibilityClaims(_:)`、`reset(confirmed:)`。
依赖：Foundation、Persistence、Audit 与 HostProfile canonical 值类型。不得直接写文件，不得删除用户目录、Skill Source 或 Git 工作树。
成员：`Registry.swift` 保存主张语义、稳定错误与只读投影。首次接管同次保存记录和初始主张。更新接管记录保留现有档位，批量改档以 Skill × 宿主为槽位替换。持久化成功后才发布内存状态，来源映射保存后再调用 Audit 窄入口。
反模式：禁止持久化可用性或分歧状态、自动删除不可用记录、让 Registry Claim 覆写实时宿主文件、把写失败降级为内存态、重复实现 Persistence 写路径。
测试锚点：repo://ReefwardTests/RegistryTests.swift、repo://ReefwardTests/RegistryV3Tests.swift；映射创建/删除只审计实际落盘变更。
</module>

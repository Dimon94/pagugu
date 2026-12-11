# Views 模块合同（L2）

主窗口消费 Skill Read Model，并通过 AppModel 发出动作。目录呈现来源仓库、子 Skill、来源不明及失效映射。详情呈现已发现宿主、同名诊断、逐检出状态、安装位置、来源与 SKILL.md。Magpie 式分组卡片和行内调控由 #77 接入。

- `ContentView.swift` 提供目录、详情、扫描范围、来源映射、检查更新、更新确认和「最近活动」。检出卡片逐检出发起更新，多目标时当次选定，确认页展示精确计划和影响名单。受限恢复占据全窗口，退出动作交给 `AppModel.requestQuit()`。
- `DesignTokens.swift` 定义应用自有界面的品牌、间距、圆角、尺寸、字形、状态色与按压反馈。窗口跟随系统明暗外观。
- `MenuBarView.swift` 提供打开主窗口与退出。

测试见 repo://ReefwardTests/AppModelTests.swift 和 repo://ReefwardTests/ReefwardTests.swift。

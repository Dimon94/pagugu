# Reefward 产品愿景

Status: confirmed product intent

本文是 Reefward 产品动机、目标用户、目标体验和品牌方向的 canonical owner。当前实现状态以 repo://docs/architecture/current-system-map.md 为准。

## 为何存在

Codex、Claude Code 与 Pi 等 Agent Host 会从个人目录、项目目录和托管插件加载 Skill。用户同时使用多个 Agent Host、多个项目和多台 Mac 后，需要手工判断以下信息：

- 系统里安装了哪些 Skill。
- 同一个 Skill 被哪些 Agent Host 使用。
- Skill Installation 对应哪个 Skill Source。
- 远程是否有更新，本地是否安全可更新。

这些关系分散在 `.claude`、`.agents`、`.codex`、软链接和 Git 仓库中。直接覆盖安装目录可能破坏本地修改、来源所有权或同名异源内容。

各 Agent Host 围绕 Skill 的可见性与调用规则同样各自为政：同名 precedence、隐式曝光开关与禁用机制分散在宿主配置、SKILL.md frontmatter 和第三方扩展中，能力与语义逐宿主不同。

Reefward 把这些关系与规则整理成一个本地、可解释、可安全操作的 macOS 产品。

## 目标用户

首位目标用户是同时使用 Codex、Claude Code 与 Pi，并维护自有及第三方 Skill 的个人开发者。用户希望在多台电脑间保持 Skill 最新，但不愿逐个目录和仓库执行检查。

未来可服务具有相同工作方式的 Agent Skill 重度用户。团队协作、云端账户和集中式 Skill 托管不属于当前产品方向。

## 第一成功体验

用户打开 Reefward 后，可以完成一条闭环：

1. 看见个人目录和已选择项目目录内的 Skill。
2. 看见每个 Skill 的 Agent Host、安装位置、Skill Source 和 Git 状态。
3. 打开详情，理解状态原因并维护来源映射。
4. 对 Eligible Update 执行一次安全更新。
5. 对被阻止的更新，看见明确原因和人工恢复动作。

用户不需要先理解软链接、插件缓存或 Git 分支细节。

## MVP 1.0

MVP 1.0 验证“单机安全更新闭环”。用户在一台 Mac 上可以：

1. 发现四个 Personal Skill Root 和明确选择的 Project Scan Root 中的 Skill，覆盖 Claude Code、Codex 与 Pi。
2. 看清 Agent Host、Skill Installation、Skill Source 与 Git 状态的关系。
3. 维护来源映射，并理解同名共存的逐宿主诊断与来源不明的阻断原因。
4. 手动检查更新，对一个 Eligible Update 执行安全 fast-forward。
5. 在更新被阻止或失败时，看见明确原因和人工恢复动作。

MVP 1.0 使用主窗口承载完整闭环。现有状态栏入口只负责打开主窗口和退出应用。

以下能力延后到 MVP 1.0 之后：托管插件来源、多机或云端同步、自动推送 Skill Source、每日后台检查与系统通知、完整状态栏工作流、批量更新、签名、公证和发布。

## 产品期待

### 统一发现

- 自动扫描 `~/.claude/skills`、`~/.agents/skills`、`~/.codex/skills` 与 `~/.pi/agent/skills`；Personal `~/.agents/skills` 同时服务 Codex 与 Pi。
- 递归扫描用户明确选择并保存的 Project Scan Root，发现其中的项目级安装与源码仓库内的 Skill（后者可以没有安装）。
- 同时覆盖自有 Skill 与第三方开源 Skill。
- 同一个 Skill 安装到多个 Agent Host 时聚合为一个条目（聚合全部安装位置与宿主槽位）；内容完全一致的复制安装聚合为一个只读「来源不明」呈现组，不做来源推断。
- 按 Agent Host、Skill Source 和 Skill Installation 展示关系，而不是只列目录名。
- 同名 Skill 按 trim + 大小写折叠后的 frontmatter `name` 识别（name 缺失或空白时回退安装目录名），保持原有身份与条目，只增加「同名共存组」只读诊断：Claude Code 说明 Personal 遮蔽 Project，Codex 与 Pi 说明同名位置共存可能歧义。
- 识别真实 `SKILL.md`、frontmatter、软链接和 Git 来源。托管插件的首批范围仍为 Unknown。

### 状态与详情

- 主窗口包含多个清晰板块，并支持在多个 Agent Host 间查看和筛选。默认先显示使用与可见性、来源与维护中的任务事实、阻断、恢复方向和合法动作；技术证据保持可查但不默认铺开全文。
- 每个 Skill 显示稳定、可解释的状态。
- Skill／未归因详情优先回答对象、宿主、维护与下一步四问；技术证据仍可查。Host 发现不等于一定可调用，无来源不补错误块。
- 外部来源与来源映射不是必填项。无来源标识时隐藏该块；未归因详情提供「设置来源绑定…」与「标记为自建」两个次级动作，以中性事实说明多路径聚合，不用警告催促补齐来源。动作只改变主张，不修改 Skill 内容。标记自建时明确替代旧失效绑定；撤销自建不自动恢复旧绑定。
- 来源绑定提供全部已发现 Skill，按来源分组、组内同名优先。名称只帮助查找，不替用户选择或判断来源。名称差异中性提示、不阻断；用户核对安装位置和目标后只确认一次，取消不写入。一个绑定面板固定处理一个安装位置；多个位置先按路径选定，其他位置另开一次，不继承上次目标或批量绑定。
- 详情仅在存在明确、可安全进入的下一步时突出一个主动作；不虚构一键修复，更新入口仍须重查和确认。没有安全动作时不留禁用主按钮占位；手工恢复仍说明原因与方向，维护阻断不连带禁用其他合法控制。
- 技术证据集中在明确的 disclosure 中，默认收起但不隐藏阻断；展开一次后路径、Source Key、Git 原始事实与 SKILL.md 完整可达，不再嵌套折叠或进入证据子页；长内容可滚动。支持键盘与 VoiceOver，不使用截断预览、`+N` 或 tooltip-only。来源标识与各类路径分别标注，Git 事实逐检出呈现；SKILL.md 只读可复制，标题分组不新增折叠层或事实副本。
- 保留但暂时不可用的控件，在同一操作区域直接说明原因；文字完整换行，读屏可读，不只靠灰色或悬停提示。
- 界面明确区分“已安装”“有更新”“可安全更新”和“需要人工处理”。与动作直接相关的阻断和恢复方向默认可见，操作影响在执行前说明；原始技术证据按需查看。多个问题分别说明，不合成总体异常；各恢复动作只处理对应问题，不提供一键修复全部。合法恢复入口紧邻问题说明并保持次级，不只藏在菜单或技术证据底部。

### 安全同步

- 自有 Skill 推送到远程后，其他电脑可以在 Reefward 中检查并一键同步。
- 第三方 Skill 也使用相同的检查和更新体验。
- 一键更新只作用于已识别、干净且可 fast-forward 的单个 Skill Source Checkout。当前 Skill 只有一个合格检出时省掉选择，多于一个时先按路径明确选择，不记住默认目标；两种都重查目标、披露真实影响并确认精确版本后执行。
- 脏仓库、分叉、无远程、来源不明或同名异源时，Reefward 阻止更新并解释恢复动作。
- “一键”表示减少重复操作，不表示跳过安全检查。

### 调用面调控

- Reefward 内化各 Agent Host 的 Skill 加载与可见性规则（宿主规则档案），以统一的可视化方式呈现并调控每个 Skill 对每个宿主的调用面档位：完全暴露、降级曝光（name-only）、仅显式、全禁用。
- 同名共存组如实呈现，并按宿主语义解释（遮蔽或歧义共存）；它不参与 Skill 身份判定。
- 调控只写 Agent Host 配置或 Reefward 独占文件，永不写 SKILL.md 等 Skill 内容。
- Agent Host 配置文件的事实优先：主张与事实分歧时呈现不覆盖，恢复由用户显式触发。若宿主只提供作用域宽于单个 Skill 的用户级通道，UI 必须先披露影响范围，并在写后重读所有受影响 Skill 的事实。
- 宿主不支持的档位如实呈现为缺口，不静默降级。

### 主动提醒

- Reefward 每日执行本地检查。
- 发现更新时，通过应用内状态和系统通知提醒用户。
- 状态栏入口显示简要状态，并提供打开主窗口和处理更新的短路径。
- 检查计划与上次观察结果可以持久化；它们不成为 Skill 内容的第二真相。

### 原生产品体验

- 产品是原生 macOS 应用。核心工作流同时适合主窗口和状态栏入口。
- 信息层级清楚。状态、来源和下一步动作可以快速辨认。
- 左侧主目录按用户分组组织，未分组在后；区内按最近实质操作排序。状态不参与排序，后台扫描不改变顺序；所有视图消费同一个排序 owner。
- CC Switch 只作为多板块、状态概览和原生工具体验的参考，不要求复刻其其他功能。
- 视觉设计需要支持 Skill 浏览、筛选和选择，不把安全状态藏在装饰之后。

## 产品原则

- **本地优先。** 扫描、状态判断、配置和更新在本机完成。
- **来源优先。** Skill Source 拥有内容真相；Skill Installation 是 Agent Host 可读取的投影。
- **安全优先。** 更新条件不确定时 fail closed，并给出恢复动作。
- **关系透明。** 用户可以追溯 Skill、安装位置、Agent Host 与远程来源。
- **状态可解释。** 界面说明为什么能更新或为什么被阻止。
- **操作克制。** Reefward 只操作用户选择的 Project Scan Root 和所有权明确的 Skill Source。

## 品牌方向

- 产品名：`Reefward`。
- 品牌架构（Brand Architecture）：主名 `Reefward` 承担独特性与搜索独占，英文 Descriptor 为 `Safe Agent Skill Manager for macOS`，中文定位为 `面向 Claude Code、Codex 与 Pi 的本地 Skill 安全管家`；单一英文主名全球通用，不设音译中文名。
- 品牌 IP 与文化母体：珊瑚礁与寄居蟹壳（Reef + Shell）。同一个 `Skill` 从 `Skill Source` 安全投影进入不同 `Agent Host` 的“外壳”，`Reefward` 守望来源真相并在条件不确定时 fail closed。
- 正式 Logo（Apple Liquid Glass 方案 B）：深午夜靛紫（`#161236`）至暖金琥珀（`#DDA032`）通透氛围渐变底 + 温润奶油白（`#FAF4E8`）极简几何螺旋壳内核 + 两条舒展的半透明液态玻璃折射弧带；配 1:1 同源负空间单色模板标（`MenuBarIcon`）。
- UI 主题色：中性黑白原生外观（跟随 macOS 浅色/深色系统模式，背景使用原生窗口语义色，交互强调色采用高对比度黑白双态 `#141414` / `#F2F2F2`）；语义状态色（绿/橙/红/蓝）仅用于状态表达；深午夜靛紫至暖金琥珀渐变仅用于 App Icon。
- 正式资产：正方形、连续圆角（squircle）、圆形三种 1024×1024 RGBA 彩色版本，另含全套 macOS `AppIcon`（16px–1024px）与 1:1 单色负空间 `MenuBarIcon`（18px / 36px 模板图标）。坐标为 repo://docs/product/assets/brand 与 repo://Reefward/Assets.xcassets。

完整视觉规范和正式法律商标注册检索仍为 Unknown（已完成 USPTO Class 9/42 公开初步排雷）。

## 明确边界

Reefward 不替代 Codex、Claude Code 或 Git。它不遍历整个 Home，不托管 Skill 内容，不写 SKILL.md 等 Skill 内容，不覆盖来源不明的安装目录，也不以 UI、缓存、日志或 App Registry 作为 Skill 内容真相。

## PROTOCOL

变更产品定位、目标用户、用户问题、第一成功体验、核心能力、体验原则或品牌方向时，更新本文。

若变更 canonical term，同步更新 repo://GLOSSARY.md。若变更当前模块、状态所有权、依赖或运行边界，同步更新 repo://docs/architecture/current-system-map.md。难回退且存在真实取舍的决定写入 accepted ADR。

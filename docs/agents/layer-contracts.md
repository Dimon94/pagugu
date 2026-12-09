# Layer Contracts

进入陌生模块或改变职责、依赖、公开接口、参数或状态流程时阅读。`CLAUDE.md` 配对、模块 `AGENTS.md` 成员清单双向完整与上级地图行由 `tools/check-governance.py` 强制，源文件禁固定头注释由 `tools/comment-lint/check.py` 强制。

## 1. 向上核对顺序

1. 读最近模块 `AGENTS.md` 定位文件、职责与测试入口，需要系统全貌时读 `docs/architecture/current-system-map.md`。
2. 按改动影响选证据：接口行为变化（L4）、参数边界变化（L5）、流程顺序/失败/并发/恢复变化（L6）。
3. 改完沿受影响边界向上核对并同步模块 `AGENTS.md` 与 `current-system-map.md`。

## 2. 地图只写此刻

- 模块 `AGENTS.md` 与 `current-system-map.md` 是当前代码的横截面：写现存职责、owner、依赖方向和调用方。
- 成员清单一文件一行，写它在模块里的角色与协作方；签名和字段留给源码。
- 演进史留在 git 与 ADR，要守的规则按 `entropy-governance.md` 第 2 节下沉为门禁或判断规范。

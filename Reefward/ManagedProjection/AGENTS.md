# ManagedProjection 模块合同（L2）

- `ManagedProjection.swift` 定义接管预览、期望投影、冲突报告和 `ProjectionReconciling`。`FileSystemProjectionReconciler` 的磁盘操作由 #75 落地。当前三个入口均显式抛出未实现错误。
- 目标行为按 repo://docs/adr/0012-unified-managed-projection-and-static-skill-index.md。上游检出只读，写入限定在已验证宿主专属根内。冲突保留原路径并报告恢复动作。
- 测试入口为 repo://ReefwardTests/ManagedProjectionTests.swift。

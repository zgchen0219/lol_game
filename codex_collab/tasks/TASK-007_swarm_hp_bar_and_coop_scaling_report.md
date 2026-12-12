# TASK-007 执行完成报告 (Codex)

- **执行状态** `DONE_BY_CODEX`
- **修改文件列表**
  - `scripts/ui/ChampionHealthBar.gd` 与 Godot 生成的 `.uid` 新增共享 2D 英雄血条组件和六位英雄的资源显示。
  - `scripts/render/BattleStage3D.gd` 将头顶血条投影至 2D 浮层，替换原 3D 名牌，处理离线和换局清理。
  - `scripts/ui/BattleHudView.gd` 接入底部血条、小队护盾与救援状态、局内强化倍率和结算奖励。
  - `scripts/ui/LobbyView.gd` 显示多人房间的联机倍率与结算金预告。
  - `scripts/core/GameCatalog.gd`、`scripts/core/SimWorld.gd` 接入 1–4 人强化表、存活玩家轮询、快照字段和结算金额计算。
  - `scripts/Main.gd` 使用统一结算金额入账，并为人数缩放、刷怪锁步和血条补充永久冒烟断言。
- **核心实现摘要**
  - 头顶和底部共用血量、护盾、冰甲就绪、延迟扣血、低血脉动、刻度、充能和倒地救援显示。底部同时显示精确血量、护盾剩余时间与回血提示。头顶显示等级，联机时显示玩家名。
  - 人数倍率用于常规怪和 Boss 属性、剑柱生命、常规波次速率与上限、包围圈、冲锋伤害、后期精英数和局外结算。单人倍率均为 1.0，常规刷怪阈值 230，保留原整批刷怪行为。
  - 常规怪群与周边刷怪在存活玩家间确定性轮询，单一存活者直接作为锚点。轮询本身不消耗 RNG，`SimWorld.gd` 原有 63 行 RNG 调用及源码顺序逐一核对一致。
- **与原方案差异 / 补充说明**
  - 六位英雄的充能计算集中在共享血条组件。血条沿用现有霓虹界面的等级切角和配色体系。
  - 刷怪游标只用同模拟帧的快照校正，已过期的快照不会回拨轮询。离线后，后续刷怪和结算使用当前人数。
  - 多人金币倍率在最终结算时乘一次，结算界面与入账共用同一计算。复用既有的单人、双人流程断言，救援用例在模拟强制倒地前清除接触伤害的短暂无敌，以保证用例实际进入救援。
- **自测命令与输出摘要**
  - Godot 4.7.2 无头导入退出 `0`，刷新 `ChampionHealthBar` 类缓存。
  - 标准无头冒烟退出 `0`，无 `ERROR:`、`SCRIPT ERROR`、`Parse Error` 或断言失败。

    ```bash
    export XDG_DATA_HOME="$(mktemp -d)"
    export XDG_CONFIG_HOME="$(mktemp -d)"
    /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game --import
    timeout 35s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
    ```

    ```text
    [SmokeTest v6] 1-4P Scaling Table, Mob/Boss/Pillar, Encirclement & Settlement PASSED!
    [SmokeTest v6] 2P Six-Wave Spawn Lockstep & Anchor Cursor Reconciliation PASSED!
    [SmokeTest v6] Champion Overhead/HUD Health, Shield, Trail & Cleanup PASSED!
    [SmokeTest v6] 2P Co-op Non-Blocking Modals, Lockstep Sync, 3s Rescue Ring & Anchor Snapshot PASSED!
    [SmokeTest v6] ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!
    ```

  - 同进程双端专项逐波比较敌人字典、RNG 和锚点快照。血条专项断言 1P/2P 节点数量、护盾值、资源、低血脉动、受击后持续回血时的残影、倒地救援及离线节点释放。

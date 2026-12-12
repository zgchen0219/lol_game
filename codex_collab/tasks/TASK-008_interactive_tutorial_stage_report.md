# TASK-008 执行完成报告 (Codex)

- **执行状态** `DONE_BY_CODEX`
- **修改文件列表**
  - `scripts/core/TutorialDirector.gd` 与 Godot 生成的 `.uid` 定义训练布局、七步状态机、跳步与只读引导数据。
  - `scripts/core/SimWorld.gd` 接入教学专用事件、15% 生命下限、权限卡和 Boss 脚本。
  - `scripts/render/BattleStage3D.gd` 绘制脚下金色导引箭、脉冲目标圈和投影铭牌，并在换局时释放铭牌。
  - `scripts/ui/LobbyView.gd` 增加单机教程入口、首通提示和联机禁用提示。
  - `scripts/ui/BattleHudView.gd` 增加右上进度、跳步、选卡提示、退出按钮和训练结算。
  - `scripts/autoload/MetaProgression.gd` 持久化首通标记并发放一次 300 局外金币。
  - `scripts/Main.gd` 启动和结算教程，补充完整通关冒烟断言。
- **核心实现摘要**
  - 固定金克丝、三档仓库、剧情难度与单人阵容。四阶段包含移动与自动射击、切换瞄准与箱桶、Lv.3/Lv.6 选卡和 E/R、按顺序触发五组设施、悠米花瓶挑战、北翼破门与超武进化，以及迷你 Boss 预警和剑柱转火。
  - 治疗信标演示从 62% 生命起步，老虎机固定花费 40 搜卡币并返还 80。跳板落点紧邻预充能炮台，推进以炮台实际开火为准。悠米挑战提供 60 秒，超时后可重新踩圈。
  - 北门守门精英击败后开放北翼并发放权限卡。训练 Boss 有 2400 生命，开战 1.5 秒出现红圈，达到 60% 生命时立起 450 生命的剑柱。红圈出现且剑柱拆毁后才能击杀投影。
  - 首次通关写入存档并发放 300 局外金币。重复通关与中途退出均不重复入账，模拟验证正式局的场次、胜场和最佳击杀保持原值。
- **与原方案差异 / 补充说明**
  - 使用现有目录里的金克丝主武器 `jinx_meow` 与 `paired_passive` 对应的 `ability_haste`。北门卡只提供金克丝专武进化。训练祭坛直接提供悠米强化，且教学强化池排除会额外发放权限卡的 `treasure_cat`，确保权限卡由北门发放。
  - 东门保留为地图展示。跳过技能步骤会补齐 Lv.6，跳过破门步骤会打开北门并补齐进化。跳过最后一步可完成训练，仍适用一次性首通奖励。
  - 冒烟使用固定步长驱动移动、射击、技能、设施、穿门拾卡及选卡流程。用定位夹具缩短设施间移动，用游戏伤害入口验证箱桶、花瓶、守门精英、剑柱与 Boss 的结算。场景验收在无头模式下检查绘制网格和铭牌生命周期。

## 自测命令与输出摘要

```bash
export XDG_DATA_HOME="$(mktemp -d)"
export XDG_CONFIG_HOME="$(mktemp -d)"
/home/mec/.local/bin/godot --headless --path '/home/mec/文档/lol_game' --import
timeout 40s /home/mec/.local/bin/godot --headless --path '/home/mec/文档/lol_game' -- --profile smoketest --smoke-test
```

### 无头导入与渲染

Godot 4.7.2 导入退出码为 `0`，全局类缓存登记 `TutorialDirector`。冒烟断言教学场景有地面绘制网格，场景同步创建对应铭牌，清理时移除节点并在帧结束后释放。

### 全流程通关冒烟

退出码为 `0`。导入与冒烟日志均无 `ERROR:`、`SCRIPT ERROR` 或 `Parse Error`。覆盖七步通关、联机入口禁用、15% 生命保护、花瓶重试、逐步跳过、首通入账、读档确认和重复奖励拦截。

```text
[SmokeTest v6] Jinx Tutorial 7 Steps, Facilities, Yuumi Retry, Gate Evolution, Boss Pillar, Skip, Reward & Callout Cleanup PASSED!
[SmokeTest v6] ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!
```

### 联机锁步与回归

逐行比对确认 `SimWorld.gd` 原有 63 处 RNG 调用及顺序一致。教学导演与新增渲染逻辑均不访问世界 RNG。原有 1–4 人缩放、2P 刷怪锁步与锚点快照、英雄血条、单人战斗和双人救援断言均通过。

```text
[SmokeTest v6] 1-4P Scaling Table, Mob/Boss/Pillar, Encirclement & Settlement PASSED!
[SmokeTest v6] 2P Six-Wave Spawn Lockstep & Anchor Cursor Reconciliation PASSED!
[SmokeTest v6] Champion Overhead/HUD Health, Shield, Trail & Cleanup PASSED!
[SmokeTest v6] 2P Co-op Non-Blocking Modals, Lockstep Sync, 3s Rescue Ring & Anchor Snapshot PASSED!
```

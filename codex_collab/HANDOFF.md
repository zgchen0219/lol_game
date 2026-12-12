# 📌 当前协作交接看板 (`HANDOFF.md`)

- **当前待执行任务队列**: 无（`TASK-001` ～ `TASK-008` 已全部验收完成）
- **当前状态**: `VERIFIED`（单机金克丝交互式新手教程、原版无尽狂潮血条系统、1~4人联机动态强化与全流程无头冒烟测试均零报错通过）
- **待执行方案路径**:
  1. `TASK-008`（单机交互式新手教程关卡：4 阶段 7 步骤全机制引导 + 全交互设施铭牌/导引箭 + 首通 300 局外金奖励）：`/home/mec/文档/lol_game/codex_collab/tasks/TASK-008_interactive_tutorial_stage_plan.md`
- **执行报告路径**:
  1. `/home/mec/文档/lol_game/codex_collab/tasks/TASK-008_interactive_tutorial_stage_report.md`

---

## 给 Codex 的执行指引
1. 请先完整阅读协作规范 `/home/mec/文档/lol_game/codex_collab/PROTOCOL.md`，然后完整阅读 `TASK-008` 方案并落地代码。
2. 严格遵守全局工程红线：
   - **联机锁步确定性红线**：教学关卡仅限单机模式（`tutorial_mode == true`）；常规单人/联机模式（`tutorial_mode == false`）下不得执行任何 `TutorialDirector` 分支，不得新增或改动原有 `rng` 调用顺序；渲染层严禁触碰 `world.rng`。
   - **默认英雄与单机限制**：固定选用金克丝（`jinx`），联机房间内禁用大厅教程按钮；教学局开启最低 `15%` 锁血防暴毙保护，并支持 `⏭ 跳过本步`。
   - **Godot 4.7 强类型语法红线**：禁止强类型数组三元初始化，`Dictionary` 取值显式转型；新建 `class_name TutorialDirector` 后执行 `--headless --import` 刷新类缓存。
3. 全部完成并通过无头冒烟测试（`-- --profile smoketest --smoke-test`，退出码 `0` 且零 `ERROR:` / `SCRIPT ERROR` / `Parse Error`）后：
   - 写入 `TASK-008_interactive_tutorial_stage_report.md`；
   - 将本文件顶部与下方台账状态更新为 `DONE_BY_CODEX`。

---

## 历史任务台账
| 编号 | 主题 | 方案文件 | 报告文件 | 状态 |
| :--- | :--- | :--- | :--- | :--- |
| `TASK-001` | 局内强化与界面「3秒扫读」信息减负（方案 A） | `tasks/TASK-001_ui_clarity_plan.md` | `tasks/TASK-001_ui_clarity_report.md` | `VERIFIED` |
| `TASK-002` | 强化选卡武器与全品类视觉图标 + 英雄本命专武双图标徽章 | `tasks/TASK-002_card_weapon_icons_plan.md` | `tasks/TASK-002_card_weapon_icons_report.md` | `VERIFIED` |
| `TASK-003` | 地图三档次自由选 + 路线B立体建筑 + 守门精英破门解锁区 | `tasks/TASK-003_tiered_maps_and_gates_plan.md` | `tasks/TASK-003_tiered_maps_and_gates_report.md` | `VERIFIED` |
| `TASK-004` | 三图 9 种专属新怪像素生成、差异化 AI 与禁区首领技能 | `tasks/TASK-004_map_exclusive_monsters_plan.md` | `tasks/TASK-004_map_exclusive_monsters_report.md` | `VERIFIED` |
| `TASK-005` | 地图美学与护眼重构（三套差异化 16-Bit / HD-2D 像素地面瓷砖、像素建筑贴图与三图昼夜光影） | `tasks/TASK-005_map_aesthetic_shader_lighting_plan.md` | `tasks/TASK-005_map_aesthetic_shader_lighting_report.md` | `VERIFIED` |
| `TASK-006` | 三图全套生态化高精像素怪物与纯像素呈现恢复（已移除 KayKit 3D 素材） | `tasks/TASK-006_biome_monster_models_and_sprites_plan.md` | `tasks/TASK-006_biome_monster_models_and_sprites_report.md` | `VERIFIED` |
| `TASK-007` | 原版《无尽狂潮》英雄头顶/底部血条护盾系统 + 1~4人联机动态强化机制 | `tasks/TASK-007_swarm_hp_bar_and_coop_scaling_plan.md` | `tasks/TASK-007_swarm_hp_bar_and_coop_scaling_report.md` | `VERIFIED` |
| `TASK-008` | 单机交互式新手教程关卡（幻灵新兵训练营 · 金克丝全机制演练） | `tasks/TASK-008_interactive_tutorial_stage_plan.md` | `tasks/TASK-008_interactive_tutorial_stage_report.md` | `VERIFIED` |

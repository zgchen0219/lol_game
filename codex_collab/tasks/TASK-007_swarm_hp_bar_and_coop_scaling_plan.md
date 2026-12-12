# TASK-007 执行方案：原版《无尽狂潮》英雄血条系统 + 联机人数动态强化机制

- **状态**: `PENDING_CODEX`
- **优先级**: P0（核心战斗体验与联机平衡补全）
- **协作规范**: 请严格遵守 `/home/mec/文档/lol_game/codex_collab/PROTOCOL.md` 中的三条全局红线（锁步确定性、Godot 4.7 强类型语法、冒烟测试必须带 `-- --profile smoketest --smoke-test`）。

---

## 一、需求背景与根因诊断

1. **看不到英雄自身血量（核心痛点）**：
   - `BattleStage3D.gd` 目前只给敌人挂了头顶血条，**英雄头顶完全没有血条/护盾条/等级标**，在激烈走位躲弹幕时视线集中在屏幕中央，根本看不到自身剩余血量与护盾。
   - 底部 `BattleHudView.gd` 只有一个 20px 纯绿普通 `ProgressBar`，没有原版《英雄联盟：无尽狂潮》标志性的 **100/1000 血量刻度线、受击白色延迟扣血残影、无缝护盾叠层、残血预警脉动与英雄专属充能条**。
2. **联机人数增加后敌人强度不足且不全面**：
   - `SimWorld.gd` 当前仅在 `_spawn_enemy_at`（`1 + 0.58*(N-1)`）与 `spawn_final_boss`（`1 + 0.65*(N-1)`）粗略放大了生命值；
   - **刷怪频率 (`spawn_interval`)、同屏怪上限 (`max_enemies = 230`)、敌方伤害 (`contact_damage` / 冲锋跑道)、敌方移速、深渊灭世剑柱血量 (`_spawn_boss_pillars`)、包围圈数量、刷怪锚点分布均未随人数缩放**，且大厅与局内没有明确提示联机强化倍率。

---

## 二、核心设计与逐文件修改清单

### 模块 A：模仿原版《无尽狂潮》英雄血条与护盾系统

#### 1. 新建自定义绘制组件 `scripts/ui/ChampionHealthBar.gd`（`class_name ChampionHealthBar extends Control`）
使用纯 2D `_draw()` 绘制（抗锯齿、高分辨率清晰、零 3D Quad 模糊与深度遮挡问题），支持两种显示形态：
- `enum BarStyle { OVERHEAD, HUD_BOTTOM }`
- **导出/状态字段**：
  - `style: BarStyle = BarStyle.OVERHEAD`
  - `is_local_player: bool = true`
  - `player_name: String = ""`
  - `show_name: bool = false`（单人头顶隐藏名字保持清爽；联机时头顶上方显示玩家名）
  - `level: int = 1`
  - `hp: float = 1000.0`、`max_hp: float = 1000.0`
  - `shield: float = 0.0`、`ice_armor_ready: bool = false`
  - `hp_regen: float = 0.0`
  - `dead: bool = false`、`revive_progress: float = 0.0`
  - `resource_ratio: float = 0.0`、`resource_color: Color = Color("#38bdf8")`、`show_resource: bool = true`
  - 内部受击延迟掉血缓冲：`_trail_hp: float`、`_trail_hold: float`（当 `hp < _trail_hp` 时保持 `0.12s` 后平滑线性/指数衰减追上 `hp`；当 `hp > _trail_hp` 时立刻同步，不产生虚影）。
  - 内部低血脉动相位：`_pulse_t: float`（`hp / max_hp <= 0.30` 且未倒地时累加 `dt * 7.0`）。
- **核心 API**：
  - `update_state(p_data: Dictionary, extra: Dictionary, dt: float) -> void`（负责更新所有字段、推进 `_trail_hp` 与 `_pulse_t`，并调用 `queue_redraw()`）。
- **视觉规范（高还原原版 LoL / 无尽狂潮）**：
  1. **尺寸**：
     - `OVERHEAD`：总推荐尺寸 `Vector2(108, 22)`（当 `show_name == true` 时上方多预留 14px 绘制带描边的玩家名），居中锚点对齐角色头顶正上方。
     - `HUD_BOTTOM`：`custom_minimum_size = Vector2(260, 26)`，`size_flags_horizontal = Control.SIZE_EXPAND_FILL`。
  2. **外框与左侧等级徽章**：
     - 深色半透明底框 `Color("#0c101c", 0.92)` + 1.5px 金属描边（本机玩家暗金边框 `Color("#c8a858")`；队友冷钢蓝边框 `Color("#4f709c")`；低血时边框随 `_pulse_t` 泛红）。
     - `OVERHEAD` 模式在血条左侧紧贴绘制 `18×18` 圆角深色等级小徽章，居中显示 `str(level)`（字号 `10`，亮白粗体），与原版 LoL 英雄头顶血条一致。
  3. **血量 + 延迟掉血 + 护盾三层绘制算法（完全还原 LoL 护盾挤压标尺）**：
     - 设 `display_cap: float = maxf(maxf(1.0, max_hp), hp + shield)`。
     - 血量比例 `hp_frac = clampf(hp / display_cap, 0.0, 1.0)`；
     - 残影比例 `trail_frac = clampf(_trail_hp / display_cap, hp_frac, 1.0)`；
     - 护盾终点比例 `sh_end = clampf((hp + shield) / display_cap, hp_frac, 1.0)`；
     - **绘制顺序**：
       1. 血条槽底色 `Color("#141926")`；
       2. 延迟扣血残影 `[hp_frac, trail_frac]`：亮暖白 `Color("#fff1b8", 0.92)`；
       3. 当前血量 `[0, hp_frac]`：
          - 倒地 (`dead == true`)：显示整条救援进度条 `[0, revive_progress]`，暖金 `Color("#ffc845")` + 居中文字 `🆘 救援 XX%`；
          - 存活本机玩家：LoL 经典亮翠绿 `Color("#3ee86e")`（血量 `<= 30%` 转为警示橙红 `Color("#ff4757")` 并随 `_pulse_t` 提亮）；顶部叠加 2px 浅色高光条增强立体感；
          - 存活联机队友：LoL 友军天蓝 `Color("#38bdf8")`（血量 `<= 30%` 转为 `#ff6b6b`）；
       4. 护盾叠层 `[hp_frac, sh_end]`：常规护盾银白 `Color("#e6f4ff", 0.94)`，若 `ice_armor_ready` 且护盾为 0 可在右侧画 3px 淡冰蓝边缘高光提示冰甲就绪；护盾段左侧加 1px 亮白分界线；
       5. **原版 LoL 刻度线（Signature Ticks）**：
          - 设 `minor_step: float = 100.0 if display_cap <= 3200.0 else 250.0`，`major_step: float = 1000.0`；
          - 从 `v = minor_step` 递增至 `< display_cap`，在 `x = bar_x + (v / display_cap) * bar_w` 处绘制：
            - 若 `fmod(v, major_step) < 0.01`：2px 宽、通高（100% 血条高度）深黑 `Color(0.04, 0.05, 0.09, 0.88)` 大刻度线；
            - 否则：1px 宽、上部 58% 高度深色 `Color(0.05, 0.07, 0.12, 0.65)` 小刻度线；
       6. **下方 3px 英雄专属能量/充能细条**（位于血条主体正下方 1px 间隔处，高度 `3px`）：
          - 底色 `Color("#101522")`，前景按 `resource_ratio` 绘制 `resource_color`（在 `OVERHEAD` 与 `HUD_BOTTOM` 均可清晰看到）。
       7. **`HUD_BOTTOM` 模式数字叠字**：
          - 居中绘制带 1px 暗影的清晰白字：有护盾时显示 `"%d (+%d盾 %.1fs) / %d"`，无护盾时显示 `"%d / %d"`；
          - 若 `hp_regen >= 0.5` 且 `hp < max_hp - 1.0` 且未倒地，在血条最右侧绘制淡绿 `"+%.1f/s"` 回血速率提示！

#### 2. 接入 3D 战场英雄头顶血条（`scripts/render/BattleStage3D.gd`）
- 新增成员字典：`var _player_hp_bars: Dictionary = {}`（`pid -> ChampionHealthBar`）。
- 新增纯视觉辅助函数 `_compute_hero_resource(world: SimWorld, p: Dictionary) -> Dictionary`（**严禁触碰 `world.rng`**）：
  - `yasuo`：`ratio = clampf(float(p["flow"]) / 100.0, 0.0, 1.0)`，`color = Color("#38bdf8")`
  - `riven`：根据是否进化取 `h_max = 3.0 / 4.4`，`ratio = clampf(float(p["move_charge"]) / h_max, 0.0, 1.0)`，`color = Color("#34d399")`
  - `briar`：若 `frenzy_timer > 0` 则 `clampf(frenzy_timer / 6.0, 0.0, 1.0)` 猩红 `#ff2a55`，否则 E 就绪率 `1.0 - clampf(skill_e_cd / 10.0, 0.0, 1.0)` `#fb7185`
  - `jinx`：若 `passive_buff_timer > 0` 则 `clampf(passive_buff_timer / 4.5, 0.0, 1.0)` `#ffd166`，否则 `clampf(float(p["jinx_kill_accum"]) / 40.0, 0.0, 1.0)` `#ff4fd8`
  - `leona`：`1.0 - clampf(float(p["skill_e_cd"]) / 10.0, 0.0, 1.0)`，`color = Color("#fbbf24")`
  - `xayah`：统计该玩家场上 `world.feathers` 数量，`clampf(float(f_cnt) / 8.0, 0.0, 1.0)`，`color = Color("#c084fc")`
- 在 `_sync_players(world, local_player_id, dt)` 中：
  - 当 `floating_layer != null` 且 `camera != null`：
    - 若 `_player_hp_bars` 没有该 `pid`，创建 `ChampionHealthBar.new()`（`style = OVERHEAD`，`mouse_filter = Control.MOUSE_FILTER_IGNORE`）并添加到 `floating_layer`（使用 `move_child(bar, 0)` 保持在漂浮伤害数字底层，不遮挡伤害跳字！）。
    - 计算头顶世界坐标 `var head_world := Vector3(float(p["x"]), 2.55 + py, float(p["z"]))`；
    - 若 `camera.is_position_behind(head_world)` 则隐藏，否则 `var spos: Vector2 = camera.unproject_position(head_world)`，将血条居中定位于 `spos - Vector2(bar.size.x * 0.5, bar.size.y)`。
    - 传入 `is_local_player = (pid == local_player_id)`、`show_name = (world.players.size() > 1 or world.is_coop)`、`resource` 字典调用 `bar.update_state(...)`。
  - 隐藏原 `_create_player_visual` 中的 3D `name_tag`（因为名字和救援状态已完美整合进更清晰的 2D `ChampionHealthBar` 中，避免头顶双重文字重叠！）。
- 在 `clear_dynamic_entities()` 以及 `_sync_players` 清理离线玩家时，同步 `queue_free()` 并 `erase` 对应的 `_player_hp_bars[pid]`，避免残留幽灵血条！

#### 3. 升级底部 HUD 血条与联机小队状态（`scripts/ui/BattleHudView.gd`）
- 将底部中心栏的 `_hp_bar: ProgressBar` + `_hp_lbl: Label` 替换为 `var _hp_widget: ChampionHealthBar`（`style = ChampionHealthBar.BarStyle.HUD_BOTTOM`），高度 `26px`，直接展示血量、护盾、延迟扣血、100/1000 刻度、英雄能量细条、精准数字与回血速率。
- 在 `update_hud(world, local_player_id)` 中（可给 `update_hud` 增加默认参数 `dt: float = 0.016`，并在 `scripts/Main.gd` 调用处传入实际 `delta` 以确保延迟掉血动画帧率无关）：
  - 调用 `_hp_widget.update_state(...)` 更新本机玩家底部大血条。
  - 在联机小队面板（`_squad_panel`）中：
    - 保留房间码、延迟、每位队友的等级与血量/护盾/倒地救援状态（有护盾时额外显示 `+盾`）；
    - **新增联机强度标签**（如 `👥 %d人联机强化：血量×%.2f · 伤害×%.2f · 怪潮×%.2f`），让玩家直观看到联机动态倍率正在生效！

---

### 模块 B：联机人数越多敌人越强（合理平衡数值 + 全链路确定性）

#### 1. 在 `scripts/core/GameCatalog.gd` 中建立唯一数据源 `COOP_SCALING`
新增常量表与静态方法：

```gdscript
const COOP_SCALING: Dictionary = {
	1: {
		"mob_hp_mul": 1.00,
		"boss_hp_mul": 1.00,
		"pillar_hp_mul": 1.00,
		"dmg_mul": 1.00,
		"spd_mul": 1.00,
		"spawn_rate_mul": 1.00,
		"max_enemies": 230,
		"encircle_count": 28,
		"extra_milestone_elites": 0,
		"gold_bonus_mul": 1.00,
	},
	2: {
		"mob_hp_mul": 1.60,
		"boss_hp_mul": 1.70,
		"pillar_hp_mul": 1.55,
		"dmg_mul": 1.10,
		"spd_mul": 1.03,
		"spawn_rate_mul": 1.30,
		"max_enemies": 280,
		"encircle_count": 34,
		"extra_milestone_elites": 0,
		"gold_bonus_mul": 1.10,
	},
	3: {
		"mob_hp_mul": 2.25,
		"boss_hp_mul": 2.45,
		"pillar_hp_mul": 2.10,
		"dmg_mul": 1.18,
		"spd_mul": 1.06,
		"spawn_rate_mul": 1.58,
		"max_enemies": 330,
		"encircle_count": 40,
		"extra_milestone_elites": 1,
		"gold_bonus_mul": 1.20,
	},
	4: {
		"mob_hp_mul": 2.95,
		"boss_hp_mul": 3.25,
		"pillar_hp_mul": 2.65,
		"dmg_mul": 1.26,
		"spd_mul": 1.08,
		"spawn_rate_mul": 1.85,
		"max_enemies": 380,
		"encircle_count": 46,
		"extra_milestone_elites": 1,
		"gold_bonus_mul": 1.30,
	},
}

static func get_coop_scaling(player_count: int) -> Dictionary:
	return COOP_SCALING[clampi(player_count, 1, 4)]
```

#### 2. 在 `scripts/core/SimWorld.gd` 中统一接入 `get_coop_scaling(players.size())`
新增辅助方法 `func get_coop_scaling() -> Dictionary: return GameCatalog.get_coop_scaling(players.size())` 以及确定性刷怪锚点轮询器：
- 新增状态变量 `var _spawn_anchor_cursor: int = 0`（在 `setup()` 中重置为 `0`，并同步加入 `export_anchor_snapshot()` 与 `apply_anchor_snapshot()` 确保联机锚点快照完全一致！）。
- 新增方法 `func _next_spawn_anchor() -> Dictionary`：
  - 收集所有存活玩家列表 `alive: Array[Dictionary] = []`；
  - 若 `alive.is_empty()` 返回 `_first_alive_player()`；
  - 若 `alive.size() == 1` 返回 `alive[0]`（单人模式零开销、行为 100% 不变）；
  - 否则取 `var chosen: Dictionary = alive[_spawn_anchor_cursor % alive.size()]`，并 `_spawn_anchor_cursor += 1`，返回 `chosen`（**严禁调用 `rng`！绝对确定性**）。
- 将以下 **8 处** 全部接入 `var cscale: Dictionary = get_coop_scaling()`：
  1. **常规波次刷怪速率与同屏上限（`_update_milestone_events` L1001–1007）**：
     - `var spawn_interval: float = lerpf(0.78, 0.26, prog) / float(cscale["spawn_rate_mul"])`
     - `var max_enemies: int = int(cscale["max_enemies"])`
  2. **常规波次锚点分布（`_spawn_enemy_cluster` & `_spawn_enemy_around_players` L5282–5295）**：
     - 将 `var anchor: Dictionary = _first_alive_player()` 改为 `var anchor: Dictionary = _next_spawn_anchor()`，使 2–4 人联机时各路玩家周围都能均匀刷出怪潮，不会只追着 1P 刷怪！
  3. **小怪/精英/守门精英/禁区首领属性（`_spawn_enemy_at` L5298–5325）**：
     - `var p_scale: float = float(cscale["mob_hp_mul"])`（替换原硬编码 `1.0 + (N-1)*0.58`）
     - `speed` 乘以 `float(cscale["spd_mul"])`
     - `contact_damage` 乘以 `float(cscale["dmg_mul"])`
  4. **最终 Boss 亚托克斯属性（`spawn_final_boss` L1318–1333）**：
     - `var p_scale: float = float(cscale["boss_hp_mul"])`（替换原硬编码 `1.0 + (N-1)*0.65`）
     - `speed` 乘以 `float(cscale["spd_mul"])`
     - `contact_damage` 乘以 `float(cscale["dmg_mul"])`（Boss 技能伤害本身派生自 `contact_damage`，因此六向裂地波/飞剑墙等技能也会同步温和提升 `+10%/+18%/+26%`！）
  5. **深渊灭世剑柱血量（`_spawn_boss_pillars` L1354–1358）**：
     - `var p_hp: float = roundf(float(pdef["base_hp"]) * float(cscale["pillar_hp_mul"]) * float(ddef["hp_mul"]))`，防止 3–4 人联机 1 秒融化剑柱。
  6. **360° 铁桶包围圈与冲锋跑道（`_spawn_encirclement_ring` L1036–1045 & `_spawn_stampede_formation` L1055–1065）**：
     - `var ring_cnt: int = int(cscale["encircle_count"])`（1P=`28`, 2P=`34`, 3P=`40`, 4P=`46`）；
     - `lane_dmg` 乘以 `float(cscale["dmg_mul"])`。
  7. **中后期精英里程碑波次（`_update_milestone_events` L955–961）**：
     - 在非第一波精英（或最后两波精英）时：`var base_cnt: int = 2 if _elite_milestones.is_empty() else 1`，当 `prog >= 0.45` 时叠加 `int(cscale["extra_milestone_elites"])`（3P/4P 后期精英波次更有压力与掉落回报！）。
  8. **队友离线动态降档横幅 + 局外结算金联机挑战奖励**：
     - `remove_player`（L468–473）横幅更新为显示新人数与新倍率（如 `"小队变更为 %d 人，敌方倍率已自动下调至 血量×%.2f · 伤害×%.2f · 怪潮×%.2f"`）。
     - 局外结算金（请检查 `Main.gd` 或 `SimWorld.gd` 中应用 `ddef["gold_mul"]` 和 `map_tier` `gold_mul` 的位置），将多人联机挑战奖励 `float(GameCatalog.get_coop_scaling(world.players.size())["gold_bonus_mul"])`（1P=`1.0×` 不变，2P/3P/4P=`1.1×/1.2×/1.3×`）清晰乘入并展示在结算页！

#### 3. 联机大厅实时预览强化倍率（`scripts/ui/LobbyView.gd`）
- 在 `_build_coop_room_panel()`（L468–485，当 `is_online and NetworkManager.roster.size() > 1`）下方增加一行醒目的金色/琥珀提示：
  - `"⚡ %d人联机动态强化：敌人血量 ×%.2f（Boss ×%.2f）· 伤害 ×%.2f · 刷怪密度 ×%.2f · 局外结算金 +%d%%"`

---

## 三、自测与验收标准（Codex 必须全部跑通）

1. **在 `scripts/Main.gd` 冒烟测试中补充针对性断言（不破坏既有断言）**：
   - 验证 `GameCatalog.get_coop_scaling(1..4)` 单调严格递增：
     - `1P` 所有核心倍率严格为 `1.0`、`max_enemies == 230`；
     - `1P < 2P < 3P < 4P` 覆盖 `mob_hp_mul`、`boss_hp_mul`、`pillar_hp_mul`、`dmg_mul`、`spawn_rate_mul`、`max_enemies`。
   - 用相同种子分别创建 **1P / 2P / 4P** 的 `SimWorld`，验证生成同种敌人（如 `swarmling`）、`boss_sovereign` 与 `boss_pillar` 时：
     - `hp_1p < hp_2p < hp_4p`，`dmg_1p < dmg_2p < dmg_4p`；
     - **2P 锁步双端（`w_host` 与 `w_peer`）在 `_next_spawn_anchor()` 轮询多波刷怪后 100% 确定性一致**（`enemies.size()`、坐标、血量、伤害完全相等）。
   - 验证 `BattleStage3D` 在单人与双人 `sync_from_world` 后，`floating_layer` 中正确创建对应数量的 `ChampionHealthBar`（且 `clear_dynamic_entities()` 后归零，无内存泄漏），且 `BattleHudView` 底部 `_hp_widget` 正确同步护盾与血量。
2. **执行无头冒烟测试命令（必须隔离存档并零报错）**：
   ```bash
   export XDG_DATA_HOME="$(mktemp -d)"
   timeout 35s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
   ```
   - 要求退出码 `0`，无任何 `SCRIPT ERROR`、`Parse Error`、`ERROR:`，并输出 `[SmokeTest v6] ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!`。
3. **完成后归档**：
   - 写入执行报告 `/home/mec/文档/lol_game/codex_collab/tasks/TASK-007_swarm_hp_bar_and_coop_scaling_report.md`；
   - 更新 `/home/mec/文档/lol_game/codex_collab/HANDOFF.md` 顶部与台账状态为 `DONE_BY_CODEX`。

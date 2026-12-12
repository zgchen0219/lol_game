# 🛠️ TASK-003：地图三档次自由选 + 路线B立体场景组件 + 守门精英破门动态解锁区

## 一、 设计目标与核心拍板结论

根据已确认的设计决策，本任务完成地图系统的空间与进程重构（与专属怪物包 `TASK-004` 前后衔接）：
1. **美术路线 B（零外部下载 · 组合式立体 3D 建筑组件）**：告别三张地图共用的 16 个纯色方块，按【仓库街区 / 霓虹黑市 / 生化实验室】构建完全差异化的街道掩体布局与多部件立体 3D 预制模型（双层集装箱、起重塔吊、霓虹商铺门头、全息广告牌、半透明生化培养罐、脉冲激光封锁闸门）。
2. **三档次默认全开放自由选（Tier I / Tier II / Tier III）**：大厅可自由切换任意地图的 1/2/3 档次（结算金币倍率分别为 `1.0x` / `1.35x` / `1.75x`），并通过 `"<map_id>@<tier>"` 编码零成本兼容现有联机中继服（无需重启或修改 `server/relay_server.py`）。
3. **时间进度到点刷守门精英，击杀即破门**：
   - **Tier I（核心清剿）**：开放中央核心战区 `[-46, +46] × [-46, +46]`（`92×92m`），紧凑爽刷；
   - **Tier II（封锁突破）**：外接北翼封锁区 `[-46, +46] × [-78, -46]`，入口由红色脉冲激光闸门物理阻隔；对局达 **`32%` 时间进度** 时门前刷出【北翼守门精英】，**击杀瞬间激光门破除**，开放北翼专属特产机关（自动火神炮塔 / 半价VIP黄金轮盘 / 液氮急冻罐与基因强化舱）并必掉【超武权限金卡】；
   - **Tier III（禁区全开）**：在 Tier II 基础上再外接东翼高危禁区 `[+46, +78] × [-46, +46]`；对局达 **`60%` 时间进度** 时刷出【东翼守门精英】，击杀破门后激活**双向战术跃迁跳板（Jump Pad）**并刷出【禁区次级首领】，在终局 Boss 降临前将其击败可获全队悠米海克斯强化 + **终局 Boss 战永久场地支援协议**！

---

## 二、 工程红线（必读）

1. **联机锁步随机数红线**：
   - 在 `SimWorld.gd` 中，所有新增随机逻辑**必须且只能使用 `rng`（如 `rng.randf()`、`rng.randf_range()`）**，**严禁调用全局 `randf()` / `randi()`**，保证主客端同种子同帧输入下 100% 确定性一致！
   - 在 `BattleStage3D.gd` 等纯渲染脚本中，严禁读写 `world.rng`。
2. **Godot 4.7 强类型红线**：
   - 严禁对强类型数组（如 `Array[String]`、`Array[Dictionary]`）使用三元表达式初始化；从 `Dictionary` 取值必须显式使用 `float(...)`、`int(...)`、`str(...)`、`bool(...)`、`Color(...)` 转换。
3. **未解锁区域刷怪隔离红线**：
   - 在激光闸门未破除前，普通刷怪、包围圈、空投箱、悠米任务与虚空试炼**严禁刷新在未解锁的封锁墙后方**！必须通过 `is_point_in_unlocked_bounds(x, z)` 统一约束。
4. **存档隔离红线**：运行冒烟测试必须带 `-- --profile smoketest --smoke-test`。

---

## 三、 分模块详细修改规范

---

### 模块 1：`scripts/core/GameCatalog.gd`（档次常量与地图编码解析）

1. 新增地图档次配置常量 `MAP_TIERS` 与顺序数组 `MAP_TIER_ORDER`：
   ```gdscript
   const MAP_TIER_ORDER: Array[int] = [1, 2, 3]

   const MAP_TIERS: Dictionary = {
   	1: {
   		"tier": 1,
   		"name": "I阶·核心街区",
   		"short_name": "Tier I",
   		"gold_mul": 1.0,
   		"desc": "单区紧凑激战（92×92m），无封锁门",
   	},
   	2: {
   		"tier": 2,
   		"name": "II阶·封锁突破",
   		"short_name": "Tier II",
   		"gold_mul": 1.35,
   		"desc": "32%进度刷守门精英，击杀破门解锁【北翼特产区】（结算金 +35%）",
   	},
   	3: {
   		"tier": 3,
   		"name": "III阶·禁区全开",
   		"short_name": "Tier III",
   		"gold_mul": 1.75,
   		"desc": "双阶段破门解锁【北翼+东翼深层禁区】与跃迁跳板，击败禁区首领获终局支援（结算金 +75%）",
   	},
   }
   ```
2. 新增静态编码/解析函数（用于向后兼容联机协议中的 `"map"` 字符串字段，如 `"warehouse@2"`）：
   ```gdscript
   static func format_map_spec(map_id: String, tier: int) -> String:
   	var clean_map: String = map_id if MAPS.has(map_id) else "warehouse"
   	var clean_tier: int = clampi(tier, 1, 3)
   	return clean_map if clean_tier == 1 else ("%s@%d" % [clean_map, clean_tier])

   static func parse_map_spec(spec: String) -> Dictionary:
   	var raw: String = spec.strip_edges()
   	var m_id: String = raw
   	var t_val: int = 1
   	if raw.contains("@"):
   		var parts: PackedStringArray = raw.split("@")
   		m_id = parts[0]
   		if parts.size() > 1 and parts[1].is_valid_int():
   			t_val = clampi(int(parts[1]), 1, 3)
   	if not MAPS.has(m_id):
   		m_id = "warehouse"
   	return {"map_id": m_id, "tier": t_val}
   ```

---

### 模块 2：`scripts/autoload/MetaProgression.gd` & `scripts/ui/LobbyView.gd`（大厅三档次自由切换与联机同步）

1. **`MetaProgression.gd`**：
   - 新增 `var selected_map_tier: int = 1`（默认全部开放，玩家可随时选 `1 / 2 / 3`）；
   - 在 `load_save()` 与 `write_save()` 中读写 `"selected_map_tier"`（`clampi(int(data.get("selected_map_tier", 1)), 1, 3)`）；
   - 新增 `func select_map_tier(tier: int) -> void`：校验 `1..3` 后更新 `selected_map_tier` 并 `write_save()`。

2. **`LobbyView.gd`**：
   - 解析当前生效地图与档次：
     - 若 `is_online and not is_host`：调用 `var parsed_m: Dictionary = GameCatalog.parse_map_spec(NetworkManager.room_map)` 得到 `eff_map` 与 `eff_tier`；
     - 否则：`eff_map = MetaProgression.selected_map`，`eff_tier = MetaProgression.selected_map_tier`。
   - 创建房间与更新大厅状态时（`create_private_room`、`send_lobby_update`）：传入 `GameCatalog.format_map_spec(MetaProgression.selected_map, MetaProgression.selected_map_tier)` 作为 `map_id` 参数！这样单机与在线房间 100% 自动同步地图与档次，且当 `tier == 1` 时字符串仍为纯 `"warehouse"` / `"outskirts"` / `"lab"`，完全不影响原有的 `--net-test` 断言！
   - 在大厅 `1. 选择战区` 的地图卡片下方（或紧跟 `map_row` 下方）增加一行清晰的 **「战区规模档次（默认全开放）」切换栏**：
     - 横排 3 个按钮对应 `MAP_TIER_ORDER`（`I阶·核心街区` / `II阶·封锁突破 (+35%金)` / `III阶·禁区全开 (+75%金)`），附带当前所选档次的一句话说明 `MAP_TIERS[eff_tier]["desc"]`；
     - 非房主联机时按钮 `disabled = true`；点击切换时调用 `MetaProgression.select_map_tier(t)` 并在联机房主状态下调用 `NetworkManager.send_lobby_update(...)`。
   - 单机发车 `start_match_requested.emit(...)` 时，将 `map_id` 传为 `GameCatalog.format_map_spec(MetaProgression.selected_map, MetaProgression.selected_map_tier)`；发车大按钮文案同步展示当前档次（如 `【幻灵仓库街区 · III阶】`）。

---

### 模块 3：`scripts/core/SimWorld.gd`（三图独立地形 + 激光闸门 + 守门精英破门 + 禁区玩法）

#### 3.1 状态字段与初始化（`setup`）
- 新增成员变量：
  - `var map_tier: int = 1`
  - `var unlocked_gates: Dictionary = {}`（记录 `"gate_tier2": bool`, `"gate_tier3": bool`）
  - `var _gate2_spawned: bool = false`
  - `var _gate3_spawned: bool = false`
  - `var sanctum_cleared: bool = false`
  - `var _sanctum_support_timer: float = 10.0`
- 在 `setup(...)` 中：
  - 使用 `var m_spec: Dictionary = GameCatalog.parse_map_spec(chosen_map)` 解析出 `map_id = str(m_spec["map_id"])`（确保 `world.map_id` 始终为纯 `"warehouse"` / `"outskirts"` / `"lab"`！）与 `map_tier = int(m_spec["tier"])`。
  - 重置 `unlocked_gates = {"gate_tier2": false, "gate_tier3": false}`，`_gate2_spawned = false`，`_gate3_spawned = false`，`sanctum_cleared = false`。
  - 在 `recompute_player_stats` 计算 `gold_mul` 时，乘上 `float(GameCatalog.MAP_TIERS[map_tier]["gold_mul"])`！

#### 3.2 分区边界与三图差异化障碍物布局（`_build_map_layout`）
保持中央 `r <= 21.5m` 通畅以供终局 `20.5m` 锁场决战，构建分区围墙、激光闸门与三图独立掩体（每个 `obstacle` 字典统一包含 `"active": true`, `"gate_id": ""` 字段）：

1. **外围分区封锁墙与动态激光闸门**：
   - **南侧墙 (`z = +46`)** 与 **西侧墙 (`x = -46`)**：始终放置高 `3.6m`、厚 `2.0m` 的战区边界墙（`theme = "sector_wall"`），将南/西边界收束在 `46m` 处。
   - **北侧隔断 (`z = -46`)**：
     - 若 `map_tier == 1`：整条 `x ∈ [-46, +46], z = -46` 封闭为 `sector_wall`。
     - 若 `map_tier >= 2`：左右两段 `x ∈ [-46, -7]` 与 `x ∈ [+7, +46]` 为固定 `sector_wall`；中间缺口 `x ∈ [-7, +7], z = -46` 放置动态闸门障碍物（`half_w = 7.0, half_d = 1.1, height = 3.8, theme = "laser_gate", gate_id = "gate_tier2", active = true`）；并在北翼外围 `z = -78` 及 `x = ±46 (z ∈ [-78, -46])` 围合北翼外墙！
   - **东侧隔断 (`x = +46`)**：
     - 若 `map_tier <= 2`：整条 `x = +46, z ∈ [-46, +46]` 封闭为 `sector_wall`。
     - 若 `map_tier == 3`：上下两段 `z ∈ [-46, -7]` 与 `z ∈ [+7, +46]` 为固定 `sector_wall`；中间缺口 `x = +46, z ∈ [-7, +7]` 放置第二道动态闸门（`half_w = 1.1, half_d = 7.0, height = 4.0, theme = "laser_gate_sanctum", gate_id = "gate_tier3", active = true`）；并在东翼外围 `x = +78` 及 `z = ±46 (x ∈ [46, 78])` 围合东翼禁区外墙！

2. **三张地图核心区 `[-44, +44]` 差异化立体掩体（替换原本千篇一律的方块）**：
   - **`warehouse`（幻灵仓库街区）**：8 组双层货运集装箱走廊（`theme = "shipping_container"`，分布于 `(±26, ±22)`、`(±34, ±8)` 等形成货运巷战掩体）+ 4 座工业起重塔柱（`theme = "crane_pylon"`，位于 `(0, ±32)`、`(±32, 0)`）。
   - **`outskirts`（霓虹商业黑市）**：6 栋街角霓虹商铺建筑（`theme = "neon_shop"`，分布于外环街道）+ 6 座全息霓虹广告牌立柱（`theme = "holo_billboard"`，环绕街口形成风筝绕柱路线）。
   - **`lab`（深渊生化实验室）**：6 座大型六边形对称半透明生化培养舱（`theme = "cryo_vat"`，环绕半径 `27m` 处）+ 4 道防爆隔离短墙（`theme = "lab_bulkhead"`，位于四向走廊口）。

3. **碰撞与刷怪边界适配（关键！）**：
   - 在 `_point_hits_obstacle` 与 `_resolve_obstacle_collision` 中：开头判断 `if not bool(obs.get("active", true)): continue`！这样闸门一旦设 `active = false`，物理阻挡与子弹阻挡立即消失！
   - 新增辅助方法 `is_point_in_unlocked_bounds(x: float, z: float, margin: float = 2.2) -> bool`：
     - 核心区 `absf(x) <= 46.0 - margin and absf(z) <= 46.0 - margin` ➔ `return true`；
     - 北翼区 `map_tier >= 2 and bool(unlocked_gates.get("gate_tier2", false)) and absf(x) <= 46.0 - margin and z >= -78.0 + margin and z <= -46.0 + margin` ➔ `return true`；
     - 东翼区 `map_tier >= 3 and bool(unlocked_gates.get("gate_tier3", false)) and x >= 46.0 - margin and x <= 78.0 - margin and absf(z) <= 46.0 - margin` ➔ `return true`；
     - 否则 `return false`。
   - 在 `_find_open_point_near`、`_spawn_enemy_at`（非特批强制坐标时将越界点 clamp 回当前已解锁区）、`_spawn_yuumi_zone`、`_spawn_belveth_totem` 中使用该检查，确保绝无任何物件刷进未开启的门后！

#### 3.3 到点刷守门精英 & 击杀破门事件流
1. **生成守门精英辅助方法 `_spawn_gatekeeper(gate_id: String, gx: float, gz: float)`**：
   - 预留专属守门怪映射接口 `_get_map_gatekeeper_kind() -> String`：若 `GameCatalog.ENEMIES` 已存在对应地图守门怪（`TASK-004` 将注册 `"gate_loader_mech"` / `"syndicate_enforcer"` / `"mutant_matriarch"`）则使用该专属怪，否则回退使用 `"elite_bruiser"`（使 `TASK-003` 可独立跑通验收！）。
   - 调用 `_spawn_enemy_at(gk_kind, gx, gz)`，并对刚生成的敌人字典设置：
     - `e["is_elite"] = true`
     - `e["unlock_gate_id"] = gate_id`
     - 若为 Tier III 守门员可适当乘 `1.25` 血量系数。
   - 推送醒目横幅 `fx_queue.append({"type": "banner", ...})` 与音效 `"boss_spawn"`。
2. **在 `_update_milestone_events(dt)` 中按进度触发**：
   - 当 `map_tier >= 2 and not _gate2_spawned and not boss_spawned and prog >= 0.32`：
     - `_gate2_spawned = true`
     - `_spawn_gatekeeper("gate_tier2", 0.0, -39.0)`
   - 当 `map_tier >= 3 and not _gate3_spawned and not boss_spawned and prog >= 0.60`：
     - `_gate3_spawned = true`
     - `_spawn_gatekeeper("gate_tier3", 39.0, 0.0)`
3. **在 `_handle_enemy_death` 中处理破门与禁区首领击杀**：
   - 检查 `var u_gate: String = str(e.get("unlock_gate_id", ""))`：
     - 若 `u_gate != ""`：调用 `_unlock_map_gate(u_gate, ex, ez)`！
   - 检查 `if bool(e.get("is_sanctum_boss", false)) and not sanctum_cleared`：
     - `sanctum_cleared = true`
     - 为全队每名玩家增加 `+80` 搜卡币并触发 `_open_yuumi_modal(p_ally)`！
     - 弹出金色横幅 `"★ 深层禁区攻破！全队获海克斯强化，且【终局决战支援协议】已就绪！"`！
4. **`_unlock_map_gate(gate_id: String, death_x: float, death_z: float)` 实现**：
   - `unlocked_gates[gate_id] = true`
   - 遍历 `obstacles`：凡 `str(obs.get("gate_id", "")) == gate_id` 设为 `obs["active"] = false`。
   - 若 `gate_id == "gate_tier2"`（北翼开启，`z ∈ [-74, -52]`）：
     - 在 `(0.0, -54.0)` 掉落 1 张 `"access_card"`（超武进化金卡）；
     - 按 `map_id` 生成北翼特产设施：
       - `warehouse`：在 `(-18.0, -62.0)` 与 `(18.0, -62.0)` 生成 2 座 `kind = "auto_turret"` 机关圈（玩家踩圈 `progress` 满后激活 `16s` 自动火神机炮，每 `0.22s` 对 `15m` 内最近敌人射出高伤机炮弹！）+ 6 个高爆油桶 `explosive_barrel`；
       - `outskirts`：在 `(-18.0, -62.0)`、` (0.0, -65.0)`、`(18.0, -62.0)` 生成 3 座 `kind = "vip_gamble_slot"`（单次仅耗 `20` 搜卡币，头奖率翻倍！）+ 5 个打碎必爆双倍搜卡币的 `supply_crate`；
       - `lab`：在 `(-14.0, -60.0)`、`(14.0, -60.0)`、`(-14.0, -70.0)`、`(14.0, -70.0)` 生成 4 个 `kind = "cryo_canister"` 急冻液氮罐（打爆对 `8.5m` 内所有敌人施加 `4.0s` 冰冻与高额冰伤！）+ 在 `(0.0, -65.0)` 生成 1 座一次性 `kind = "gene_pod"` 基因强化舱（踩满后全队永久 `+180` 最大生命、`+12` 技能急速并回血 `35%`！）。
   - 若 `gate_id == "gate_tier3"`（东翼深层禁区开启，`x ∈ [52, 74]`）：
     - 生成一对**双向战术跃迁跳板 `kind = "jump_pad"`**：A 点位于核心区东侧 `(20.0, 0.0)`（目标指向 `(56.0, 0.0)`），B 点位于东翼禁区内 `(56.0, 14.0)`（目标指向 `(16.0, 0.0)`）。玩家踩上跳板（角色 `jump_pad_cd <= 0.0`）立即腾空跃迁至目标坐标并设 `jump_pad_cd = 3.5s`、给 `0.6s` 短暂无敌！
     - 在 `(64.0, 0.0)` 刷出 **【东翼禁区次级首领】**（调用 `_spawn_sanctum_miniboss(64.0, 0.0)`：血量为普通精英的 `2.2` 倍，带 `is_elite = true, is_sanctum_boss = true`）。
5. **终局 Boss 战支援协议（当 `boss_arena_active and sanctum_cleared`）**：
   - 在 `_update_boss_arena_hazards(dt)` 中每 `11.5s` 触发一次支援：
     - `warehouse`：全队存活玩家获得 `260` 护盾，并在 Boss 头上降下一发 `850 * damage_mul` 的轨道重炮；
     - `outskirts`：向场内 Boss / 剑柱发射 4 枚赏金飞弹，且在 `_damage_enemy` 中若 `sanctum_cleared and map_id == "outskirts"`，根据攻击者当前搜卡币提供最高 `+32%` 额外增伤（每 `50` 币 `+4%`）；
     - `lab`：释放全决战圈超导脉冲（对 Boss 造成冰霜减速 `1.8s`），且在 `_damage_enemy` 中若 `sanctum_cleared and map_id == "lab" and ekind == "boss_pillar"`，对灭世剑柱伤害额外 `+35%`！
6. **顶部目标栏引导（`get_active_objective`）与联机锚点（`export_anchor_snapshot` / `apply_anchor_snapshot`）**：
   - 若场上存在存活的守门精英或禁区次级首领，在 `get_active_objective()` 中展示其名称与剩余血量进度条（优先级仅次于 Boss 与限时事件），让全队清晰知道去哪破门！
   - 在 `export_anchor_snapshot` 中附带 `"gates": unlocked_gates.duplicate(), "sanctum": sanctum_cleared`，客端 `apply_anchor_snapshot` 同步状态并同步 `obstacles` 中对应 `gate_id` 的 `active` 布尔值。

---

### 模块 4：`scripts/render/BattleStage3D.gd` & `scripts/ui/MinimapRadar.gd`（路线 B 立体建筑模型 + 动态激光门渲染 + 雷达标识）

1. **`BattleStage3D.gd` 组合式立体场景构件**：
   - 升级 `rebuild_arena(world)`：按 `obs["theme"]` 组装有层次感的复合 `Node3D`（双层错位集装箱+警示条、塔吊立柱+顶部发光球、霓虹商铺招牌+发光檐口、双柱全息屏幕、半透明青绿圆柱生化罐、科幻倒角分区墙）。
   - 对带 `gate_id != ""` 的 `laser_gate` / `laser_gate_sanctum`：
     - 左右两端创建不随门消失的金属门柱；
     - 中间创建 3 道发光横梁能量束 + 半透明脉冲力场幕墙，存入字典 `_gate_visuals[int(obs["id"])]`；
     - 在 `sync_from_world` 中每帧读取 `bool(obs.get("active", true))`：开启前力场幕墙做呼吸闪烁，破门后立即隐藏力场幕墙并将门柱指示灯变为亮绿色 `#38f2af`！
   - 在 `_draw_ground_zones` 与 `_sync_crates` 中为新增的 `auto_turret`、`vip_gamble_slot`、`gene_pod`、`jump_pad`、`cryo_canister` 绘制醒目的地面科技环与立体标识。
2. **`MinimapRadar.gd` 雷达升级**：
   - 绘制障碍物时：若 `not bool(obs.get("active", true))` 直接跳过；若 `str(obs.get("gate_id", "")) != ""` 且处于激活封锁态，用醒目的亮红色 `#ff2a55`（Tier II 门）或亮紫色 `#c77dff`（Tier III 门）绘制粗封锁线！
   - 为 `auto_turret`、`vip_gamble_slot`、`gene_pod`、`jump_pad` 添加清晰雷达小圆点标识。

---

## 四、 自测与验收标准

1. **标准无头冒烟测试**：
   ```bash
   export XDG_DATA_HOME="$(mktemp -d)"
   timeout 25s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
   ```
2. **新增三档次与破门机制专项断言（可集成至冒烟测试或独立无头验证脚本，临时文件测完即删）**：
   - 验证 `warehouse@2`、`outskirts@3`、`lab@3` 解析正确，`Tier 1/2/3` 封锁墙与 `is_point_in_unlocked_bounds` 严格阻挡越界刷怪；
   - 快进或推进至 `32%` 与 `60%` 进度，断言守门精英准时刷新，击杀后 `unlocked_gates["gate_tier2"] == true` 且对应 `obstacle["active"] == false`，北翼特产机关、双向 `jump_pad`、东翼禁区首领及终局支援协议全部正常工作且 `BattleStage3D` / `MinimapRadar` 渲染零报错；
   - 验证双端 `SimWorld` 在 `outskirts@3` 下跑满多帧及破门事件后，锁步坐标与 `anchor_snapshot` 100% 一致！
3. **交付归档**：完成后写入 `/home/mec/文档/lol_game/codex_collab/tasks/TASK-003_tiered_maps_and_gates_report.md` 并更新 `HANDOFF.md`。

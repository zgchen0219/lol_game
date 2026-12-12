# 🛠️ TASK-001：武器 1～6 级递进攻击特效 & 分层专属音效落地执行规范

- **派单方**: Antigravity
- **执行方**: Neon
- **项目根目录**: `/home/mec/文档/lol_game`
- **Godot 可执行文件**: `/home/mec/.local/bin/godot` (`v4.7.2.stable`)
- **完成报告写入路径**: `/home/mec/文档/lol_game/neon_collab/tasks/TASK-001_vfx_sfx_report.md`

---

## 0. 当前代码基线与红线约束（执行前必读）

### 0.1 已就绪的前置基线（请勿回退或破坏）
1. **`scripts/render/SynthSfx.gd` 已升级完毕**：
   - 已升级为 32kHz 立体声 6 引擎程序化合成器（支持 `sine`、`tri`、`saw`、`square`、`noise` 滤波噪声、`fm_metal` 双算子金属共鸣、延迟多音符编排 `delay`、立体声声像 `pan` 及 `±6%` 微随机音高抖动）。
   - 入口签名为 `play_sound(sound_name: String, level: int = 1)`（`level` 取值 `1..6`，其中 `6` 代表超武形态，合成器内部会根据 `level` 自动叠加高频泛音与 `Sub-Bass` 低频重击）。
   - 已内置的全部可用 `sound_name` 列表：
     - 近战与技能：`katana_thrust`、`wind_tornado`、`iaido_cut`、`phantom_blade`、`claw_rend`、`briar_scream`、`shark_chomp`、`bunny_slam`、`shield_bash`、`solar_flare`、`hammer_quake`、`slicer_whir`
     - 远程与重武：`plasma_pop`、`uwu_pew`、`feather_throw`、`feather_recall`、`crossbow_twang`、`rpg_launch`、`zap_chain`、`boomerang_spin`、`fire_lob`、`poison_hiss`、`mine_drop`、`mine_blast`、`orbital_blast`、`train_horn`
     - 通用与交互：`shoot`、`hit`、`crit`、`explosion`、`freeze`、`pickup_exp`、`pickup_gold`、`level_up`、`evolve`、`skill_e`、`skill_r`、`boss_spawn`
2. **`scripts/Main.gd`（第 317～321 行）已支持双参数音效回调**：
   `func(snd: String, lv: int = 1) -> void: sfx.play_sound(snd, lv)`。

### 0.2 架构与语法红线约束（严禁违反）
1. **联机帧同步确定性红线**：
   - `scripts/core/SimWorld.gd` 是纯确定性帧同步模拟层（`RefCounted`），双端（`w_host` 与 `w_peer`）依赖完全一致的 `rng` 调用次数保持零漂移。
   - **严禁在 `SimWorld.gd` 中为了纯视觉/音效表现新增任何 `rng.randf()` / `rng.randi_range()` 调用！** 任何视觉火花、电弧抖动、碎石粒子随机性必须只在渲染层 `scripts/render/BattleStage3D.gd` 中使用全局 `randf()` / `randf_range()` 生成。
2. **Godot 4.7 GDScript 语法红线**：
   - 严禁对强类型数组使用三元表达式（例如 `var arr: Array[Vector3] = [a] if cond else [b]` 在 Godot 4.7 下会报编译期类型推断错误），必须先 `var arr: Array[Vector3] = []` 再通过 `if/else` `.append(...)`。
   - 所有循环倒序遍历 `enemies` 时若内部调用了 `_damage_enemy`，必须保留顶部的 `if ei >= enemies.size(): continue` 越界保护。

---

## 1. 修改任务一：`scripts/Main.gd`（个人分级微震屏过滤）

在 `scripts/Main.gd` 第 `310`～`316` 行的本地事件过滤循环中，将 `screen_shake` 也纳入按 `player_id` 过滤（使玩家重武器的微震屏只震动自己的屏幕，不干扰联机队友；而无 `player_id` 的 Boss 全屏震屏依然对全队生效）：

```gdscript
	for ev in raw_events:
		var ev_owner: String = str(ev.get("player_id", ""))
		var etype: String = str(ev.get("type", ""))
		if (etype == "banner" or etype == "sfx" or etype == "screen_shake") and ev_owner != "" and ev_owner != my_pid:
			continue
		events.append(ev)
```

---

## 2. 修改任务二：`scripts/core/SimWorld.gd`（注入 `level`、`owner_id`、20把武器专属音效与分级微震屏）

统一计算武器视觉阶梯等级：
`var vfx_lv: int = 6 if evolved else int(slot["level"])`（取值 `1..6`），玩家 ID 字符串：`var pid_str: String = str(p["id"])`。

### 2.1 英雄位移被动与主动技能 `[E]` / `[R]`（约第 1568～1980 行）
1. **`_trigger_riven_bunny_hop(p, slot)`（约第 1568～1610 行）**：
   - `riven_cleave` 事件补充 `"level": 6 if evolved else lvl, "owner_id": str(p["id"])`；
   - `"sfx"` 改为 `{"type": "sfx", "sound": "bunny_slam", "level": 6 if evolved else lvl}`；
   - 当 `(evolved or lvl >= 5) and does_knockup` 时，追加个人微震屏：
     `fx_queue.append({"type": "screen_shake", "player_id": str(p["id"]), "intensity": 0.24 if evolved else 0.14, "duration": 0.16})`。
2. **`_end_briar_frenzy(p, early_cancel)`（约第 1612～1652 行）**：
   - `briar_scream_cone` 补充 `"level": 5, "owner_id": str(p["id"])`；
   - `"sfx"` 改为 `{"type": "sfx", "sound": "briar_scream", "level": 5}`。
3. **`_cast_skill_e(p, mx, mz)`（约第 1654～1790 行）**：
   - 移除原本顶部统一的 `fx_queue.append({"type": "sfx", "sound": "skill_e"})`，改为按英雄播放专属音效并补充特效字段：
     - `jinx`：`jinx_trap` 区域带 `"level": 4`，播 `{"type": "sfx", "sound": "zap_chain", "level": 4}`；
     - `yasuo`：`yasuo_dash_streak` 补充 `"level": 4, "owner_id": str(p["id"])`，播 `{"type": "sfx", "sound": "wind_tornado", "level": 4}`；
     - `xayah`：`xayah_recall_beam` 补充 `"level": 5, "owner_id": str(p["id"])`，播 `{"type": "sfx", "sound": "feather_recall", "level": 5}`；
     - `riven`：`riven_cleave` 补充 `"level": 4, "owner_id": str(p["id"])`，播 `{"type": "sfx", "sound": "bunny_slam", "level": 4}`；
     - `leona`：`leona_shield_ram` 补充 `"level": 4, "owner_id": str(p["id"])`，播 `{"type": "sfx", "sound": "shield_bash", "level": 4}`。
4. **`_cast_skill_r(p)`（约第 1792～1978 行）**：
   - 移除顶部统一 `"skill_r"` 音效，改为各英雄专属大招音效，且所有生成投射物/区域/瞬态特效均补充 `"level": 6, "owner_id": str(p["id"])`：
     - `jinx`：`jinx_rocket` 带 `"level": 6`，播 `rpg_launch` (`level: 6`)；
     - `yasuo`：`yasuo_omni_slash` 带 `"level": 6, "owner_id": str(p["id"])`，播 `iaido_cut` (`level: 6`)；
     - `xayah`：`feather_shot` 带 `"level": 6`，播 `feather_recall` (`level: 6`)；
     - `briar`：`briar_claws` 带 `"level": 6, "owner_id": str(p["id"])`，播 `claw_rend` (`level: 6`)；
     - `riven`：`riven_crescent` 带 `"level": 6`，播 `katana_thrust` (`level: 6`)；
     - `leona`：`leona_solar` 带 `"level": 6`，播 `solar_flare` (`level: 6`)。

### 2.2 全部 20 把武器的等级透传与专属音效对照表（约第 2037～2865 行）
1. **所有 `projectiles.append({...})`**：
   - 玩家武器投射物一律新增字段 `"level": vfx_lv`（`_fire_yasuo_whirlwind` 中为 `6 if evolved else int(slot["level"])`）；
   - 敌方投射物（`stampede_boar`、`boss_sword`、`enemy_orb`）新增 `"level": 1`。
2. **所有玩家武器 `zones.append({...})`**：
   - `fire_pool`、`train_track`、`annihilator_beam`、`poison_pool`、`sea_mine_zone`、`radiant_aura` 一律新增 `"level": vfx_lv`；
   - `_ensure_radiant_zone` 更新已有光环时同步写入 `z["level"] = 6 if evolved else int(slot["level"])`。
3. **20 把武器逐项改动明细**：
   - `yasuo_tempest`：
     - 平A `yasuo_thrust` 补充 `"level": vfx_lv, "evolved": evolved, "owner_id": pid_str`，音效改为 `"katana_thrust", "level": vfx_lv`；
     - 满剑意 `_fire_yasuo_whirlwind` 音效改为 `"wind_tornado", "level": (6 if evolved else int(slot["level"]))`。
   - `xayah_dagger`：音效改为 `"feather_throw", "level": vfx_lv`。
   - `briar_slash`：`briar_claws` 补充 `"level": vfx_lv, "owner_id": pid_str`，新增音效 `{"type": "sfx", "sound": "claw_rend", "level": vfx_lv}`。
   - `jinx_meow`：`jinx_muzzle` 补充 `"level": vfx_lv, "angle": base_angle, "owner_id": pid_str`，音效改为 `"plasma_pop", "level": vfx_lv`。
   - `leona_shield`：`leona_sunburst` / `leona_shield_ram` 补充 `"level": vfx_lv, "owner_id": pid_str`，新增音效 `{"type": "sfx", "sound": "shield_bash", "level": vfx_lv}`。
   - `crossbow`：音效改为 `"crossbow_twang", "level": vfx_lv`；当 `vfx_lv >= 4` 时在发射点追加后坐力气环 `{"type": "ring_pulse", "x": px, "z": pz, "radius": 1.4 + float(vfx_lv) * 0.15, "color": Color("#ff9f1c"), "level": vfx_lv, "owner_id": pid_str, "duration": 0.18}`。
   - `uwu_blaster`：新增音效 `{"type": "sfx", "sound": "uwu_pew", "level": vfx_lv}` 与小型青色枪口闪光 `jinx_muzzle` (`color: Color("#4deeea"), level: vfx_lv, owner_id: pid_str`)。
   - `radiant_field`：每次脉冲追加轻量波纹 `{"type": "radiant_pulse_fx", "x": px, "z": pz, "radius": eff_r, "level": vfx_lv, "owner_id": pid_str, "duration": 0.25}`；`super_nova` 时播放 `"solar_flare", "level": 5`。
   - `cyclonic_slicers`：可见切割触发时追加 `{"type": "sfx", "sound": "slicer_whir", "level": vfx_lv}`。
   - `blade_o_rang`：新增音效 `{"type": "sfx", "sound": "boomerang_spin", "level": vfx_lv}`。
   - `iceblast_armor`：`_trigger_ice_nova` 中 `ring_pulse` 补充 `"level": 6 if bool(slot.get("evolved", false)) else int(slot.get("level", 1)), "owner_id": str(p["id"])`。
   - `iaido_slash`：`iaido_flash` 补充 `"level": vfx_lv, "owner_id": pid_str`，音效改为 `"iaido_cut", "level": vfx_lv`。
   - `phantom_blades`：音效改为 `"phantom_blade", "level": vfx_lv`。
   - `shark_bite`：`shark_jaws` 补充 `"level": vfx_lv, "owner_id": pid_str`，音效改为 `"shark_chomp", "level": vfx_lv`；当 `vfx_lv >= 5` 时追加个人微震屏 `intensity: 0.22 if evolved else 0.14, duration: 0.16`。
   - `titan_hammer`：`hammer_quake` 补充 `"level": vfx_lv, "owner_id": pid_str`，音效改为 `"hammer_quake", "level": vfx_lv`；当 `vfx_lv >= 5` 时追加个人微震屏 `intensity: 0.30 if evolved else 0.18, duration: 0.20`。
   - `statikk_blade`：`slash_arc` 与 `chain_lightning` 均补充 `"level": vfx_lv, "owner_id": pid_str`，新增音效 `{"type": "sfx", "sound": "zap_chain", "level": vfx_lv}`。
   - `fishbones_rpg`：音效改为 `"rpg_launch", "level": vfx_lv`；在 `_detonate_projectile` 中若 `style == "rpg_shell"` 且 `int(proj.get("level", 1)) >= 5`，追加个人微震屏 `intensity: 0.26 if bool(proj["evolved"]) else 0.16, duration: 0.18`。
   - `tesla_rifle`：音效改为 `"zap_chain", "level": vfx_lv`；在 `_update_projectiles` 中 `tesla_bolt` 触发的 `chain_lightning` 补充 `"level": int(proj.get("level", 1)), "owner_id": str(proj["owner_id"])`。
   - `ricochet_batblade`：音效改为 `"boomerang_spin", "level": vfx_lv`；在 `_update_projectiles` 撞墙反弹与敌群弹射分支追加小型紫晶火花 `{"type": "ring_pulse", "x": float(proj["x"]), "z": float(proj["z"]), "radius": 1.15, "color": Color("#ff5ae2") if bool(proj["evolved"]) else Color("#e0aaff"), "level": int(proj.get("level", 1)), "owner_id": str(proj["owner_id"]), "duration": 0.16}`。
   - `ember_shortbow`：抛射光束 `xayah_recall_beam` 补充 `"level": vfx_lv, "owner_id": pid_str, "color": Color("#ff6b35")`，音效改为 `"fire_lob", "level": vfx_lv`。
   - `city_transit`：铺设铁轨时追加音效 `{"type": "sfx", "sound": "train_horn", "level": vfx_lv}`；`_update_zones` 中 `train_track` 生成 `train_car` 投射物时传入 `"level": int(z.get("level", 1))`，并将震屏标上 `"player_id": str(owner_p["id"]), "intensity": 0.18 + float(int(z.get("level", 1))) * 0.03`。
   - `annihilator`：`_update_zones` 中 `annihilator_beam` 倒计时结束引爆时，替换为立体天基光柱事件：
     ```gdscript
     var b_lv: int = int(z.get("level", 1))
     fx_queue.append({
         "type": "orbital_sky_beam",
         "x": float(z["x"]), "z": float(z["z"]),
         "radius": float(z["radius"]),
         "level": b_lv,
         "evolved": bool(z["evolved"]),
         "owner_id": str(z["owner_id"]),
         "duration": 0.46,
     })
     fx_queue.append({"type": "sfx", "sound": "orbital_blast", "level": b_lv})
     if b_lv >= 5:
         fx_queue.append({"type": "screen_shake", "player_id": str(z["owner_id"]), "intensity": 0.34 if bool(z["evolved"]) else 0.22, "duration": 0.22})
     ```
   - `paw_poisoner`：生成毒沼时追加低频嘶嘶声 `{"type": "sfx", "sound": "poison_hiss", "level": vfx_lv}`。
   - `sea_mine`：投雷时追加 `{"type": "sfx", "sound": "mine_drop", "level": vfx_lv}`；`_update_zones` 中 `sea_mine_zone` 引爆时将 `"sfx"` 改为 `"mine_blast", "level": int(z.get("level", 1))`，并在 `ring_pulse` 中带上 `"level": int(z.get("level", 1)), "owner_id": str(z["owner_id"])`（`lv >= 4` 时额外爆出一圈内层高光水花环）。

---

## 3. 修改任务三：`scripts/render/BattleStage3D.gd`（4 阶视觉递进、3D 弹道尾迹与友军特效柔化）

### 3.1 基础状态、音效等级透传与友军透明度系数
1. 新增成员变量 `var _proj_trails: Dictionary = {}`，并在 `clear_dynamic_entities()` 中调用 `_proj_trails.clear()`。
2. 在 `ingest_fx_events` 中修改 `"sfx"` 分支为：
   ```gdscript
   "sfx":
       on_sfx.call(str(ev["sound"]), int(ev.get("level", 1)))
   ```
3. 新增辅助方法 `_ally_alpha_mul(owner_id: String, local_player_id: String) -> float`：
   ```gdscript
   func _ally_alpha_mul(owner_id: String, local_player_id: String) -> float:
       if owner_id == "" or owner_id == "enemy" or owner_id == local_player_id:
           return 1.0
       return 0.65
   ```
4. 在 `sync_from_world(world, local_player_id, dt)` 中将 `local_player_id` 传入 `_sync_projectiles(world, local_player_id, dt)` 与 `_draw_transient_fx(world, local_player_id, dt)`。

### 3.2 全局投射物 1～6 级复合弹头与 3D 丝带尾迹
1. **`_create_proj_node(proj)` 按 `lv = int(proj.get("level", 1))` 阶梯升级**：
   - 计算等级缩放：`var lv_sc: float = 0.88 + float(lv) * 0.13`（敌方子弹保持 `1.0`）。
   - `tornado`：风环层数设为 `var rings: int = clampi(1 + int((lv + 1) / 2), 2, 5)`；`lv >= 5` 增加中心亮白旋转风芯柱；`lv == 6` 外环带金青流光。
   - `train_car`：`lv >= 3` 组合车顶导流罩与前方探照光束片；`lv == 6` 升级为金紫宽体特快车头。
   - 其余玩家投射物（`jinx_tracer`、`feather_shot`、`crossbow_bolt`、`rpg_shell`、`tesla_bolt`、`uwu_laser`、`boomerang`、`batblade`、`phantom_slash`）：
     - 尺寸乘上 `lv_sc`，材质透明度乘上友军系数；
     - 当 `lv >= 3` 时：改用 `Node3D` 根节点包裹主弹体，并在中心叠加一枚 `0.55` 倍尺寸的纯白高亮内芯 `MeshInstance3D`（`Color(1.0, 1.0, 1.0, 0.94)`）；
     - 当 `lv >= 5` 时：额外挂载一枚小型 `TorusMesh` 能量光环或交叉尾翼，使满级与超武弹头一眼可见质变！
2. **`_sync_projectiles` 记录轨迹并在 `_draw_transient_fx` 绘制 3D 渐变拖尾**：
   - 在 `_sync_projectiles` 中为每个玩家投射物（及 `boss_sword`）维护 `_proj_trails[pid]`：
     - 当新位置与上次采样点距离 `>= 0.18` 时，压入 `pts` 前端；最大长度 `max_pts = clampi(2 + lv, 3, 8)`（`Lv.1` 短尾 ➔ `Lv.6` 长虹尾迹）；
     - 投射物移除时同步 `_proj_trails.erase(pid)`。
   - 在 `_draw_transient_fx` 开头将判空条件改为 `if _transient_fx.is_empty() and _proj_trails.is_empty(): return`；
   - 遍历 `_proj_trails`，对相邻轨迹点 `(p_a, p_b)` 用 `_append_oriented_rect` 绘制逐节收窄、Alpha 衰减的彩色流光带（乘上 `_ally_alpha_mul`）；当 `lv >= 3` 时在中心叠加 `0.36` 倍宽度的纯白高亮光芯带！

### 3.3 旋风切割器与地面持续区域 1～6 级进化
1. **`_sync_players` 中的 `cyclonic_slicers`**：
   - 刀轮尺寸按 `(0.88 + float(slicer_lv) * 0.10) * area_mul` 放大；
   - 颜色分 4 阶：`1~2级` `#7bf1a8` ➔ `3~4级` `#38f2af` ➔ `5级` `#ffe066` ➔ `6级超武` `#3bf0ff`；
   - 在 `_draw_ground_zones` 中，若玩家 `cyclonic_slicers` 可见且等级 `>= 3`，在 `orbit_r` 处绘制高速风轨环（`>= 5` 级绘制双圈风轨 + 四向切割星芒）。
2. **`_draw_ground_zones` 中的武器区域（读取 `z_lv = int(z.get("level", 1))`，乘上 `_ally_alpha_mul`）**：
   - `radiant_aura`：`1~2级` 基础光环；`3~4级` 内部绘制随 `world.elapsed_time` 旋转的八芒星阵（`_append_oriented_rect` 旋转叠加）；`5~6级` 内外双圈光环 + 双层逆旋日冕星纹！
   - `fire_pool` / `poison_pool`：`3~4级` 增加高亮内圈沸腾环；`5~6级` 沿边缘立起 `5` 道高度随正弦波起伏的立体火舌/毒雾片（`_append_vertical_wall`）！
   - `annihilator_beam`：`3~4级` 增加十字瞄准刻度线；`5~6级` 增加旋转八芒星锁定阵 + 细垂直导引光束！
   - `train_track`（玩家召唤的列车轨道）：在矩形底带两侧绘制高亮紫青双铁轨线与等距横向枕木条！

### 3.4 `_draw_transient_fx` 近战与爆发武器的 4 阶递进几何绘制
在 `_draw_transient_fx` 中统一提取：
```gdscript
var lv: int = int(fx.get("level", 6 if bool(fx.get("evolved", false)) else 1))
var a_mul: float = _ally_alpha_mul(str(fx.get("owner_id", "")), local_player_id)
var alpha: float = (1.0 - t) * 0.92 * a_mul
```
并升级以下各特效分支：
1. **`yasuo_thrust`（斩钢闪）**：
   - `1~2级`：银青剑身 + 纯白剑芯；
   - `3~4级`：追加 `±0.40 rad` **V 型破风气浪双翼** + 剑尖 `_append_star8` 十字寒芒；
   - `5级`：沿剑身绘制 `3` 道横向破空风环；
   - `6级`：金青双色加宽贯日剑芒 + 双层破风翼 + 地面裂风线！
2. **`briar_claws`（木枷血爪）**：
   - `1~2级`：3 道猩红爪痕；
   - `3~4级`：**5 道黑红暗影衬底 + 亮红内刃的双层扇面锯齿爪**；
   - `5级`：爪尖前端连起一道横扫半月猩红血浪弧（`_append_sector`）；
   - `6级`：巨型双十字 X 断头斩 + 地面八芒血星震爆！
3. **`riven_cleave`（兔兔跳）**：
   - `1~2级`：单道竖劈剑弧 + 4 道短裂纹；
   - `3~4级`：**内外双圈扩散震波环** + **6 道翠绿符文地裂纹**；
   - `5级`：落点外围等距升起 **3 根十字立体翠绿符文晶柱**（`_append_vertical_wall`）；
   - `6级`：金橙+翠绿双色陨坑震波 + 8 道熔岩裂纹 + 高耸巨剑光壁！
4. **`leona_shield_ram` & `leona_sunburst`（盾牌猛击）**：
   - `shield_ram`：`1~2级` 单面金盾墙 ➔ `3~4级` 前中后 **3 重递进幻影圣盾阵** ➔ `5级` 盾心绽放十字圣光辉耀 + 扇形地面圣纹；
   - `sunburst`：升级为内外 **双层逆向旋转八芒星烈阳圣徽** + 外扩圣光波！
5. **`iaido_flash`（居合·拔刀斩）**：
   - `1~2级`：单道雪白拔刀弧；
   - `3~4级`：叠加偏转 `0.28 rad` 的冰蓝残影追斩 + 刀心四角寒星；
   - `5级`：**X 型十字空间裂隙斩** + 扩散真空白环；
   - `6级`：紫、青、白三色六向次元碎裂斩笼！
6. **`shark_jaws`（狂鲨噬咬）**：
   - `1~2级`：上下双红弧咬合；
   - `3~4级`：上下颚各排布 **4 枚交错咬合的立体三角利齿** + 暗红漩涡底盘；
   - `5~6级`：咬合中心冲起**立体猩红血泉立柱** + 鲜血冲击外环！
7. **`hammer_quake`（泰坦震荡锤）**：
   - `1~2级`：单圈琥珀震波 + 4 道裂纹；
   - `3~4级`：**内外双层错时地震波** + 6 道熔岩裂纹；
   - `5~6级`：中心冲起**立体金橙岩浆火柱** + 8 向崩山星芒！
8. **`chain_lightning`（电刀 / 磁暴枪）**：
   - `1~2级`：折线电弧；
   - `3~4级`：**双股交错电弧**（外层主题色 + 内层纯白电芯）+ 每个节点绘制小型电火花圈；
   - `5~6级`：用 `_append_oriented_rect` 绘制**立体宽幅雷霆光带** + 节点八芒电光星！
9. **`jinx_muzzle` & `xayah_recall_beam`**：
   - `jinx_muzzle` 尺寸随 `lv` 放大，`lv >= 4` 叠加双色星芒；
   - `xayah_recall_beam` 支持自定义 `fx.get("color", Color(0.85, 0.40, 1.0))`（兼容火弓橙红抛射弧）并随 `lv` 加宽内芯。
10. **新增 `orbital_sky_beam` & `radiant_pulse_fx` 两个 `match` 分支**：
    - `orbital_sky_beam`：绘制两片正交（`0` 与 `PI * 0.5`）高达 `20.0m` 的 `_append_vertical_wall` 贯通天地激光巨柱（外层粉红/金红宽光柱 + 内层纯白高能光芯，宽度随 `1.0 - t` 收束）+ 地面双层扩散爆破环！
    - `radiant_pulse_fx`：绘制柔和扩散金环（外圈 `alpha * 0.36`），`lv >= 4` 附带内圈星纹闪烁。

---

## 4. 验收测试与交单步骤

1. **运行无头全量冒烟测试（必跑）**：
   ```bash
   timeout 15s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
   ```
   - 通过标准：退出码为 `0`，输出包含 `ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!`，且无任何 `SCRIPT ERROR` 或 `Parse Error`（退出时的 DummyRenderer RID 提示属 Godot `--headless` 正常现象）。
2. **写入完成报告并更新看板**：
   - 按 `PROTOCOL.md` 模板将修改摘要与测试输出写入 `/home/mec/文档/lol_game/neon_collab/tasks/TASK-001_vfx_sfx_report.md`；
   - 将 `/home/mec/文档/lol_game/neon_collab/HANDOFF.md` 中的状态更新为 `DONE_BY_NEON`。

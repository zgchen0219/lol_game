# 🛠️ TASK-004：三张地图 9 种专属新怪像素生成、差异化 AI 与禁区首领技能方案

## 一、 背景与设计目标

在 `TASK-003` 完成「三档次地图 + 动态激光闸门 + 北翼/东翼禁区架构」的基础上，本任务彻底解决**“不同地图怪物同质化”**问题，采用 **路线 B（扩展内置 Python 像素生成器 + 引擎自动导入）** 为三张地图注入截然不同的怪物生态与应对策略：
1. **幻灵仓库街区（3 种专属怪）**：主打**正面重盾减伤冲撞 + 掩体后越障迫击炮 + 重锤裂地机甲守门员**；
2. **霓虹商业黑市（3 种专属怪）**：主打**残影绕后闪现刺客 + 偷搜卡币逃跑（追杀双倍爆币）小鬼 + 电磁护盾召怪统领**；
3. **深渊生化实验室（3 种专属怪）**：主打**死亡留酸液并分裂双小怪的软泥 + 绿色光束连线回血加速的辅助水母 + 孵卵喷酸畸变母体**。

---

## 二、 工程红线（必读）

1. **联机锁步随机数红线**：
   - `SimWorld.gd` 内所有新增随机判定、位置偏移、刷怪抽取**必须 100% 使用 `rng`（`rng.randf()` / `rng.randf_range()` / `rng.randi_range()`）**，严禁调用全局 `randf()` / `randi()`！
2. **新 PNG 资源导入红线**：
   - 运行 `python3 tools/generate_placeholder_sprites.py` 生成新 `.png` 后，**必须执行一次 Godot 无头导入命令**：
     ```bash
     export XDG_DATA_HOME="$(mktemp -d)"
     /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game --import
     ```
     确保 `assets/sprites/*.png.import` 全部生成且 `load("res://assets/sprites/<name>.png")` 在无头与窗口模式下均返回非空 `Texture2D`！
3. **Godot 4.7 强类型红线**：禁止强类型数组使用三元表达式；`Dictionary` 取值显式转型。

---

## 三、 分模块详细实现规范

---

### 模块 1：`tools/generate_placeholder_sprites.py`（生成 9 种新怪双帧像素图 + 地砖纹理升级）

在 `tools/generate_placeholder_sprites.py` 中新增以下 **9 种专属怪物**（以及为原本复用贴图的 `abyss_hopper` 补上独立青色跳蛙精灵图 `abyss_hopper.png`）的 `16×14`～`20×18` 双帧动作像素矩阵（帧 1 与帧 2 有明显迈步/挥爪/浮动动画差异，`scale = 4`）：

1. **`cargo_bulldozer.png`（重装推土机甲虫）**：深灰履带底盘 + 醒目亮橙黄宽幅推土铲盾前装甲 + 红色独眼传感器。
2. **`mortar_crab.png`（电磁迫击炮蟹）**：暗蓝甲壳六足蟹 + 背部高耸的青白发光电磁迫击炮筒。
3. **`gate_loader_mech.png`（失控货运巨像 · 仓库守门/禁区精英）**：宽肩工业黄黑条纹重型机甲 + 左右双液压巨锤手臂（`scale = 4`，矩阵 `20×18`）。
4. **`neon_stalker.png`（霓虹幽影刺客）**：深紫紧身潜行服 + 双手反握品红霓虹光刃 + 飘动残影围巾。
5. **`coin_snatcher.png`（黑市窃币小鬼）**：狡黠赛博小鬼 + 背部抗着硕大的亮金色钱袋（带醒目金光高光）。
6. **`syndicate_enforcer.png`（财阀护卫统领 · 黑市守门/禁区精英）**：紫金装甲大衣领主 + 胸前青蓝六角护盾核心与肩炮（矩阵 `20×18`）。
7. **`split_ooze.png`（腐化分裂软泥）**：荧光毒绿果冻状半圆软泥躯体 + 内部悬浮两颗亮黄分裂细胞核。
8. **`bio_tether.png`（原初共生水母）**：青绿发光伞盖悬浮水母 + 下垂摆动的 4 条翠绿能量触须。
9. **`mutant_matriarch.png`（零号畸变母体 · 实验室守门/禁区精英）**：深紫膨大生化虫母躯干 + 多颗猩红复眼与背部发光毒囊（矩阵 `20×18`）。
10. **顺手升级 3 张地板贴图（`build_floor_tile`）**：在保持柔和低对比不晃眼的前提下，为 `floor_tile.png` 增加工业铆钉与黄黑微标线，为 `floor_outskirts.png` 增加霓虹街砖双色边线，为 `floor_lab.png` 增加科技十字格栅节点。

生成后执行 `--headless --import` 生成 `.import` 文件。

---

### 模块 2：`scripts/core/GameCatalog.gd`（注册 9 种专属新怪与地图刷怪配置）

1. 在 `ENEMIES` 中将 `abyss_hopper["sprite_path"]` 更新为 `"res://assets/sprites/abyss_hopper.png"`，并新增 9 种专属敌人定义（千血刻度校准）：

| `kind` | `name` | 所属地图 | `base_hp` | `speed` | `radius` | `contact_damage` | `armor` | `exp_reward` | `gold_reward` |
| :--- | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `"cargo_bulldozer"` | `"重装推土机甲虫"` | `warehouse` | `480.0` | `4.5` | `0.95` | `225.0` | `36.0` | `30.0` | `8` |
| `"mortar_crab"` | `"电磁迫击炮蟹"` | `warehouse` | `260.0` | `3.8` | `0.82` | `180.0` | `16.0` | `26.0` | `7` |
| `"gate_loader_mech"` | `"失控货运巨像 [守卫]"` | `warehouse` | `7200.0` | `5.2` | `1.50` | `320.0` | `35.0` | `200.0` | `75` |
| `"neon_stalker"` | `"霓虹幽影刺客"` | `outskirts` | `175.0` | `7.4` | `0.66` | `245.0` | `4.0` | `24.0` | `7` |
| `"coin_snatcher"` | `"黑市窃币小鬼"` | `outskirts` | `310.0` | `6.6` | `0.72` | `140.0` | `10.0` | `28.0` | `16` |
| `"syndicate_enforcer"` | `"财阀护卫统领 [守卫]"` | `outskirts` | `6800.0` | `5.5` | `1.45` | `305.0` | `28.0` | `200.0` | `95` |
| `"split_ooze"` | `"腐化分裂软泥"` | `lab` | `290.0` | `4.8` | `0.84` | `195.0` | `8.0` | `22.0` | `6` |
| `"split_ooze_mini"` | `"微型毒液软泥"` | `lab`（分裂子体） | `95.0` | `7.2` | `0.50` | `130.0` | `0.0` | `8.0` | `2` |
| `"bio_tether"` | `"原初共生水母"` | `lab` | `250.0` | `4.6` | `0.76` | `165.0` | `6.0` | `28.0` | `7` |
| `"mutant_matriarch"` | `"零号畸变母体 [守卫]"` | `lab` | `7000.0` | `5.0` | `1.52` | `315.0` | `26.0` | `200.0` | `80` |

> 注：`split_ooze_mini` 复用 `res://assets/sprites/split_ooze.png`，在渲染层缩小 `pixel_size * 0.65` 即可！

2. 在 `MAPS` 各条目中补充字段：
   - `"exclusive_mobs": ["cargo_bulldozer", "mortar_crab"]`（黑市：`["neon_stalker", "coin_snatcher"]`；实验室：`["split_ooze", "bio_tether"]`）
   - `"gatekeeper_elite": "gate_loader_mech"`（黑市：`"syndicate_enforcer"`；实验室：`"mutant_matriarch"`）

---

### 模块 3：`scripts/core/SimWorld.gd`（差异化刷怪池 + 6 大专属怪机制 + 3 大守卫精英技能）

#### 3.1 地图差异化刷怪池（`_update_milestone_events`）
- 当 `prog >= 0.10` 时，常规刷怪池留出 **`32%` 权重** 刷新当前 `GameCatalog.MAPS[map_id]["exclusive_mobs"]` 中的本地图专属怪（2 种各占约 `16%`），并在 Tier II / Tier III 新区域解锁瞬间，在新区域内部额外刷出 2～3 组本地图专属怪驻防！
- 将 `TASK-003` 中的 `_get_map_gatekeeper_kind()` 与 `_spawn_sanctum_miniboss()` 正式绑定到 `str(GameCatalog.MAPS[map_id]["gatekeeper_elite"])`，常规里程碑精英波次（`_elite_milestones`）也可 50% 概率刷出本地图专属精英！

#### 3.2 六种常规专属怪核心战斗机制
1. **🚜 重装推土机甲虫 (`cargo_bulldozer`)**：
   - **正面合金铲盾减伤**：在 `_damage_enemy` 中，若 `ekind == "cargo_bulldozer"` 且未处于眩晕/冰冻、且 `not ignore_half_armor`：计算怪物朝向 `(e["vx"], e["vz"])` 与攻击者方向夹角，若攻击者位于其正前方 `110°` 扇形内，受到的伤害乘 `0.50`（引导玩家走位绕侧后或使用破甲武器）！
   - **直线推铲冲锋**：在 `_update_enemies` 中每 `4.2s`（距离玩家 `< 10.5m`）蓄力 `0.55s`（地面生成橙色窄矩形预警 `boss_line`）后以 `16.5 m/s` 直线推铲冲撞 `0.45s`，撞中玩家造成接触伤害并小幅击退。
2. **💣 电磁迫击炮蟹 (`mortar_crab`)**：
   - 距离玩家 `< 14.5m` 时保持中远距离游走，每 `3.2s` 朝玩家当前位置（带轻微移动预判）发射越障高空迫击炮：在落点生成 `radius = 2.6, duration = 1.05s` 的红色预警轰炸圈（可复用 `hopper_leap` 或新增 `mortar_shell` 区域类型），倒计时结束炸开造成范围伤害（完全无视集装箱掩体阻挡，逼迫蹲掩体玩家走位）！
3. **⚡ 霓虹幽影刺客 (`neon_stalker`)**：
   - 高移速追击；当距离玩家 `< 8.5m` 且 `attack_timer <= 0.0`（冷却 `4.0s`）时，在原地留下一团品红残影粒子（`fx_queue`），瞬移闪现至目标玩家侧后方 `2.2m` 处（校验 `is_point_in_unlocked_bounds` 且不卡墙），随后 `0.35s` 后发起一次近身突刺！
4. **💰 黑市窃币小鬼 (`coin_snatcher`)**：
   - 初始状态 `e["stolen_credits"] = 0` 时全速冲向最近玩家；
   - 一旦碰撞接触玩家且玩家 `credits > 0`：偷走 `mini(15, int(p["credits"]))` 搜卡币（`p["credits"] -= stolen`，设 `e["stolen_credits"] = stolen`），弹出飘字 `"-15 搜卡币!"` 并立即切换为**像赏金甲虫一样背向玩家加速逃跑（持续 `9.0s`，超时逃脱则消失）**！
   - 在它逃脱前将其击杀（`_handle_enemy_death`）：若 `int(e.get("stolen_credits", 0)) > 0`，除了基础掉落外，额外在原地爆出 **3 枚总价值 `35` 搜卡币** 的黄金币雨！即使未偷到币被秒杀，也必掉 1 枚 `16` 币大金币！
5. **🧪 腐化分裂软泥 (`split_ooze` & `split_ooze_mini`)**：
   - 当母体 `split_ooze` 死亡时（`_handle_enemy_death`）：
     - 在原地生成一滩持续 `3.2s`、半径 `2.4m` 的毒绿减速酸液区 `kind = "acid_puddle"`（玩家踩中移速降低 `28%` 并受轻微持续腐蚀伤害）；
     - 立即在左右两侧偏移 `±0.8m` 处分裂生成 **2 只 `split_ooze_mini`**！
6. **🧬 原初共生水母 (`bio_tether`)**：
   - 倾向于停留在距离玩家 `7.0～10.0m` 的中后排；
   - 每帧自动寻找自身 `8.5m` 范围内血量最高的一只非水母友方怪物（优先精英/重甲怪），记录 `e["tether_target_id"] = int(ally_e["id"])`：
     - 被连线的目标怪物移动速度额外 `+25%`，且每秒恢复 `3.5%` 最大生命（上限不超过 `max_hp`）！玩家必须按 `[C]` 手动点掉后排水母才能高效处理前排大怪！

#### 3.3 三大地图守门/禁区首领专属技能（`_update_enemies` 精英分支扩展）
在保留精英基础压迫感的同时，按 `ekind` 赋予差异化招式：
- **`gate_loader_mech`（失控货运巨像）**：蓄力重锤砸地，向前方扇面同时铺出 **3 道呈 `28°` 夹角的裂地冲击波预警线（`boss_line`）**。
- **`syndicate_enforcer`（财阀护卫统领）**：每 `6.5s` 开启持续 `2.2s` 的电磁护盾（`e["enforcer_shield_timer"] = 2.2`，期间护甲临时 `+60`），并同时在身旁召唤 2 只 `coin_snatcher` 干扰玩家！
- **`mutant_matriarch`（零号畸变母体）**：每 `5.8s` 向玩家方向铺设扇形生化酸液预警区，并在身旁孵化 2 只 `baneling`（剧毒自爆虫）冲向玩家！

---

### 模块 4：`scripts/render/BattleStage3D.gd` & `scripts/ui/MinimapRadar.gd`（新怪视觉反馈）

1. **`BattleStage3D.gd`**：
   - `split_ooze_mini`：在 `_sync_enemies` 中设置 `sprite.pixel_size = base_px * 0.65` 且 `modulate = Color("#b7efc5")`。
   - `coin_snatcher`：当 `int(e.get("stolen_credits", 0)) > 0`（已得手逃跑中）时，周身/头顶闪烁亮金色光环或脉冲提示，提醒玩家集火追杀！
   - `syndicate_enforcer`：当 `float(e.get("enforcer_shield_timer", 0.0)) > 0.0` 时，渲染半透明青蓝色护盾光圈。
   - `bio_tether`（共生水母连线）：在 `_draw_ground_zones`（或瞬态光束网格）中，若 `int(e.get("tether_target_id", 0)) > 0`，在水母与被连线目标怪之间绘制一条醒目的翠绿色 `#38f2af` 能量连接光带！
   - `acid_puddle`（软泥死亡酸液洼）：在 `_draw_ground_zones` 中绘制毒绿色 `#80ff72` 半透明地面腐蚀圆盘。
2. **`MinimapRadar.gd`**：
   - 将 3 种新的守门/禁区精英统一按精英金点高亮；携带赃款逃跑中的 `coin_snatcher` 用闪烁亮黄点标注。

---

## 四、 自测与验收标准

1. **像素精灵生成与导入校验**：
   ```bash
   python3 /home/mec/文档/lol_game/tools/generate_placeholder_sprites.py
   export XDG_DATA_HOME="$(mktemp -d)"
   /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game --import
   ```
   确认 `assets/sprites/` 下全部 10 张新增怪物 `.png` 及其 `.png.import` 文件均已生成。

2. **全套无头冒烟测试 + 9 种新怪专项行为断言**：
   ```bash
   export XDG_DATA_HOME="$(mktemp -d)"
   timeout 25s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
   ```
   并在测试中验证：
   - 全部 9 种新怪（含 `split_ooze_mini`）在 `BattleStage3D` 中加载精灵纹理均非 `null`，零渲染报错；
   - 断言 `cargo_bulldozer` 正面受击减伤生效、背后受击全额伤害；
   - 断言 `coin_snatcher` 接触偷币并被击杀后爆出双倍金币；
   - 断言 `split_ooze` 死亡生成 `acid_puddle` 与 2 只 `split_ooze_mini`；
   - 断言 `bio_tether` 自动建立 `tether_target_id` 并为友军回血；
   - 断言三张图的 `Tier III` 模式分别刷出对应的专属守门精英（`gate_loader_mech` / `syndicate_enforcer` / `mutant_matriarch`），且双端联机锁步 100% 零误差！

3. **交付归档**：完成后写入 `/home/mec/文档/lol_game/codex_collab/tasks/TASK-004_map_exclusive_monsters_report.md`，并将 `HANDOFF.md` 中对应状态更新为 `DONE_BY_CODEX`。

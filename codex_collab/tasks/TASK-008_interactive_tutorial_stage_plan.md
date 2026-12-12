# TASK-008 执行方案：单机交互式新手教程关卡（幻灵新兵训练营 · 金克丝专属）

- **状态**: `PENDING_CODEX`
- **优先级**: P0（新手全机制上手引导）
- **协作规范**: 请严格遵守 `/home/mec/文档/lol_game/codex_collab/PROTOCOL.md` 中的三条全局红线（联机锁步确定性、Godot 4.7 强类型语法、冒烟测试必须带 `-- --profile smoketest --smoke-test`）。

---

## 一、需求定位与硬性约束

1. **仅限单机模式**：新手教程入口仅在单机模式下可用；当处于联机房间（`NetworkManager.is_online()`）时禁用按钮并提示「退出联机房间后可进入新手训练营」。教学逻辑绝不干扰常规单人或 1～4P 联机锁步模拟。
2. **默认固定英雄**：固定选用 **金克丝（`jinx`）** 作为教学基础角色，最直观演示移动射击、`[C]` 自动/手动瞄准切换、点爆油桶、技能 `[E]/[R]` 与超武觉醒。
3. **“做中学”全机制覆盖**：通过 4 个阶段 / 7 个实战步骤，借助 **3D 脚下动态金色指路箭 + 交互设施 2D 悬浮铭牌 + 激光封锁门分段开放 + 右上角任务进度条**，教会玩家游戏内**全部基础操作、全部可交互设施、升级/刷新/锁定、特殊事件、精英破门、超武进化与终局 Boss 剑柱转火**。
4. **防卡死与可跳过**：
   - 教学局开启「新兵防暴毙保护」：英雄血量最低锁在 `max_hp * 0.15`（不死亡、不打断教程）；
   - HUD 顶部提供随时可点的 **`⏭ 跳过本步`** 按钮，暂停菜单可随时返回大厅；
   - 首次通关奖励 **`+300 局外金币`**（重复游玩不再重复发放，且教学局不污染正式局 `best_kills` / `victories` 战绩，仅在首次通关时标记 `tutorial_completed = true` 并发放奖励）。

---

## 二、逐文件设计与实现清单

### 1. 持久化首通状态：`scripts/autoload/MetaProgression.gd`
- 新增状态字段：`var tutorial_completed: bool = false`（在 `load_save()` 读取 `bool(data.get("tutorial_completed", false))`，在 `write_save()` 持久化写入 `"tutorial_completed": tutorial_completed`）。
- 新增方法：
  ```gdscript
  func record_tutorial_clear(bonus_gold: int = 300) -> int:
  	if tutorial_completed:
  		return 0
  	tutorial_completed = true
  	gold += bonus_gold
  	write_save()
  	return bonus_gold
  ```

### 2. 新建独立教学导演：`scripts/core/TutorialDirector.gd`（`class_name TutorialDirector extends RefCounted`）
采用外挂导演模式，仅当 `world.tutorial_mode == true` 时被 `SimWorld` 驱动，彻底与常规刷怪/联机逻辑解耦！

#### 2.1 教学场地布局（`build_layout(world: SimWorld) -> void`）
- 复用高审美像素地图 `warehouse`（`map_id = "warehouse"`, `map_tier = 3` 以便天然具备核心区 + 北翼 + 东翼三个连贯片区，以及现成的 `gate_tier2` 北翼红激光门与 `gate_tier3` 东翼紫激光门！）。
- 清空随机初始木箱与随机设施，改由 `TutorialDirector` 精准放置带教学定位的交互点与少量遮挡集装箱（确保路径开阔、无卡脚）：
  - **南/中核心训练区**（玩家出生在 `(0.0, 14.0)`）：
    - Step 1 移动打卡圈 `tutorial_waypoint` 位于 `(0.0, 4.0)`（半径 `3.2m`）；
    - Step 2 教学 `supply_crate`（`(-6.0, -2.0)`）与 `explosive_barrel`（`(6.0, -2.0)`，旁刷 4 只低血量靶子虫）；
    - **阶段 3 交互设施展示环**（在核心区顺时针清晰排布，间距 ≥ 12m，互不重叠）：
      1. 治疗信标 `healing_beacon`：`(-18.0, 0.0)`
      2. 地图超级机关 `map_device`：`(-14.0, -16.0)`（初始预充能 `progress = 1.0` 就绪！）
      3. 幸运老虎机 `gamble_slot`：`(14.0, -16.0)`（初始冷却 `timer = 0.0`）
      4. 诅咒祭坛 `cursed_shrine`：`(18.0, 0.0)`
      5. 战术跳板 `jump_pad`：`(12.0, 12.0)`（落地目标 `(0.0, -12.0)`）+ 自动炮台 `auto_turret`：`(2.0, -12.0)`（初始就绪）
  - **两道教学激光门**：
    - `gate_tier2`（北门 `(0.0, -46.0)`）：由 Step 6 的守门精英击杀后解除，进入北翼演练场！
    - `gate_tier3`（东门 `(46.0, 0.0)`）：教学局可保持视觉展示并在 Step 6 同步解除或保持封锁作为高阶地图预告（推荐：Step 6 守门精英直接解锁北门 `gate_tier2`，通往北翼迷你 Boss 战区，路线最顺直！）。

#### 2.2 7 个实战步骤状态机（`enum Step { MOVE_AND_SHOOT, AIM_AND_CRATES, LEVEL_AND_SKILLS, INTERACT_FACILITIES, YUUMI_EVENT, GATEKEEPER_AND_EVOLVE, MINI_BOSS, COMPLETED }`）
每进入新步骤自动推送一条简洁 `banner`（1 行标题 + 1 行操作指引），并在满足目标后延迟 `0.45s` 自动切下一步；支持 `skip_current_step()` 随时跳到下一步（并自动补齐前置状态如解锁技能/打开激光门，确保跳过后绝不卡关！）：

1. **`Step 0 · MOVE_AND_SHOOT`（基础移动、自动射击与经验拾取）**
   - 生成 1 个地面蓝圈打卡点 `(0.0, 4.0)` + 3 只弱化 `swarmling`（血量 `55`）。
   - 完成条件：玩家走入打卡圈 **且** 击杀这 3 只小怪（或击杀数 `>= 3`）。
   - 完成后自动在原位补落几颗大经验球，引导进入 Step 1。
2. **`Step 1 · AIM_AND_CRATES`（`[C]` 切换瞄准 + 木质补给箱与高爆红油桶）**
   - 在 `(-6.0, -2.0)` 生成 `supply_crate`，在 `(6.0, -2.0)` 生成 `explosive_barrel`（周围放 4 只静止/慢速低血 `swarmling`）。
   - 记录玩家是否按过 `[C]`（检测 `aim_mode` 切换）以及油桶/木箱是否被打爆；油桶或木箱破损时强制保证掉落 1 个 `health_pack` 和 1 个 `magnet_orb`。
   - 完成条件：切换过一次瞄准模式 `[C]` **且** 打爆红油桶与木质补给箱（任一已破则高亮提示另一个）。
3. **`Step 2 · LEVEL_AND_SKILLS`（升级选卡 / 刷新锁定 + `[E]` 与 `[R]` 技能释放）**
   - 进入时直接调用 `world.grant_player_exp` 让玩家先升至 **Lv.3**（触发首次教学选卡；选卡窗口顶部显示教学小贴士：`按 [1/2/3] 选卡，可点右上 [F] 刷新或 🔒 锁定下回保留`）；
   - 玩家关闭选卡后提示按 **`[E]`** 释放金克丝陷阱；
   - 释放 `[E]` 后立刻补发经验升至 **Lv.6**（再体验一次选卡并解锁 `[R]`），在前方刷 5 只慢速小怪，提示按 **`[R]`** 释放超究极死神飞弹；
   - 完成条件：选完卡 + 放过 1 次 `[E]` + 放过 1 次 `[R]`。
4. **`Step 3 · INTERACT_FACILITIES`（全地图 5 类可交互设施逐一亲手触发）**
   - 内部子阶段 `facility_sub: int = 0..4`，按顺序高亮指引（一次只激活指向当前那一个设施的金色指路箭，避免满屏乱指！）：
     - `sub 0` **治疗信标**：进入子步骤时把玩家血量安全调至 `max_hp * 0.62`（直观展示 `TASK-007` 掉血白条！），走进 `healing_beacon` 绿圈触发回血即完成；
     - `sub 1` **地图超级机关**：在机关前方刷 5 只测试怪，走进 `map_device` 蓝圈触发扫射清怪即完成；
     - `sub 2` **幸运老虎机**：若玩家 `credits < 60` 自动补至 `60`，走进 `gamble_slot` 金圈完成一次摇奖（教学局保证抽到正面金币/强化奖励，不给坑人负面）即完成；
     - `sub 3` **诅咒祭坛**：走进 `cursed_shrine` 红圈完成献祭并选完弹出的悠米强化卡即完成；
     - `sub 4` **战术跳板 & 自动炮台**：踩一次 `jump_pad` 飞跃至自动炮台旁（触发跳跃飞行并体验炮台开火）即完成全部 5 项交互！
5. **`Step 4 · YUUMI_EVENT`（特殊事件：悠米花瓶任务 + 卑尔维斯试炼说明）**
   - 直接在 `(0.0, -24.0)` 生成简化版 `yuumi_zone`（或 3 个发光 `yuumi_vase` 花瓶，倒计时宽裕设为 `60s`）；
   - 玩家踩圈并打碎 3 个花瓶（选完奖励卡）即完成；任务卡同时简短说明「正式局中段还会刷出卑尔维斯 12 秒守点试炼，守住可得超武进化卡」。
6. **`Step 5 · GATEKEEPER_AND_EVOLVE`（守门精英破门 + 拾取权限卡体验「超武觉醒」）**
   - 在北门前 `(0.0, -37.0)` 刷新 1 只弱化版守门精英 `gate_loader_mech`（血量调整为约 `650`、`unlock_gate_id = "gate_tier2"`）；
   - 同时为了保证玩家必定亲手体验到「超武觉醒」，在精英被击杀掉落 `access_card` 前，将金克丝主武器 `jinx_powpow` 补到满级 Lv.5 并赋予对应进化被动（查 `GameCatalog.WEAPONS["jinx_powpow"]["evolve_passive"]`），确保拾取掉落的金色 `access_card` 后 **100% 弹出超武觉醒进化卡**！
   - 完成条件：击杀守门精英（自动破开北翼激光门 `gate_tier2`）**且** 拾取权限卡完成超武进化选卡！
7. **`Step 6 · MINI_BOSS`（北翼演练场：迷你亚托克斯预警躲避 + 深渊灭世剑柱转火）**
   - 引导玩家穿过刚解锁的北门进入北翼 `(0.0, -58.0)`，召唤 1 只教学版低血量 `boss_sovereign`（名称 `"原初统帅 · 亚托克斯 [训练投影]"`，血量约 `2400`，伤害降为 `0.45×`）；
   - 开战 1.5s 后释放 1 次可见红线/红圈预警攻击（提示走位躲开红色预警）；
   - 当 Boss 血量降至 `<= 60%` 时，必定立起 **1 根低血量深渊灭世剑柱 (`boss_pillar`，血量约 `450`)**，横幅强提示按 `[C]` 集火拆毁剑柱；
   - 击败训练投影 ➜ 进入 `Step 7 · COMPLETED`，设置 `world.outcome = "victory"` 并播报 **「🎓 幻灵新兵训练通关！全部机制已掌握！」**！

#### 2.3 对外查询接口（供渲染层与 HUD 使用，纯只读、零 `rng`）
- `get_guide_objective() -> Dictionary`：返回 `{ "kind": "tutorial", "title": "🎓 新兵训练 (X/7) · ...", "detail": "...", "progress": float, "target_x": float, "target_z": float, "has_target": bool }`。
- `get_world_callouts() -> Array[Dictionary]`：返回当前阶段需要在场景里展示的设施/目标悬浮铭牌列表 `[{ "x": float, "z": float, "y": float, "title": String, "desc": String, "color": Color, "highlight": bool }]`（例如 `💚 治疗信标 / 进圈快速回血`、`🎰 幸运老虎机 / 花费金币抽奖`、`🩸 诅咒祭坛 / 献祭血量换强力强化`、`🚀 战术跳板 / 踩踏飞跃防线` 等）。
- `get_step_summary() -> Dictionary`：`{ "step": int, "total": 7, "title": String, "hint": String, "can_skip": bool }`。

### 3. 轻量挂载至 `scripts/core/SimWorld.gd`
- 新增字段：
  - `var tutorial_mode: bool = false`
  - `var tutorial_director: TutorialDirector = null`
- 在 `setup()` 中增加可选尾部默认参数 `is_tutorial: bool = false`（保持对所有既有 7 参数调用的 **100% 向后兼容**！）：
  - 当 `is_tutorial == true` 时：强制 `is_coop = false`、`tutorial_mode = true`、`map_id = "warehouse"`、`map_tier = 3`、`difficulty_id = "story"`；创建 `tutorial_director = TutorialDirector.new(self)`，用 `tutorial_director.build_layout()` 替代常规随机箱子/设施，并跳过常规随机初始怪。
- 在 `step(dt, frame_inputs)` 中：
  - 当 `tutorial_mode == true` 时，跳过常规 `_update_milestone_events(dt)`（不再按时间乱刷随机怪或倒计时强制招 Boss），改为调用 `tutorial_director.step(dt, frame_inputs)`；
  - 将玩家触发事件（瞄准模式切换、释放 E/R、打爆木箱/油桶、触发信标/机关/老虎机/祭坛/跳板、完成花瓶、击杀守门精英、拾取权限卡、拆毁剑柱、击杀 Boss）通过轻量回调 `tutorial_director.on_event(event_name, payload)` 通知导演推进状态（**仅在 `tutorial_director != null` 时调用，常规模式零开销**）。
- 在 `_damage_player()` 中：当 `tutorial_mode` 时，扣血后若 `float(p["hp"]) < max_hp * 0.15`，钳制为 `max_hp * 0.15`（新兵防暴毙保护，绝不在教程中死亡卡死）。
- 在 `get_active_objective()` 中：若 `tutorial_mode and tutorial_director != null`，优先返回 `tutorial_director.get_guide_objective()`。
- 新增 `func skip_tutorial_step() -> void` 转发给 `tutorial_director.skip_current_step()`。
- **确定性红线**：当 `tutorial_mode == false` 时，不执行任何 `TutorialDirector` 代码、不新增/修改任何 `rng` 调用！

### 4. 场景内视觉指引：`scripts/render/BattleStage3D.gd`
- 新增 2 个仅在 `world.tutorial_mode` 激活的轻量视觉元素（常规模式完全隐藏、零额外节点）：
  1. **脚下金色导引箭 + 脉冲打卡圈**：在 `_draw_ground_zones` 中，若 `world.tutorial_mode` 且 `obj.get("has_target", false)`，当玩家离目标距离 `> 3.5m` 时，从玩家脚下朝目标方向绘制醒目金色发光指向箭（复用 `_append_oriented_rect` / `_append_ring`），并在目标点绘制柔和呼吸脉冲高亮圈！
  2. **交互点 2D 悬浮说明铭牌**：在 `floating_layer` 中维护 `_tutorial_callouts: Array[PanelContainer]`，按 `world.tutorial_director.get_world_callouts()` 投影至每个教学设施/靶子/油桶/木箱上方（深色半透明胶囊面板 + 1～2 行中文说明，例如 `🛢️ 高爆红油桶` / `按[C]切手动瞄准点爆`），在 `clear_dynamic_entities()` 与退出教学时彻底清理！

### 5. 大厅入口、局内教学条与结算衔接：`LobbyView.gd` / `BattleHudView.gd` / `Main.gd`
- **`scripts/ui/LobbyView.gd`**：
  - 新增信号：`signal start_tutorial_requested()`；
  - 在大厅操作栏醒目位置增加 **`🎓 新手教程（金克丝 · 全机制演练）`** 按钮：
    - 若 `not MetaProgression.tutorial_completed`：显示绿色/金色高亮描边与副标签 `首通赠 +300 局外金`；
    - 若已通关：显示 `🎓 重温新手教程（已通关）`；
    - 若 `NetworkManager.is_online()`：自动 `disabled = true`，Tooltip/文案提示「退出联机房间后可进入新手训练营」。
- **`scripts/ui/BattleHudView.gd`**：
  - 新增信号：`signal tutorial_skip_step_requested()`；
  - 仅在 `world.tutorial_mode` 时，在右上目标卡下方展示紧凑的 **`⏭ 跳过本步`** 按钮，并在选卡弹窗顶部追加 1 行教学小贴士（仅教学局显示）；
  - 教学局通关结算页 (`_render_result_menu`) 显示专属祝贺标题 **`🎓 幻灵新兵训练通关！`**，展示首通奖励 `+300 局外金币`（若已领过则提示「已领取过首通奖励」），并提示玩家前往大厅「局外强化」消费升级！
- **`scripts/Main.gd`**：
  - 连接 `lobby_view.start_tutorial_requested` ➜ `_on_start_tutorial()`：确保处于单机模式，构造单人 `jinx` 阵容，调用 `world.setup(777001, roster, MetaProgression.upgrades, 600.0, "warehouse@3", "story", false, true)` 进入训练营；
  - 连接 `hud_view.tutorial_skip_step_requested` ➜ `world.skip_tutorial_step()`；
  - 在 `_bank_rewards_if_needed()` 中：当 `world.tutorial_mode` 时，不走正式局 `record_run_result`（避免污染 `victories`/`best_kills`），而是在 `world.outcome == "victory"` 时调用 `MetaProgression.record_tutorial_clear(300)`。

---

## 三、自动化冒烟测试与验收标准（Codex 必须全部跑通）

1. **在 `scripts/Main.gd` 无头冒烟测试中新增完整「新手教程全流程通关测试」**（不影响原有单人/联机断言）：
   - 以 `is_tutorial = true` 启动金克丝单人教学局，校验：
     - 初始英雄为 `jinx`，`tutorial_mode == true`，`tutorial_director != null`，`get_world_callouts()` 非空；
     - 模拟玩家受到巨额致命伤害（如 `_damage_player(p, 99999.0)`），断言血量仍 `>= max_hp * 0.15`（防暴毙保护生效）；
     - 推进并验证全部 **7 个教学步骤**（含移动打卡、打爆木箱/油桶+切瞄准、升级选卡+放 E/R、5 类交互设施逐一触发、悠米花瓶任务、守门精英破门+拾取权限卡实现超武进化、迷你 Boss 剑柱与击杀通关），并测试 `skip_tutorial_step()` 正常推进不报错；
     - 验证最终 `world.outcome == "victory"`、`MetaProgression.record_tutorial_clear(300)` 首次返回 `300` 且二次调用返回 `0`（不重复发金）；
     - 验证 `BattleStage3D` 渲染教学局调用 `sync_from_world` 创建悬浮铭牌且 `clear_dynamic_entities()` 后全部释放归零。
2. **必须通过以下命令（零报错、退出码 `0`）**：
   ```bash
   export XDG_DATA_HOME="$(mktemp -d)"
   export XDG_CONFIG_HOME="$(mktemp -d)"
   /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game --import
   timeout 40s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
   ```
3. **完成后归档**：
   - 写入 `/home/mec/文档/lol_game/codex_collab/tasks/TASK-008_interactive_tutorial_stage_report.md`；
   - 更新 `/home/mec/文档/lol_game/codex_collab/HANDOFF.md` 顶部与台账状态为 `DONE_BY_CODEX`。

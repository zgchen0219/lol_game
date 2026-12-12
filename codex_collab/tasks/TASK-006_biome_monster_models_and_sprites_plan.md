# 🛠️ TASK-006：三图全套生态化高精怪物精灵重绘 + 2.5D/3D 混合怪物模型同步升级

## 一、 背景与设计目标

在 `TASK-005` 将三张地图全面升级为 **「🌅 幻灵暮光港区 / 🏮 霓虹星夜商街 / 💎 深渊白金研究所」** 后，如果场上刷出的常规小怪仍然是早期 `14×8` 像素的粗糙紫色外星虫，会与新地图严重割裂！
本任务实现**“怪物模型与地图风格 100% 同步进化”**：
1. **三张地图拥有各自独立的全套常规波次小怪外观与命名**：进入海港打的是**港区失控工程机蟹与油桶自爆蛛**，进入商街打的是**街头霓虹机械猎犬与过载灯笼爆弹**，进入研究所打的是**深渊白金逃逸实验体与高压培养爆囊**！
2. **像素精灵精度跃升（多层立体光影重绘）**：升级 `tools/generate_placeholder_sprites.py`，将小怪与专属怪从早期扁平色块升级为 **`24×24`～`34×34` 多阶明暗着色（深色描边 + 主体色 + 暗部体积阴影 + 亮部高光 + 发光核心）** 的精致双帧精灵图，特别确保研究所怪物带有深海蓝黑清晰描边，在明亮钛白甲板上锐利醒目不融底！
3. **2.5D + 3D 混合立体怪物模型（`BattleStage3D.gd`）**：为怪物挂载**随移动朝向旋转的共享网格 3D 立体模型部件**（正面 3D 铆钉钢盾 / 防暴电磁盾 / 六角力场盾、背部搏动 3D 油桶/灯笼/培养球、肩部 3D 炮管/悬浮棱镜环、脚下主题生态底座环），让怪物真正融入新 3D 光影与实时阴影场景！

---

## 二、 工程红线（必读）

1. **联机锁步确定性红线（最高优先级）**：
   - `SimWorld.gd` 中怪物的底层机制 ID（`swarmling`, `shellback`, `baneling`, `abyss_hopper`, `spitter`, `elite_bruiser` 及 9 种地图专属怪 ID）与碰撞半径/血量数值保持兼容；
   - **严禁在 `SimWorld.gd` 中新增全局 `randf()`/`randi()` 调用，且尽量不打乱现有 `rng` 调用序列**（常规波次提前专属怪权重直接复用已有的 `var roll: float = rng.randf()` 即可，零额外 `rng` 开销！）；
   - `BattleStage3D.gd` 中所有 3D 模型部件旋转与呼吸动画仅读取怪物现有的 `vx, vz, elapsed_time, anim_seed`，严禁调用 `world.rng`。
2. **性能与资源共享红线**：
   - 同屏最多有 `230` 只怪物，`BattleStage3D.gd` 中新增的怪物 3D 配件**必须复用在 `_init_shared_resources()` 中预创建的共享 `Mesh` 与按地图/类型缓存的共享 `StandardMaterial3D`**（严禁每只小怪每帧 `new()` 新材质或新 Mesh！）。
3. **新贴图无头导入红线**：运行 `python3 tools/generate_placeholder_sprites.py` 后必须执行 `--headless --import` 确保所有新增 `.png.import` 完整生成。

---

## 三、 分模块详细实现规范

---

### 模块 1：`tools/generate_placeholder_sprites.py`（程序化多层光影重绘 15 张三图常规怪 + 精修 9 张专属怪）

在 `tools/generate_placeholder_sprites.py` 中编写干净的程序化像素画辅助器（支持圆角/多边形填充、自动 1px 深色外轮廓描边 `outline_color`、左上受光亮面高光与右下暗部阴影、双帧肢体/悬浮动态偏移，`scale = 3`，单帧画布 `26×26` ～ `34×34`），生成以下全部贴图至 `assets/sprites/`：

#### 1.1 🌅 幻灵暮光港区生态小怪组（暖橙金工业涂装 `#e07a2b` + 海港蓝钢 `#3b556e` + 青白传感器 `#38bdf8`）
- `harbor_swarmling.png`（港区巡逻机蟹）：紧凑六足工程机械蟹，橙金弧形甲壳 + 前置双机械铆钳 + 亮青独眼传感器。
- `harbor_shellback.png`（船坞防撞重盾卫）：宽厚深蓝钢铆钉重甲躯体 + 正面黄黑警示条纹防撞巨盾。
- `harbor_baneling.png`（红桶高爆自爆蛛）：四足机械底盘背负醒目的猩红危险品燃油桶（带黄色爆炸三角标与顶部跳动火花）。
- `harbor_hopper.png`（液压弹射焊工蟹）：双侧粗壮银灰弹簧液压腿 + 青白电焊面罩。
- `harbor_spitter.png`（码头双轨射钉炮）：工程履带底座 + 背部高昂的琥珀金电弧铆钉发射管。
- **同步高精重绘港区 3 专属怪**：`cargo_bulldozer.png`（重装推土机甲虫）、`mortar_crab.png`（电磁迫击炮蟹）、`gate_loader_mech.png`（失控货运巨像，34×34 工业巨神兵质感）。

#### 1.2 🏮 霓虹星夜商街生态小怪组（黑紫丝绒装甲 `#241b35` + 暖琥珀金纹 `#fbbf24` + 赛博品红/青霓虹 `#f472b6`）
- `market_swarmling.png`（街头霓虹机械猎犬）：矫健黑紫赛博猎犬轮廓 + 暖金鬼火双目 + 品红霓虹刀尾。
- `market_shellback.png`（黑金财阀防暴卫）：黑金浮雕重装卫士 + 宽幅霓虹边框防暴方盾。
- `market_baneling.png`（过载纸灯笼爆弹）：悬浮圆润暖橙红发光赛博灯笼鬼火球 + 金色顶盖与流苏。
- `market_hopper.png`（屋顶霓虹折跃蛙）：深青赛博忍者装束 + 发光品红围巾与双足折跃光环。
- `market_spitter.png`（商街音浪电浆炮）：黑金悬浮音箱环绕体 + 中心品红声波发射核。
- **同步高精重绘商街 3 专属怪**：`neon_stalker.png`、`coin_snatcher.png`、`syndicate_enforcer.png`。

#### 1.3 💎 深渊白金研究所生态小怪组（深海蓝黑锐利描边 `#0f172a` + 钴蓝钛白外甲 `#1e3a5f`/`#f1f5f9` + 高饱和翠绿/冰青荧光核 `#10b981`/`#06b6d4`，确保在银白地面极度清晰！）
- `lab_swarmling.png`（逃逸深渊实验幼体）：深海蓝甲壳流线虫体 + 钛白实验拘束环 + 背部透亮翠绿生物核。
- `lab_shellback.png`（白金力场重甲体）：深钴蓝重装核心 + 正面折光钛白冰青六角护盾。
- `lab_baneling.png`（高压培养自爆囊）：深色合金三爪托盘 + 硕大剔透的荧光翠绿高危液囊（内含亮白气泡高光）。
- `lab_hopper.png`（低温棱镜跃迁兽）：冰蓝深海流线型掠食兽 + 背部晶莹棱镜背鳍。
- `lab_spitter.png`（光子棱镜浮游炮）：钛白几何外框旋转环 + 中心深紫青聚焦激光眼。
- **同步高精重绘研究所 3 专属怪**：`split_ooze.png`、`bio_tether.png`、`mutant_matriarch.png`（均带深色清晰外轮廓，杜绝在浅银白甲板上发飘融底）。

生成完毕后立即执行 `--headless --import` 导入全部贴图。

---

### 模块 2：`scripts/core/GameCatalog.gd` & `scripts/core/SimWorld.gd`（地图生态怪物映射与高占比登场）

1. **`GameCatalog.gd`**：
   - 新增常量字典 `MAP_ENEMY_VARIANTS: Dictionary`，按 `"warehouse"` / `"outskirts"` / `"lab"` 定义 5 种基础职能怪（`swarmling`, `shellback`, `baneling`, `abyss_hopper`, `spitter`）及 `elite_bruiser` 在该地图下的专属配置：
     - `"name"`（如港区：`"港区巡逻机蟹"` / `"船坞防撞重盾卫"` / `"红桶燃油自爆蛛"` / `"液压弹射焊工蟹"` / `"码头射钉电弧炮"` / `"海港重装督军 [精英]"`；商街与研究所同理对应各自主题名！）
     - `"sprite_path"`（指向对应 `res://assets/sprites/harbor_*.png` / `market_*.png` / `lab_*.png`；`elite_bruiser` 也可映射或叠加地图主题色调）
     - `"accent"`（该地图下该怪物的 3D 配件与弹幕/爆炸特效颜色）
   - 新增静态查询方法：
     ```gdscript
     static func get_map_enemy_profile(map_id: String, kind: String) -> Dictionary:
     ```
     若 `MAP_ENEMY_VARIANTS.get(map_id, {}).has(kind)` 则返回合并后的地图专属外观/名称字典，否则返回 `ENEMIES[kind]` 默认配置！
2. **`SimWorld.gd`**：
   - 在 `_spawn_enemy_at(kind, px, pz)` 中，通过 `GameCatalog.get_map_enemy_profile(map_id, kind)` 获取 `enemy["name"]`（保留 `enemy["kind"] = kind` 不变，保证所有战斗逻辑 100% 兼容！）。
   - 在 `_update_milestone_events` 常规波次抽取处（复用原有的单次 `var roll: float = rng.randf()`，**不增加任何 `rng` 调用**）：
     - 将本地图专属怪（`exclusive_mobs`）的登场时间从 `prog >= 0.10` 提前至 **`prog >= 0.03`**，权重从 `0.32` 提升至 **`0.38`**（各 `0.19`），让玩家一落地就能强烈感受到本地图独有的怪物生态与机制！
   - 在 `spitter` 发射 `enemy_orb`、跳蛙 `hopper_leap` 预警、自爆虫 `baneling` 爆炸脉冲处，读取 `get_map_enemy_profile(map_id, ekind)` 的主题色（如港区橙金火球、商街霓虹粉弹、研究所翠绿电浆球）。

---

### 模块 3：`scripts/render/BattleStage3D.gd`（2.5D 高精精灵 + 共享网格 3D 模型部件组装）

让每只怪物不仅贴图随地图焕新，还拥有真正的 **3D 立体剪影配件与朝向感**：

1. **在 `_init_shared_resources()` 中预构建共享轻量几何体（零每帧分配）**：
   - `_mob_shield_mesh`（前倾装甲盾牌 `BoxMesh` / `PrismMesh`）
   - `_mob_volatile_orb_mesh`（自爆背囊 `SphereMesh` / `CylinderMesh`）
   - `_mob_cannon_mesh`（肩扛炮管/浮游环 `CylinderMesh` / `TorusMesh`）
   - `_mob_fin_mesh`（突进侧翼 `BoxMesh`）
   - `_mob_base_ring_mesh`（脚下立体生态底座环 `TorusMesh` 或薄 `CylinderMesh`）
   - 建立材质缓存字典 `_mob_part_mat_cache: Dictionary`（按颜色与是否发光键值缓存 `StandardMaterial3D`，全局最多十几个材质实例，同屏 200 怪性能丝滑！）。

2. **升级 `_create_enemy_visual(e: Dictionary)`（传入或读取当前地图 `_current_map_id`）**：
   - 使用 `GameCatalog.get_map_enemy_profile(_current_map_id, ekind)` 加载对应地图的专属 `sprite_path` 与 `accent` 主题色！
   - 调整高精度精灵的 `pixel_size`（例如由于新精灵画布从 `14px` 提升到了 `26~34px`，按贴图实际像素高度自适应计算 `px_size = target_world_height / float(tex.get_height())`，确保怪物在屏幕上的物理身高与碰撞体积 `radius` 完美匹配，不会因为贴图分辨率变高而变成巨人！**这一点极其关键，务必按 `tex.get_height()` 自适应缩放 `pixel_size`！**）。
   - 开启怪物精灵的柔和立体落地感：脚下除阴影外增加一枚贴地 `base_ring`（微弱主题色底座圈，在明亮与暗色地面都能清晰锚定怪物碰撞圈中心）。
   - 创建随移动方向旋转的 `rig := Node3D.new()` 挂在 `root` 下，按怪物职能挂载共享 3D 模型部件：
     - **`shellback` / `cargo_bulldozer`**：正前方挂载 3D 立体装甲盾板（港区铆钉钢铲、商街黑金霓虹盾、研究所半透明冰青力场盾）；
     - **`baneling`**：背部/头顶挂载发光搏动的 3D 高爆核心（港区红油桶、商街暖橙灯笼球、研究所翠绿培养球）；
     - **`spitter` / `mortar_crab`**：上方/侧后挂载 3D 能量炮管或悬浮棱镜环；
     - **`abyss_hopper` / `neon_stalker`**：两侧挂载流线型 3D 推进翼；
     - **全体精英与守卫 (`is_elite == true`)**：脚下挂载旋转双层 3D 精英威压底座环 + 左右悬浮肩甲棱柱！

3. **在 `_sync_enemies(world)` 中同步 3D 部件姿态**：
   - 若怪物存在 `vis["rig"]`：当 `hypot(vx, vz) > 0.1` 时平滑更新 `rig.rotation.y = atan2(-vz, vx)`（或与运动方向对齐，确保盾牌始终朝向怪物前进的正前方，与 `SimWorld` 中 `cargo_bulldozer` 的 `(vx, vz)` 正面减伤判定方向 100% 物理对齐！）；
   - 若为 `baneling` 的背囊核心，随 `sin(world.elapsed_time * 10.0)` 做轻微缩放呼吸搏动！

---

## 四、 自测与验收标准

1. **贴图生成与导入校验**：
   ```bash
   python3 /home/mec/文档/lol_game/tools/generate_placeholder_sprites.py
   export XDG_DATA_HOME="$(mktemp -d)"
   export XDG_CONFIG_HOME="$(mktemp -d)"
   /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game --import
   ```
   确认全部 15 张三图常规怪贴图（`harbor_*`、`market_*`、`lab_*`）与精修后的 9 张专属怪贴图及其 `.import` 全部生成且非空。

2. **标准无头冒烟测试**：
   ```bash
   export XDG_DATA_HOME="$(mktemp -d)"
   timeout 25s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
   ```
   退出码为 `0`，输出 `ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!`。

3. **三图全怪物模型渲染、尺寸自适应与双端帧同步专项测试**：
   - 编写临时验证场景（测完即删），在 `warehouse@3`、`outskirts@3`、`lab@3` 三张地图下分别生成全部基础怪 + 专属怪 + 守卫精英并执行 `stage_3d.sync_from_world`，断言：
     - 三张图的 `swarmling` / `shellback` / `baneling` / `abyss_hopper` / `spitter` 实际绑定的 `Sprite3D.texture.resource_path` 互不相同且严格对应 `harbor_*` / `market_*` / `lab_*`；
     - 自适应 `pixel_size` 计算正确（世界高度在合理区间 `1.1m ~ 4.2m`，无巨型溢出）；
     - 3D 盾牌/炮管/自爆核 `rig` 节点正确挂载且共享材质缓存生效；
     - 双端联机 `rng.state` 与锚点快照在 180 帧模拟后 100% 一致！

4. **交付归档**：写入 `/home/mec/文档/lol_game/codex_collab/tasks/TASK-006_biome_monster_models_and_sprites_report.md` 并更新 `HANDOFF.md` 为 `DONE_BY_CODEX`。

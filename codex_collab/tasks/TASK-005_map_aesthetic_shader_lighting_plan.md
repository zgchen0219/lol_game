# 🛠️ TASK-005：地图美学与护眼全面重构（世界坐标多层地面 Shader + ACES 柔和光影阴影 + 三图差异化昼夜景观与三阶段分区远景）

## 一、 背景与设计目标

当前实机画面存在明显的**“视觉疲劳（看着不舒服）”**与**“三图审美单一”**问题：
1. 地面将 `128×128` 硬边小方格贴图平铺了 `40×40 = 1,600` 次，角色移动时产生严重的高频网格频闪（莫尔条纹眩晕）；
2. 三张地图全都是黑蓝/黑紫压抑暗底 + 默认线性曝光过曝荧光块，缺乏色调映射（Tonemapping）、实时阴影、建筑路缘基座与墙外远景（Vista）。

### 本次核心重构目标（100% 保留 Tier I / II / III 分阶段破门设计！）
1. **地面革命（新增 `scripts/render/ArenaGround.gdshader`）**：
   - 彻底废除 `40×40` 贴图高频平铺！改用基于 3D 世界坐标的 `spatial` 着色器（接收真实光照、点光源高光与实时阴影），用 `smoothstep + fwidth` 抗锯齿程序化绘制**主干道、人行道、中央 `20.5m` 幻灵广场地标暗纹、雨夜局部积水镜面反射**；
   - **强化三阶段（Tier I / II / III）分区地面过渡**：中央核心区（`[-46, 46]`）、北翼特产区（`z < -46`）、东翼深层禁区（`x > 46`）在 Shader 中拥有截然不同的专属地面铺装与门廊导流光带（破门前后导流带由警戒红切换为通行翠青）！
2. **三张地图截然不同的昼夜与主色调定位（告别“三张图一片黑”）**：
   - **`warehouse` ➔ 【幻灵暮光港区】**（🌅 落日余晖 × 海港工业风：暖金夕阳斜长阴影 + 舒适岩灰海港沥青街道 + 墙外波光海面与远景巨型港口龙门吊剪影）；
   - **`outskirts` ➔ 【霓虹星夜商街】**（🏮 赛博雨夜 × 暖金灯火步行街：深青宽缝石板路与局部微雨积水倒影 + 沿街暖琥珀色街灯点光源 `OmniLight3D` 光池 + 墙外高低错落万家灯火摩天楼天际线）；
   - **`lab` ➔ 【深渊白金研究所】**（💎 明亮洁净科幻 × 幽翠生态深渊：护眼明亮的浅钛白/银灰磨砂合金甲板 + 青翠冷却液暗槽 + 悬浮平台外围幽蓝深海发光晶簇深渊）。
3. **电影级光影管线与微缩街景细节**：
   - 开启 `Environment.TONEMAPPER_ACES` 柔光色调映射与高阈值柔和 Glow；
   - 开启 `DirectionalLight3D` 柔和实时阴影（`shadow_opacity = 0.44`），消除建筑与角色悬浮感；
   - 为所有建筑掩体底部增加 **石阶路缘基座（Curb Plinth）与软暗角底板**，增设非碰撞微缩街景小品（码头鹅颈路灯、商街双悬臂暖光灯笼、研究所冷却导管束），并确保地面战斗红圈在明亮地图（`lab`）上依然高对比清晰醒目！

---

## 二、 工程红线（必读）

1. **100% 保留 Tier I / II / III 阶段机制与碰撞体**：
   - **严禁破坏 `TASK-003` 的任何分区墙、激光闸门（`gate_tier2` / `gate_tier3`）、守门精英、北翼机关、东翼双向跃迁跳板、禁区首领与终局支援逻辑**！所有新增街灯、路缘基座、墙外远景均为纯视觉节点（挂在 `_arena_root` 下，不写入 `SimWorld.obstacles`），绝不卡玩家和怪物走位！
2. **联机帧同步红线**：`SimWorld.gd` 本任务无需改动任何逻辑与 `rng`（仅更新 `GameCatalog.gd` 中地图展示文案与配色元数据）。
3. **Godot 4.7 语法与 Shader 红线**：
   - Godot 4 `gdshader` 中注意保留字冲突（不要用 `active`、`light`、` smooth` 等保留关键字做变量名），使用 `MODEL_MATRIX` 计算世界坐标，务必通过无头与渲染编译测试确认 **零 Shader 编译错误**！
   - GDScript 严格遵守强类型规范（禁止强类型数组三元初始化，`Dictionary` 取值显式转型）。

---

## 三、 分模块详细实现规范

---

### 模块 1：`scripts/core/GameCatalog.gd`（更新地图美学名称与环境色板元数据）

保持 `MAPS` 的键名 `"warehouse"`、`"outskirts"`、`"lab"`、`exclusive_mobs`、`gatekeeper_elite`、`gimmick` 完全不变，更新展示名称与环境氛围配置：
- `"warehouse"`:
  - `"name": "幻灵暮光港区"`
  - `"subtitle": "暮色海港 · 战术设施：【诅咒祭坛 & 轨道激光塔】"`
  - `"desc": "落日余晖下的货运海港十字街巷。善用集装箱走廊掩护，开启轨道激光塔清扫包围圈！"`
  - `"bg_color": Color("#1b263b")`, `"accent": Color("#38bdf8")`
- `"outskirts"`:
  - `"name": "霓虹星夜商街"`
  - `"subtitle": "雨夜步行街 · 战术设施：【黄金轮盘机 & 厄运火炮】"`
  - `"desc": "暖金街灯与微雨积水交织的赛博商街。探索轮盘机与赏金猎物，存币吃利息滚雪球！"`
  - `"bg_color": Color("#141829")`, `"accent": Color("#ff5da2")`
- `"lab"`:
  - `"name": "深渊白金研究所"`
  - `"subtitle": "深海悬浮科研岛 · 战术设施：【基因样本舱 & 超频反应堆】"`
  - `"desc": "明亮洁净的钛白合金实验大厅，外临幽邃发光晶簇深渊。激活反应堆超载破围！"`
  - `"bg_color": Color("#0f293a")`, `"accent": Color("#10b981")`

---

### 模块 2：新增 `scripts/render/ArenaGround.gdshader`（世界坐标无频闪多层地表着色器）

编写高质量 `shader_type spatial;` 着色器（不设 `unshaded`，正常输出 `ALBEDO`、`ROUGHNESS`、`METALLIC`、`EMISSION` 以完美响应太阳阴影与街灯点光源）：

1. **核心 Uniforms**：
   - `uniform int map_style = 0;`（`0`: 暮光港区，`1`: 星夜商街，`2`: 白金研究所）
   - `uniform int map_tier = 1;`（`1 / 2 / 3`）
   - `uniform float north_open = 0.0;`（`0.0` 未开门 / `1.0` 北翼已破门）
   - `uniform float east_open = 0.0;`（`0.0` 未开门 / `1.0` 东翼已破门）
2. **顶点传递**：
   - `varying vec2 v_wxz;`
   - `void vertex() { v_wxz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }`
3. **平滑无频闪过程噪声与抗锯齿线条辅助**：
   - 实现平滑 value noise `hash21(vec2 p)` 与 `vnoise(vec2 p)`（采样尺度在 `0.15 ~ 0.6` 米以上，柔和细腻，移动时绝不产生像素级闪烁）；
   - 实现屏幕空间抗锯齿带状函数 `aa_band(float dist, float half_w)`：`float fw = max(fwidth(dist), 0.02); return 1.0 - smoothstep(half_w - fw, half_w + fw, abs(dist));`。
4. **三阶段区域与道路广场构图（基于 `v_wxz`）**：
   - 判断所在区域：
     - `bool in_north = (v_wxz.y < -46.0);`
     - `bool in_east = (v_wxz.x > 46.0);`
   - **中央 `20.5m` 幻灵广场地标纹章**（仅核心区 `r = length(v_wxz) <= 22.0`）：
     - 绘制柔和优雅的外环（`r ≈ 20.5m`，宽 `0.35m`）、内环（`r ≈ 11.5m`，宽 `0.22m`）以及十字/八向几何镶嵌细线，与基底色温差控制在 `8%~12%`，精致不抢戏。
   - **按 `map_style` 绘制三种截然不同的高颜值护眼地面**：
     - **`map_style == 0`（🌅 幻灵暮光港区）**：
       - 核心区：舒适低饱和暖岩灰海港沥青（`#2d3748` 叠柔和沥青颗粒），东西与南北向宽 `11.0m` 的货运主干道（`#252f3f`），道路边缘柔和暖白实线与中心虚线（`#e2e8f0` 混合度 `0.24`），四角集装箱泊位区绘有工业琥珀黄导流角标；
       - 北翼（重火军械库 `in_north`）：切换为深钢蓝重型防滑甲板（`#223042`）配琥珀金军械警戒框，`roughness = 0.62`, `metallic = 0.25`；
       - 东翼（机甲停机坪 `in_east`）：切换为宽幅停机坪混凝土与青蓝引导灯带。
     - **`map_style == 1`（🏮 霓虹星夜商街）**：
       - 核心区：温润深青石板步行街（`#242a3d`），以 `6.0m × 6.0m` 大尺度宽缝石材拼花 + 半径 `22m ~ 30m` 环形商业漫步道（`#2e344b`）构成，彻底告别细碎小格；
       - **微雨积水倒影**：用大尺度平滑噪声 `vnoise(v_wxz * 0.09)` 生成自然水洼区 `puddle = smoothstep(0.56, 0.72, n)`，水洼处 `ROUGHNESS` 平滑降至 `0.14`、`METALLIC` 升至 `0.38`，在暖黄街灯照射下呈现温润迷人的雨夜反光；
       - 北翼（VIP黄金赌坊 `in_north`）：切换为黑金曜石地毯纹（`#1d192b` 配柔和暗金 `#d4af37` 菱格镶边）；
       - 东翼（财阀金库 `in_east`）：切换为深紫金库抛光石材地面。
     - **`map_style == 2`（💎 深渊白金研究所）**：
       - 核心区：**明亮护眼的钛白/浅银灰磨砂科研甲板（`#c8d4e0` ～ `#b8c7d6`）**，配大尺度 `8.0m` 六角/斜切舱板宽柔浅缝（`#94a7bb`），主轴线内嵌柔和幽翠色（`#10b981`，微弱 `EMISSION * 0.12`）生态导能暗槽，`ROUGHNESS = 0.46`；
       - 北翼（急冻基因库 `in_north`）：切换为冰青白低温霜化合金甲板（`#bde0eb`）；
       - 东翼（零号母体禁区 `in_east`）：切换为深海蓝灰与紫晶微光侵蚀甲板（`#64748b` 混幽翠裂纹），营造踏入深层污染禁区的强烈戏剧反差！
   - **破门通道地面导流指示**：
     - 当 `map_tier >= 2` 时，在北门走廊 `(abs(v_wxz.x) < 5.5 && v_wxz.y > -50.0 && v_wxz.y < -36.0)` 绘制前指导流箭头纹：未破门（`north_open < 0.5`）泛微弱警戒琥珀红，破门后（`north_open >= 0.5`）亮起柔和通行青绿微光！东门同理（`map_tier >= 3`）。

---

### 模块 3：`scripts/render/BattleStage3D.gd`（ACES 光影 + 实时阴影 + 街灯点光源 + 精细建筑基座与 360° 墙外远景）

1. **升级全局光影与实时阴影（`_setup_environment_and_lights` & `rebuild_arena`）**：
   - 将 `main_light` 和 `rim_light` 保存为成员变量 `_main_light`、`_rim_light`，方便 `rebuild_arena` 按地图动态调光！
   - 配置 `Environment`：
     - `env.tonemap_mode = Environment.TONEMAPPER_ACES`
     - `env.tonemap_exposure = 1.0`
     - `env.glow_enabled = true`, `env.glow_normalized = true`, `env.glow_intensity = 0.42`, `env.glow_bloom = 0.08`, `env.glow_hdr_threshold = 1.08`
   - 配置 `_main_light` 柔和实时阴影：
     - `_main_light.shadow_enabled = true`
     - `_main_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS`
     - `_main_light.directional_shadow_max_distance = 96.0`
     - `_main_light.shadow_opacity = 0.42`
     - `_main_light.shadow_blur = 1.5`
   - 在 `rebuild_arena(world)` 中按 `world.map_id` 切换三套精心调校的光影预设：
     - **`warehouse`（暮光港区）**：`_main_light` 暖金夕阳 `Color("#ffd29d")`, `energy = 1.28`, `rotation_degrees = Vector3(-42.0, -38.0, 0.0)`, `shadow_opacity = 0.45`；环境光 `Color("#6e88b0")`, `energy = 0.86`；`_rim_light` 海风青 `Color("#5eead4")`, `energy = 0.30`；雾色 `Color("#1e293b")`, `fog_density = 0.0020`。
     - **`outskirts`（星夜商街）**：`_main_light` 清冷月光 `Color("#b8d0ff")`, `energy = 0.76`, `rotation_degrees = Vector3(-52.0, 28.0, 0.0)`, `shadow_opacity = 0.44`；环境光 `Color("#565c7e")`, `energy = 0.82`；`_rim_light` 柔粉霓虹 `Color("#f472b6")`, `energy = 0.32`；雾色 `Color("#141829")`, `fog_density = 0.0025`；**并在街道交汇处生成 8 盏暖琥珀色 `OmniLight3D` 街灯点光源**（`light_color = Color("#ffb347")`, `light_energy = 1.55`, `omni_range = 14.5`, `shadow_enabled = false`），为石板路与水洼洒下温暖治愈的光池！
     - **`lab`（白金研究所）**：`_main_light` 清透冷白光 `Color("#f8fbff")`, `energy = 1.08`, `rotation_degrees = Vector3(-58.0, 35.0, 0.0)`, `shadow_opacity = 0.30`；环境光 `Color("#b5d0e6")`, `energy = 0.92`；`_rim_light` 幽翠生物光 `Color("#34d399")`, `energy = 0.25`；雾色 `Color("#102a3c")`, `fog_density = 0.0016`。

2. **接入 `ArenaGround.gdshader` 并实时同步破门状态**：
   - 将原本的 `StandardMaterial3D` 棋盘格地面替换为 `ShaderMaterial`（加载 `res://scripts/render/ArenaGround.gdshader`），保存到成员变量 `_ground_shader_mat: ShaderMaterial`。
   - 在 `rebuild_arena` 中设置 `map_style`（`0/1/2`）与 `map_tier`；在 `_sync_sector_visuals(world)` 中每帧同步更新 `_ground_shader_mat.set_shader_parameter("north_open", 1.0 if bool(world.unlocked_gates.get("gate_tier2", false)) else 0.0)` 与 `"east_open"`！

3. **升级建筑细节与石阶路缘基座（`_build_sector_obstacle`）**：
   - 为所有非激光门的掩体与建筑底部统一增加一层 **倒角石阶路缘基座（Curb Plinth）**：宽 `w + 0.7`、深 `d + 0.7`、高 `0.12`（根据地图选用海港混凝土灰 `#3b4759` / 商街花岗岩 `#353b50` / 研究所银灰金属底座 `#7c90a6`），让所有建筑稳稳扎根地面，配合实时阴影彻底消除漂浮感！
   - 丰富三图建筑色板层次与微缩细节：
     - `shipping_container`：采用海港暖橙红 `#d97736`、远洋蓝 `#2b5b84`、军械灰绿 `#4d6b53` 协调涂装，增加箱门锁杆与顶部暖白小型照明灯；
     - `crane_pylon`：增加横梁桁架与暖琥珀色码头鹅颈路灯头；
     - `neon_shop`：深青灰建筑立面 + 温暖的米黄/琥珀室内透光橱窗格（替代原本单调紫块）+ 屋檐下悬挂暖光灯笼小柱 + 柔和品红/青蓝霓虹店招；
     - `cryo_vat` & `lab_bulkhead`：升级为干净明亮的钛白/银蓝合金外框（`#dce6f0` / `#5b7691`），搭配高透翡翠绿培养液柱与内部悬浮发光晶核，在银白地面上呈现苹果/守望先锋式清爽科幻质感！
     - `sector_wall`（分区边界墙）：根据三张图赋予不同主题涂装（海港防波护栏墙 / 商街霓虹幕墙 / 研究所钛白隔离墙），避免千篇一律的暗蓝墙。

4. **新增墙外 360° 远景景观环（`_build_map_vista(world)`，挂于 `_arena_root` 下）**：
   - 在可玩区域外围（`r > 50m` 至 `140m`，高度低于主地面避免遮挡近处视线）：
     - **`warehouse`（暮光港区）**：在 `y = -0.55` 铺设大面积暮色海港水面（深海蓝 `#162a40`, `roughness = 0.16`, `metallic = 0.45`，反射暖金夕阳！），外围远景树立 4～6 座巨型港口龙门吊剪影与远洋货轮轮廓；
     - **`outskirts`（星夜商街）**：在墙外四周 `60m～115m` 处环绕布置 18～24 栋高低错落的远景赛博摩天大楼剪影（带暖黄与青粉发光窗户灯带），营造繁华不夜城纵深感；
     - **`lab`（白金研究所）**：将主地面边缘包一圈钛白厚重悬空甲板底座，外围下方 `y = -2.2` 为深海海床，耸立 14～18 簇高低错落的发光冰蓝/幽翠深渊水晶棱柱群！

5. **保障明亮地面（`lab`）上的战斗预警圈可读性**：
   - 检查 `_draw_ground_zones`：在 `lab` 明亮浅色地面上，适当提高敌人危险红圈（`boss_circle`、`hopper_leap`、`mortar_shell`、`boss_line`、`boss_cone`）与玩家目标圈的边缘环不透明度（或在浅色图下为光圈外缘加一圈细暗色描边衬底），确保在银白地面上走位躲技能同样一眼看清！

---

## 四、 自测与验收标准

1. **运行标准无头冒烟测试**：
   ```bash
   export XDG_DATA_HOME="$(mktemp -d)"
   timeout 25s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
   ```
   确认退出码为 `0`，无任何 Shader 编译报错、`SCRIPT ERROR` 或 `Parse Error`。
2. **三图 × 三档次渲染与破门状态专项验证**：
   - 编写临时无头/OpenGL 验证场景（测完即删），依次构建 `warehouse@3`、`outskirts@3`、`lab@3` 并调用 `stage_3d.rebuild_arena(world)` 与 `stage_3d.sync_from_world(...)`，推进破开北门与东门，断言：
     - `ArenaGround.gdshader` 正常编译绑定，`north_open` / `east_open` 参数随破门实时更新；
     - `TONEMAPPER_ACES` 与 `_main_light.shadow_enabled` 已启用，商街 `OmniLight3D` 与三图远景节点正常生成；
     - 原有 Tier I/II/III 墙体阻挡、破门、跳板与机关 100% 正常无回归！
3. **交付归档**：写入 `/home/mec/文档/lol_game/codex_collab/tasks/TASK-005_map_aesthetic_shader_lighting_report.md` 并更新 `HANDOFF.md`。

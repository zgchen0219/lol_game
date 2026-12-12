# 🛠️ TASK-002：强化选卡武器与全品类图标系统 + 英雄本命专武徽章方案

## 一、 背景与设计目标

在完成 `TASK-001` 文案精简与数值增量高亮后，选卡界面的文字阅读负担已大幅降低，但目前所有强化卡片仍为**纯文字排版**，缺少第一眼可识别的图形锚点：
1. **缺少武器图形锚点**：联机不暂停战斗时，玩家扫视 3 张卡片仍需先读武器名才能反应过来是哪把武器。
2. **英雄本命专武不够突出**：6 位英雄各自拥有 1 把核心本命专武（如亚索【斩钢闪】、金克丝【喵喵双枪】等），在升级或超武进化选卡中与普通武库武器长得一样，玩家无法一眼识别“这是我的英雄专武”。

### 本次核心目标
1. **选卡界面全品类图标化（重点打磨 26 把武器图标）**：
   - 新增纯 GDScript 矢量徽章绘制组件 `scripts/ui/CardIconView.gd`（零外部未导入 PNG 依赖、分辨率无关、支持任意尺寸缩放）。
   - 为 **全部 26 把武器** 绘制几何特征鲜明、一眼可辨的专属武器图标（含 `weapon_evolve` 6 级超武鎏金强化态视觉）。
   - 为 **11 项被动属性、7 张稀有奇遇、8 项悠米海克斯、战地补给箱** 同步提供同尺寸（`58×58`）专属图标框，保证三张选卡并排时视觉高度与重心完全对齐。
2. **英雄专武「双图标 + 皇冠胶囊」高亮识别**：
   - 当卡片为 **英雄专武**（6 把本命武器）时，在 `58×58` 武器大图标的**右下角叠加 `26×26` 英雄像素头像徽章**（直接切取已导入的 `res://assets/sprites/<hero>.png` 第 1 帧 `AtlasTexture`），并在标题区展示金色 **`👑 <英雄名>专武`**（若恰为当前出战英雄则显示 **`👑 本命专武`**）胶囊标签！
3. **图鉴联动记忆**：
   - 在 `[Space]` 暂停/配方图鉴面板的 7 把专属武库列表中，每行左侧同步嵌入 `24×24` 武器图标（专武行额外标注 `👑专武`），让图鉴与选卡形成统一视觉记忆。
4. **100% 零帧同步风险**：
   - `SimWorld.gd` 现有的 `choices` 字典已包含完整 `kind`、`weapon_id`、`passive_id`、`perk_id`、`augment_id` 字段，**本次严禁修改 `SimWorld.gd`**，从根源上杜绝任何联机锁步 `rng` 分叉风险。

---

## 二、 涉及文件清单

1. **新增** `scripts/ui/CardIconView.gd`（纯 GDScript `Control._draw()` 武器/属性/奇遇/海克斯图标绘制组件 + 英雄专武复合图标工厂函数）
2. **修改** `scripts/core/GameCatalog.gd`（新增静态查询辅助方法 `get_weapon_signature_champion(weapon_id: String) -> String`，不改动任何战斗数值与文案）
3. **修改** `scripts/ui/BattleHudView.gd`（升级 `_render_modal` 卡片头部为「图标徽章 + 专武标识 + 标题等级」结构；在 `_render_pause_menu` 配方列表左侧加入 `24×24` 小图标）

> **⚠️ 工程红线提醒**：
> 1. **严禁修改 `scripts/core/SimWorld.gd`**！
> 2. **Godot 4.7 强类型红线**：严禁对强类型数组（如 `Array[String]`、`PackedVector2Array`）使用三元运算符初始化；从 `Dictionary` 取值务必显式使用 `str(...)`、`int(...)`、`float(...)`、`bool(...)`、`Color(...)` 转换。
> 3. **`CanvasItem` 多边形绘制红线**：使用 `draw_colored_polygon` 时，务必只传入**非自交的凸多边形（三角形、矩形、菱形、凸五/六边形）**，复杂剪影请拆分为多个简单凸多边形 + `draw_line` / `draw_polyline` / `draw_arc` / `draw_circle` / `draw_rect` 组合绘制，严禁传入自交顶点或重复相邻顶点（否则 Godot 4 会打印 `Invalid polygon data, triangulation failed` 错误）！
> 4. **存档隔离红线**：运行无头冒烟测试必须带 `-- --profile smoketest --smoke-test`。

---

## 三、 分模块详细实现规范

---

### 模块 1：`scripts/core/GameCatalog.gd`

在文件末尾（`get_champion_weapon_pool` 下方）新增纯静态查询函数，用于 `O(1)` 判断某把武器是否为某位英雄的本命专武：

```gdscript
static func get_weapon_signature_champion(weapon_id: String) -> String:
	for cid in CHAMPION_ORDER:
		var cdef: Dictionary = CHAMPIONS[cid]
		if str(cdef["signature_weapon"]) == weapon_id:
			return cid
	return ""
```

---

### 模块 2：新增 `scripts/ui/CardIconView.gd`

创建 `class_name CardIconView extends Control`，支持在任意方形尺寸（默认 `56×56`，图鉴可用 `24×24`）下绘制高对比度科幻霓虹图标。

#### 2.1 基础组件属性与坐标映射辅助
- 成员变量：
  - `var icon_kind: String = ""`（`"weapon"` / `"passive"` / `"perk"` / `"augment"` / `"supply"`）
  - `var item_id: String = ""`（如 `"yasuo_tempest"`、`"damage"`、`"perk_gambler_dice"` 等）
  - `var accent_color: Color = Color("#4deeea")`
  - `var is_evolved: bool = false`（`weapon_evolve` 或已进化超武态）
  - `var is_signature: bool = false`（是否为英雄专武）
- 提供虚拟 `32×32` 网格到实际控件尺寸 `size` 的缩放辅助函数：
  - `func _p(gx: float, gy: float) -> Vector2`: 返回 `Vector2(gx / 32.0 * size.x, gy / 32.0 * size.y)`
  - `func _s(v: float) -> float`: 返回 `v / 32.0 * minf(size.x, size.y)`（用于线宽与半径按比例缩放，线宽下限 `maxf(1.2, ...)`）
- 背景底衬（在 `_draw()` 开头统一绘制，也可由外层 `PanelContainer` 提供边框、内层 `_draw` 画底纹光晕与主体图形）：
  - 若 `is_evolved`：在中心绘制柔和金色能量底晕 `draw_circle(_p(16, 16), _s(12.5), Color(1.0, 0.78, 0.22, 0.20))` 及左上角金色四角星芒。
  - 否则：在中心绘制主题色微光底晕 `draw_circle(_p(16, 16), _s(11.0), Color(accent_color.r, accent_color.g, accent_color.b, 0.15))`。

#### 2.2 全部 26 把武器的专属几何图形规范（`icon_kind == "weapon"`）
每把武器必须采用**主色（`accent_color`）+ 高光亮白/浅青/亮金（`#f8fafc` / `#ffe066`）+ 深色内衬**的 2～3 层几何组合，确保小尺寸与标准尺寸下一眼可辨、绝不撞脸：

1. **`yasuo_tempest`（斩钢闪 / 游荡狂风）**：左下至右上的修长斜向武士太刀（亮白刀身 + 冰蓝刃光 + 横向刀镡护手）+ 环绕刀身的两道青色旋风弧线（`draw_arc`）；`is_evolved` 时增绘金色第三道外圈狂风弧。
2. **`briar_slash`（木枷血爪 / 狂野断头斩）**：三道平行的斜向猩红撕裂利爪刃痕（中间长两侧略短，带亮粉白爪尖高光）；`is_evolved` 时叠加横向交叉构成十字断头血斩。
3. **`riven_bunny`（兔兔跳 / 胡萝卜猛击）**：宽厚翠绿符文断剑剑身（带菱形符文刻痕）+ 顶部一对俏皮粉白兔耳轮廓与底部跃击扩散弧线。
4. **`leona_shield`（盾牌猛击 / 雄狮之光）**：居中厚重鎏金圣殿鸢形盾牌轮廓 + 盾心明亮十字烈阳徽记；`is_evolved` 时盾牌外圈绽放 8 道金色日冕射线。
5. **`jinx_meow`（喵喵双枪 / 幻灵猫猫炮）**：左右双持斜向交叉的粉/青双色电浆手枪剪影 + 枪口亮黄猫耳形炮口焰星芒。
6. **`xayah_dagger`（锐切翼刃 / 爱人弹射）**：3 枚呈扇形向上发散的紫晶菱形飞羽匕首（品红羽刃 + 亮青中轴）；`is_evolved` 时扩展为 5 枚金紫羽刃扇面。
7. **`iaido_slash`（居合·拔刀斩）**：左下深色刀鞘线段 + 一道贯穿全图对角线的极亮冰白拔刀斩弧光与右上角十字寒星闪光。
8. **`phantom_blades`（影分身剑阵）**：3 道并排向右上方推进的新月形弯弧剑气（`draw_arc` 叠加亮白内刃）。
9. **`shark_bite`（狂鲨噬咬）**：上下相对咬合的深红鲨鱼巨颚弧形轮廓 + 上下各 3～4 颗白色三角尖牙相对交错。
10. **`titan_hammer`（泰坦震荡锤）**：大号琥珀金矩形重锤锤头 + 斜向锤柄 + 底部地面震裂折线纹。
11. **`cyclonic_slicers`（旋风切割器）**：中心圆环 + 3 片环绕排列的翠绿弯刀锯片与外圈高速旋转虚线圆弧。
12. **`radiant_field`（耀光力场）**：中心明亮日核圆球 + 内外双层金黄同心脉冲光环 + 四向短辐射光刺。
13. **`iceblast_armor`（冰爆护甲）**：冰青色多面体护甲外框 + 中心醒目的六向对称冰晶雪花纹（3 条相交轴线带分叉晶枝）。
14. **`statikk_blade`（斯塔缇克电刀）**：斜向窄刃短刀 + 缠绕刀身向外弹射的明黄色 Z 字折线闪电链。
15. **`paw_poisoner`（爪印投毒器）**：经典熊掌印构图（下方 1 个大椭圆/圆角掌垫 + 上方弧形排列 4 个脚趾圆垫）+ 右上 2 颗毒绿色小气泡圆点。
16. **`tibbers_mech`（提伯斯机甲熊）**：橙黄装甲熊头正视图（左右半圆机械熊耳 + 梯形装甲头颅 + 青色发光横向电子护目镜条 + 鼻口部金属格栅）。
17. **`crossbow`（战兔十字弩）**：弧形张开的橙红弩弓两翼 + 纵向弩身 + 搭在弦上指向右上的亮白箭簇。
18. **`fishbones_rpg`（鱼骨头火箭筒）**：粗壮粉紫火箭发射管 + 前端大号高爆鲨鱼弹头（带尖头与尾翼）+ 尾部喷射橙黄火焰三角。
19. **`tesla_rifle`（磁暴电弧步枪）**：修长青色科技枪身 + 枪管上 2 圈磁暴感应圆环 + 枪口射出的分叉亮青电弧。
20. **`ricochet_batblade`（回响蝠刃）**：中心菱形向左右展开对称紫罗兰蝠翼飞镖 + 左上折向右上撞墙反弹的虚线/折线箭头轨迹。
21. **`ember_shortbow`（炽烈短弓）**：赤橙半月形反曲弓身与弓弦 + 搭弦火焰箭及箭头跃动的双层火苗三角。
22. **`blade_o_rang`（回旋刃）**：中心空心圆环 + 十字四向对称伸出的青绿锋利回旋弯刃。
23. **`uwu_blaster`（喵喵冲击波）**：圆润青蓝双联发爆能枪主体 + 枪身一对发光大圆眼与右侧连续射出的 3 颗电浆光弹圆点。
24. **`sea_mine`（防鲨水雷）**：深色金属圆球水雷主体 + 8 根均匀向外伸出的琥珀金触发刺针 + 球心红色警示圆灯。
25. **`annihilator`（歼灭者）**：底部透视椭圆锁定红圈与十字准星 + 从顶部垂直贯穿轰入准星中心的粗壮亮白红边激光柱。
26. **`city_transit`（最终都市列车）**：底部向中心汇聚的双轨枕木透视线 + 紫晶霓虹流线型子弹头列车车头正面（亮青挡风窗 + 左右双高亮黄色车头大灯）。

#### 2.3 被动属性 / 奇遇 / 海克斯 / 补给图标规范
- **11 项被动（`icon_kind == "passive"`，按 `item_id` 区分）**：
  - `damage`：双剑交叉剪影；
  - `ability_haste`：闪电穿过顺时针冷却圆弧；
  - `crit_chance`：十字暴击准星 + 四角爆发尖刺；
  - `area_size`：中心圆点 + 向外扩张的同心圆环与四向扩张箭头；
  - `move_speed`：带双翼疾风线的轻灵战靴剪影；
  - `max_health`：饱满红心 / 医疗生命十字徽章；
  - `armor`：厚边重装盾牌轮廓；
  - `health_regen`：翠绿生命水滴 + 右上 `+` 号；
  - `duration`：金色沙漏剪影（上下对称三角 + 顶底横杠）；
  - `projectiles`：3 枚并列齐射的发光棱形飞弹头；
  - `pickup_range`：U 型红蓝/紫青磁铁剪影 + 吸附星点。
- **奇遇卡（`icon_kind == "perk"`）**：绘制六芒星/菱形奇遇核心徽记（可根据 `perk_id` 微调：骰子点数、金币、穿甲弹头、狂战双刃、铁砧锤、双子双环、点金星芒）。
- **悠米海克斯（`icon_kind == "augment"`）**：绘制带一对猫耳轮廓的海克斯六边形能量水晶徽记 + 中心符文光核。
- **战地补给箱（`icon_kind == "supply"`）**：绘制带绿色医疗十字与金币光点的战地补给箱矩形图标。

#### 2.4 静态组装工厂函数（供 `BattleHudView` 直接调用）
在 `CardIconView.gd` 中提供两个简洁的静态方法：

1. **`static func make_choice_emblem(choice: Dictionary, player: Dictionary, box_size: float = 58.0) -> Control`**：
   - 解析 `choice["kind"]`：
     - `"weapon_new"`, `"weapon_upgrade"`, `"weapon_evolve"`：`icon_kind = "weapon"`，`item_id = str(choice.get("weapon_id", ""))`，`is_evolved = (kind == "weapon_evolve")`。
     - `"passive_new"`, `"passive_upgrade"`：`icon_kind = "passive"`，`item_id = str(choice.get("passive_id", ""))`。
     - `"rarity_perk"`：`icon_kind = "perk"`，`item_id = str(choice.get("perk_id", ""))`。
     - `"augment"`：`icon_kind = "augment"`，`item_id = str(choice.get("augment_id", ""))`。
     - 其他（`"fallback_heal_gold"`）：`icon_kind = "supply"`，`item_id = "supply"`。
   - 查询专武归属：若 `icon_kind == "weapon"`，调用 `var sig_cid: String = GameCatalog.get_weapon_signature_champion(item_id)`。
   - 创建外层固定尺寸容器 `root := Control.new()`：
     - 若为专武（`sig_cid != ""`），`root.custom_minimum_size = Vector2(box_size + 6.0, box_size + 4.0)`（为右下角英雄头像徽章留出微外挂空间，不遮挡主武器图形）；否则 `root.custom_minimum_size = Vector2(box_size, box_size)`。
   - 在 `(0, 0)` 放置 `PanelContainer` 图标底框（尺寸 `Vector2(box_size, box_size)`）：
     - 背景深色 `Color(0.04, 0.07, 0.15, 0.95)`；
     - 边框颜色：若 `is_evolved` 或 `sig_cid != ""` 用亮金 `Color("#ffc845")`（线宽 `2`），否则用卡片主题色 `Color(choice.get("color", Color("#4deeea")))`（线宽 `1` 或 `2`），圆角 `10`，内边距 `4`；
     - 内部放入 `CardIconView` 实例（`size_flags_horizontal = SIZE_EXPAND_FILL`, `size_flags_vertical = SIZE_EXPAND_FILL`）。
   - **若是英雄专武（`sig_cid != ""`）——叠加右下角英雄像素头像角标**：
     - 读取 `var cdef: Dictionary = GameCatalog.CHAMPIONS[sig_cid]`，`var sheet_tex: Texture2D = load(str(cdef["sprite_path"])) as Texture2D`。
     - 创建 `avatar_frame := PanelContainer.new()`（尺寸 `26×26`，定位在 `Vector2(box_size - 20.0, box_size - 22.0)`，带 `Color(0.08, 0.10, 0.20, 0.98)` 深色底与 `2px` 金色/英雄色描边 `Color("#ffd166")`，圆角 `6`，内边距 `2`）：
       - 内放 `TextureRect`（`AtlasTexture` 切取第 1 帧：`Rect2(0.0, 0.0, sheet_tex.get_width() / float(int(cdef["hframes"])), sheet_tex.get_height())`，`expand_mode = EXPAND_IGNORE_SIZE`，`stretch_mode = STRETCH_KEEP_ASPECT_CENTERED`，`texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST`）。
     - `root.add_child(avatar_frame)`。
   - 返回 `root`。

2. **`static func make_weapon_mini_icon(weapon_id: String, icon_px: float = 24.0, evolved: bool = false) -> Control`**：
   - 供图鉴面板（或配对提示）使用的轻量小尺寸武器图标框（`PanelContainer` + `CardIconView`，尺寸 `Vector2(icon_px, icon_px)`，圆角 `5`，内边距 `2`）。

---

### 模块 3：`scripts/ui/BattleHudView.gd`

#### 3.1 选卡弹窗宽度微调与卡片头部重构（`_make_centered_overlay` & `_render_modal`）
1. 在 `_make_centered_overlay` 中，将 `card.custom_minimum_size = Vector2(920, 0)` 微调为 `Vector2(960, 0)`（在 `1440×900` 视口下非常宽裕，给三张并排卡片的「图标 + 标题」留出更舒展的横向空间）。
2. 在 `_render_modal` 单张卡片内部，将原有的纯文字 `title_row` 升级为 **「左大图标 + 右标题/专武胶囊/副标题」视觉焦点区**：
   - `header_row := HBoxContainer.new()`（`separation = 10`）：
     - **左侧**：调用 `CardIconView.make_choice_emblem(c, player, 56.0)` 添加 `56×56` 图标组件（专武自动附带右下角 `26×26` 英雄像素头像角标！）。
     - **右侧**：`title_col := VBoxContainer.new()`（`size_flags_horizontal = Control.SIZE_EXPAND_FILL`, `alignment = BoxContainer.ALIGNMENT_CENTER`, `separation = 3`）：
       - **第 1 行（`name_line: HBoxContainer`）**：左放 `ctitle`（`18~19px` 粗体亮白武器/属性名），右放 `csub`（`12px` 右对齐等级或分类，如 `Lv.1 ➜ Lv.2`）。
       - **第 2 行（仅当该卡是英雄专武 `sig_cid != ""` 时显示！）**：
         创建一个醒目的金色专武胶囊标签 `sig_pill := PanelContainer.new()`（`size_flags_horizontal = Control.SIZE_SHRINK_BEGIN`，样式为 `UiThemeHelper.make_panel_box(Color(0.26, 0.18, 0.04, 0.95), Color("#ffc845"), 1, 5, 4)`，左右上下微内边距）：
         - 胶囊内文案 `sig_lbl`（`11px`，颜色 `Color("#ffe066")`）：
           - 若 `sig_cid == str(player.get("champion_id", ""))`：显示 `"👑 %s · 本命专武" % str(GameCatalog.CHAMPIONS[sig_cid]["name"])`
           - 否则：显示 `"👑 %s专武" % str(GameCatalog.CHAMPIONS[sig_cid]["name"])`
3. **新被动卡配对已装备武器时的迷你图标联动（可选加分项，简洁优先）**：
   - 在渲染底部 `synergy` 时，保持现有简洁高亮文案即可，避免底部再堆叠多层容器撑高卡片。

#### 3.2 `[Space]` 图鉴面板同步嵌入武器小图标（`_render_pause_menu`）
在 `_render_pause_menu` 遍历 `hero_weapons` 生成 2 列 `grid` 时（约 L900–918）：
- 将每项从单个 `Label` 改为紧凑 `HBoxContainer`（`separation = 6`）：
  - 左侧：`CardIconView.make_weapon_mini_icon(wid, 24.0)`；
  - 右侧：`row_lbl`（如果是第 1 把本命专武 `wid == str(cdef_cur["signature_weapon"])`，在文字前加上 `"👑[专武] "` 前缀高亮为金色 `Color("#ffe066")`）。

---

## 四、 自测与验收标准

1. **运行标准无头冒烟测试（验证零语法错误与联机锁步 100% 一致）**：
   ```bash
   export XDG_DATA_HOME="$(mktemp -d)"
   timeout 20s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
   ```
   - 退出码为 `0`，输出 `[SmokeTest v6] ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!`，无任何 `SCRIPT ERROR` / `Parse Error`。

2. **运行无头 UI 图标渲染与多边形三角化校验（必做！）**：
   编写一个临时无头测试脚本/场景（跑完即删，不要遗留在仓库中），在 SceneTree 中实例化并触发绘制：
   - 遍历全部 **26 把武器**（普通态 + `is_evolved` 态）、**11 项被动**、**7 张奇遇**、**8 项悠米海克斯** 与 **补给箱** 的 `CardIconView`，加入视口等待至少 2 帧让 `_draw()` 实际执行；
   - 实例化 `BattleHudView` 并分别渲染包含 **英雄本命专武升级卡、本命专武超武进化卡、普通武器卡、新被动卡、悠米海克斯卡** 以及 **`[Space]` 图鉴面板**，断言：
     - 专武卡成功生成英雄像素头像 `TextureRect`（`texture != null`）及 `"本命专武"` 标签；
     - 全程终端输出**零 `ERROR:`（特别是零 `Invalid polygon data, triangulation failed`）**！

3. **确认 `SimWorld.gd` 零改动**：
   确认 `scripts/core/SimWorld.gd` 未做任何修改。

4. **交付归档**：
   按 `codex_collab/PROTOCOL.md` 模板将结果写入 `/home/mec/文档/lol_game/codex_collab/tasks/TASK-002_card_weapon_icons_report.md`，并将 `/home/mec/文档/lol_game/codex_collab/HANDOFF.md` 的状态更新为 `DONE_BY_CODEX`。

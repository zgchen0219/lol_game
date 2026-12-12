# 🛠️ TASK-001：局内强化与界面「3秒扫读」信息减负方案（方案 A）

## 一、 背景与设计目标

实机游玩反馈表明当前强化卡片与 HUD 存在严重的**“信息过载 + 重点缺失”**：
1. **升级卡不写本级数值提升**：武器从 `Lv.1 ➜ Lv.2` 时，卡面没有写伤害、弹体数或冷却变了多少，反而每次都重复印 40 字的攻略长句（如 `[原版神技：...]`）。
2. **被动属性名绕弯子 + 开发者黑话过多**：如 `高能火药（伤害）`、`分裂棱镜（飞弹数量）`、`原版千血刻度`、`原版线性公式`，阅读时需要二次翻译。
3. **单张卡片叠了 5～6 层信息**：同时混杂按键提示、留牌锁、武器分类、未激活的 `(0➜1)` 流派羁绊、长段说明与本英雄无关卡组配对列表，联机不暂停时根本来不及看。
4. **常驻 HUD 噪音大、货币概念易混**：左上角 `战术币` 与右上角 `结算金` 容易混淆，未激活的 `(1/4)` 羁绊长期占屏，底部栏与按钮塞满教学小字。

### 本次重构原则（方案 A：保留全部底层机制，极简文案 + 增量高亮 + UI 折叠）
- **底层机制 100% 保留**：保留四大流派 `(2)/(4)` 羁绊、每 30 秒存款利息、`[F]` 搜卡、`[🔒]` 锁卡、超武进化、稀有奇遇与悠米海克斯契约，**不改变任何战斗数值与帧同步随机序列**。
- **卡片「3 秒扫读」重排**：为所有选卡项新增醒目的 **`gain_text`（本次选择直接获得的数值提升）**，砍掉所有开发者黑话，将武器与技能介绍压缩到 **一句话（12～20 字）**。
- **次要信息按需折叠**：
  - 选新武器时，只有**刚好凑齐 `(2)` 或 `(4)` 羁绊**才在卡片上高亮提示；平时不再刷屏 `0➜1`。
  - 选被动时，只有**当前已装备的武器**配对该被动时才高亮提示 `⚡ 可进化已装备【xxx】`；彻底移除无关的 `"本英雄卡组配对：xxx/xxx"`。
  - 左上角 HUD 平时隐藏未激活的 `(1/4)` 羁绊与 `0` 利息倒计时，完整流派羁绊表与超武配方统一收纳在 `[Space]` 图鉴面板中。

---

## 二、 涉及修改文件清单

1. `scripts/core/GameCatalog.gd`（全量被动直白命名 + 20 把武器/6 英雄/奇遇/海克斯极简文案替换）
2. `scripts/core/SimWorld.gd`（新增零 RNG 的武器/被动升级数值增量计算函数，精简选卡弹窗字典文案与羁绊/配对按需提示）
3. `scripts/ui/BattleHudView.gd`（升级卡片新增 `gain_text` 高亮行与清晰排版、HUD 常驻去噪、货币命名区分、未激活羁绊折叠、底部武器槽配对标识）
4. `scripts/ui/LobbyView.gd`（精简大厅英雄卡片，移除拥挤的 6 武器长名单，保持清爽易读）

> **⚠️ 铁律提醒**：
> - `SimWorld.gd` 中**严禁新增、删除或移动任何 `rng.randf()` / `rng.randi_range()` 调用**！
> - 保持原有字典字段兼容（保留 `kind`, `rarity`, `title`, `subtitle`, `desc`, `color`, `badge`, `synergy`，额外增加 `"gain_text": String`）。
> - 严格遵守 Godot 4.7 GDScript 强类型语法（禁止强类型数组使用三元表达式）。

---

## 三、 分文件详细修改规范

---

### 模块 1：`scripts/core/GameCatalog.gd`

#### 1.1 被动属性直白化（`PASSIVES` 字典，约 L693–782）
去掉所有科幻前缀与“原版公式/原版千血刻度”字眼，将 `name` 与 `short_name` 统一改为一眼看懂的直白属性名（保持 `id`、`color`、`value_per_level` 完全不变）：

| `id` | 新 `name` | 新 `short_name` | 新 `desc` |
| :--- | :--- | :--- | :--- |
| `"damage"` | `"攻击力"` | `"攻击力"` | `"提升所有武器与技能造成的伤害"` |
| `"ability_haste"` | `"技能急速"` | `"技能急速"` | `"加快武器攻击频率，缩短 E / R 技能冷却"` |
| `"crit_chance"` | `"暴击率"` | `"暴击率"` | `"提升暴击几率（暴击造成 175% 伤害）"` |
| `"area_size"` | `"攻击范围"` | `"攻击范围"` | `"扩大近战挥砍、光环与爆炸覆盖范围"` |
| `"move_speed"` | `"移动速度"` | `"移动速度"` | `"提升移动速度（加快亚索攒风与锐雯跳步）"` |
| `"max_health"` | `"最大生命"` | `"最大生命"` | `"提升生命上限，大幅增强生存容错"` |
| `"armor"` | `"护甲"` | `"护甲"` | `"减免受到的怪物碰撞与远程弹幕伤害"` |
| `"health_regen"` | `"生命回复"` | `"生命回复"` | `"持续恢复生命（贝蕾亚转为提升吸血）"` |
| `"duration"` | `"持续时间"` | `"持续时间"` | `"延长旋风刀、毒火区、护盾与大招时间"` |
| `"projectiles"` | `"飞弹数量"` | `"飞弹数量"` | `"增加每次发射的子弹、剑气或环刃数量"` |
| `"pickup_range"` | `"拾取范围"` | `"拾取范围"` | `"扩大吸球距离，并提升经验获取与幸运"` |

#### 1.2 全部 20 把武器文案极简化（`WEAPONS` 字典，约 L254–676）
保持所有数值（`base_damage`, `damage_per_level`, `evolved_damage`, `base_cd`, `evolved_cd`, `trait`, `paired_passive`, `color`, `name`, `evolved_name`）**完全不变**，仅将每把武器的 `category`、`desc`、`evolved_desc` 更新为下表的一句话精炼版：

| `id` | 新 `category` | 新 `desc`（1句话讲清怎么打） | 新 `evolved_desc`（1句话讲清超武质变） |
| :--- | :--- | :--- | :--- |
| `"yasuo_tempest"` | `"近战·攒风刺击"` | `"向准星刺出剑芒；移动攒满剑意自动卷出吹飞龙卷风"` | `"剑意积攒翻倍，满剑意同时吹出 3 道游荡狂风！"` |
| `"briar_slash"` | `"近战·吸血挥砍"` | `"撕开前方扇形敌群并吸取生命，受最大生命加成"` | `"化为巨型十字断头血斩，范围与吸血大幅提升！"` |
| `"riven_bunny"` | `"近战·走位跃击"` | `"移动攒步数自动跃劈（停步不攻击），每2跳击飞刷盾"` | `"所需步数缩短，每次跃击必定大范围击飞并刷护盾！"` |
| `"leona_shield"` | `"近战·护甲盾击"` | `"向准星推出圣盾击退前方敌人，护甲越高伤害越高"` | `"展开 360° 太阳圣徽，持续脉冲眩晕周身敌群！"` |
| `"jinx_meow"` | `"远程·高速连射"` | `"向准星高速连射电浆弹（按 C 可手动点杀后排）"` | `"升级多发猫爪榴弹齐射，命中引发十字范围爆炸！"` |
| `"xayah_dagger"` | `"远程·铺羽穿透"` | `"射出穿透飞羽留在地面，按 [E] 召回沿途贯穿爆发"` | `"5 枚飞羽扇面齐射，落地额外炸开紫晶割裂波！"` |
| `"iaido_slash"` | `"近战·破甲拔刀"` | `"向准星挥出高伤居合斩，必定暴击且无视 50% 护甲"` | `"连续三道次元十字斩横扫前方，破甲秒杀精英！"` |
| `"phantom_blades"` | `"近战·剑气齐射"` | `"向前挥出穿透月牙剑气，受【飞弹数量】加成"` | `"四面八方同时挥出环身剑影，彻底封锁近身怪群！"` |
| `"shark_bite"` | `"近战·残血处决"` | `"咬合前方敌群并回血，对 40% 血以下目标 1.6 倍暴击"` | `"处决线提至 48%，咬死敌人时引爆范围鲜血冲击波！"` |
| `"titan_hammer"` | `"近战·碎甲眩晕"` | `"重砸前方地面眩晕敌人，并附加 5 秒碎甲易伤"` | `"范围扩大并激起双层余波，群体眩晕长达 1.1 秒！"` |
| `"cyclonic_slicers"` | `"近战·环身刀阵"` | `"召唤环身旋转刀刃切割击退，旋转 3.5 秒后短暂冷却"` | `"彻底消除冷却真空期！6 把巨刃永久环身高速切割！"` |
| `"radiant_field"` | `"近战·灼烧光环"` | `"持续灼烧周身敌人，附带自身最大生命 1.5% 伤害"` | `"每第 3 次脉冲引爆大范围高伤日冕新星冲击波！"` |
| `"iceblast_armor"` | `"近战·冰甲保命"` | `"周期生成寒冰护甲，受击时抵挡伤害并冰冻周身敌人"` | `"冷却大幅缩短，生成时直接主动爆开大范围冰冻新星！"` |
| `"statikk_blade"` | `"近战·连锁闪电"` | `"攻击近身敌人时释放跳跃闪电链，高效清理杂兵"` | `"同时释放双道雷霆，最多连续弹射 10 名敌人！"` |
| `"paw_poisoner"` | `"近战·移动毒径"` | `"移动时在身后留下腐蚀毒潭（站立不动时不生效）"` | `"铺设超宽剧毒血海，持续腐蚀并无视 50% 护甲！"` |
| `"tibbers_mech"` | `"近战·召唤巨熊"` | `"召唤机甲巨熊自动追击最近敌群，周期重踏拍击"` | `"进化超大号巨神兵形态，每次重踏附带范围眩晕！"` |
| `"crossbow"` | `"远程·随机扇形"` | `"向随机方向扇形射出弩箭（暴击穿透，贴脸伤害极高）"` | `"10 连发弩炮齐射，与首领重合可瞬间打满爆发！"` |
| `"fishbones_rpg"` | `"远程·高爆火箭"` | `"向准星发射火箭弹，命中炸开大范围高伤火球"` | `"三连发重型鲨鱼榴弹扇面覆盖轰炸！"` |
| `"tesla_rifle"` | `"远程·电磁弹射"` | `"向准星射出高速电磁弹，命中后拉出连环闪电链"` | `"双发超导轨道束齐射，闪电链弹射多达 10 名目标！"` |
| `"ricochet_batblade"` | `"远程·弹墙飞刃"` | `"射出穿透飞刃，撞击障碍物与边界可多次反弹"` | `"多枚炫彩飞刃高频弹射全场，锁场决战收益翻倍！"` |
| `"ember_shortbow"` | `"远程·燃烧火海"` | `"向准星抛射火焰箭，在落点铺开持续灼烧火海"` | `"三箭齐发铺满大片余烬火海，灼烧无视 50% 护甲！"` |
| `"blade_o_rang"` | `"远程·折返飞轮"` | `"掷出穿透回旋刃并飞回自身，走位可拉长刮擦轨迹"` | `"向十字四方同时掷出高速大型回旋刃！"` |
| `"uwu_blaster"` | `"远程·自动锁近"` | `"自动高速点射离你最近的单个敌人（贴近目标集火）"` | `"双管加特林极速连射，命中附带小范围爆破！"` |
| `"sea_mine"` | `"远程·延迟水雷"` | `"向周围抛投多枚延迟水雷，短暂读条后大范围引爆"` | `"每次抛投 5 枚集束水雷，连环爆破清空周围怪群！"` |
| `"annihilator"` | `"远程·天基轰炸"` | `"随机锁定周围区域降下轨道激光，击杀额外爆经验"` | `"每次降下 3 道幻灵天启激光柱连环洗地！"` |
| `"city_transit"` | `"远程·列车碾压"` | `"沿准星铺设铁轨，召唤重型列车直线撞穿整排敌群"` | `"十字双向同时发车，两列特快专列交叉碾压全场！"` |

#### 1.3 6 位英雄技能介绍精简（`CHAMPIONS` 字典，约 L107–252）
保留英雄全部数值与字段结构，仅精简 `passive_desc`、`skill_e_desc`、`skill_r_desc` 为清爽短句（供大厅选人卡片展示）：
- **亚索 (`yasuo`)**：
  - `passive_desc`: `"暴击率 +15%；移动攒满剑意自动放旋风，受击触发风盾"`
  - `skill_e_desc`: `"向准星/移动方向突进穿怪（2层充能），命中获护盾并攒剑意"`
  - `skill_r_desc`: `"立起风墙挡弹幕，并对前方敌群降下大范围浮空狂斩"`
- **贝蕾亚 (`briar`)**：
  - `passive_desc`: `"无自然回血，自带 5% 吸血；血量越低移速与伤害越高"`
  - `skill_e_desc`: `"开启自动追怪狂砍（减伤+高回血）；再按 E 提前打断并震晕周围"`
  - `skill_r_desc`: `"消耗少量当前生命扑向目标大范围斩击，进入 6 秒狂暴"`
- **锐雯 (`riven`)**：
  - `passive_desc`: `"持续移动自动向前跃劈（停步不出刀），每 2 跳击飞并获护盾"`
  - `skill_e_desc`: `"向前突进震晕周围敌人，立即获得 2.5 秒护盾"`
  - `skill_r_desc`: `"巨剑强化 8 秒（加范围与移速），并挥出三道宽幅剑气"`
- **蕾欧娜 (`leona`)**：
  - `passive_desc`: `"超高基础护甲；每 10 点护甲额外提升 3% 攻击范围与盾伤"`
  - `skill_e_desc`: `"开启 2.5 秒圣盾，并眩晕前方扇形敌人"`
  - `skill_r_desc`: `"在准星处降下太阳神柱，重创并长时间眩晕范围内敌群"`
- **金克丝 (`jinx`)**：
  - `passive_desc`: `"0 护甲高输出；每击杀 40 怪或精英触发 7 秒移速与攻速狂热"`
  - `skill_e_desc`: `"向前投掷 3 枚电网夹子，禁锢踩中的敌人"`
  - `skill_r_desc`: `"发射巨型飞弹，目标血越少、飞越远爆炸伤害越高"`
- **霞 (`xayah`)**：
  - `passive_desc`: `"0 护甲高爆发；攻击在地面留羽，拉走位按 E 贯穿收羽"`
  - `skill_e_desc`: `"召回全场地面羽毛沿直线穿刺，同目标中 5 羽触发禁锢重创"`
  - `skill_r_desc`: `"跃空短暂无敌（可躲 Boss 技能），向前方扇面洒下 15 枚飞羽"`

#### 1.4 奇遇卡、悠米海克斯与局外天赋去黑话（`RARITY_PERKS`, `AUGMENTS`, `DIFFICULTIES`, `META_UPGRADES`）
- `RARITY_PERKS`：精简 `subtitle` 与 `desc`（如去掉 `"极低概率抽出！"`）：
  - `perk_gambler_dice`: `subtitle: "稀有奇遇"`, `desc: "幸运 +25（更容易刷出紫/橙卡），立即获得 +35 搜卡币"`
  - `perk_compound_interest`: `subtitle: "史诗奇遇"`, `desc: "利息上限提至 80；每持有 100 搜卡币额外 +8% 攻击力"`
  - `perk_armor_shredder`: `subtitle: "稀有奇遇"`, `desc: "无视敌人 50% 护甲，对重甲蟹、精英与剑柱伤害 +20%"`
  - `perk_risk_berserk`: `subtitle: "史诗奇遇"`, `desc: "攻击力 +30%、暴击率 +12%（代价：受到的伤害 +25%）"`
  - `perk_jackpot_anvil`: `subtitle: "传说奇遇"`, `desc: "等级最低的一把武器直接升 +2 级，且总攻击力 +18%"`
  - `perk_twin_cast`: `subtitle: "传说奇遇"`, `desc: "飞弹数量 +1、技能急速 +20（代价：最大生命 -15%）"`
  - `perk_golden_touch`: `subtitle: "史诗奇遇"`, `desc: "立即获得 +80 搜卡币，击杀精英与自爆虫额外掉币"`
- `AUGMENTS`（悠米海克斯）：统一将 `subtitle` 简化为 `"悠米海克斯"`，把正负面写得清清楚楚：
  - `glass_cannon`: `"攻击力 +38%，暴击伤害 +25%（代价：最大生命 -25%）"`
  - `zoomies`: `"移动速度 +18%，且每 1% 额外移速转化为 +0.8% 攻击力"`
  - `colossus`: `"最大生命 +380，护甲 +18，攻击范围 +25%（代价：移速 -8%）"`
  - `treasure_cat`: `"幸运 +30，立即获得 +75 搜卡币并空投 1 张【超武权限卡】"`
  - `overclock`: `"技能急速 +25，且 E / R 主动技能冷却额外缩短 28%"`
  - `vampiric_claws`: `"全能吸血 +4%，满血溢出治疗量的 40% 转为限时护盾"`
  - `twin_fang`: `"飞弹数量 +1，持续时间 +20%（代价：攻击力 -10%）"`
  - `chain_detonation`: `"普通怪死亡时 40% 概率引发范围尸爆，快速清理包围圈"`
- `META_UPGRADES`（局外强化）：将 `desc` 中的 `"原版永久加成：最高 X 级 (+Y)"` 简化为 `"上限 X 级（满级总计 +Y）"`。

---

### 模块 2：`scripts/core/SimWorld.gd`

#### 2.1 新增纯计算增量格式化函数（不调用任何 `rng`！）
在 `_open_level_up_modal` 上方新增两个辅助方法：

1. **`_format_weapon_upgrade_gain(p: Dictionary, wid: String, from_lvl: int, to_lvl: int) -> String`**：
   - 计算当前玩家属性下的单发伤害变化：
     - `var wdef: Dictionary = GameCatalog.WEAPONS[wid]`
     - `var dmul: float = float(p["stats"]["damage_mul"])`
     - `var d0: int = roundi((float(wdef["base_damage"]) + float(from_lvl - 1) * float(wdef["damage_per_level"])) * dmul)`
     - `var d1: int = roundi((float(wdef["base_damage"]) + float(to_lvl - 1) * float(wdef["damage_per_level"])) * dmul)`
   - 计算冷却变化：
     - `var cdr: float = 100.0 / (100.0 + float(p["stats"]["ability_haste"]))`
     - `var cd0: float = maxf(0.08, float(wdef["base_cd"]) * pow(0.93, float(from_lvl - 1)) * cdr)`
     - `var cd1: float = maxf(0.08, float(wdef["base_cd"]) * pow(0.93, float(to_lvl - 1)) * cdr)`
   - 检查该武器在此等级区间是否有弹体/弹射/范围阶梯提升（严格对应 `_fire_weapon` 中的真实公式）：
     - `"crossbow"`: 箭矢数 `4 + from_lvl` ➜ `4 + to_lvl` ➔ `extra = "弩箭 +%d发" % (to_lvl - from_lvl)`
     - `"jinx_meow"`: 若 `int(to_lvl / 2) > int(from_lvl / 2)` ➔ `extra = "连射 +%d发" % (int(to_lvl / 2) - int(from_lvl / 2))`
     - `"xayah_dagger"`: 若 `int(to_lvl / 3) > int(from_lvl / 3)` ➔ `extra = "飞羽 +%d枚" % (int(to_lvl / 3) - int(from_lvl / 3))`
     - `"cyclonic_slicers"`: 若 `int(to_lvl / 2) > int(from_lvl / 2)` ➔ `extra = "环刃 +%d把" % (int(to_lvl / 2) - int(from_lvl / 2))`
     - `"statikk_blade"`, `"tesla_rifle"`: `extra = "弹射 +%d次" % (to_lvl - from_lvl)`
     - `"ricochet_batblade"`: 若 `int(to_lvl / 3) > int(from_lvl / 3)` ➔ `extra = "飞刃 +%d枚" % (int(to_lvl / 3) - int(from_lvl / 3))`
     - `"fishbones_rpg"`: 若 `int(to_lvl / 4) > int(from_lvl / 4)` ➔ `extra = "火箭 +1发"`；否则 `extra = "爆炸范围扩大"`
     - `"ember_shortbow"`: 若 `int(to_lvl / 4) > int(from_lvl / 4)` ➔ `extra = "火矢 +1发"`；否则 `extra = "火海扩大"`
     - `"sea_mine"`: 若 `int(to_lvl / 3) > int(from_lvl / 3)` ➔ `extra = "水雷 +%d枚" % (int(to_lvl / 3) - int(from_lvl / 3))`
     - `"yasuo_tempest"`, `"briar_slash"`, `"riven_bunny"`, `"leona_shield"`, `"radiant_field"`, `"shark_bite"`, `"titan_hammer"`, `"paw_poisoner"`: `extra = "范围扩大 · 冷却 %.2fs➜%.2fs" % [cd0, cd1]`
   - 若 `extra == ""`：默认设为 `"冷却 %.2fs ➜ %.2fs" % [cd0, cd1]`。
   - 返回：`"🎯 伤害 %d ➜ %d  ·  %s" % [d0, d1, extra]`。

2. **`_format_passive_gain(p: Dictionary, pid: String, from_lvl: int, to_lvl: int) -> String`**：
   - 直观返回本次选卡增加的数值及总加成对比：
     - `"damage"`: `"📈 攻击力 +10%%（当前 +%d%% ➜ +%d%%）" % [from_lvl * 10, to_lvl * 10]`（若 `from_lvl == 0` 可简写 `"📈 攻击力 +10%"`）
     - `"ability_haste"`: `"⚡ 技能急速 +10（+%d ➜ +%d）" % [from_lvl * 10, to_lvl * 10]`（`from_lvl == 0` 写 `"⚡ 技能急速 +10"`）
     - `"crit_chance"`: `"💥 暴击率 +8%%（+%d%% ➜ +%d%%）" % [from_lvl * 8, to_lvl * 8]`（`from_lvl == 0` 写 `"💥 暴击率 +8%"`）
     - `"area_size"`: `"⭕ 攻击范围 +11%%（+%d%% ➜ +%d%%）" % [from_lvl * 11, to_lvl * 11]`（`from_lvl == 0` 写 `"⭕ 攻击范围 +11%"`）
     - `"move_speed"`: `"👟 移动速度 +9%%（+%d%% ➜ +%d%%）" % [from_lvl * 9, to_lvl * 9]`（`from_lvl == 0` 写 `"👟 移动速度 +9%"`）
     - `"max_health"`: `"❤️ 最大生命 +150（+%d ➜ +%d）" % [from_lvl * 150, to_lvl * 150]`（`from_lvl == 0` 写 `"❤️ 最大生命 +150"`）
     - `"armor"`: `"🛡️ 护甲 +8（+%d ➜ +%d）" % [from_lvl * 8, to_lvl * 8]`（`from_lvl == 0` 写 `"🛡️ 护甲 +8"`）
     - `"health_regen"`: 若 `str(p["champion_id"]) == "briar"` 返回 `"🩸 全能吸血 +1.2%"`；否则返回 `"💚 每秒回血 +4（+%d ➜ +%d/秒）" % [from_lvl * 4, to_lvl * 4]`（`from_lvl == 0` 写 `"💚 每秒回血 +4"`）
     - `"duration"`: `"⏱️ 持续时间 +12%%（+%d%% ➜ +%d%%）" % [from_lvl * 12, to_lvl * 12]`（`from_lvl == 0` 写 `"⏱️ 持续时间 +12%"`）
     - `"projectiles"`: 按 `0, 1, 1, 2, 2, 3` 阶梯表取值 `p0` 和 `p1`：
       - 若 `p1 > p0`：返回 `"✨ 飞弹数量 +1 发（总计 +%d 发）" % p1`
       - 若 `p1 == p0`（即升至 Lv.2 或 Lv.4 蓄力阶梯）：返回 `"✨ 当前 +%d 发（再升 1 级达 +%d 发）" % [p1, p1 + 1]`
     - `"pickup_range"`: `"🧲 拾取范围 +30%  ·  经验 +6%  ·  幸运 +8"`

#### 2.2 重构选卡弹窗内容（`_handle_access_card`, `_open_level_up_modal`, `_open_yuumi_modal`）
> **再次确认：绝对不要改变 `_open_level_up_modal` 内部原有的 `jump_two` 随机判定、`_roll_rarity_tier` 调用、`matching_perks` 随机抽取及洗牌循环的 `rng` 调用次数与顺序！**

1. **`weapon_upgrade`（武器升级卡）**：
   - `title`: `str(wdef["name"])`（去掉 `"★ 暴击连升："` 前缀，放到 `badge` 即可）
   - `subtitle`: `"Lv.%d ➜ Lv.%d" % [lvl, mini(5, lvl + gain)]`
   - `gain_text`: `_format_weapon_upgrade_gain(player, wid, lvl, mini(5, lvl + gain))`
   - `desc`: `str(wdef["desc"])`
   - `badge`: `"⚡ 暴击连升+2!"` if `jump_two` else (`"⬆️ 升满5级!"` if `lvl + gain >= 5` else `"⬆️ 武器升级"`)
   - `synergy`: `("✅ 超武已配齐【%s】（满5级捡金卡进化）" % str(pdef["short_name"]))` if `has_p` else `("🔗 超武需配对：【%s】" % str(pdef["short_name"]))`

2. **`weapon_new`（新武器卡 · 方案 A 羁绊按需显示）**：
   - 计算 `var next_t: int = cur_t + 1`
   - 计算初始实战伤害与冷却：`var d_init: int = roundi(float(wdef["base_damage"]) * float(player["stats"]["damage_mul"]))`，`var cd_init: float = maxf(0.08, float(wdef["base_cd"]) * (100.0 / (100.0 + float(player["stats"]["ability_haste"]))))`
   - `title`: `str(wdef["name"])`
   - `subtitle`:
     - 若 `next_t == 2` 或 `next_t == 4`：`"%s · ✨激活【%s(%d)】!" % [str(wdef["category"]), str(tdef["name"]), next_t]`
     - 否则：仅显示 `str(wdef["category"])`（**不显示未激活的羁绊计数！**）
   - `gain_text`:
     - 若 `next_t == 2`：`"⚔️ 伤害 %d · 冷却 %.2fs  |  ✨凑齐2羁绊：%s" % [d_init, cd_init, str(tdef["bonus_2"]).replace("(2) ", "")]`
     - 若 `next_t == 4`：`"⚔️ 伤害 %d · 冷却 %.2fs  |  ★凑齐4羁绊：%s" % [d_init, cd_init, str(tdef["bonus_4"]).replace("(4) ", "")]`
     - 否则：`"⚔️ 伤害 %d  ·  冷却 %.2fs" % [d_init, cd_init]`
   - `desc`: `str(wdef["desc"])`
   - `badge`: `("✨ 激活%d羁绊" % next_t)` if `(next_t == 2 or next_t == 4)` else `"⚔️ 新武器"`
   - `synergy`: `("✅ 已拥有超武被动【%s】" % str(pdef["short_name"]))` if `has_p` else `("🔗 超武需配对：【%s】" % str(pdef["short_name"]))`

3. **`passive_upgrade`（被动升级卡）**：
   - `title`: `str(pdef["name"])`
   - `subtitle`: `"Lv.%d ➜ Lv.%d" % [plvl, plvl + 1]`
   - `gain_text`: `_format_passive_gain(player, pid, plvl, plvl + 1)`
   - `desc`: `str(pdef["desc"])`
   - `badge`: `"⬆️ 属性升级"`
   - `synergy`: `""`

4. **`passive_new`（新被动卡 · 移除无关武器长列表）**：
   - 只检查玩家**当前已装备武器（`wlist`）**中是否有配对该 `pid` 的武器 `matched_names`（删除 `deck_matched` 回退逻辑！）：
   - `title`: `str(pdef["name"])`
   - `subtitle`: `"新属性（槽位 %d/%d）" % [plist.size() + 1, MAX_PASSIVE_SLOTS]`
   - `gain_text`: `_format_passive_gain(player, pid, 0, 1)`
   - `desc`: `str(pdef["desc"])`
   - `badge`: `"⚡ 解锁超武"` if `not matched_names.is_empty()` else `"💎 新属性"`
   - `synergy`: `("⚡ 可进化已装备武器：【%s】" % " / ".join(matched_names))` if `not matched_names.is_empty()` else `""`

5. **`weapon_evolve` / `rarity_perk` / `augment` / `fallback_heal_gold`**：
   - `weapon_evolve`: 计算进化前后伤害 `d_evo = roundi(float(wdef["evolved_damage"]) * float(player["stats"]["damage_mul"]))`，设 `"gain_text": "★ 进化伤害 %d  ·  冷却 %.2fs" % [d_evo, float(wdef["evolved_cd"])]`，`synergy: ""`。
   - `rarity_perk`: 设 `"gain_text": str(chosen_pk["desc"])`，`"desc": ""`，`"synergy": ""`（避免一句话拆两段重复，直接用醒目高亮字展示奇遇效果！）。
   - `augment`（`_open_yuumi_modal`）: 设 `"gain_text": str(adef["desc"])`，`"desc": ""`，`"synergy": ""`。
   - `fallback_heal_gold`: 设 `"gain_text": "💚 恢复 30% 生命  ·  +45 搜卡币"`，`"desc": ""`。

6. **精简弹窗主标题与副标题**：
   - `_open_level_up_modal`:
     - `"title": "选择 1 项强化（Lv.%d）" % int(player["level"])`
     - `"subtitle": ""`（置空，彻底去掉两行冗长小字）
   - `_open_yuumi_modal`:
     - `"title": "🐱 选择 1 项悠米海克斯强化"`
     - `"subtitle": ""`
   - `_handle_access_card`:
     - `"title": "★ 超武进化就绪！"`
     - `"subtitle": "将满级武器晋升为 6 级终极超武"`

---

### 模块 3：`scripts/ui/BattleHudView.gd`

#### 3.1 选卡弹窗卡片排版升级（`_render_modal`，约 L681–812）
1. **副标题按需隐藏**：若 `str(modal.get("subtitle", "")) == ""`，不创建或设 `sub.visible = false`。
2. **联机顶部提示精简**：将 `coop_tip.text` 精简为 `"⚡ 联机实时战斗中：可边走位边按数字键 [1] [2] [3] 秒选！"`。
3. **单张卡片内部清晰 4 层结构**：
   - **第 1 行（角标 + 锁卡）**：`badge_lbl.text = "[%d] %s" % [idx + 1, str(c.get("badge", ""))]`；锁卡按钮 `lock_btn.text = "🔒 已锁" if is_locked else "🔓 锁卡"`。
   - **第 2 行（名称 + 等级同行排列）**：用一个 `HBoxContainer` 左放 `ctitle`（`font_size = 19`，粗亮白），右放 `csub`（`font_size = 12`，右对齐，主题色 `border_col`）。这样省去整整一行纵向高度！
   - **第 3 行（核心新增：`gain_text` 收益高亮框）**：
     当 `str(c.get("gain_text", "")) != ""` 时，创建一个带浅底色（如 `Color(0.04, 0.08, 0.16, 0.78)`，圆角 `6`，内边距 `8`）的 `PanelContainer` 包裹 `gain_lbl`：
     - `gain_lbl.text = str(c["gain_text"])`
     - `gain_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART`
     - `gain_lbl.add_theme_font_size_override("font_size", 14)`
     - `gain_lbl.add_theme_color_override("font_color", Color("#ffe066") if (rarity == "legendary" or rarity == "epic") else Color("#38f2af"))`
   - **第 4 行（一句话简述 `cdesc` + 底部配对提示 `syn`）**：
     - 若 `str(c.get("desc", "")) != ""`：渲染 `cdesc`（`font_size = 12`，颜色 `Color("#b8caec")`）。
     - 若 `str(c.get("synergy", "")) != ""`：渲染 `syn`（`font_size = 12`，若以 `"✅"` 或 `"⚡"` 开头用亮绿 `Color("#38f2af")`，否则用柔和金 `Color("#fcd34d")`）。
4. **底部搜卡栏去噪**：
   - `wallet_hint.text = "⚡ 搜卡币：%d（每满50币每30秒生 +10 利息）" % p_credits`
   - `reroll_btn.text = "🎲 花 %d 币换一批 [F]" % p_reroll`

#### 3.2 战斗常驻 HUD 去噪与折叠（`_build_hud` & `update_hud` & `_sync_loadout_slots`）
1. **货币命名明确区分**：
   - 左上角 `_credits_lbl.text = "⚡ 搜卡币 %d" % p_credits`
   - 利息 `_interest_lbl`：**仅当 `next_interest > 0` 时显示**（`_interest_lbl.visible = next_interest > 0`，文案 `"利息 +%d (%.0fs)"`）；`0` 利息时直接隐藏，减少数字跳动干扰！
   - 右上角局外金币 `_gold_lbl.text = "🪙 局外金 %d" % int(p["session_gold"])`（`_build_hud` 初始文案同步改为 `"🪙 局外金 0"`）。
2. **左上角羁绊栏按方案 A 折叠（仅显示已激活羁绊）**：
   - 在 `update_hud` 统计 `trait_parts` 时，**只把 `cnt >= 2`（已激活 2 件或 4 件）的流派加入 `trait_parts`**！
   - 若 `trait_parts.is_empty()`：设 `_traits_lbl.visible = false`（平时未凑齐 2 件时不占用左上角视线）；
   - 若非空：设 `_traits_lbl.visible = true`，文案为 `"✨ 已激活羁绊：" + " · ".join(trait_parts)`。
3. **移除常驻教学长句**：
   - 右上角暂停按钮文案改为 `"📖 图鉴/配方 [Space]"`；雷达下方删除或隐藏 `legend_lbl`（将该说明移入 `_render_pause_menu` 图鉴面板顶部一行小字即可）。
   - 底部左侧 `w_title.text` 精简为 `"武器 (5)"`；
   - 底部右侧 `p_title.text` 精简为 `"被动属性 (6)"`；
   - 瞄准切换按钮 `_aim_btn.text` 精简为：`"🖱️ 鼠标瞄准 [C]"` if `is_manual` else `"🎯 自动瞄准 [C]"`。
4. **底部武器槽直观显示超武配对进度（`_sync_loadout_slots`）**：
   - 已进化超武：`"%s\n★ 超武" % str(wdef["evolved_name"])`
   - 满 5 级且已有配对被动：`"%s\n★ 捡金卡进化!" % str(wdef["name"])`
   - 未满 5 级但**已拥有配对被动**（`owned_p.has(str(wdef["paired_passive"]))`）：`"%s\nLv.%d 🔗已配" % [str(wdef["name"]), int(slot["level"])]`
   - 未拥有配对被动：`"%s\nLv.%d" % [str(wdef["name"]), int(slot["level"])]`
   - 被动槽显示：`"%s\nLv.%d" % [str(pdef["short_name"]), int(ps["level"])]`。

---

### 模块 4：`scripts/ui/LobbyView.gd`

#### 4.1 选人卡片精简（`_build_champion_card`，约 L511–604）
- 移除 `deck_names` / `deck_lbl`（即删除 `"独立卡组(6)：居合·拔刀斩 / 影分身剑阵 / ..."` 那一整段密集小字）。
- 将 `w_lbl.text` 精简为：`"主武：%s ➜ ★%s（%s）" % [str(w["name"]), str(w["evolved_name"]), t_name]`。
- 保留精简后的 3 行一句话技能（`被动：...`、`E：...`、`R：...`，字号可从 `10` 微调至 `11` 提升可读性）。
- 将顶部副标题与分栏标题中的冗余宣传语略作精简：
  - `map_sec.text`: `"1. 选择战区"` + `(" · [房主选定]" if (is_online and not is_host) else "")`
  - `champ_sec.text`: `"2. 选择出战英雄（近战抽近战武库，远程抽远程武库）"`
  - `sec3.text`: `"3. 局外永久强化"`

---

## 四、 自测与验收标准

完成全部修改后，请运行以下无头冒烟测试命令验证单机 6 英雄流程、UI 渲染（含暂停面板与选卡弹窗同步）以及双端联机锁步确定性：

```bash
timeout 20s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
```

### 验收通过条件：
1. 命令退出码为 `0`，全程无任何 `Parse Error`、`SCRIPT ERROR` 或断言失败。
2. 终端打印 `[SmokeTest v6] ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!`。
3. 确认 `SimWorld.gd` 中未新增任何 `rng` 调用，帧同步测试 100% 通过。
4. 按 `PROTOCOL.md` 规范写入 `/home/mec/文档/lol_game/codex_collab/tasks/TASK-001_ui_clarity_report.md`，并将 `/home/mec/文档/lol_game/codex_collab/HANDOFF.md` 状态更新为 `DONE_BY_CODEX`。

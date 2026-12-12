import {
  AugmentId,
  ChampionId,
  EnemyKind,
  MetaUpgradeId,
  PassiveId,
  WeaponId,
} from './types';

export interface ChampionDefinition {
  id: ChampionId;
  name: string;
  title: string;
  role: string;
  accentColor: string;
  hexColor: number;
  signatureWeapon: WeaponId;
  baseHp: number;
  baseArmor: number;
  baseSpeed: number;
  passiveName: string;
  passiveDesc: string;
  skillEName: string;
  skillEDesc: string;
  skillECooldown: number;
  skillRName: string;
  skillRDesc: string;
  skillRCooldown: number;
}

export interface WeaponDefinition {
  id: WeaponId;
  name: string;
  evolvedName: string;
  isSignatureFor?: ChampionId;
  pairedPassive: PassiveId;
  accentColor: string;
  hexColor: number;
  baseDamage: number;
  damagePerLevel: number;
  evolvedDamage: number;
  baseCooldown: number;
  evolvedCooldown: number;
  description: string;
  evolvedDescription: string;
}

export interface PassiveDefinition {
  id: PassiveId;
  name: string;
  shortName: string;
  accentColor: string;
  perLevelDesc: string;
  valuePerLevel: number;
}

export interface AugmentDefinition {
  id: AugmentId;
  name: string;
  subtitle: string;
  description: string;
  accentColor: string;
}

export interface EnemyDefinition {
  kind: EnemyKind;
  name: string;
  baseHp: number;
  speed: number;
  radius: number;
  contactDamage: number;
  armor: number;
  expReward: number;
  goldReward: number;
}

export interface MetaUpgradeDefinition {
  id: MetaUpgradeId;
  name: string;
  description: string;
  maxLevel: number; // 0 = infinite (Anima Power)
  baseCost: number;
  costStep: number;
  bonusPerLevelText: string;
}

export const CHAMPIONS: Record<ChampionId, ChampionDefinition> = {
  jinx: {
    id: 'jinx',
    name: '金克丝',
    title: '幻灵战猫 · Jinx',
    role: '远程跑打 / 弹幕倾泻',
    accentColor: '#ff4fd8',
    hexColor: 0xff4fd8,
    signatureWeapon: 'jinx_meow',
    baseHp: 460,
    baseArmor: 12,
    baseSpeed: 7.6,
    passiveName: '罪恶快感',
    passiveDesc: '每击杀敌人叠加幻灵兴奋度（最高20层），提供高达 +25% 移速与 +30 技能急速。',
    skillEName: 'E · 嚼火者手雷阵',
    skillEDesc: '向瞄准方向投掷 3 枚电浆陷阱，禁锢踩中的敌人并造成高额范围电击伤害。',
    skillECooldown: 9.5,
    skillRName: 'R · 超究极死神飞弹',
    skillRDesc: '发射巨型穿透飞弹横扫战场，命中首名精英/Boss或飞至尽头引发毁灭核爆。',
    skillRCooldown: 22,
  },
  riven: {
    id: 'riven',
    name: '锐雯',
    title: '幻灵战兔 · Riven',
    role: '近战连跳 / 护盾永动',
    accentColor: '#38f2af',
    hexColor: 0x38f2af,
    signatureWeapon: 'riven_bunny',
    baseHp: 560,
    baseArmor: 24,
    baseSpeed: 8.1,
    passiveName: '充能战刃',
    passiveDesc: '移动与命中敌人时自动充能生成护盾；持有护盾期间所有武器伤害提升 +20%。',
    skillEName: 'E · 勇往直前',
    skillEDesc: '向瞄准方向迅捷突进，立即获得高额护盾并震晕落点周围敌人。',
    skillECooldown: 6.5,
    skillRName: 'R · 放逐之锋',
    skillRDesc: '8 秒内圣剑超载：效果范围 +35%、移速 +25%，并立即斩出一道环形疾风剑气。',
    skillRCooldown: 24,
  },
  leona: {
    id: 'leona',
    name: '蕾欧娜',
    title: '幻灵圣狮 · Leona',
    role: '重装护盾 / 防反轰炸',
    accentColor: '#ffc845',
    hexColor: 0xffc845,
    signatureWeapon: 'leona_shield',
    baseHp: 680,
    baseArmor: 38,
    baseSpeed: 7.1,
    passiveName: '烈阳圣铠',
    passiveDesc: '每 10 点护甲额外提供 +4% 效果范围与 +2.5% 暴击率，越肉清屏越快。',
    skillEName: 'E · 破晓之盾',
    skillEDesc: '展开金色圣狮护盾吸收大量伤害，并对前方扇形敌群造成眩晕重击。',
    skillECooldown: 8.5,
    skillRName: 'R · 日炎耀斑',
    skillRDesc: '在瞄准位置召唤从天而降的太阳轨道光柱，造成巨额轰炸伤害、眩晕并持续灼烧地面。',
    skillRCooldown: 23,
  },
};

export const WEAPONS: Record<WeaponId, WeaponDefinition> = {
  jinx_meow: {
    id: 'jinx_meow',
    name: '喵喵枪',
    evolvedName: '幻灵猫猫炮',
    isSignatureFor: 'jinx',
    pairedPassive: 'ability_haste',
    accentColor: '#ff5ae2',
    hexColor: 0xff5ae2,
    baseDamage: 24,
    damagePerLevel: 9,
    evolvedDamage: 48,
    baseCooldown: 0.72,
    evolvedCooldown: 0.42,
    description: '向瞄准方向高速连射穿透能量弹幕。',
    evolvedDescription: '超武质变：双排猫爪重炮齐射，穿透大幅提升且末端附带电浆爆裂！',
  },
  riven_bunny: {
    id: 'riven_bunny',
    name: '兔兔跳',
    evolvedName: '胡萝卜猛击',
    isSignatureFor: 'riven',
    pairedPassive: 'move_speed',
    accentColor: '#38f2af',
    hexColor: 0x38f2af,
    baseDamage: 44,
    damagePerLevel: 16,
    evolvedDamage: 125,
    baseCooldown: 1.35,
    evolvedCooldown: 0.92,
    description: '周期性腾空跃起猛砸前方地面，释放震荡波并为自身叠加护盾。',
    evolvedDescription: '超武质变：二连重踏召唤巨型幻灵胡萝卜震波，范围翻倍并附带击退！',
  },
  leona_shield: {
    id: 'leona_shield',
    name: '盾牌猛击',
    evolvedName: '雄狮之光',
    isSignatureFor: 'leona',
    pairedPassive: 'armor',
    accentColor: '#ffc845',
    hexColor: 0xffc845,
    baseDamage: 42,
    damagePerLevel: 15,
    evolvedDamage: 118,
    baseCooldown: 1.4,
    evolvedCooldown: 0.95,
    description: '挥动圣盾向面朝扇形释放金色冲击波，伤害受护甲额外加成。',
    evolvedDescription: '超武质变：360度全周身爆发圣狮耀光，附带短暂眩晕并为自身回复护盾！',
  },
  crossbow: {
    id: 'crossbow',
    name: '战兔十字弩',
    evolvedName: '战兔至尊弩炮',
    pairedPassive: 'crit_chance',
    accentColor: '#ff7b54',
    hexColor: 0xff7b54,
    baseDamage: 22,
    damagePerLevel: 8,
    evolvedDamage: 46,
    baseCooldown: 1.25,
    evolvedCooldown: 0.82,
    description: '扇形发射多支高暴击弩箭；贴脸“身位重合”可让多箭同时命中单目标！',
    evolvedDescription: '超武质变：9 连发穿透重型弩炮齐射，暴击伤害提升，贴脸秒杀 Boss 神器！',
  },
  uwu_blaster: {
    id: 'uwu_blaster',
    name: '喵喵冲击波',
    evolvedName: 'OwO 爆能枪',
    pairedPassive: 'ability_haste',
    accentColor: '#4deeea',
    hexColor: 0x4deeea,
    baseDamage: 19,
    damagePerLevel: 7,
    evolvedDamage: 38,
    baseCooldown: 0.55,
    evolvedCooldown: 0.24,
    description: '自动锁定最近精英或敌人高速点射激光束，单体压制极强。',
    evolvedDescription: '超武质变：化身全自动幻灵加特林激光束，附带小范围溅射伤害！',
  },
  radiant_field: {
    id: 'radiant_field',
    name: '耀光力场',
    evolvedName: '爆裂拥抱',
    pairedPassive: 'area_size',
    accentColor: '#ffe66d',
    hexColor: 0xffe66d,
    baseDamage: 15,
    damagePerLevel: 6,
    evolvedDamage: 36,
    baseCooldown: 0.5,
    evolvedCooldown: 0.35,
    description: '在脚底展开持续跟随的 3D 贴地能量光环，灼烧踏入范围的所有敌人。',
    evolvedDescription: '超武质变：光环面积大幅扩张，且每 3 次脉冲额外引爆一次全环新星冲击！',
  },
  cyclonic_slicers: {
    id: 'cyclonic_slicers',
    name: '旋风切割器',
    evolvedName: '无尽旋风',
    pairedPassive: 'health_regen',
    accentColor: '#7bf1a8',
    hexColor: 0x7bf1a8,
    baseDamage: 20,
    damagePerLevel: 7,
    evolvedDamage: 42,
    baseCooldown: 0.25,
    evolvedCooldown: 0.18,
    description: '在周身生成高速旋转的幻灵光刃，持续切割并推开试图贴身的怪物。',
    evolvedDescription: '超武质变：6 枚巨型光轮永驻高速环绕，形成密不透风的近身绝对领域！',
  },
  blade_o_rang: {
    id: 'blade_o_rang',
    name: '回旋刃',
    evolvedName: '四重回旋刃',
    pairedPassive: 'move_speed',
    accentColor: '#64dfdf',
    hexColor: 0x64dfdf,
    baseDamage: 28,
    damagePerLevel: 10,
    evolvedDamage: 62,
    baseCooldown: 1.5,
    evolvedCooldown: 1.05,
    description: '掷出穿透全路径敌人的能量回旋镖，飞抵最远处后折返再次切割。',
    evolvedDescription: '超武质变：向十字四方向同时甩出巨型高速回旋刃，来回双段清屏！',
  },
  iceblast_armor: {
    id: 'iceblast_armor',
    name: '冰爆护甲',
    evolvedName: '深度冻结',
    pairedPassive: 'armor',
    accentColor: '#72efdd',
    hexColor: 0x72efdd,
    baseDamage: 34,
    damagePerLevel: 13,
    evolvedDamage: 92,
    baseCooldown: 5.5,
    evolvedCooldown: 3.4,
    description: '周期性凝结寒冰护甲抵挡一次伤害，并在触发时冰冻周身敌人。',
    evolvedDescription: '超武质变：寒霜新星主动高频爆发，大范围深度冻结敌群并附带碎冰高伤！',
  },
  statikk_sword: {
    id: 'statikk_sword',
    name: '斯塔缇克之剑',
    evolvedName: '普朗比斯电雕刀',
    pairedPassive: 'max_health',
    accentColor: '#ffe066',
    hexColor: 0xffe066,
    baseDamage: 30,
    damagePerLevel: 12,
    evolvedDamage: 78,
    baseCooldown: 1.45,
    evolvedCooldown: 0.88,
    description: '释放跳跃弹射的金色闪电链，在密集怪群之间瞬间传导。',
    evolvedDescription: '超武质变：双重超载雷霆链最多弹射 9 名目标，每次跳跃引发电弧爆破！',
  },
  city_transit: {
    id: 'city_transit',
    name: '最终都市列车',
    evolvedName: '最终都市特快',
    pairedPassive: 'damage',
    accentColor: '#b589ff',
    hexColor: 0xb589ff,
    baseDamage: 85,
    damagePerLevel: 30,
    evolvedDamage: 230,
    baseCooldown: 4.4,
    evolvedCooldown: 2.8,
    description: '铺设轨道预警后召唤幻灵磁悬浮列车呼啸驶过，碾碎直线上一切敌人！',
    evolvedDescription: '超武质变：双向交叉特快专列同时发车，毁天灭地的高面板重装碾压！',
  },
};

export const GENERAL_WEAPON_IDS: WeaponId[] = [
  'crossbow',
  'uwu_blaster',
  'radiant_field',
  'cyclonic_slicers',
  'blade_o_rang',
  'iceblast_armor',
  'statikk_sword',
  'city_transit',
];

export const PASSIVES: Record<PassiveId, PassiveDefinition> = {
  ability_haste: {
    id: 'ability_haste',
    name: '技能急速核心',
    shortName: '技能急速',
    accentColor: '#4deeea',
    perLevelDesc: '每级 +14 技能急速（大幅缩短所有武器与主动技能冷却）',
    valuePerLevel: 14,
  },
  crit_chance: {
    id: 'crit_chance',
    name: '瞄准暴击透镜',
    shortName: '暴击几率',
    accentColor: '#ff7b54',
    perLevelDesc: '每级 +9% 暴击几率',
    valuePerLevel: 0.09,
  },
  damage: {
    id: 'damage',
    name: '高能火药模组',
    shortName: '全局伤害',
    accentColor: '#ff5d8f',
    perLevelDesc: '每级 +14% 全局伤害倍率',
    valuePerLevel: 0.14,
  },
  area_size: {
    id: 'area_size',
    name: '广域扩幅器',
    shortName: '效果范围',
    accentColor: '#ffe66d',
    perLevelDesc: '每级 +14% 武器与爆炸效果范围',
    valuePerLevel: 0.14,
  },
  move_speed: {
    id: 'move_speed',
    name: '幻灵推进靴',
    shortName: '移动速度',
    accentColor: '#38f2af',
    perLevelDesc: '每级 +9% 移动速度',
    valuePerLevel: 0.09,
  },
  max_health: {
    id: 'max_health',
    name: '纳米生命装甲',
    shortName: '最大生命',
    accentColor: '#ff6b6b',
    perLevelDesc: '每级 +95 最大生命值（选择时同步回复生命）',
    valuePerLevel: 95,
  },
  armor: {
    id: 'armor',
    name: '钛金防护镀层',
    shortName: '护甲减伤',
    accentColor: '#ffc845',
    perLevelDesc: '每级 +12 护甲（显著降低受到的碰撞与弹幕伤害）',
    valuePerLevel: 12,
  },
  health_regen: {
    id: 'health_regen',
    name: '活性再生注射器',
    shortName: '生命回复',
    accentColor: '#7bf1a8',
    perLevelDesc: '每级 +5.5 每秒生命回复',
    valuePerLevel: 5.5,
  },
};

export const ALL_PASSIVE_IDS: PassiveId[] = Object.keys(PASSIVES) as PassiveId[];

export const AUGMENTS: Record<AugmentId, AugmentDefinition> = {
  glass_cannon: {
    id: 'glass_cannon',
    name: '玻璃大炮',
    subtitle: '悠米海克斯 · 极限输出',
    description: '全局伤害提升 +45%，暴击伤害提升 +35%，但最大生命值降低 20%。',
    accentColor: '#ff4d6d',
  },
  zoomies: {
    id: 'zoomies',
    name: '喵咪狂飙',
    subtitle: '悠米海克斯 · 机动转化',
    description: '移动速度 +22%，且每 1% 额外移速转化为 +1.2% 武器伤害。',
    accentColor: '#38f2af',
  },
  colossus: {
    id: 'colossus',
    name: '幻灵巨像',
    subtitle: '悠米海克斯 · 重装扩张',
    description: '最大生命值 +220，护甲 +20，且效果范围扩大 +28%。',
    accentColor: '#ffc845',
  },
  treasure_cat: {
    id: 'treasure_cat',
    name: '招财猫无人机',
    subtitle: '悠米海克斯 · 发育超载',
    description: '拾取范围 +85%，经验获取 +35%，金币获取 +50%，并立即掉落 1 张权限卡！',
    accentColor: '#ffe066',
  },
  overclock: {
    id: 'overclock',
    name: '反应堆超频',
    subtitle: '悠米海克斯 · 技能连发',
    description: '获得 +35 技能急速，且 E / R 英雄主动技能冷却额外缩短 30%。',
    accentColor: '#4deeea',
  },
  vampiric_claws: {
    id: 'vampiric_claws',
    name: '嗜血利爪',
    subtitle: '悠米海克斯 · 续航战神',
    description: '获得 6% 全能吸血（所有武器与技能命中敌人时按伤害比例回复生命）。',
    accentColor: '#ff5ae2',
  },
  twin_fang: {
    id: 'twin_fang',
    name: '多重幻影弹仓',
    subtitle: '悠米海克斯 · 弹幕翻倍',
    description: '所有投射物类武器飞弹数量 +2，暴击几率 +12%。',
    accentColor: '#b589ff',
  },
  shield_overload: {
    id: 'shield_overload',
    name: '等离子偏导盾',
    subtitle: '悠米海克斯 · 攻防一体',
    description: '每秒自动充能 18 点护盾（上限为最大生命值的 40%），有护盾时技能急速 +25。',
    accentColor: '#72efdd',
  },
};

export const ALL_AUGMENT_IDS: AugmentId[] = Object.keys(AUGMENTS) as AugmentId[];

export const ENEMIES: Record<EnemyKind, EnemyDefinition> = {
  swarmling: {
    kind: 'swarmling',
    name: '原初幼虫',
    baseHp: 46,
    speed: 4.3,
    radius: 0.65,
    contactDamage: 16,
    armor: 0,
    expReward: 12,
    goldReward: 2,
  },
  shellback: {
    kind: 'shellback',
    name: '原初重甲蟹',
    baseHp: 135,
    speed: 3.1,
    radius: 0.95,
    contactDamage: 26,
    armor: 14,
    expReward: 26,
    goldReward: 5,
  },
  spitter: {
    kind: 'spitter',
    name: '深海喷吐者',
    baseHp: 78,
    speed: 3.6,
    radius: 0.75,
    contactDamage: 18,
    armor: 4,
    expReward: 22,
    goldReward: 4,
  },
  elite_bruiser: {
    kind: 'elite_bruiser',
    name: '原初深渊督军 [精英]',
    baseHp: 1050,
    speed: 4.0,
    radius: 1.45,
    contactDamage: 42,
    armor: 18,
    expReward: 160,
    goldReward: 45,
  },
  boss_sovereign: {
    kind: 'boss_sovereign',
    name: '原初统帅 · 亚托克斯-零号体',
    baseHp: 16500,
    speed: 4.4,
    radius: 2.35,
    contactDamage: 62,
    armor: 26,
    expReward: 1000,
    goldReward: 500,
  },
};

export const META_UPGRADES: MetaUpgradeDefinition[] = [
  {
    id: 'meta_exp',
    name: '战术情报终端（经验获取）',
    description: '提升局内经验球提供的经验值，更快升满 5 级武器解锁超武',
    maxLevel: 5,
    baseCost: 80,
    costStep: 70,
    bonusPerLevelText: '+10% 经验获取 / 级',
  },
  {
    id: 'meta_haste',
    name: '幻灵冷却核心（技能急速）',
    description: '开局永久附加技能急速，缩短全部武器与主动技能冷却',
    maxLevel: 5,
    baseCost: 90,
    costStep: 80,
    bonusPerLevelText: '+8 技能急速 / 级',
  },
  {
    id: 'meta_damage',
    name: '原初破甲弹头（全局伤害）',
    description: '永久提升所有英雄与武器的基础伤害倍率',
    maxLevel: 5,
    baseCost: 90,
    costStep: 80,
    bonusPerLevelText: '+8% 伤害 / 级',
  },
  {
    id: 'meta_health',
    name: '源计划生命纤维（最大生命）',
    description: '永久增加开局最大生命值与每秒自然恢复',
    maxLevel: 5,
    baseCost: 75,
    costStep: 65,
    bonusPerLevelText: '+60 生命 & +1.2秒回 / 级',
  },
  {
    id: 'meta_speed',
    name: '反重力战靴（移速与拾取）',
    description: '永久提升英雄移动速度与经验磁吸半径',
    maxLevel: 5,
    baseCost: 70,
    costStep: 60,
    bonusPerLevelText: '+5% 移速 & +15% 拾取范围 / 级',
  },
  {
    id: 'meta_crit',
    name: '鹰眼锁定仪（暴击几率）',
    description: '永久增加开局基础暴击率',
    maxLevel: 5,
    baseCost: 95,
    costStep: 85,
    bonusPerLevelText: '+5% 暴击率 / 级',
  },
  {
    id: 'meta_anima_power',
    name: '∞ 幻灵之力（无限巅峰）',
    description: '无等级上限的终极强化，每级全方位增幅伤害、急速与生命',
    maxLevel: 0,
    baseCost: 250,
    costStep: 150,
    bonusPerLevelText: '+3% 全伤 / +3 急速 / +25 生命',
  },
];

/** Find all weapons whose evolution depends on the given passive */
export function getWeaponsPairedWithPassive(passiveId: PassiveId): WeaponDefinition[] {
  return Object.values(WEAPONS).filter((w) => w.pairedPassive === passiveId);
}

export type PlayerId = string;
export type AimMode = 'auto' | 'manual';

export type ChampionId = 'jinx' | 'riven' | 'leona';

export type WeaponId =
  | 'jinx_meow'
  | 'riven_bunny'
  | 'leona_shield'
  | 'crossbow'
  | 'uwu_blaster'
  | 'radiant_field'
  | 'cyclonic_slicers'
  | 'blade_o_rang'
  | 'iceblast_armor'
  | 'statikk_sword'
  | 'city_transit';

export type PassiveId =
  | 'ability_haste'
  | 'crit_chance'
  | 'damage'
  | 'area_size'
  | 'move_speed'
  | 'max_health'
  | 'armor'
  | 'health_regen';

export type AugmentId =
  | 'glass_cannon'
  | 'zoomies'
  | 'colossus'
  | 'treasure_cat'
  | 'overclock'
  | 'vampiric_claws'
  | 'twin_fang'
  | 'shield_overload';

export type MetaUpgradeId =
  | 'meta_damage'
  | 'meta_haste'
  | 'meta_health'
  | 'meta_exp'
  | 'meta_speed'
  | 'meta_crit'
  | 'meta_anima_power';

export interface PlayerInputCommand {
  moveX: number;
  moveZ: number;
  aimMode: AimMode;
  aimWorldX: number;
  aimWorldZ: number;
  castE: boolean;
  castR: boolean;
}

export interface WeaponSlot {
  id: WeaponId;
  level: number; // 1..5 (when evolved = true, effective tier is 6)
  evolved: boolean;
  cooldownTimer: number;
  orbitAngle: number;
  totalDamage: number;
}

export interface PassiveSlot {
  id: PassiveId;
  level: number; // 1..5
}

export interface ComputedStats {
  maxHp: number;
  hpRegen: number;
  armor: number;
  damageMul: number;
  abilityHaste: number;
  critChance: number;
  critMultiplier: number;
  areaMul: number;
  moveSpeed: number;
  pickupRadius: number;
  expMul: number;
  goldMul: number;
  extraProjectiles: number;
  skillHasteMul: number;
  omnivamp: number;
}

export interface PlayerState {
  id: PlayerId;
  name: string;
  championId: ChampionId;
  x: number;
  y: number; // Vertical jump / knockup height in 2.5D space
  z: number;
  vx: number;
  vy: number;
  vz: number;
  radius: number;
  facingX: number;
  facingZ: number;
  aimX: number;
  aimZ: number;
  aimMode: AimMode;
  hp: number;
  shield: number;
  maxShield: number;
  dead: boolean;
  reviveProgress: number; // 0..1 when ally stands in rescue circle
  skillECooldown: number;
  skillEMaxCooldown: number;
  skillRCooldown: number;
  skillRMaxCooldown: number;
  ultBuffTimer: number;
  dashTimer: number;
  dashDirX: number;
  dashDirZ: number;
  invulnTimer: number;
  iceArmorReady: boolean;
  iceArmorTimer: number;
  passiveStacks: number;
  passiveBuffTimer: number;
  weapons: WeaponSlot[];
  passives: PassiveSlot[];
  augments: AugmentId[];
  stats: ComputedStats;
  animTime: number;
  hurtFlash: number;
  attackAnimTimer: number;
}

export type EnemyKind =
  | 'swarmling'
  | 'shellback'
  | 'spitter'
  | 'elite_bruiser'
  | 'boss_sovereign';

export type BossBehaviorState =
  | 'chase'
  | 'telegraph_slam'
  | 'telegraph_charge'
  | 'charging'
  | 'telegraph_meteor';

export interface EnemyState {
  id: number;
  kind: EnemyKind;
  name?: string;
  x: number;
  y: number;
  z: number;
  vx: number;
  vz: number;
  radius: number;
  hp: number;
  maxHp: number;
  speed: number;
  contactDamage: number;
  armor: number;
  expReward: number;
  goldReward: number;
  isElite: boolean;
  isBoss: boolean;
  freezeTimer: number;
  stunTimer: number;
  hurtFlash: number;
  attackTimer: number;
  bossPhase: 1 | 2;
  bossState: BossBehaviorState;
  bossStateTimer: number;
  bossTargetX: number;
  bossTargetZ: number;
  animSeed: number;
}

export type ProjectileStyle =
  | 'meow_bullet'
  | 'crossbow_bolt'
  | 'uwu_laser'
  | 'boomerang'
  | 'jinx_rocket'
  | 'riven_wave'
  | 'train_car'
  | 'enemy_orb';

export interface ProjectileState {
  id: number;
  ownerId: PlayerId | 'enemy';
  weaponId?: WeaponId;
  style: ProjectileStyle;
  x: number;
  y: number;
  z: number;
  vx: number;
  vz: number;
  radius: number;
  damage: number;
  isCrit: boolean;
  pierce: number;
  hitIds: Set<number>;
  ttl: number;
  maxTtl: number;
  evolved: boolean;
  color: number;
  returnToOwner?: boolean;
  returning?: boolean;
  explodeRadius?: number;
  stunDuration?: number;
}

export type GroundZoneKind =
  | 'radiant_aura'
  | 'jinx_trap'
  | 'leona_solar'
  | 'boss_cone'
  | 'boss_line'
  | 'boss_circle'
  | 'healing_beacon'
  | 'yuumi_zone'
  | 'belveth_trial'
  | 'revive_circle'
  | 'train_track';

export interface GroundZoneState {
  id: number;
  kind: GroundZoneKind;
  ownerId?: PlayerId;
  weaponId?: WeaponId;
  x: number;
  z: number;
  radius: number;
  angle: number;
  arc: number;
  length: number;
  width: number;
  timer: number;
  duration: number;
  tickTimer: number;
  progress: number; // 0..1 charge / capture progress
  damage: number;
  active: boolean;
  evolved?: boolean;
  color: number;
}

export type PickupKind =
  | 'exp_small'
  | 'exp_medium'
  | 'exp_large'
  | 'gold_coin'
  | 'access_card'
  | 'health_pack'
  | 'magnet_orb';

export interface PickupState {
  id: number;
  kind: PickupKind;
  x: number;
  z: number;
  value: number;
  magnetizedBy?: PlayerId;
  age: number;
}

export interface ObstacleBox {
  id: number;
  x: number;
  z: number;
  halfW: number;
  halfD: number;
  height: number;
  theme: 'crate' | 'pillar' | 'terminal';
}

export type UpgradeChoiceKind =
  | 'weapon_new'
  | 'weapon_upgrade'
  | 'weapon_evolve'
  | 'passive_new'
  | 'passive_upgrade'
  | 'augment'
  | 'fallback_heal_gold';

export interface UpgradeChoice {
  kind: UpgradeChoiceKind;
  id: string;
  weaponId?: WeaponId;
  passiveId?: PassiveId;
  augmentId?: AugmentId;
  title: string;
  subtitle: string;
  description: string;
  currentLevel: number;
  nextLevel: number;
  accentColor: string;
  badgeText?: string;
  synergyHint?: string;
}

export interface PendingSelectionModal {
  playerId: PlayerId;
  mode: 'level_up' | 'access_card' | 'yuumi_augment';
  title: string;
  subtitle: string;
  choices: UpgradeChoice[];
}

export type WorldFxEvent =
  | {
      type: 'damage_text';
      x: number;
      y: number;
      z: number;
      amount: number;
      isCrit: boolean;
      isHeal?: boolean;
      isPlayerHurt?: boolean;
      label?: string;
    }
  | {
      type: 'ring_pulse';
      x: number;
      z: number;
      radius: number;
      color: number;
      duration: number;
    }
  | {
      type: 'slash_arc';
      x: number;
      z: number;
      angle: number;
      arc: number;
      radius: number;
      color: number;
    }
  | {
      type: 'chain_lightning';
      points: Array<{ x: number; y: number; z: number }>;
      color: number;
    }
  | {
      type: 'particles';
      x: number;
      y: number;
      z: number;
      color: number;
      count: number;
      speed: number;
    }
  | {
      type: 'banner';
      text: string;
      subtext?: string;
      tone: 'info' | 'warning' | 'evolve' | 'boss';
    }
  | {
      type: 'screen_shake';
      intensity: number;
      duration: number;
    }
  | {
      type: 'sfx';
      sound:
        | 'shoot'
        | 'hit'
        | 'crit'
        | 'pickup_exp'
        | 'pickup_gold'
        | 'level_up'
        | 'evolve'
        | 'skill_e'
        | 'skill_r'
        | 'boss_spawn'
        | 'explosion'
        | 'freeze';
    };

export type MatchOutcome = 'playing' | 'victory' | 'defeat';

export interface ActiveObjectiveHud {
  kind: 'yuumi' | 'belveth' | 'boss';
  title: string;
  detail: string;
  progress: number; // 0..1
}

export interface WorldSnapshotSummary {
  tick: number;
  elapsedTime: number;
  targetBossTime: number;
  teamLevel: number;
  teamExp: number;
  teamExpToNext: number;
  sessionGold: number;
  killCount: number;
  waveIndex: number;
  bossSpawned: boolean;
  outcome: MatchOutcome;
}

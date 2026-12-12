import {
  ALL_AUGMENT_IDS,
  ALL_PASSIVE_IDS,
  AUGMENTS,
  CHAMPIONS,
  ENEMIES,
  GENERAL_WEAPON_IDS,
  PASSIVES,
  WEAPONS,
  getWeaponsPairedWithPassive,
} from './catalog';
import { MetaSaveData } from './meta';
import { SeededRng } from './rng';
import {
  ActiveObjectiveHud,
  AugmentId,
  ChampionId,
  ComputedStats,
  EnemyKind,
  EnemyState,
  GroundZoneState,
  MatchOutcome,
  ObstacleBox,
  PassiveId,
  PendingSelectionModal,
  PickupKind,
  PickupState,
  PlayerId,
  PlayerInputCommand,
  PlayerState,
  ProjectileState,
  UpgradeChoice,
  WeaponId,
  WeaponSlot,
  WorldFxEvent,
  WorldSnapshotSummary,
} from './types';

export const WORLD_HALF_SIZE = 32;
export const MAX_WEAPON_SLOTS = 5;
export const MAX_PASSIVE_SLOTS = 6;

export interface WorldInitOptions {
  seed?: number;
  players: Array<{ id: PlayerId; name: string; championId: ChampionId }>;
  metaSave: MetaSaveData;
  targetBossTime?: number; // Default 240s (4-minute action-packed vertical slice)
}

export class GameWorld {
  readonly rng: SeededRng;
  readonly metaSave: MetaSaveData;
  readonly targetBossTime: number;

  tick = 0;
  elapsedTime = 0;
  teamLevel = 1;
  teamExp = 0;
  teamExpToNext = 55;
  sessionGold = 0;
  killCount = 0;
  waveIndex = 1;
  bossSpawned = false;
  outcome: MatchOutcome = 'playing';

  players: PlayerState[] = [];
  enemies: EnemyState[] = [];
  projectiles: ProjectileState[] = [];
  zones: GroundZoneState[] = [];
  pickups: PickupState[] = [];
  obstacles: ObstacleBox[] = [];

  pendingModals: PendingSelectionModal[] = [];
  fxQueue: WorldFxEvent[] = [];

  private nextEntityId = 1;
  private spawnAccumulator = 0;
  private eliteMilestones: number[];
  private yuumiMilestones: number[];
  private belvethMilestoneTriggered = false;
  private activeTrialWaveTimer = 0;
  private activeTrialSpawnAccum = 0;
  private radiantPulseCounter = 0;

  constructor(options: WorldInitOptions) {
    this.rng = new SeededRng(options.seed ?? Date.now());
    this.metaSave = options.metaSave;
    this.targetBossTime = options.targetBossTime ?? 240;

    const scale = this.targetBossTime / 240;
    this.eliteMilestones = [42 * scale, 95 * scale, 150 * scale, 200 * scale];
    this.yuumiMilestones = [30 * scale, 115 * scale, 185 * scale];

    this.buildArenaLayout();
    this.initPlayers(options.players);
    this.spawnInitialWave();

    this.fxQueue.push({
      type: 'banner',
      text: '幻灵战队 · 仓库区防线部署完毕',
      subtext: 'WASD 移动 | C 切换自动/手动瞄准 | 3级解锁 E · 6级解锁 R',
      tone: 'info',
    });
  }

  private allocId(): number {
    return this.nextEntityId++;
  }

  private buildArenaLayout(): void {
    // Symmetric sci-fi warehouse crates & pillars (clear center arena for Boss fight)
    const coords: Array<[number, number, number, number, number, ObstacleBox['theme']]> = [
      [-12, -11, 2.1, 1.5, 2.4, 'crate'],
      [12, -11, 2.1, 1.5, 2.4, 'crate'],
      [-12, 11, 2.1, 1.5, 2.4, 'crate'],
      [12, 11, 2.1, 1.5, 2.4, 'crate'],
      [0, -18, 1.6, 1.6, 3.4, 'pillar'],
      [0, 18, 1.6, 1.6, 3.4, 'pillar'],
      [-20, 0, 1.6, 2.4, 2.6, 'terminal'],
      [20, 0, 1.6, 2.4, 2.6, 'terminal'],
    ];

    for (const [x, z, halfW, halfD, height, theme] of coords) {
      this.obstacles.push({
        id: this.allocId(),
        x,
        z,
        halfW,
        halfD,
        height,
        theme,
      });
    }

    // Two recharging Anima Healing Beacons on the map
    const beaconPositions: Array<[number, number]> = [
      [-15, 0],
      [15, 0],
    ];
    for (const [bx, bz] of beaconPositions) {
      this.zones.push({
        id: this.allocId(),
        kind: 'healing_beacon',
        x: bx,
        z: bz,
        radius: 2.6,
        angle: 0,
        arc: Math.PI * 2,
        length: 0,
        width: 0,
        timer: 999999,
        duration: 20,
        tickTimer: 0,
        progress: 1, // Starts fully charged
        damage: 0,
        active: true,
        color: 0x38f2af,
      });
    }
  }

  private initPlayers(roster: Array<{ id: PlayerId; name: string; championId: ChampionId }>): void {
    roster.forEach((entry, idx) => {
      const def = CHAMPIONS[entry.championId];
      const offsetAngle = (idx / Math.max(1, roster.length)) * Math.PI * 2;
      const startX = roster.length > 1 ? Math.cos(offsetAngle) * 2.5 : 0;
      const startZ = roster.length > 1 ? Math.sin(offsetAngle) * 2.5 : 0;

      const player: PlayerState = {
        id: entry.id,
        name: entry.name,
        championId: entry.championId,
        x: startX,
        y: 0,
        z: startZ,
        vx: 0,
        vy: 0,
        vz: 0,
        radius: 0.72,
        facingX: 0,
        facingZ: 1,
        aimX: 0,
        aimZ: 5,
        aimMode: 'auto',
        hp: def.baseHp,
        shield: 0,
        maxShield: Math.round(def.baseHp * 0.6),
        dead: false,
        reviveProgress: 0,
        skillECooldown: 0,
        skillEMaxCooldown: def.skillECooldown,
        skillRCooldown: 0,
        skillRMaxCooldown: def.skillRCooldown,
        ultBuffTimer: 0,
        dashTimer: 0,
        dashDirX: 0,
        dashDirZ: 1,
        invulnTimer: 0,
        iceArmorReady: false,
        iceArmorTimer: 0,
        passiveStacks: 0,
        passiveBuffTimer: 0,
        weapons: [
          {
            id: def.signatureWeapon,
            level: 1,
            evolved: false,
            cooldownTimer: 0.2,
            orbitAngle: 0,
            totalDamage: 0,
          },
        ],
        passives: [],
        augments: [],
        stats: {
          maxHp: def.baseHp,
          hpRegen: 2,
          armor: def.baseArmor,
          damageMul: 1,
          abilityHaste: 0,
          critChance: 0.08,
          critMultiplier: 1.85,
          areaMul: 1,
          moveSpeed: def.baseSpeed,
          pickupRadius: 3.6,
          expMul: 1,
          goldMul: 1,
          extraProjectiles: 0,
          skillHasteMul: 1,
          omnivamp: 0,
        },
        animTime: 0,
        hurtFlash: 0,
        attackAnimTimer: 0,
      };

      this.recomputePlayerStats(player, true);
      this.players.push(player);
    });
  }

  private spawnInitialWave(): void {
    for (let i = 0; i < 8; i++) {
      this.spawnEnemyAroundPlayers('swarmling');
    }
  }

  public getLocalPlayer(playerId: PlayerId): PlayerState {
    return this.players.find((p) => p.id === playerId) ?? this.players[0];
  }

  public getSummary(): WorldSnapshotSummary {
    return {
      tick: this.tick,
      elapsedTime: this.elapsedTime,
      targetBossTime: this.targetBossTime,
      teamLevel: this.teamLevel,
      teamExp: this.teamExp,
      teamExpToNext: this.teamExpToNext,
      sessionGold: this.sessionGold,
      killCount: this.killCount,
      waveIndex: this.waveIndex,
      bossSpawned: this.bossSpawned,
      outcome: this.outcome,
    };
  }

  public getActiveObjective(): ActiveObjectiveHud | null {
    const boss = this.enemies.find((e) => e.isBoss);
    if (boss) {
      return {
        kind: 'boss',
        title: `${boss.name ?? '原初统帅'} ${boss.bossPhase === 2 ? '· [二阶段狂暴]' : ''}`,
        detail: `HP ${Math.max(0, Math.ceil(boss.hp))} / ${Math.ceil(boss.maxHp)}`,
        progress: Math.max(0, boss.hp / boss.maxHp),
      };
    }

    const yuumi = this.zones.find((z) => z.kind === 'yuumi_zone' && z.active);
    if (yuumi) {
      return {
        kind: 'yuumi',
        title: '悠米支援任务：占领幻灵信标圈',
        detail: `站在蓝色猫爪光圈内充能 (${Math.round(yuumi.progress * 100)}%) · 奖励悠米海克斯符文！`,
        progress: yuumi.progress,
      };
    }

    if (this.activeTrialWaveTimer > 0) {
      return {
        kind: 'belveth',
        title: '卑尔维斯试炼进行中！',
        detail: `在虚空怪潮中存活 ${this.activeTrialWaveTimer.toFixed(1)} 秒 · 完成后必掉进化权限卡！`,
        progress: 1 - this.activeTrialWaveTimer / 12,
      };
    }

    const belvethZone = this.zones.find((z) => z.kind === 'belveth_trial' && z.active);
    if (belvethZone) {
      return {
        kind: 'belveth',
        title: '发现卑尔维斯试炼图腾',
        detail: '踏入紫色虚空法阵开启高压试炼，赢取海量金币与进化权限卡',
        progress: belvethZone.progress,
      };
    }

    return null;
  }

  public consumeFxEvents(): WorldFxEvent[] {
    if (this.fxQueue.length === 0) return [];
    const copy = [...this.fxQueue];
    this.fxQueue.length = 0;
    return copy;
  }

  public recomputePlayerStats(player: PlayerState, refillNewMaxHp = false): void {
    const champ = CHAMPIONS[player.championId];
    const upg = this.metaSave.upgrades;
    const animaLvl = upg.meta_anima_power ?? 0;

    const prevMaxHp = player.stats.maxHp;

    let maxHp =
      champ.baseHp +
      (upg.meta_health ?? 0) * 60 +
      animaLvl * 25 +
      this.getPassiveLevel(player, 'max_health') * PASSIVES.max_health.valuePerLevel;

    let hpRegen =
      2.2 +
      (upg.meta_health ?? 0) * 1.2 +
      this.getPassiveLevel(player, 'health_regen') * PASSIVES.health_regen.valuePerLevel;

    let armor =
      champ.baseArmor +
      this.getPassiveLevel(player, 'armor') * PASSIVES.armor.valuePerLevel;

    let damageMul =
      1 +
      (upg.meta_damage ?? 0) * 0.08 +
      animaLvl * 0.03 +
      this.getPassiveLevel(player, 'damage') * PASSIVES.damage.valuePerLevel;

    let abilityHaste =
      (upg.meta_haste ?? 0) * 8 +
      animaLvl * 3 +
      this.getPassiveLevel(player, 'ability_haste') * PASSIVES.ability_haste.valuePerLevel;

    let critChance =
      0.08 +
      (upg.meta_crit ?? 0) * 0.05 +
      this.getPassiveLevel(player, 'crit_chance') * PASSIVES.crit_chance.valuePerLevel;

    let critMultiplier = 1.85;

    let areaMul =
      1 + this.getPassiveLevel(player, 'area_size') * PASSIVES.area_size.valuePerLevel;

    let speedMul =
      1 +
      (upg.meta_speed ?? 0) * 0.05 +
      this.getPassiveLevel(player, 'move_speed') * PASSIVES.move_speed.valuePerLevel;

    let pickupRadius = 3.8 * (1 + (upg.meta_speed ?? 0) * 0.15);
    let expMul = 1 + (upg.meta_exp ?? 0) * 0.1;
    let goldMul = 1;
    let extraProjectiles = 0;
    let skillHasteMul = 1;
    let omnivamp = 0;

    // Champion innate passives & R buffs
    if (player.championId === 'jinx' && player.passiveStacks > 0) {
      const ratio = player.passiveStacks / 20;
      speedMul += 0.25 * ratio;
      abilityHaste += 30 * ratio;
    } else if (player.championId === 'riven') {
      if (player.shield > 1) {
        damageMul += 0.2;
      }
      if (player.ultBuffTimer > 0) {
        areaMul += 0.35;
        speedMul += 0.25;
      }
    } else if (player.championId === 'leona') {
      const armorChunks = armor / 10;
      areaMul += armorChunks * 0.04;
      critChance += armorChunks * 0.025;
    }

    // Yuumi Augments
    for (const aug of player.augments) {
      switch (aug) {
        case 'glass_cannon':
          damageMul += 0.45;
          critMultiplier += 0.35;
          maxHp *= 0.8;
          break;
        case 'zoomies':
          speedMul += 0.22;
          damageMul += Math.max(0, speedMul - 1) * 1.2;
          break;
        case 'colossus':
          maxHp += 220;
          armor += 20;
          areaMul += 0.28;
          break;
        case 'treasure_cat':
          pickupRadius *= 1.85;
          expMul += 0.35;
          goldMul += 0.5;
          break;
        case 'overclock':
          abilityHaste += 35;
          skillHasteMul *= 0.7;
          break;
        case 'vampiric_claws':
          omnivamp += 0.06;
          break;
        case 'twin_fang':
          extraProjectiles += 2;
          critChance += 0.12;
          break;
        case 'shield_overload':
          if (player.shield > 1) {
            abilityHaste += 25;
          }
          break;
      }
    }

    maxHp = Math.max(120, Math.round(maxHp));
    player.maxShield = Math.round(maxHp * 0.65);

    player.stats = {
      maxHp,
      hpRegen,
      armor,
      damageMul,
      abilityHaste,
      critChance: Math.min(0.95, critChance),
      critMultiplier,
      areaMul,
      moveSpeed: champ.baseSpeed * speedMul,
      pickupRadius,
      expMul,
      goldMul,
      extraProjectiles,
      skillHasteMul,
      omnivamp,
    };

    if (refillNewMaxHp) {
      player.hp = maxHp;
    } else if (maxHp > prevMaxHp) {
      player.hp = Math.min(maxHp, player.hp + (maxHp - prevMaxHp));
    } else {
      player.hp = Math.min(maxHp, player.hp);
    }
  }

  public getPassiveLevel(player: PlayerState, id: PassiveId): number {
    return player.passives.find((p) => p.id === id)?.level ?? 0;
  }

  /**
   * Main simulation step. Completely frozen while a level-up / evolution modal is open
   * in singleplayer, or when paused by the caller.
   */
  public step(dt: number, inputs: Map<PlayerId, PlayerInputCommand>): void {
    if (this.outcome !== 'playing') return;
    if (this.pendingModals.length > 0) return;

    this.tick++;
    this.elapsedTime += dt;
    this.waveIndex = Math.min(8, 1 + Math.floor((this.elapsedTime / this.targetBossTime) * 7));

    this.updateMilestoneEvents(dt);
    this.updatePlayers(dt, inputs);
    this.updateWeapons(dt);
    this.updateProjectiles(dt);
    this.updateZones(dt);
    this.updateEnemies(dt);
    this.updatePickups(dt);

    // Check defeat condition (all players dead)
    if (this.players.every((p) => p.dead)) {
      this.outcome = 'defeat';
      this.fxQueue.push({
        type: 'banner',
        text: '防线失守 · 行动失败',
        subtext: '使用结算金币在局外强化幻灵天赋后再次出击！',
        tone: 'warning',
      });
    }
  }

  private updateMilestoneEvents(dt: number): void {
    // Scheduled Elite Bruiser spawns (guaranteed Access Card droppers)
    while (this.eliteMilestones.length > 0 && this.elapsedTime >= this.eliteMilestones[0]) {
      this.eliteMilestones.shift();
      this.spawnEnemyAroundPlayers('elite_bruiser');
      this.fxQueue.push({
        type: 'banner',
        text: '原初深渊督军来袭！',
        subtext: '击败精英将掉落【超武进化权限卡】',
        tone: 'warning',
      });
    }

    // Yuumi Quest spawns
    while (this.yuumiMilestones.length > 0 && this.elapsedTime >= this.yuumiMilestones[0]) {
      this.yuumiMilestones.shift();
      this.spawnYuumiQuestZone();
    }

    // Bel'Veth Trial spawn around 45% match progress
    if (!this.belvethMilestoneTriggered && this.elapsedTime >= this.targetBossTime * 0.44) {
      this.belvethMilestoneTriggered = true;
      this.spawnBelvethTrialTotem();
    }

    // Active Bel'Veth Trial horde
    if (this.activeTrialWaveTimer > 0) {
      this.activeTrialWaveTimer -= dt;
      this.activeTrialSpawnAccum += dt;
      if (this.activeTrialSpawnAccum >= 0.45) {
        this.activeTrialSpawnAccum = 0;
        const kind: EnemyKind = this.rng.next() < 0.35 ? 'spitter' : 'swarmling';
        this.spawnEnemyAroundPlayers(kind, 11);
      }
      if (this.activeTrialWaveTimer <= 0) {
        this.completeBelvethTrial();
      }
    }

    // Boss spawn at targetBossTime
    if (!this.bossSpawned && this.elapsedTime >= this.targetBossTime) {
      this.spawnFinalBoss();
    }

    // Continuous wave spawning (toned down slightly while Boss is alive so arena stays readable)
    const spawnInterval = this.bossSpawned
      ? 1.65
      : Math.max(0.22, 0.88 - (this.elapsedTime / this.targetBossTime) * 0.58);
    const maxActiveEnemies = this.bossSpawned ? 45 : 140;

    this.spawnAccumulator += dt;
    while (this.spawnAccumulator >= spawnInterval) {
      this.spawnAccumulator -= spawnInterval;
      if (this.enemies.length < maxActiveEnemies) {
        const progress = Math.min(1, this.elapsedTime / this.targetBossTime);
        const roll = this.rng.next();
        let kind: EnemyKind = 'swarmling';
        if (progress > 0.5 && roll < 0.24) {
          kind = 'spitter';
        } else if (progress > 0.22 && roll < 0.52) {
          kind = 'shellback';
        }
        const batchCount = progress > 0.65 && !this.bossSpawned ? 2 : 1;
        for (let i = 0; i < batchCount; i++) {
          this.spawnEnemyAroundPlayers(kind);
        }
      }
    }
  }

  private spawnYuumiQuestZone(): void {
    const anchor = this.players.find((p) => !p.dead) ?? this.players[0];
    const pos = this.findOpenPointNear(anchor.x, anchor.z, 9, 15);
    this.zones.push({
      id: this.allocId(),
      kind: 'yuumi_zone',
      x: pos.x,
      z: pos.z,
      radius: 3.4,
      angle: 0,
      arc: Math.PI * 2,
      length: 0,
      width: 0,
      timer: 45,
      duration: 45,
      tickTimer: 0,
      progress: 0,
      damage: 0,
      active: true,
      color: 0x4deeea,
    });
    this.fxQueue.push({
      type: 'banner',
      text: '悠米支援任务已刷新！',
      subtext: '前往蓝色猫爪法阵驻守充能，获取强力海克斯强化符文',
      tone: 'info',
    });
  }

  private spawnBelvethTrialTotem(): void {
    const anchor = this.players.find((p) => !p.dead) ?? this.players[0];
    const pos = this.findOpenPointNear(anchor.x, anchor.z, 10, 16);
    this.zones.push({
      id: this.allocId(),
      kind: 'belveth_trial',
      x: pos.x,
      z: pos.z,
      radius: 3.0,
      angle: 0,
      arc: Math.PI * 2,
      length: 0,
      width: 0,
      timer: 60,
      duration: 60,
      tickTimer: 0,
      progress: 0,
      damage: 0,
      active: true,
      color: 0xb589ff,
    });
    this.fxQueue.push({
      type: 'banner',
      text: '卑尔维斯试炼图腾降临！',
      subtext: '踏入紫色虚空法阵开启挑战，完成后必掉超武权限卡与巨额金币',
      tone: 'warning',
    });
  }

  private completeBelvethTrial(): void {
    const anchor = this.players.find((p) => !p.dead) ?? this.players[0];
    this.spawnPickup('access_card', anchor.x + 1.5, anchor.z, 1);
    this.spawnPickup('magnet_orb', anchor.x - 1.5, anchor.z, 1);
    for (let i = 0; i < 10; i++) {
      const a = (i / 10) * Math.PI * 2;
      this.spawnPickup('gold_coin', anchor.x + Math.cos(a) * 2.8, anchor.z + Math.sin(a) * 2.8, 18);
      this.spawnPickup('exp_large', anchor.x + Math.cos(a) * 3.6, anchor.z + Math.sin(a) * 3.6, 55);
    }
    this.fxQueue.push({
      type: 'banner',
      text: '卑尔维斯试炼突破成功！',
      subtext: '已空投【进化权限卡】、全图磁铁与海量赏金！',
      tone: 'evolve',
    });
    this.fxQueue.push({ type: 'sfx', sound: 'evolve' });
  }

  public spawnFinalBoss(): void {
    if (this.bossSpawned) return;
    this.bossSpawned = true;

    const anchor = this.players.find((p) => !p.dead) ?? this.players[0];
    const pos = this.findOpenPointNear(anchor.x, anchor.z, 11, 15);
    const def = ENEMIES.boss_sovereign;
    const playerCountScale = 1 + (this.players.length - 1) * 0.65;

    this.enemies.push({
      id: this.allocId(),
      kind: 'boss_sovereign',
      name: def.name,
      x: pos.x,
      y: 0,
      z: pos.z,
      vx: 0,
      vz: 0,
      radius: def.radius,
      hp: def.baseHp * playerCountScale,
      maxHp: def.baseHp * playerCountScale,
      speed: def.speed,
      contactDamage: def.contactDamage,
      armor: def.armor,
      expReward: def.expReward,
      goldReward: def.goldReward,
      isElite: true,
      isBoss: true,
      freezeTimer: 0,
      stunTimer: 0,
      hurtFlash: 0,
      attackTimer: 2.0,
      bossPhase: 1,
      bossState: 'chase',
      bossStateTimer: 2.2,
      bossTargetX: anchor.x,
      bossTargetZ: anchor.z,
      animSeed: this.rng.next() * 10,
    });

    this.fxQueue.push({
      type: 'banner',
      text: '⚠ 关底决战：原初统帅 · 亚托克斯降临！',
      subtext: '注意躲避地面 3D 红色预警区域，贴脸爆发或风筝击破他！',
      tone: 'boss',
    });
    this.fxQueue.push({ type: 'screen_shake', intensity: 0.65, duration: 0.6 });
    this.fxQueue.push({ type: 'sfx', sound: 'boss_spawn' });
  }

  private updatePlayers(dt: number, inputs: Map<PlayerId, PlayerInputCommand>): void {
    for (const player of this.players) {
      if (player.dead) {
        // Co-op rescue circle logic for 2-4 players
        const rescuer = this.players.find(
          (ally) =>
            !ally.dead &&
            ally.id !== player.id &&
            Math.hypot(ally.x - player.x, ally.z - player.z) <= 3.0
        );
        if (rescuer) {
          player.reviveProgress += dt / 3.0;
          if (player.reviveProgress >= 1) {
            player.dead = false;
            player.reviveProgress = 0;
            player.hp = player.stats.maxHp * 0.5;
            player.invulnTimer = 2.0;
            this.fxQueue.push({
              type: 'ring_pulse',
              x: player.x,
              z: player.z,
              radius: 3.5,
              color: 0x38f2af,
              duration: 0.5,
            });
          }
        } else {
          player.reviveProgress = Math.max(0, player.reviveProgress - dt * 0.25);
        }
        continue;
      }

      // Timers
      player.hurtFlash = Math.max(0, player.hurtFlash - dt * 4);
      player.attackAnimTimer = Math.max(0, player.attackAnimTimer - dt);
      player.invulnTimer = Math.max(0, player.invulnTimer - dt);
      player.skillECooldown = Math.max(0, player.skillECooldown - dt);
      player.skillRCooldown = Math.max(0, player.skillRCooldown - dt);

      if (player.ultBuffTimer > 0) {
        player.ultBuffTimer = Math.max(0, player.ultBuffTimer - dt);
      }
      if (player.passiveBuffTimer > 0) {
        player.passiveBuffTimer -= dt;
        if (player.passiveBuffTimer <= 0) {
          player.passiveStacks = Math.max(0, player.passiveStacks - 4);
          if (player.passiveStacks > 0) player.passiveBuffTimer = 1.5;
        }
      }

      // Augment shield overload passive charging
      if (player.augments.includes('shield_overload')) {
        const cap = player.stats.maxHp * 0.4;
        if (player.shield < cap) {
          player.shield = Math.min(cap, player.shield + 18 * dt);
        }
      }

      this.recomputePlayerStats(player, false);

      // Natural HP regeneration
      if (player.hp < player.stats.maxHp) {
        player.hp = Math.min(player.stats.maxHp, player.hp + player.stats.hpRegen * dt);
      }

      // Vertical 2.5D gravity (Riven Bunny Hop / knockups)
      if (player.y > 0 || player.vy !== 0) {
        player.y += player.vy * dt;
        player.vy -= 26 * dt;
        if (player.y <= 0) {
          player.y = 0;
          player.vy = 0;
        }
      }

      const cmd = inputs.get(player.id);
      if (cmd) {
        player.aimMode = cmd.aimMode;
      }

      // Movement & Dash
      let moveDirX = cmd?.moveX ?? 0;
      let moveDirZ = cmd?.moveZ ?? 0;
      const moveLen = Math.hypot(moveDirX, moveDirZ);
      if (moveLen > 0.001) {
        moveDirX /= moveLen;
        moveDirZ /= moveLen;
      }

      if (player.dashTimer > 0) {
        player.dashTimer -= dt;
        const dashSpeed = 24;
        player.vx = player.dashDirX * dashSpeed;
        player.vz = player.dashDirZ * dashSpeed;
      } else {
        player.vx = moveDirX * player.stats.moveSpeed;
        player.vz = moveDirZ * player.stats.moveSpeed;
      }

      player.x += player.vx * dt;
      player.z += player.vz * dt;
      this.resolveObstacleAndBoundaryCollision(player);

      if (moveLen > 0.05) {
        player.animTime += dt * 10;
        // Riven passive: moving charges small shield
        if (player.championId === 'riven') {
          player.shield = Math.min(player.maxShield, player.shield + 9 * dt);
        }
      } else {
        player.animTime += dt * 2.5;
      }

      // Aiming resolution (Auto-target nearest threat vs Manual cursor)
      if (player.aimMode === 'manual' && cmd) {
        const dx = cmd.aimWorldX - player.x;
        const dz = cmd.aimWorldZ - player.z;
        const dist = Math.hypot(dx, dz);
        player.aimX = cmd.aimWorldX;
        player.aimZ = cmd.aimWorldZ;
        if (dist > 0.05) {
          player.facingX = dx / dist;
          player.facingZ = dz / dist;
        }
      } else {
        const target = this.findNearestEnemy(player.x, player.z, 18, false);
        if (target) {
          const dx = target.x - player.x;
          const dz = target.z - player.z;
          const dist = Math.max(0.01, Math.hypot(dx, dz));
          player.facingX = dx / dist;
          player.facingZ = dz / dist;
          player.aimX = target.x;
          player.aimZ = target.z;
        } else if (moveLen > 0.05) {
          player.facingX = moveDirX;
          player.facingZ = moveDirZ;
          player.aimX = player.x + moveDirX * 6;
          player.aimZ = player.z + moveDirZ * 6;
        }
      }

      // Cast Active Skills (E unlocks at Lv.3, R unlocks at Lv.6, matching LoL Swarm!)
      if (cmd?.castE && this.teamLevel >= 3 && player.skillECooldown <= 0) {
        this.castChampionSkillE(player, moveDirX, moveDirZ);
      }
      if (cmd?.castR && this.teamLevel >= 6 && player.skillRCooldown <= 0) {
        this.castChampionSkillR(player);
      }
    }
  }

  private castChampionSkillE(player: PlayerState, moveDirX: number, moveDirZ: number): void {
    const champ = CHAMPIONS[player.championId];
    const cdr = (100 / (100 + player.stats.abilityHaste)) * player.stats.skillHasteMul;
    player.skillEMaxCooldown = champ.skillECooldown * cdr;
    player.skillECooldown = player.skillEMaxCooldown;
    player.attackAnimTimer = 0.28;
    this.fxQueue.push({ type: 'sfx', sound: 'skill_e' });

    if (player.championId === 'jinx') {
      // Throw 3 Flame Chomper stasis grenades in a spread
      const baseAngle = Math.atan2(player.facingZ, player.facingX);
      for (let i = -1; i <= 1; i++) {
        const a = baseAngle + i * 0.34;
        const dist = 4.6;
        this.zones.push({
          id: this.allocId(),
          kind: 'jinx_trap',
          ownerId: player.id,
          x: Math.max(-WORLD_HALF_SIZE + 1, Math.min(WORLD_HALF_SIZE - 1, player.x + Math.cos(a) * dist)),
          z: Math.max(-WORLD_HALF_SIZE + 1, Math.min(WORLD_HALF_SIZE - 1, player.z + Math.sin(a) * dist)),
          radius: 2.3 * player.stats.areaMul,
          angle: 0,
          arc: Math.PI * 2,
          length: 0,
          width: 0,
          timer: 4.5,
          duration: 4.5,
          tickTimer: 0.25,
          progress: 0,
          damage: 68 * player.stats.damageMul,
          active: true,
          color: 0xff4fd8,
        });
      }
    } else if (player.championId === 'riven') {
      // Valor dash + shield + shockwave stun
      const dirX = Math.hypot(moveDirX, moveDirZ) > 0.1 ? moveDirX : player.facingX;
      const dirZ = Math.hypot(moveDirX, moveDirZ) > 0.1 ? moveDirZ : player.facingZ;
      player.dashDirX = dirX;
      player.dashDirZ = dirZ;
      player.dashTimer = 0.2;
      player.invulnTimer = 0.3;
      this.grantPlayerShield(player, player.stats.maxHp * 0.28);

      const radius = 3.4 * player.stats.areaMul;
      this.fxQueue.push({
        type: 'ring_pulse',
        x: player.x + dirX * 2,
        z: player.z + dirZ * 2,
        radius,
        color: 0x38f2af,
        duration: 0.35,
      });
      for (const enemy of this.enemies) {
        if (Math.hypot(enemy.x - (player.x + dirX * 2), enemy.z - (player.z + dirZ * 2)) <= radius + enemy.radius) {
          this.damageEnemy(enemy, 62 * player.stats.damageMul, player, undefined, true);
          enemy.stunTimer = Math.max(enemy.stunTimer, enemy.isBoss ? 0.5 : 1.4);
        }
      }
    } else if (player.championId === 'leona') {
      // Eclipse shield + frontal cone stun
      this.grantPlayerShield(player, player.stats.maxHp * 0.36);
      const angle = Math.atan2(player.facingZ, player.facingX);
      const radius = 4.6 * player.stats.areaMul;
      const arc = Math.PI * 0.85;
      this.fxQueue.push({
        type: 'slash_arc',
        x: player.x,
        z: player.z,
        angle,
        arc,
        radius,
        color: 0xffc845,
      });
      for (const enemy of this.enemies) {
        if (this.isEnemyInCone(enemy, player.x, player.z, angle, arc, radius)) {
          this.damageEnemy(enemy, (72 + player.stats.armor * 0.9) * player.stats.damageMul, player);
          enemy.stunTimer = Math.max(enemy.stunTimer, enemy.isBoss ? 0.7 : 1.8);
        }
      }
    }
  }

  private castChampionSkillR(player: PlayerState): void {
    const champ = CHAMPIONS[player.championId];
    const cdr = (100 / (100 + player.stats.abilityHaste)) * player.stats.skillHasteMul;
    player.skillRMaxCooldown = champ.skillRCooldown * cdr;
    player.skillRCooldown = player.skillRMaxCooldown;
    player.attackAnimTimer = 0.4;
    this.fxQueue.push({ type: 'sfx', sound: 'skill_r' });

    if (player.championId === 'jinx') {
      // Super Mega Death Rocket
      const speed = 22;
      this.projectiles.push({
        id: this.allocId(),
        ownerId: player.id,
        style: 'jinx_rocket',
        x: player.x + player.facingX * 1.0,
        y: 0.9,
        z: player.z + player.facingZ * 1.0,
        vx: player.facingX * speed,
        vz: player.facingZ * speed,
        radius: 0.95,
        damage: 280 * player.stats.damageMul,
        isCrit: true,
        pierce: 3,
        hitIds: new Set(),
        ttl: 1.8,
        maxTtl: 1.8,
        evolved: true,
        color: 0xff4fd8,
        explodeRadius: 5.2 * player.stats.areaMul,
      });
    } else if (player.championId === 'riven') {
      // Blade of the Exile overdrive + Wind Slash ring of waves
      player.ultBuffTimer = 8.0;
      this.grantPlayerShield(player, player.stats.maxHp * 0.35);
      const count = 8;
      for (let i = 0; i < count; i++) {
        const a = (i / count) * Math.PI * 2;
        this.projectiles.push({
          id: this.allocId(),
          ownerId: player.id,
          style: 'riven_wave',
          x: player.x,
          y: 0.6,
          z: player.z,
          vx: Math.cos(a) * 15,
          vz: Math.sin(a) * 15,
          radius: 1.25 * player.stats.areaMul,
          damage: 155 * player.stats.damageMul,
          isCrit: this.rng.next() < player.stats.critChance,
          pierce: 99,
          hitIds: new Set(),
          ttl: 0.85,
          maxTtl: 0.85,
          evolved: true,
          color: 0x38f2af,
        });
      }
      this.fxQueue.push({ type: 'screen_shake', intensity: 0.4, duration: 0.3 });
    } else if (player.championId === 'leona') {
      // Solar Flare orbital beam at target location
      let tx = player.aimX;
      let tz = player.aimZ;
      if (player.aimMode === 'auto') {
        const priority = this.findNearestEnemy(player.x, player.z, 18, true) ??
          this.findNearestEnemy(player.x, player.z, 18, false);
        if (priority) {
          tx = priority.x;
          tz = priority.z;
        }
      }
      this.zones.push({
        id: this.allocId(),
        kind: 'leona_solar',
        ownerId: player.id,
        x: tx,
        z: tz,
        radius: 4.8 * player.stats.areaMul,
        angle: 0,
        arc: Math.PI * 2,
        length: 0,
        width: 0,
        timer: 4.2,
        duration: 4.2,
        tickTimer: 0.45,
        progress: 0,
        damage: 240 * player.stats.damageMul,
        active: true,
        color: 0xffc845,
      });
    }
  }

  private updateWeapons(dt: number): void {
    for (const player of this.players) {
      if (player.dead) continue;
      const cdrMultiplier = 100 / (100 + player.stats.abilityHaste);

      for (const slot of player.weapons) {
        const def = WEAPONS[slot.id];

        // Continuous weapons (Radiant Field & Cyclonic Slicers)
        if (slot.id === 'radiant_field') {
          this.ensureRadiantAuraZone(player, slot);
        }
        if (slot.id === 'cyclonic_slicers') {
          slot.orbitAngle += dt * (slot.evolved ? 5.2 : 3.6);
        }

        slot.cooldownTimer -= dt;
        if (slot.cooldownTimer > 0) continue;

        const baseCd = slot.evolved ? def.evolvedCooldown : def.baseCooldown * Math.pow(0.93, slot.level - 1);
        slot.cooldownTimer = Math.max(0.08, baseCd * cdrMultiplier);

        this.fireWeapon(player, slot);
      }
    }
  }

  private computeWeaponBaseDamage(player: PlayerState, slot: WeaponSlot): number {
    const def = WEAPONS[slot.id];
    const raw = slot.evolved
      ? def.evolvedDamage
      : def.baseDamage + (slot.level - 1) * def.damagePerLevel;
    return raw * player.stats.damageMul;
  }

  private fireWeapon(player: PlayerState, slot: WeaponSlot): void {
    const baseDmg = this.computeWeaponBaseDamage(player, slot);
    const baseAngle = Math.atan2(player.facingZ, player.facingX);

    switch (slot.id) {
      case 'jinx_meow': {
        const count = (slot.evolved ? 4 : 1 + Math.floor(slot.level / 2)) + player.stats.extraProjectiles;
        const spread = 0.11;
        for (let i = 0; i < count; i++) {
          const offset = (i - (count - 1) / 2) * spread;
          const a = baseAngle + offset;
          const isCrit = this.rng.next() < player.stats.critChance;
          this.projectiles.push({
            id: this.allocId(),
            ownerId: player.id,
            weaponId: slot.id,
            style: 'meow_bullet',
            x: player.x + Math.cos(a) * 0.7,
            y: 0.75,
            z: player.z + Math.sin(a) * 0.7,
            vx: Math.cos(a) * 21,
            vz: Math.sin(a) * 21,
            radius: slot.evolved ? 0.42 : 0.28,
            damage: baseDmg * (isCrit ? player.stats.critMultiplier : 1),
            isCrit,
            pierce: slot.evolved ? 4 : 1 + Math.floor(slot.level / 3),
            hitIds: new Set(),
            ttl: 0.9,
            maxTtl: 0.9,
            evolved: slot.evolved,
            color: 0xff5ae2,
            explodeRadius: slot.evolved ? 1.8 * player.stats.areaMul : undefined,
          });
        }
        player.attackAnimTimer = 0.14;
        this.fxQueue.push({ type: 'sfx', sound: 'shoot' });
        break;
      }

      case 'riven_bunny': {
        // Real 2.5D vertical hop + shockwave slam
        if (player.y <= 0.05) {
          player.vy = 6.8;
        }
        const radius = (slot.evolved ? 4.3 : 2.7 + slot.level * 0.2) * player.stats.areaMul;
        const impactX = player.x + player.facingX * 1.5;
        const impactZ = player.z + player.facingZ * 1.5;

        this.grantPlayerShield(player, slot.evolved ? 32 : 16);
        this.fxQueue.push({
          type: 'ring_pulse',
          x: impactX,
          z: impactZ,
          radius,
          color: slot.evolved ? 0xff9f1c : 0x38f2af,
          duration: 0.32,
        });

        for (const enemy of this.enemies) {
          if (Math.hypot(enemy.x - impactX, enemy.z - impactZ) <= radius + enemy.radius) {
            const isCrit = this.rng.next() < player.stats.critChance;
            this.damageEnemy(
              enemy,
              baseDmg * (isCrit ? player.stats.critMultiplier : 1),
              player,
              slot,
              isCrit
            );
            if (slot.evolved && !enemy.isBoss) {
              const dx = enemy.x - impactX;
              const dz = enemy.z - impactZ;
              const d = Math.max(0.1, Math.hypot(dx, dz));
              enemy.x += (dx / d) * 1.1;
              enemy.z += (dz / d) * 1.1;
            }
          }
        }
        break;
      }

      case 'leona_shield': {
        const radius = (slot.evolved ? 4.5 : 3.2 + slot.level * 0.2) * player.stats.areaMul;
        const bonusArmorDmg = player.stats.armor * 0.65;
        if (slot.evolved) {
          this.grantPlayerShield(player, 24);
          this.fxQueue.push({
            type: 'ring_pulse',
            x: player.x,
            z: player.z,
            radius,
            color: 0xffc845,
            duration: 0.35,
          });
          for (const enemy of this.enemies) {
            if (Math.hypot(enemy.x - player.x, enemy.z - player.z) <= radius + enemy.radius) {
              const isCrit = this.rng.next() < player.stats.critChance;
              this.damageEnemy(
                enemy,
                (baseDmg + bonusArmorDmg) * (isCrit ? player.stats.critMultiplier : 1),
                player,
                slot,
                isCrit
              );
              enemy.stunTimer = Math.max(enemy.stunTimer, enemy.isBoss ? 0.2 : 0.65);
            }
          }
        } else {
          const arc = Math.PI * 0.78;
          this.fxQueue.push({
            type: 'slash_arc',
            x: player.x,
            z: player.z,
            angle: baseAngle,
            arc,
            radius,
            color: 0xffc845,
          });
          for (const enemy of this.enemies) {
            if (this.isEnemyInCone(enemy, player.x, player.z, baseAngle, arc, radius)) {
              const isCrit = this.rng.next() < player.stats.critChance;
              this.damageEnemy(
                enemy,
                (baseDmg + bonusArmorDmg) * (isCrit ? player.stats.critMultiplier : 1),
                player,
                slot,
                isCrit
              );
            }
          }
        }
        break;
      }

      case 'crossbow': {
        // Signature Swarm shotgun-cone crossbow: overlapping hitbox melts bosses!
        const bolts = (slot.evolved ? 9 : 3 + slot.level) + player.stats.extraProjectiles;
        const totalArc = slot.evolved ? 0.78 : 0.62;
        for (let i = 0; i < bolts; i++) {
          const offset = bolts === 1 ? 0 : (i / (bolts - 1) - 0.5) * totalArc;
          const a = baseAngle + offset;
          const isCrit = this.rng.next() < Math.min(0.98, player.stats.critChance + 0.12);
          const critMul = player.stats.critMultiplier + (slot.evolved ? 0.25 : 0);
          this.projectiles.push({
            id: this.allocId(),
            ownerId: player.id,
            weaponId: slot.id,
            style: 'crossbow_bolt',
            x: player.x + Math.cos(a) * 0.5,
            y: 0.7,
            z: player.z + Math.sin(a) * 0.5,
            vx: Math.cos(a) * 23,
            vz: Math.sin(a) * 23,
            radius: 0.28,
            damage: baseDmg * (isCrit ? critMul : 1),
            isCrit,
            pierce: slot.evolved ? 5 : 2,
            hitIds: new Set(),
            ttl: 0.68,
            maxTtl: 0.68,
            evolved: slot.evolved,
            color: 0xff7b54,
          });
        }
        this.fxQueue.push({ type: 'sfx', sound: 'shoot' });
        break;
      }

      case 'uwu_blaster': {
        // Locks onto nearest Elite/Boss first, otherwise nearest enemy
        const target =
          this.findNearestEnemy(player.x, player.z, 17, true) ??
          this.findNearestEnemy(player.x, player.z, 17, false);
        if (!target) break;
        const baseTargetAngle = Math.atan2(target.z - player.z, target.x - player.x);
        const shots = 1 + Math.floor(player.stats.extraProjectiles / 2);
        for (let i = 0; i < shots; i++) {
          const a = baseTargetAngle + (i - (shots - 1) / 2) * 0.08;
          const isCrit = this.rng.next() < player.stats.critChance;
          this.projectiles.push({
            id: this.allocId(),
            ownerId: player.id,
            weaponId: slot.id,
            style: 'uwu_laser',
            x: player.x,
            y: 0.8,
            z: player.z,
            vx: Math.cos(a) * 27,
            vz: Math.sin(a) * 27,
            radius: slot.evolved ? 0.36 : 0.24,
            damage: baseDmg * (isCrit ? player.stats.critMultiplier : 1),
            isCrit,
            pierce: slot.evolved ? 2 : 1,
            hitIds: new Set(),
            ttl: 0.65,
            maxTtl: 0.65,
            evolved: slot.evolved,
            color: 0x4deeea,
            explodeRadius: slot.evolved ? 1.5 * player.stats.areaMul : undefined,
          });
        }
        break;
      }

      case 'radiant_field': {
        const radius = (slot.evolved ? 4.4 : 2.6 + slot.level * 0.26) * player.stats.areaMul;
        this.radiantPulseCounter++;
        const isSuperNova = slot.evolved && this.radiantPulseCounter % 3 === 0;
        const effectiveRadius = isSuperNova ? radius * 1.35 : radius;
        const dmgMultiplier = isSuperNova ? 1.85 : 1;

        if (isSuperNova) {
          this.fxQueue.push({
            type: 'ring_pulse',
            x: player.x,
            z: player.z,
            radius: effectiveRadius,
            color: 0xffe66d,
            duration: 0.3,
          });
        }

        for (const enemy of this.enemies) {
          if (Math.hypot(enemy.x - player.x, enemy.z - player.z) <= effectiveRadius + enemy.radius) {
            const isCrit = this.rng.next() < player.stats.critChance;
            this.damageEnemy(
              enemy,
              baseDmg * dmgMultiplier * (isCrit ? player.stats.critMultiplier : 1),
              player,
              slot,
              isCrit
            );
          }
        }
        break;
      }

      case 'cyclonic_slicers': {
        const bladeCount = (slot.evolved ? 6 : 2 + Math.floor(slot.level / 2)) + player.stats.extraProjectiles;
        const orbitRadius = (slot.evolved ? 3.5 : 2.6) * player.stats.areaMul;
        const hitRadius = (slot.evolved ? 0.95 : 0.7) * player.stats.areaMul;

        for (let i = 0; i < bladeCount; i++) {
          const a = slot.orbitAngle + (i / bladeCount) * Math.PI * 2;
          const bx = player.x + Math.cos(a) * orbitRadius;
          const bz = player.z + Math.sin(a) * orbitRadius;
          for (const enemy of this.enemies) {
            if (Math.hypot(enemy.x - bx, enemy.z - bz) <= hitRadius + enemy.radius) {
              const isCrit = this.rng.next() < player.stats.critChance;
              this.damageEnemy(
                enemy,
                baseDmg * (isCrit ? player.stats.critMultiplier : 1),
                player,
                slot,
                isCrit
              );
              if (!enemy.isBoss) {
                const dx = enemy.x - player.x;
                const dz = enemy.z - player.z;
                const d = Math.max(0.1, Math.hypot(dx, dz));
                enemy.x += (dx / d) * 0.45;
                enemy.z += (dz / d) * 0.45;
              }
            }
          }
        }
        break;
      }

      case 'blade_o_rang': {
        const directions = slot.evolved
          ? [baseAngle, baseAngle + Math.PI / 2, baseAngle + Math.PI, baseAngle + (Math.PI * 3) / 2]
          : [baseAngle];
        const bonusCount = slot.evolved ? 0 : Math.min(2, player.stats.extraProjectiles);
        for (let b = 0; b < bonusCount; b++) {
          directions.push(baseAngle + (b + 1) * 0.35 * (b % 2 === 0 ? 1 : -1));
        }

        for (const a of directions) {
          const isCrit = this.rng.next() < player.stats.critChance;
          this.projectiles.push({
            id: this.allocId(),
            ownerId: player.id,
            weaponId: slot.id,
            style: 'boomerang',
            x: player.x,
            y: 0.75,
            z: player.z,
            vx: Math.cos(a) * 17,
            vz: Math.sin(a) * 17,
            radius: (slot.evolved ? 0.78 : 0.55) * player.stats.areaMul,
            damage: baseDmg * (isCrit ? player.stats.critMultiplier : 1),
            isCrit,
            pierce: 999,
            hitIds: new Set(),
            ttl: 1.35,
            maxTtl: 1.35,
            evolved: slot.evolved,
            color: 0x64dfdf,
            returnToOwner: true,
            returning: false,
          });
        }
        break;
      }

      case 'iceblast_armor': {
        player.iceArmorReady = true;
        if (slot.evolved) {
          this.triggerIceNova(player, slot, baseDmg, 4.8 * player.stats.areaMul, 2.2);
        }
        break;
      }

      case 'statikk_sword': {
        const chains = slot.evolved ? 2 : 1;
        const bounces = slot.evolved ? 9 : 3 + slot.level;
        for (let c = 0; c < chains; c++) {
          const visited = new Set<number>();
          let curX = player.x;
          let curZ = player.z;
          const points: Array<{ x: number; y: number; z: number }> = [
            { x: player.x, y: 0.9, z: player.z },
          ];

          for (let b = 0; b < bounces; b++) {
            let best: EnemyState | null = null;
            let bestDist = b === 0 ? 13 : 8.5;
            for (const e of this.enemies) {
              if (visited.has(e.id)) continue;
              const d = Math.hypot(e.x - curX, e.z - curZ);
              if (d <= bestDist) {
                bestDist = d;
                best = e;
              }
            }
            if (!best) break;
            visited.add(best.id);
            points.push({ x: best.x, y: 0.9, z: best.z });
            const isCrit = this.rng.next() < player.stats.critChance;
            this.damageEnemy(
              best,
              baseDmg * (isCrit ? player.stats.critMultiplier : 1),
              player,
              slot,
              isCrit
            );
            curX = best.x;
            curZ = best.z;
          }

          if (points.length > 1) {
            this.fxQueue.push({
              type: 'chain_lightning',
              points,
              color: slot.evolved ? 0x4deeea : 0xffe066,
            });
          }
        }
        break;
      }

      case 'city_transit': {
        const target =
          this.findNearestEnemy(player.x, player.z, 18, true) ??
          this.findNearestEnemy(player.x, player.z, 18, false);
        const centerX = target ? target.x : player.x + player.facingX * 5;
        const centerZ = target ? target.z : player.z + player.facingZ * 5;
        const trackAngles = slot.evolved
          ? [baseAngle, baseAngle + Math.PI / 2]
          : [baseAngle];

        for (const a of trackAngles) {
          this.zones.push({
            id: this.allocId(),
            kind: 'train_track',
            ownerId: player.id,
            weaponId: slot.id,
            x: centerX,
            z: centerZ,
            radius: 0,
            angle: a,
            arc: 0,
            length: 34,
            width: (slot.evolved ? 3.2 : 2.5) * player.stats.areaMul,
            timer: 0.65,
            duration: 0.65,
            tickTimer: 0,
            progress: 0,
            damage: baseDmg,
            active: true,
            evolved: slot.evolved,
            color: 0xb589ff,
          });
        }
        break;
      }
    }
  }

  private triggerIceNova(
    player: PlayerState,
    slot: WeaponSlot | undefined,
    damage: number,
    radius: number,
    freezeSeconds: number
  ): void {
    this.fxQueue.push({
      type: 'ring_pulse',
      x: player.x,
      z: player.z,
      radius,
      color: 0x72efdd,
      duration: 0.4,
    });
    this.fxQueue.push({ type: 'sfx', sound: 'freeze' });
    for (const enemy of this.enemies) {
      if (Math.hypot(enemy.x - player.x, enemy.z - player.z) <= radius + enemy.radius) {
        this.damageEnemy(enemy, damage, player, slot, false);
        enemy.freezeTimer = Math.max(enemy.freezeTimer, enemy.isBoss ? freezeSeconds * 0.35 : freezeSeconds);
      }
    }
  }

  private ensureRadiantAuraZone(player: PlayerState, slot: WeaponSlot): void {
    let aura = this.zones.find(
      (z) => z.kind === 'radiant_aura' && z.ownerId === player.id
    );
    const radius = (slot.evolved ? 4.4 : 2.6 + slot.level * 0.26) * player.stats.areaMul;
    if (!aura) {
      aura = {
        id: this.allocId(),
        kind: 'radiant_aura',
        ownerId: player.id,
        weaponId: 'radiant_field',
        x: player.x,
        z: player.z,
        radius,
        angle: 0,
        arc: Math.PI * 2,
        length: 0,
        width: 0,
        timer: 999999,
        duration: 999999,
        tickTimer: 0,
        progress: 1,
        damage: 0,
        active: true,
        evolved: slot.evolved,
        color: slot.evolved ? 0xff9f1c : 0xffe66d,
      };
      this.zones.push(aura);
    } else {
      aura.x = player.x;
      aura.z = player.z;
      aura.radius = radius;
      aura.evolved = slot.evolved;
      aura.color = slot.evolved ? 0xff9f1c : 0xffe66d;
    }
  }

  private updateProjectiles(dt: number): void {
    for (let i = this.projectiles.length - 1; i >= 0; i--) {
      const proj = this.projectiles[i];
      proj.ttl -= dt;

      // Boomerang turnaround
      if (proj.returnToOwner && !proj.returning && proj.ttl <= proj.maxTtl * 0.5) {
        proj.returning = true;
        proj.hitIds.clear(); // Hits enemies a second time on return flight!
      }
      if (proj.returning && proj.ownerId !== 'enemy') {
        const owner = this.getLocalPlayer(proj.ownerId);
        const dx = owner.x - proj.x;
        const dz = owner.z - proj.z;
        const d = Math.hypot(dx, dz);
        if (d < 0.9) {
          this.projectiles.splice(i, 1);
          continue;
        }
        const speed = 20;
        proj.vx = (dx / d) * speed;
        proj.vz = (dz / d) * speed;
      }

      proj.x += proj.vx * dt;
      proj.z += proj.vz * dt;

      // Obstacle check (trains & boomerangs & waves pass over crates; standard bullets collide)
      if (
        proj.style !== 'train_car' &&
        proj.style !== 'boomerang' &&
        proj.style !== 'riven_wave' &&
        this.pointHitsObstacle(proj.x, proj.z, proj.radius * 0.5)
      ) {
        if (proj.explodeRadius && proj.ownerId !== 'enemy') {
          this.detonateProjectileExplosion(proj);
        }
        this.projectiles.splice(i, 1);
        continue;
      }

      if (proj.ownerId === 'enemy') {
        // Enemy projectile vs players
        let hitPlayer = false;
        for (const player of this.players) {
          if (player.dead || player.y > 0.85) continue;
          if (Math.hypot(player.x - proj.x, player.z - proj.z) <= player.radius + proj.radius) {
            this.damagePlayer(player, proj.damage);
            hitPlayer = true;
            break;
          }
        }
        if (hitPlayer || proj.ttl <= 0) {
          this.projectiles.splice(i, 1);
        }
        continue;
      }

      // Player projectile vs enemies
      const owner = this.getLocalPlayer(proj.ownerId);
      const slot = proj.weaponId
        ? owner.weapons.find((w) => w.id === proj.weaponId)
        : undefined;

      let expired = proj.ttl <= 0;
      for (const enemy of this.enemies) {
        if (proj.hitIds.has(enemy.id)) continue;
        if (Math.hypot(enemy.x - proj.x, enemy.z - proj.z) <= enemy.radius + proj.radius) {
          proj.hitIds.add(enemy.id);
          this.damageEnemy(enemy, proj.damage, owner, slot, proj.isCrit);

          if (proj.style === 'jinx_rocket' && (enemy.isElite || enemy.isBoss)) {
            proj.pierce = 0;
          } else {
            proj.pierce--;
          }

          if (proj.explodeRadius && (proj.pierce <= 0 || proj.style === 'uwu_laser')) {
            this.detonateProjectileExplosion(proj);
          }

          if (proj.pierce <= 0) {
            expired = true;
            break;
          }
        }
      }

      if (expired) {
        if (proj.style === 'jinx_rocket' && proj.explodeRadius) {
          this.detonateProjectileExplosion(proj);
        }
        this.projectiles.splice(i, 1);
      }
    }
  }

  private detonateProjectileExplosion(proj: ProjectileState): void {
    if (!proj.explodeRadius || proj.ownerId === 'enemy') return;
    const owner = this.getLocalPlayer(proj.ownerId);
    const slot = proj.weaponId
      ? owner.weapons.find((w) => w.id === proj.weaponId)
      : undefined;

    this.fxQueue.push({
      type: 'ring_pulse',
      x: proj.x,
      z: proj.z,
      radius: proj.explodeRadius,
      color: proj.color,
      duration: 0.35,
    });
    if (proj.style === 'jinx_rocket') {
      this.fxQueue.push({ type: 'screen_shake', intensity: 0.45, duration: 0.3 });
      this.fxQueue.push({ type: 'sfx', sound: 'explosion' });
    }

    for (const enemy of this.enemies) {
      if (Math.hypot(enemy.x - proj.x, enemy.z - proj.z) <= proj.explodeRadius + enemy.radius) {
        this.damageEnemy(enemy, proj.damage * 0.65, owner, slot, proj.isCrit);
      }
    }
  }

  private updateZones(dt: number): void {
    for (let i = this.zones.length - 1; i >= 0; i--) {
      const z = this.zones[i];

      if (z.kind === 'radiant_aura') {
        const owner = this.players.find((p) => p.id === z.ownerId);
        if (!owner || owner.dead) {
          this.zones.splice(i, 1);
        }
        continue;
      }

      if (z.kind === 'healing_beacon') {
        if (z.progress < 1) {
          z.progress = Math.min(1, z.progress + dt / z.duration);
        } else {
          const hurtAlly = this.players.find(
            (p) => !p.dead && p.hp < p.stats.maxHp * 0.92 && Math.hypot(p.x - z.x, p.z - z.z) <= z.radius
          );
          if (hurtAlly) {
            const healAmount = Math.round(hurtAlly.stats.maxHp * 0.36);
            hurtAlly.hp = Math.min(hurtAlly.stats.maxHp, hurtAlly.hp + healAmount);
            z.progress = 0;
            this.fxQueue.push({
              type: 'damage_text',
              x: hurtAlly.x,
              y: 1.5,
              z: hurtAlly.z,
              amount: healAmount,
              isCrit: false,
              isHeal: true,
            });
            this.fxQueue.push({
              type: 'ring_pulse',
              x: z.x,
              z: z.z,
              radius: z.radius * 1.4,
              color: 0x38f2af,
              duration: 0.4,
            });
          }
        }
        continue;
      }

      z.timer -= dt;

      switch (z.kind) {
        case 'jinx_trap': {
          const owner = this.getLocalPlayer(z.ownerId ?? 'p1');
          const triggered = this.enemies.some(
            (e) => Math.hypot(e.x - z.x, e.z - z.z) <= z.radius * 0.8 + e.radius
          );
          if (triggered || z.timer <= 0.1) {
            for (const e of this.enemies) {
              if (Math.hypot(e.x - z.x, e.z - z.z) <= z.radius + e.radius) {
                this.damageEnemy(e, z.damage, owner);
                e.stunTimer = Math.max(e.stunTimer, e.isBoss ? 0.6 : 1.8);
              }
            }
            this.fxQueue.push({
              type: 'ring_pulse',
              x: z.x,
              z: z.z,
              radius: z.radius,
              color: 0xff4fd8,
              duration: 0.3,
            });
            this.zones.splice(i, 1);
            continue;
          }
          break;
        }

        case 'leona_solar': {
          const owner = this.getLocalPlayer(z.ownerId ?? 'p1');
          const elapsed = z.duration - z.timer;
          if (z.progress < 1 && elapsed >= 0.55) {
            z.progress = 1; // Orbital strike impacts!
            this.fxQueue.push({
              type: 'ring_pulse',
              x: z.x,
              z: z.z,
              radius: z.radius,
              color: 0xffc845,
              duration: 0.5,
            });
            this.fxQueue.push({ type: 'screen_shake', intensity: 0.45, duration: 0.3 });
            this.fxQueue.push({ type: 'sfx', sound: 'explosion' });
            for (const e of this.enemies) {
              if (Math.hypot(e.x - z.x, e.z - z.z) <= z.radius + e.radius) {
                this.damageEnemy(e, z.damage, owner, undefined, true);
                e.stunTimer = Math.max(e.stunTimer, e.isBoss ? 0.9 : 2.3);
              }
            }
          } else if (z.progress >= 1) {
            z.tickTimer -= dt;
            if (z.tickTimer <= 0) {
              z.tickTimer = 0.5;
              for (const e of this.enemies) {
                if (Math.hypot(e.x - z.x, e.z - z.z) <= z.radius + e.radius) {
                  this.damageEnemy(e, z.damage * 0.18, owner);
                }
              }
            }
          } else {
            z.progress = elapsed / 0.55;
          }
          break;
        }

        case 'train_track': {
          z.progress = Math.min(1, 1 - z.timer / z.duration);
          if (z.timer <= 0) {
            // Spawn speeding Final City Express train along track!
            const halfLen = z.length * 0.5;
            const startX = z.x - Math.cos(z.angle) * halfLen;
            const startZ = z.z - Math.sin(z.angle) * halfLen;
            const speed = 42;
            const owner = this.getLocalPlayer(z.ownerId ?? 'p1');
            const isCrit = this.rng.next() < owner.stats.critChance;
            this.projectiles.push({
              id: this.allocId(),
              ownerId: owner.id,
              weaponId: 'city_transit',
              style: 'train_car',
              x: startX,
              y: 1.0,
              z: startZ,
              vx: Math.cos(z.angle) * speed,
              vz: Math.sin(z.angle) * speed,
              radius: z.width * 0.55,
              damage: z.damage * (isCrit ? owner.stats.critMultiplier : 1),
              isCrit,
              pierce: 9999,
              hitIds: new Set(),
              ttl: z.length / speed,
              maxTtl: z.length / speed,
              evolved: Boolean(z.evolved),
              color: 0xb589ff,
            });
            this.fxQueue.push({ type: 'screen_shake', intensity: 0.25, duration: 0.22 });
            this.fxQueue.push({ type: 'sfx', sound: 'explosion' });
            this.zones.splice(i, 1);
            continue;
          }
          break;
        }

        case 'yuumi_zone': {
          const occupant = this.players.some(
            (p) => !p.dead && Math.hypot(p.x - z.x, p.z - z.z) <= z.radius
          );
          if (occupant) {
            z.progress = Math.min(1, z.progress + dt / 3.2);
            if (z.progress >= 1) {
              this.openYuumiAugmentModal(this.players[0]);
              this.zones.splice(i, 1);
              continue;
            }
          } else {
            z.progress = Math.max(0, z.progress - dt * 0.12);
          }
          break;
        }

        case 'belveth_trial': {
          const occupant = this.players.some(
            (p) => !p.dead && Math.hypot(p.x - z.x, p.z - z.z) <= z.radius
          );
          if (occupant) {
            z.progress = Math.min(1, z.progress + dt / 1.5);
            if (z.progress >= 1) {
              this.activeTrialWaveTimer = 12;
              this.fxQueue.push({
                type: 'banner',
                text: '虚空裂隙开启 · 存活 12 秒！',
                subtext: '清理汹涌而来的虚空虫群！',
                tone: 'warning',
              });
              this.zones.splice(i, 1);
              continue;
            }
          }
          break;
        }

        case 'boss_cone': {
          z.progress = Math.min(1, 1 - z.timer / z.duration);
          if (z.timer <= 0) {
            this.fxQueue.push({
              type: 'slash_arc',
              x: z.x,
              z: z.z,
              angle: z.angle,
              arc: z.arc,
              radius: z.radius,
              color: 0xff3355,
            });
            this.fxQueue.push({ type: 'screen_shake', intensity: 0.4, duration: 0.25 });
            this.fxQueue.push({ type: 'sfx', sound: 'explosion' });
            for (const p of this.players) {
              if (!p.dead && this.isPointInCone(p.x, p.z, z.x, z.z, z.angle, z.arc, z.radius + p.radius)) {
                this.damagePlayer(p, z.damage);
              }
            }
            this.zones.splice(i, 1);
            continue;
          }
          break;
        }

        case 'boss_circle': {
          z.progress = Math.min(1, 1 - z.timer / z.duration);
          if (z.timer <= 0) {
            this.fxQueue.push({
              type: 'ring_pulse',
              x: z.x,
              z: z.z,
              radius: z.radius,
              color: 0xff2a55,
              duration: 0.35,
            });
            for (const p of this.players) {
              if (!p.dead && Math.hypot(p.x - z.x, p.z - z.z) <= z.radius + p.radius) {
                this.damagePlayer(p, z.damage);
              }
            }
            this.zones.splice(i, 1);
            continue;
          }
          break;
        }

        case 'boss_line': {
          z.progress = Math.min(1, 1 - z.timer / z.duration);
          break;
        }
      }

      if (z.timer <= 0) {
        this.zones.splice(i, 1);
      }
    }
  }

  private updateEnemies(dt: number): void {
    for (let i = 0; i < this.enemies.length; i++) {
      const enemy = this.enemies[i];
      enemy.hurtFlash = Math.max(0, enemy.hurtFlash - dt * 5);

      if (enemy.freezeTimer > 0) {
        enemy.freezeTimer -= dt;
        continue;
      }
      if (enemy.stunTimer > 0) {
        enemy.stunTimer -= dt;
        continue;
      }

      const target = this.findNearestAlivePlayer(enemy.x, enemy.z);
      if (!target) continue;

      if (enemy.isBoss) {
        this.updateBossBehavior(enemy, target, dt);
      } else {
        const dx = target.x - enemy.x;
        const dz = target.z - enemy.z;
        const dist = Math.max(0.01, Math.hypot(dx, dz));

        if (enemy.kind === 'spitter' && dist < 9.5) {
          // Ranged spitter holds medium range and fires深海弹幕
          if (dist < 5.2) {
            enemy.vx = (-dx / dist) * enemy.speed * 0.6;
            enemy.vz = (-dz / dist) * enemy.speed * 0.6;
          } else {
            enemy.vx = 0;
            enemy.vz = 0;
          }
          enemy.attackTimer -= dt;
          if (enemy.attackTimer <= 0) {
            enemy.attackTimer = 2.4;
            this.projectiles.push({
              id: this.allocId(),
              ownerId: 'enemy',
              style: 'enemy_orb',
              x: enemy.x,
              y: 0.75,
              z: enemy.z,
              vx: (dx / dist) * 9.2,
              vz: (dz / dist) * 9.2,
              radius: 0.34,
              damage: enemy.contactDamage,
              isCrit: false,
              pierce: 1,
              hitIds: new Set(),
              ttl: 2.2,
              maxTtl: 2.2,
              evolved: false,
              color: 0xff3b6b,
            });
          }
        } else {
          enemy.vx = (dx / dist) * enemy.speed;
          enemy.vz = (dz / dist) * enemy.speed;
        }

        enemy.x += enemy.vx * dt;
        enemy.z += enemy.vz * dt;
      }

      // Soft separation between nearby enemies so hundreds of minions form organic swarms
      for (let j = i + 1; j < Math.min(this.enemies.length, i + 10); j++) {
        const other = this.enemies[j];
        const sx = enemy.x - other.x;
        const sz = enemy.z - other.z;
        const minDist = enemy.radius + other.radius;
        const dSq = sx * sx + sz * sz;
        if (dSq > 0.0001 && dSq < minDist * minDist) {
          const d = Math.sqrt(dSq);
          const overlap = (minDist - d) * 0.35;
          const nx = sx / d;
          const nz = sz / d;
          if (!enemy.isBoss) {
            enemy.x += nx * overlap;
            enemy.z += nz * overlap;
          }
          if (!other.isBoss) {
            other.x -= nx * overlap;
            other.z -= nz * overlap;
          }
        }
      }

      this.resolveObstacleAndBoundaryCollision(enemy);

      // Contact damage vs players
      for (const p of this.players) {
        if (p.dead || p.invulnTimer > 0) continue;
        if (Math.hypot(p.x - enemy.x, p.z - enemy.z) <= p.radius + enemy.radius * 0.85) {
          this.damagePlayer(p, enemy.contactDamage);
          p.invulnTimer = 0.42;
        }
      }
    }
  }

  private updateBossBehavior(boss: EnemyState, target: PlayerState, dt: number): void {
    // Phase 2 transition at 55% HP
    if (boss.bossPhase === 1 && boss.hp <= boss.maxHp * 0.55) {
      boss.bossPhase = 2;
      boss.speed *= 1.18;
      boss.bossState = 'telegraph_meteor';
      boss.bossStateTimer = 1.2;
      this.fxQueue.push({
        type: 'banner',
        text: '原初统帅进入【二阶段：深渊剑域】！',
        subtext: '全屏深渊陨石与环绕剑阵已激活！',
        tone: 'boss',
      });
      this.fxQueue.push({ type: 'screen_shake', intensity: 0.7, duration: 0.55 });
    }

    boss.bossStateTimer -= dt;
    const dx = target.x - boss.x;
    const dz = target.z - boss.z;
    const dist = Math.max(0.01, Math.hypot(dx, dz));

    switch (boss.bossState) {
      case 'chase': {
        boss.vx = (dx / dist) * boss.speed;
        boss.vz = (dz / dist) * boss.speed;
        boss.x += boss.vx * dt;
        boss.z += boss.vz * dt;

        if (boss.bossStateTimer <= 0) {
          const roll = this.rng.next();
          if (dist < 7.5 || roll < 0.42) {
            // Cone Slam Telegraph
            const angle = Math.atan2(dz, dx);
            const telegraphSec = boss.bossPhase === 2 ? 0.95 : 1.15;
            boss.bossState = 'telegraph_slam';
            boss.bossStateTimer = telegraphSec + 0.25;
            this.zones.push({
              id: this.allocId(),
              kind: 'boss_cone',
              x: boss.x,
              z: boss.z,
              radius: 8.2,
              angle,
              arc: Math.PI * 0.72,
              length: 0,
              width: 0,
              timer: telegraphSec,
              duration: telegraphSec,
              tickTimer: 0,
              progress: 0,
              damage: boss.contactDamage * 1.45,
              active: true,
              color: 0xff2a55,
            });
          } else if (roll < 0.78 || boss.bossPhase === 1) {
            // Abyssal Charge Line Telegraph
            const angle = Math.atan2(dz, dx);
            const chargeLen = 16;
            const telegraphSec = 0.95;
            boss.bossTargetX = Math.cos(angle);
            boss.bossTargetZ = Math.sin(angle);
            boss.bossState = 'telegraph_charge';
            boss.bossStateTimer = telegraphSec;
            this.zones.push({
              id: this.allocId(),
              kind: 'boss_line',
              x: boss.x + Math.cos(angle) * (chargeLen * 0.5),
              z: boss.z + Math.sin(angle) * (chargeLen * 0.5),
              radius: 0,
              angle,
              arc: 0,
              length: chargeLen,
              width: 3.6,
              timer: telegraphSec,
              duration: telegraphSec,
              tickTimer: 0,
              progress: 0,
              damage: 0,
              active: true,
              color: 0xff2a55,
            });
          } else {
            boss.bossState = 'telegraph_meteor';
            boss.bossStateTimer = 1.3;
          }
        }
        break;
      }

      case 'telegraph_slam': {
        if (boss.bossStateTimer <= 0) {
          boss.bossState = 'chase';
          boss.bossStateTimer = boss.bossPhase === 2 ? 1.8 : 2.5;
        }
        break;
      }

      case 'telegraph_charge': {
        if (boss.bossStateTimer <= 0) {
          boss.bossState = 'charging';
          boss.bossStateTimer = 0.55;
          this.fxQueue.push({ type: 'sfx', sound: 'explosion' });
        }
        break;
      }

      case 'charging': {
        const dashSpeed = 29;
        boss.x += boss.bossTargetX * dashSpeed * dt;
        boss.z += boss.bossTargetZ * dashSpeed * dt;
        if (boss.bossStateTimer <= 0) {
          boss.bossState = 'chase';
          boss.bossStateTimer = boss.bossPhase === 2 ? 1.6 : 2.3;
        }
        break;
      }

      case 'telegraph_meteor': {
        if (boss.bossStateTimer > 1.15 && boss.bossStateTimer - dt <= 1.15) {
          // Spawn multiple red AoE circles + radial bullet ring
          for (let m = 0; m < 5; m++) {
            const mx = m === 0 ? target.x : target.x + this.rng.range(-7, 7);
            const mz = m === 0 ? target.z : target.z + this.rng.range(-7, 7);
            this.zones.push({
              id: this.allocId(),
              kind: 'boss_circle',
              x: mx,
              z: mz,
              radius: 3.1,
              angle: 0,
              arc: Math.PI * 2,
              length: 0,
              width: 0,
              timer: 1.15,
              duration: 1.15,
              tickTimer: 0,
              progress: 0,
              damage: boss.contactDamage * 1.3,
              active: true,
              color: 0xff2a55,
            });
          }
          const orbs = 10;
          for (let k = 0; k < orbs; k++) {
            const a = (k / orbs) * Math.PI * 2;
            this.projectiles.push({
              id: this.allocId(),
              ownerId: 'enemy',
              style: 'enemy_orb',
              x: boss.x,
              y: 0.9,
              z: boss.z,
              vx: Math.cos(a) * 8.5,
              vz: Math.sin(a) * 8.5,
              radius: 0.42,
              damage: boss.contactDamage * 0.85,
              isCrit: false,
              pierce: 1,
              hitIds: new Set(),
              ttl: 2.6,
              maxTtl: 2.6,
              evolved: false,
              color: 0xff2a55,
            });
          }
        }
        if (boss.bossStateTimer <= 0) {
          boss.bossState = 'chase';
          boss.bossStateTimer = 2.0;
        }
        break;
      }
    }
  }

  private damagePlayer(player: PlayerState, rawDamage: number): void {
    if (player.dead || player.invulnTimer > 0) return;

    // Iceblast Armor blocks 1 hit completely and triggers freeze nova!
    if (player.iceArmorReady) {
      player.iceArmorReady = false;
      const slot = player.weapons.find((w) => w.id === 'iceblast_armor');
      const dmg = slot ? this.computeWeaponBaseDamage(player, slot) : 45;
      this.triggerIceNova(player, slot, dmg, 4.0 * player.stats.areaMul, 1.8);
      this.fxQueue.push({
        type: 'damage_text',
        x: player.x,
        y: 1.7,
        z: player.z,
        amount: 0,
        isCrit: false,
        label: '寒冰格挡!',
      });
      return;
    }

    const mitigation = 100 / (100 + Math.max(0, player.stats.armor));
    let remaining = Math.max(2, Math.round(rawDamage * mitigation));

    if (player.shield > 0) {
      const absorbed = Math.min(player.shield, remaining);
      player.shield -= absorbed;
      remaining -= absorbed;
    }

    if (remaining > 0) {
      player.hp -= remaining;
      player.hurtFlash = 1;
      this.fxQueue.push({
        type: 'damage_text',
        x: player.x,
        y: 1.5,
        z: player.z,
        amount: remaining,
        isCrit: false,
        isPlayerHurt: true,
      });
    }

    if (player.hp <= 0) {
      player.hp = 0;
      player.dead = true;
      player.reviveProgress = 0;
    }
  }

  private grantPlayerShield(player: PlayerState, amount: number): void {
    player.shield = Math.min(player.maxShield, player.shield + amount);
  }

  private damageEnemy(
    enemy: EnemyState,
    rawAmount: number,
    attacker: PlayerState,
    weaponSlot?: WeaponSlot,
    isCrit = false
  ): void {
    const mitigation = 100 / (100 + enemy.armor);
    const finalDmg = Math.max(1, Math.round(rawAmount * mitigation));
    enemy.hp -= finalDmg;
    enemy.hurtFlash = 1;

    if (weaponSlot) {
      weaponSlot.totalDamage += finalDmg;
    }

    // Riven passive: hitting enemies charges shield slightly
    if (attacker.championId === 'riven') {
      this.grantPlayerShield(attacker, 2.2);
    }

    // Omnivamp healing
    if (attacker.stats.omnivamp > 0 && attacker.hp < attacker.stats.maxHp) {
      attacker.hp = Math.min(attacker.stats.maxHp, attacker.hp + finalDmg * attacker.stats.omnivamp);
    }

    this.fxQueue.push({
      type: 'damage_text',
      x: enemy.x + this.rng.range(-0.35, 0.35),
      y: enemy.isBoss ? 2.8 : 1.35,
      z: enemy.z,
      amount: finalDmg,
      isCrit,
    });
    this.fxQueue.push({ type: 'sfx', sound: isCrit ? 'crit' : 'hit' });

    if (enemy.hp <= 0) {
      this.handleEnemyDeath(enemy, attacker);
    }
  }

  private handleEnemyDeath(enemy: EnemyState, killer: PlayerState): void {
    const idx = this.enemies.indexOf(enemy);
    if (idx >= 0) {
      this.enemies.splice(idx, 1);
    }

    this.killCount++;

    // Jinx passive: Get Excited! stacks on kill
    if (killer.championId === 'jinx') {
      killer.passiveStacks = Math.min(20, killer.passiveStacks + 1);
      killer.passiveBuffTimer = 5.0;
    }

    this.fxQueue.push({
      type: 'particles',
      x: enemy.x,
      y: 0.7,
      z: enemy.z,
      color: enemy.isBoss ? 0xff2a55 : enemy.isElite ? 0xffc845 : 0xa855f7,
      count: enemy.isBoss ? 42 : enemy.isElite ? 18 : 6,
      speed: enemy.isBoss ? 9 : 5,
    });

    if (enemy.isBoss) {
      this.sessionGold += Math.round(enemy.goldReward * killer.stats.goldMul);
      this.outcome = 'victory';
      this.fxQueue.push({
        type: 'banner',
        text: '★ 幻灵战队大捷 · 原初统帅已被歼灭！',
        subtext: '仓库区防线成功收复！',
        tone: 'evolve',
      });
      this.fxQueue.push({ type: 'sfx', sound: 'evolve' });
      return;
    }

    if (enemy.isElite) {
      // Elite always drops an Evolution Access Card + Gold burst!
      this.spawnPickup('access_card', enemy.x, enemy.z, 1);
      for (let g = 0; g < 4; g++) {
        const a = (g / 4) * Math.PI * 2;
        this.spawnPickup('gold_coin', enemy.x + Math.cos(a) * 1.1, enemy.z + Math.sin(a) * 1.1, 14);
      }
      this.spawnPickup('exp_large', enemy.x, enemy.z + 0.8, enemy.expReward);
      return;
    }

    // Standard drops
    const expKind: PickupKind =
      enemy.expReward >= 25 ? 'exp_medium' : 'exp_small';
    this.spawnPickup(expKind, enemy.x, enemy.z, enemy.expReward);

    const dropRoll = this.rng.next();
    if (dropRoll < 0.22) {
      this.spawnPickup('gold_coin', enemy.x + 0.3, enemy.z - 0.3, enemy.goldReward * 3);
    } else if (dropRoll < 0.245) {
      this.spawnPickup('health_pack', enemy.x, enemy.z, 65);
    } else if (dropRoll < 0.252) {
      this.spawnPickup('magnet_orb', enemy.x, enemy.z, 1);
    }
  }

  public spawnPickup(kind: PickupKind, x: number, z: number, value: number): void {
    // Cap tiny exp orbs by merging if ground is very crowded
    if (kind === 'exp_small' && this.pickups.length > 220) {
      const existing = this.pickups.find(
        (p) => p.kind === 'exp_small' && Math.hypot(p.x - x, p.z - z) < 2.2
      );
      if (existing) {
        existing.value += value;
        existing.kind = existing.value >= 35 ? 'exp_medium' : 'exp_small';
        return;
      }
    }

    this.pickups.push({
      id: this.allocId(),
      kind,
      x: Math.max(-WORLD_HALF_SIZE + 1, Math.min(WORLD_HALF_SIZE - 1, x)),
      z: Math.max(-WORLD_HALF_SIZE + 1, Math.min(WORLD_HALF_SIZE - 1, z)),
      value,
      age: 0,
    });
  }

  private updatePickups(dt: number): void {
    for (let i = this.pickups.length - 1; i >= 0; i--) {
      const p = this.pickups[i];
      p.age += dt;

      let collector: PlayerState | null = null;
      let bestDist = Infinity;
      for (const player of this.players) {
        if (player.dead) continue;
        const d = Math.hypot(player.x - p.x, player.z - p.z);
        if (d < bestDist) {
          bestDist = d;
          collector = player;
        }
      }
      if (!collector) continue;

      // Access cards require intentional walk-over (radius 1.45) so players can leave cards on ground until Lv.5!
      const attractRadius = p.kind === 'access_card' ? 1.45 : collector.stats.pickupRadius;
      if (p.magnetizedBy || bestDist <= attractRadius) {
        p.magnetizedBy = collector.id;
      }

      if (p.magnetizedBy) {
        const targetPlayer = this.getLocalPlayer(p.magnetizedBy);
        const dx = targetPlayer.x - p.x;
        const dz = targetPlayer.z - p.z;
        const dist = Math.hypot(dx, dz);
        if (dist <= 0.85) {
          this.collectPickup(targetPlayer, p);
          this.pickups.splice(i, 1);
          continue;
        }
        const pullSpeed = p.kind === 'access_card' ? 11 : 19;
        p.x += (dx / dist) * pullSpeed * dt;
        p.z += (dz / dist) * pullSpeed * dt;
      }
    }
  }

  private collectPickup(player: PlayerState, pickup: PickupState): void {
    switch (pickup.kind) {
      case 'exp_small':
      case 'exp_medium':
      case 'exp_large': {
        this.grantTeamExp(pickup.value * player.stats.expMul);
        this.fxQueue.push({ type: 'sfx', sound: 'pickup_exp' });
        break;
      }
      case 'gold_coin': {
        const gained = Math.max(1, Math.round(pickup.value * player.stats.goldMul));
        this.sessionGold += gained;
        this.fxQueue.push({ type: 'sfx', sound: 'pickup_gold' });
        break;
      }
      case 'health_pack': {
        player.hp = Math.min(player.stats.maxHp, player.hp + pickup.value);
        this.fxQueue.push({
          type: 'damage_text',
          x: player.x,
          y: 1.5,
          z: player.z,
          amount: pickup.value,
          isCrit: false,
          isHeal: true,
        });
        break;
      }
      case 'magnet_orb': {
        for (const other of this.pickups) {
          if (other.kind !== 'access_card') {
            other.magnetizedBy = player.id;
          }
        }
        this.fxQueue.push({
          type: 'banner',
          text: '幻灵全图磁吸已激活！',
          subtext: '全图散落经验水晶与金币正在汇集（已为你保留地面权限卡）',
          tone: 'info',
        });
        break;
      }
      case 'access_card': {
        this.handleAccessCardCollection(player);
        break;
      }
    }
  }

  public grantTeamExp(amount: number): void {
    this.teamExp += amount;
    while (this.teamExp >= this.teamExpToNext) {
      this.teamExp -= this.teamExpToNext;
      this.teamLevel++;
      this.teamExpToNext = Math.round(55 + (this.teamLevel - 1) * 32 + Math.pow(this.teamLevel, 1.45) * 4);

      if (this.teamLevel === 3) {
        this.fxQueue.push({
          type: 'banner',
          text: '小队升至 3 级 · 解锁 [E] 英雄战术技能！',
          tone: 'info',
        });
      } else if (this.teamLevel === 6) {
        this.fxQueue.push({
          type: 'banner',
          text: '小队升至 6 级 · 解锁 [R] 终极必杀技！',
          tone: 'evolve',
        });
      }

      this.fxQueue.push({ type: 'sfx', sound: 'level_up' });
      for (const p of this.players) {
        if (!p.dead) {
          this.openLevelUpModal(p);
        }
      }
    }
  }

  private handleAccessCardCollection(player: PlayerState): void {
    // Check eligible weapons for Level 6 Evolution: Weapon Lv.5 + Paired Passive Lv >= 1
    const evolvable = player.weapons.filter(
      (w) =>
        !w.evolved &&
        w.level >= 5 &&
        this.getPassiveLevel(player, WEAPONS[w.id].pairedPassive) >= 1
    );

    if (evolvable.length > 0) {
      const choices: UpgradeChoice[] = evolvable.map((slot) => {
        const def = WEAPONS[slot.id];
        const passiveDef = PASSIVES[def.pairedPassive];
        return {
          kind: 'weapon_evolve',
          id: `evolve_${slot.id}`,
          weaponId: slot.id,
          title: `★ 超武进化：${def.evolvedName}`,
          subtitle: `${def.name} Lv.5 + ${passiveDef.name}`,
          description: def.evolvedDescription,
          currentLevel: 5,
          nextLevel: 6,
          accentColor: def.accentColor,
          badgeText: '终极超武进化',
          synergyHint: `已激活羁绊被动【${passiveDef.name}】`,
        };
      });

      this.pendingModals.push({
        playerId: player.id,
        mode: 'access_card',
        title: '检测到权限卡 · 武器超进化就绪！',
        subtitle: '选择一把已满 5 级且配齐对应被动的武器晋升为 6 级终极超武',
        choices,
      });
      this.fxQueue.push({ type: 'sfx', sound: 'evolve' });
      return;
    }

    // Otherwise upgrade a non-maxed weapon for free + bonus gold
    const upgradable = player.weapons.filter((w) => w.level < 5);
    if (upgradable.length > 0) {
      const picked = this.rng.pick(upgradable);
      picked.level++;
      const def = WEAPONS[picked.id];
      this.sessionGold += 35;
      this.fxQueue.push({
        type: 'banner',
        text: `权限卡解析：${def.name} 提升至 Lv.${picked.level}`,
        subtext: '提示：留着地面权限卡等武器升至 5 级且持有对应 1 级被动再捡，可直接进化超武！',
        tone: 'info',
      });
      this.fxQueue.push({ type: 'sfx', sound: 'level_up' });
    } else {
      this.sessionGold += 90;
      player.hp = Math.min(player.stats.maxHp, player.hp + 120);
      this.fxQueue.push({
        type: 'banner',
        text: '权限卡折算：获得 +90 金币与生命恢复',
        tone: 'info',
      });
    }
  }

  private openLevelUpModal(player: PlayerState): void {
    const pool: UpgradeChoice[] = [];
    const ownedWeaponIds = new Set(player.weapons.map((w) => w.id));
    const ownedPassiveIds = new Set(player.passives.map((p) => p.id));

    // 1. Existing weapon upgrades (Lv < 5)
    for (const slot of player.weapons) {
      if (slot.level < 5) {
        const def = WEAPONS[slot.id];
        const passiveDef = PASSIVES[def.pairedPassive];
        const hasPassive = ownedPassiveIds.has(def.pairedPassive);
        pool.push({
          kind: 'weapon_upgrade',
          id: `w_up_${slot.id}`,
          weaponId: slot.id,
          title: def.name,
          subtitle: `武器强化 · Lv.${slot.level} ➜ Lv.${slot.level + 1}`,
          description: `${def.description}（伤害提升至 ${def.baseDamage + slot.level * def.damagePerLevel}，冷却缩短）`,
          currentLevel: slot.level,
          nextLevel: slot.level + 1,
          accentColor: def.accentColor,
          badgeText: slot.level + 1 === 5 ? '满级可进化!' : '强化武器',
          synergyHint: hasPassive
            ? `✨ 已集齐进化被动【${passiveDef.name}】！`
            : `进化需搭配：【${passiveDef.name}】`,
        });
      }
    }

    // 2. New weapons if slots < 5
    if (player.weapons.length < MAX_WEAPON_SLOTS) {
      for (const wid of GENERAL_WEAPON_IDS) {
        if (ownedWeaponIds.has(wid)) continue;
        const def = WEAPONS[wid];
        const passiveDef = PASSIVES[def.pairedPassive];
        const hasPassive = ownedPassiveIds.has(def.pairedPassive);
        pool.push({
          kind: 'weapon_new',
          id: `w_new_${wid}`,
          weaponId: wid,
          title: def.name,
          subtitle: `新武器解锁 · 槽位 ${player.weapons.length + 1}/${MAX_WEAPON_SLOTS}`,
          description: def.description,
          currentLevel: 0,
          nextLevel: 1,
          accentColor: def.accentColor,
          badgeText: '新武器',
          synergyHint: hasPassive
            ? `⚡ 已持有搭档被动【${passiveDef.name}】！`
            : `超武搭档：【${passiveDef.name}】`,
        });
      }
    }

    // 3. Existing passive upgrades (Lv < 5)
    for (const pSlot of player.passives) {
      if (pSlot.level < 5) {
        const def = PASSIVES[pSlot.id];
        const pairedOwned = player.weapons
          .filter((w) => WEAPONS[w.id].pairedPassive === pSlot.id)
          .map((w) => WEAPONS[w.id].name);
        pool.push({
          kind: 'passive_upgrade',
          id: `p_up_${pSlot.id}`,
          passiveId: pSlot.id,
          title: def.name,
          subtitle: `被动升级 · Lv.${pSlot.level} ➜ Lv.${pSlot.level + 1}`,
          description: def.perLevelDesc,
          currentLevel: pSlot.level,
          nextLevel: pSlot.level + 1,
          accentColor: def.accentColor,
          badgeText: '被动属性',
          synergyHint:
            pairedOwned.length > 0 ? `已激活【${pairedOwned.join(' / ')}】进化条件` : undefined,
        });
      }
    }

    // 4. New passives if slots < 6
    if (player.passives.length < MAX_PASSIVE_SLOTS) {
      for (const pid of ALL_PASSIVE_IDS) {
        if (ownedPassiveIds.has(pid)) continue;
        const def = PASSIVES[pid];
        const matchingOwnedWeapons = player.weapons
          .filter((w) => WEAPONS[w.id].pairedPassive === pid)
          .map((w) => WEAPONS[w.id].name);
        const allPairedNames = getWeaponsPairedWithPassive(pid)
          .slice(0, 2)
          .map((w) => w.name);

        pool.push({
          kind: 'passive_new',
          id: `p_new_${pid}`,
          passiveId: pid,
          title: def.name,
          subtitle: `新被动模块 · 槽位 ${player.passives.length + 1}/${MAX_PASSIVE_SLOTS}`,
          description: def.perLevelDesc,
          currentLevel: 0,
          nextLevel: 1,
          accentColor: def.accentColor,
          badgeText: matchingOwnedWeapons.length > 0 ? '⚡超武配对!' : '新被动',
          synergyHint:
            matchingOwnedWeapons.length > 0
              ? `⚡ 立即满足【${matchingOwnedWeapons.join(' / ')}】进化被动需求！`
              : `可进化：${allPairedNames.join(' / ')}`,
        });
      }
    }

    const shuffled = this.rng.shuffle(pool);
    // Prioritize showing at least 1 synergy or weapon option if available
    shuffled.sort((a, b) => {
      const scoreA = a.badgeText?.includes('超武') || a.badgeText?.includes('满级') ? 1 : 0;
      const scoreB = b.badgeText?.includes('超武') || b.badgeText?.includes('满级') ? 1 : 0;
      return scoreB - scoreA;
    });

    const choices = shuffled.slice(0, 3);
    while (choices.length < 3) {
      choices.push({
        kind: 'fallback_heal_gold',
        id: `fallback_${choices.length}`,
        title: '幻灵战地补给箱',
        subtitle: '全满级额外奖励',
        description: '立即恢复 35% 最大生命值并获得 +75 局外金币。',
        currentLevel: 0,
        nextLevel: 1,
        accentColor: '#ffe066',
        badgeText: '补给奖励',
      });
    }

    this.pendingModals.push({
      playerId: player.id,
      mode: 'level_up',
      title: `战术升级 · Lv.${this.teamLevel}`,
      subtitle: '武器满 5 级 + 持有对应 1 级被动 + 拾取精英权限卡 = 6级终极超武',
      choices,
    });
  }

  private openYuumiAugmentModal(player: PlayerState): void {
    const available = ALL_AUGMENT_IDS.filter((id) => !player.augments.includes(id));
    const picks = this.rng.shuffle(available).slice(0, 3);
    if (picks.length === 0) return;

    const choices: UpgradeChoice[] = picks.map((aid) => {
      const def = AUGMENTS[aid];
      return {
        kind: 'augment',
        id: `aug_${aid}`,
        augmentId: aid,
        title: def.name,
        subtitle: def.subtitle,
        description: def.description,
        currentLevel: 0,
        nextLevel: 1,
        accentColor: def.accentColor,
        badgeText: '悠米强化符文',
      };
    });

    this.pendingModals.push({
      playerId: player.id,
      mode: 'yuumi_augment',
      title: '🐱 悠米海克斯支援完成！',
      subtitle: '选择一项永久改写本局规则的幻灵海克斯强化',
      choices,
    });
    this.fxQueue.push({ type: 'sfx', sound: 'evolve' });
  }

  public applyModalChoice(choiceIndex: number): void {
    const modal = this.pendingModals.shift();
    if (!modal) return;
    const choice = modal.choices[choiceIndex];
    if (!choice) return;

    const player = this.getLocalPlayer(modal.playerId);

    switch (choice.kind) {
      case 'weapon_new': {
        if (choice.weaponId && player.weapons.length < MAX_WEAPON_SLOTS) {
          player.weapons.push({
            id: choice.weaponId,
            level: 1,
            evolved: false,
            cooldownTimer: 0.1,
            orbitAngle: 0,
            totalDamage: 0,
          });
        }
        break;
      }
      case 'weapon_upgrade': {
        const slot = player.weapons.find((w) => w.id === choice.weaponId);
        if (slot && slot.level < 5) {
          slot.level++;
        }
        break;
      }
      case 'weapon_evolve': {
        const slot = player.weapons.find((w) => w.id === choice.weaponId);
        if (slot) {
          slot.evolved = true;
          slot.level = 5;
          slot.cooldownTimer = 0.05;
          const def = WEAPONS[slot.id];
          this.fxQueue.push({
            type: 'banner',
            text: `★ 超武觉醒：【${def.evolvedName}】！`,
            subtext: def.evolvedDescription,
            tone: 'evolve',
          });
          this.fxQueue.push({
            type: 'ring_pulse',
            x: player.x,
            z: player.z,
            radius: 5.2,
            color: def.hexColor,
            duration: 0.55,
          });
          this.fxQueue.push({ type: 'sfx', sound: 'evolve' });
        }
        break;
      }
      case 'passive_new': {
        if (choice.passiveId && player.passives.length < MAX_PASSIVE_SLOTS) {
          player.passives.push({ id: choice.passiveId, level: 1 });
          this.recomputePlayerStats(player, false);
        }
        break;
      }
      case 'passive_upgrade': {
        const pSlot = player.passives.find((p) => p.id === choice.passiveId);
        if (pSlot && pSlot.level < 5) {
          pSlot.level++;
          this.recomputePlayerStats(player, false);
        }
        break;
      }
      case 'augment': {
        if (choice.augmentId) {
          player.augments.push(choice.augmentId);
          if (choice.augmentId === 'treasure_cat') {
            this.spawnPickup('access_card', player.x + 1.6, player.z, 1);
          }
          this.recomputePlayerStats(player, false);
        }
        break;
      }
      case 'fallback_heal_gold': {
        player.hp = Math.min(player.stats.maxHp, player.hp + player.stats.maxHp * 0.35);
        this.sessionGold += 75;
        break;
      }
    }
  }

  /** Sandbox helper for players who want to test evolutions / Boss immediately from Pause menu */
  public debugBoostForTesting(playerId: PlayerId): void {
    const player = this.getLocalPlayer(playerId);
    this.grantTeamExp(this.teamExpToNext * 3.2);
    this.spawnPickup('access_card', player.x + 2.0, player.z, 1);
  }

  private spawnEnemyAroundPlayers(kind: EnemyKind, customDist?: number): void {
    const anchor = this.players.find((p) => !p.dead) ?? this.players[0];
    const dist = customDist ?? this.rng.range(13.5, 18.5);
    const pos = this.findOpenPointNear(anchor.x, anchor.z, dist, dist + 3);
    const def = ENEMIES[kind];

    const timeScale = 1 + (this.elapsedTime / this.targetBossTime) * 1.15;
    const playerScale = 1 + (this.players.length - 1) * 0.5;

    this.enemies.push({
      id: this.allocId(),
      kind,
      name: def.name,
      x: pos.x,
      y: 0,
      z: pos.z,
      vx: 0,
      vz: 0,
      radius: def.radius,
      hp: Math.round(def.baseHp * timeScale * playerScale),
      maxHp: Math.round(def.baseHp * timeScale * playerScale),
      speed: def.speed * (1 + Math.min(0.25, (this.elapsedTime / this.targetBossTime) * 0.2)),
      contactDamage: Math.round(def.contactDamage * (1 + (this.elapsedTime / this.targetBossTime) * 0.55)),
      armor: def.armor,
      expReward: def.expReward,
      goldReward: def.goldReward,
      isElite: kind === 'elite_bruiser',
      isBoss: false,
      freezeTimer: 0,
      stunTimer: 0,
      hurtFlash: 0,
      attackTimer: this.rng.range(0.8, 2.0),
      bossPhase: 1,
      bossState: 'chase',
      bossStateTimer: 0,
      bossTargetX: 0,
      bossTargetZ: 0,
      animSeed: this.rng.next() * 10,
    });
  }

  private findOpenPointNear(cx: number, cz: number, minR: number, maxR: number): { x: number; z: number } {
    for (let attempt = 0; attempt < 12; attempt++) {
      const a = this.rng.range(0, Math.PI * 2);
      const r = this.rng.range(minR, maxR);
      const x = Math.max(-WORLD_HALF_SIZE + 2, Math.min(WORLD_HALF_SIZE - 2, cx + Math.cos(a) * r));
      const z = Math.max(-WORLD_HALF_SIZE + 2, Math.min(WORLD_HALF_SIZE - 2, cz + Math.sin(a) * r));
      if (!this.pointHitsObstacle(x, z, 1.5)) {
        return { x, z };
      }
    }
    return {
      x: Math.max(-WORLD_HALF_SIZE + 2, Math.min(WORLD_HALF_SIZE - 2, cx + minR)),
      z: Math.max(-WORLD_HALF_SIZE + 2, Math.min(WORLD_HALF_SIZE - 2, cz)),
    };
  }

  private findNearestEnemy(x: number, z: number, maxRange: number, eliteOnly: boolean): EnemyState | null {
    let best: EnemyState | null = null;
    let bestDist = maxRange;
    for (const e of this.enemies) {
      if (eliteOnly && !e.isElite && !e.isBoss) continue;
      const d = Math.hypot(e.x - x, e.z - z);
      if (d <= bestDist) {
        bestDist = d;
        best = e;
      }
    }
    return best;
  }

  private findNearestAlivePlayer(x: number, z: number): PlayerState | null {
    let best: PlayerState | null = null;
    let bestDist = Infinity;
    for (const p of this.players) {
      if (p.dead) continue;
      const d = Math.hypot(p.x - x, p.z - z);
      if (d < bestDist) {
        bestDist = d;
        best = p;
      }
    }
    return best;
  }

  private isEnemyInCone(
    enemy: EnemyState,
    ox: number,
    oz: number,
    angle: number,
    arc: number,
    radius: number
  ): boolean {
    return this.isPointInCone(enemy.x, enemy.z, ox, oz, angle, arc, radius + enemy.radius);
  }

  private isPointInCone(
    px: number,
    pz: number,
    ox: number,
    oz: number,
    angle: number,
    arc: number,
    maxDist: number
  ): boolean {
    const dx = px - ox;
    const dz = pz - oz;
    const d = Math.hypot(dx, dz);
    if (d > maxDist) return false;
    if (d < 0.4) return true;
    let diff = Math.atan2(dz, dx) - angle;
    while (diff > Math.PI) diff -= Math.PI * 2;
    while (diff < -Math.PI) diff += Math.PI * 2;
    return Math.abs(diff) <= arc * 0.5;
  }

  private pointHitsObstacle(x: number, z: number, radius: number): boolean {
    if (Math.abs(x) > WORLD_HALF_SIZE - radius || Math.abs(z) > WORLD_HALF_SIZE - radius) {
      return true;
    }
    for (const obs of this.obstacles) {
      const closestX = Math.max(obs.x - obs.halfW, Math.min(x, obs.x + obs.halfW));
      const closestZ = Math.max(obs.z - obs.halfD, Math.min(z, obs.z + obs.halfD));
      const dx = x - closestX;
      const dz = z - closestZ;
      if (dx * dx + dz * dz < radius * radius) {
        return true;
      }
    }
    return false;
  }

  private resolveObstacleAndBoundaryCollision(entity: { x: number; z: number; radius: number }): void {
    const limit = WORLD_HALF_SIZE - entity.radius;
    entity.x = Math.max(-limit, Math.min(limit, entity.x));
    entity.z = Math.max(-limit, Math.min(limit, entity.z));

    for (const obs of this.obstacles) {
      const closestX = Math.max(obs.x - obs.halfW, Math.min(entity.x, obs.x + obs.halfW));
      const closestZ = Math.max(obs.z - obs.halfD, Math.min(entity.z, obs.z + obs.halfD));
      const dx = entity.x - closestX;
      const dz = entity.z - closestZ;
      const distSq = dx * dx + dz * dz;
      if (distSq < entity.radius * entity.radius) {
        const dist = Math.sqrt(distSq);
        if (dist > 0.0001) {
          const push = entity.radius - dist;
          entity.x += (dx / dist) * push;
          entity.z += (dz / dist) * push;
        } else {
          entity.x += entity.radius;
        }
      }
    }
  }
}

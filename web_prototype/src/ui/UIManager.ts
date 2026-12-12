import {
  AUGMENTS,
  CHAMPIONS,
  META_UPGRADES,
  PASSIVES,
  WEAPONS,
} from '../core/catalog';
import { GameWorld, MAX_PASSIVE_SLOTS, MAX_WEAPON_SLOTS } from '../core/GameWorld';
import {
  MetaSaveData,
  canPurchaseMetaUpgrade,
  getMetaUpgradeCost,
} from '../core/meta';
import {
  ChampionId,
  MetaUpgradeId,
  PendingSelectionModal,
  PlayerId,
  WorldFxEvent,
} from '../core/types';

export interface UICallbacks {
  onStartRun: (championId: ChampionId, targetBossTime: number) => void;
  onBuyMetaUpgrade: (upgradeId: MetaUpgradeId) => void;
  onSelectChampion: (championId: ChampionId) => void;
  onToggleAimMode: () => void;
  onTogglePause: () => void;
  onToggleMute: () => boolean;
  onChooseModalCard: (index: number) => void;
  onReturnToLobby: () => void;
  onDebugBoost: () => void;
  onDebugSpawnBoss: () => void;
}

export class UIManager {
  private root: HTMLElement;
  private callbacks: UICallbacks;

  private lobbyEl!: HTMLDivElement;
  private hudEl!: HTMLDivElement;
  private bannerEl!: HTMLDivElement;
  private modalEl!: HTMLDivElement;
  private pauseEl!: HTMLDivElement;
  private resultEl!: HTMLDivElement;

  private selectedDuration = 240; // 4-minute action slice default
  private activeModalRef: PendingSelectionModal | null = null;
  private resultShownForOutcome: string | null = null;
  private bannerTimeout: number | null = null;

  // Cached HUD DOM nodes for smooth 60fps updates without recreating layout
  private timerText!: HTMLElement;
  private waveText!: HTMLElement;
  private goldText!: HTMLElement;
  private killText!: HTMLElement;
  private objectiveBox!: HTMLElement;
  private objTitle!: HTMLElement;
  private objDetail!: HTMLElement;
  private objFill!: HTMLElement;
  private hpFill!: HTMLElement;
  private shieldFill!: HTMLElement;
  private hpLabel!: HTMLElement;
  private expFill!: HTMLElement;
  private levelBadge!: HTMLElement;
  private statsLine!: HTMLElement;
  private aimBtn!: HTMLButtonElement;
  private skillEBox!: HTMLElement;
  private skillRBox!: HTMLElement;
  private weaponsGrid!: HTMLElement;
  private passivesGrid!: HTMLElement;
  private muteBtn!: HTMLButtonElement;

  constructor(root: HTMLElement, callbacks: UICallbacks) {
    this.root = root;
    this.callbacks = callbacks;
    this.buildShell();
  }

  private buildShell(): void {
    this.root.innerHTML = `
      <div id="lobby-screen" class="overlay-screen"></div>

      <div id="hud-layer" class="hud-layer hidden">
        <div class="hud-top-bar">
          <div class="hud-clock-card">
            <span class="hud-tag">幻灵战区</span>
            <strong id="hud-timer">00:00</strong>
            <span id="hud-wave" class="hud-sub">第 1 波 · 04:00 决战统帅</span>
          </div>

          <div id="hud-objective" class="hud-objective hidden">
            <div class="obj-header">
              <strong id="obj-title">目标</strong>
              <span id="obj-detail"></span>
            </div>
            <div class="obj-bar-bg"><div id="obj-bar-fill" class="obj-bar-fill"></div></div>
          </div>

          <div class="hud-right-stats">
            <div class="stat-pill gold-pill">🪙 <span id="hud-gold">0</span></div>
            <div class="stat-pill kill-pill">👾 <span id="hud-kills">0</span></div>
            <button id="btn-mute" class="hud-icon-btn" title="切换音效">🔊</button>
            <button id="btn-pause" class="hud-icon-btn" title="暂停 / 查看超武合成表 [Space / Esc]">⏸ 配方/暂停</button>
          </div>
        </div>

        <div id="hud-banner" class="hud-banner hidden"></div>

        <div class="hud-bottom-dock">
          <div class="dock-left-slots">
            <div class="slots-title">武器槽 (5) · 满5级+配对被动+拾取金卡=超武</div>
            <div id="hud-weapons" class="slot-row"></div>
          </div>

          <div class="dock-center-hero">
            <div class="hero-vitals-top">
              <span id="hud-level" class="lv-badge">Lv.1</span>
              <div class="exp-bar-bg"><div id="hud-exp-fill" class="exp-bar-fill"></div></div>
              <button id="btn-aim-mode" class="aim-toggle-btn">[C] 自动索敌</button>
            </div>

            <div class="hp-bar-container">
              <div id="hud-hp-fill" class="hp-bar-fill"></div>
              <div id="hud-shield-fill" class="shield-bar-fill"></div>
              <span id="hud-hp-label" class="hp-bar-text">500 / 500</span>
            </div>

            <div class="skills-and-stats">
              <div id="skill-e-box" class="skill-key-box locked">
                <span class="key-cap">E</span>
                <span class="skill-cd-text">3级解锁</span>
              </div>
              <div id="skill-r-box" class="skill-key-box locked">
                <span class="key-cap">R</span>
                <span class="skill-cd-text">6级解锁</span>
              </div>
              <div id="hud-stats-line" class="stats-micro-line"></div>
            </div>
          </div>

          <div class="dock-right-slots">
            <div class="slots-title">被动模块 (6) · 1级即可解锁超武进化条件</div>
            <div id="hud-passives" class="slot-row"></div>
          </div>
        </div>
      </div>

      <div id="modal-screen" class="overlay-screen modal-backdrop hidden"></div>
      <div id="pause-screen" class="overlay-screen modal-backdrop hidden"></div>
      <div id="result-screen" class="overlay-screen modal-backdrop hidden"></div>
    `;

    this.lobbyEl = this.root.querySelector('#lobby-screen')!;
    this.hudEl = this.root.querySelector('#hud-layer')!;
    this.bannerEl = this.root.querySelector('#hud-banner')!;
    this.modalEl = this.root.querySelector('#modal-screen')!;
    this.pauseEl = this.root.querySelector('#pause-screen')!;
    this.resultEl = this.root.querySelector('#result-screen')!;

    this.timerText = this.root.querySelector('#hud-timer')!;
    this.waveText = this.root.querySelector('#hud-wave')!;
    this.goldText = this.root.querySelector('#hud-gold')!;
    this.killText = this.root.querySelector('#hud-kills')!;
    this.objectiveBox = this.root.querySelector('#hud-objective')!;
    this.objTitle = this.root.querySelector('#obj-title')!;
    this.objDetail = this.root.querySelector('#obj-detail')!;
    this.objFill = this.root.querySelector('#obj-bar-fill')!;
    this.hpFill = this.root.querySelector('#hud-hp-fill')!;
    this.shieldFill = this.root.querySelector('#hud-shield-fill')!;
    this.hpLabel = this.root.querySelector('#hud-hp-label')!;
    this.expFill = this.root.querySelector('#hud-exp-fill')!;
    this.levelBadge = this.root.querySelector('#hud-level')!;
    this.statsLine = this.root.querySelector('#hud-stats-line')!;
    this.aimBtn = this.root.querySelector('#btn-aim-mode')!;
    this.skillEBox = this.root.querySelector('#skill-e-box')!;
    this.skillRBox = this.root.querySelector('#skill-r-box')!;
    this.weaponsGrid = this.root.querySelector('#hud-weapons')!;
    this.passivesGrid = this.root.querySelector('#hud-passives')!;
    this.muteBtn = this.root.querySelector('#btn-mute')!;

    this.aimBtn.addEventListener('click', () => this.callbacks.onToggleAimMode());
    this.root.querySelector('#btn-pause')!.addEventListener('click', () => this.callbacks.onTogglePause());
    this.muteBtn.addEventListener('click', () => {
      const muted = this.callbacks.onToggleMute();
      this.muteBtn.textContent = muted ? '🔇' : '🔊';
    });
  }

  public renderLobby(save: MetaSaveData): void {
    this.lobbyEl.classList.remove('hidden');
    this.hudEl.classList.add('hidden');
    this.modalEl.classList.add('hidden');
    this.pauseEl.classList.add('hidden');
    this.resultEl.classList.add('hidden');
    this.resultShownForOutcome = null;

    const selectedChamp = CHAMPIONS[save.selectedChampion];
    const sigWeapon = WEAPONS[selectedChamp.signatureWeapon];
    const sigPassive = PASSIVES[sigWeapon.pairedPassive];

    const champCardsHtml = (Object.keys(CHAMPIONS) as ChampionId[])
      .map((cid) => {
        const c = CHAMPIONS[cid];
        const w = WEAPONS[c.signatureWeapon];
        const p = PASSIVES[w.pairedPassive];
        const active = cid === save.selectedChampion ? 'selected' : '';
        return `
          <div class="champ-card ${active}" data-champ="${cid}" style="--accent: ${c.accentColor}">
            <div class="champ-card-head">
              <span class="champ-role">${c.role}</span>
              <h3>${c.title}</h3>
            </div>
            <div class="champ-weapon-tag">
              专属武器：<strong>${w.name}</strong> ➜ <strong>${w.evolvedName}</strong>
              <div class="tiny-hint">超武绑定被动：${p.name}</div>
            </div>
            <p class="champ-desc"><strong>被动·${c.passiveName}：</strong>${c.passiveDesc}</p>
            <p class="champ-desc"><strong>${c.skillEName}：</strong>${c.skillEDesc}</p>
            <p class="champ-desc"><strong>${c.skillRName}：</strong>${c.skillRDesc}</p>
          </div>
        `;
      })
      .join('');

    const metaRowsHtml = META_UPGRADES.map((u) => {
      const lvl = save.upgrades[u.id] ?? 0;
      const isMax = u.maxLevel > 0 && lvl >= u.maxLevel;
      const cost = getMetaUpgradeCost(u.id, lvl);
      const affordable = canPurchaseMetaUpgrade(save, u.id);
      return `
        <div class="meta-item">
          <div class="meta-info">
            <div class="meta-title-row">
              <strong>${u.name}</strong>
              <span class="meta-lvl">${u.maxLevel > 0 ? `Lv.${lvl}/${u.maxLevel}` : `Lv.${lvl} (无限)`}</span>
            </div>
            <div class="meta-desc">${u.bonusPerLevelText} · ${u.description}</div>
          </div>
          <button class="meta-buy-btn ${affordable ? 'can-buy' : ''}" data-meta="${u.id}" ${
            !affordable || isMax ? 'disabled' : ''
          }>
            ${isMax ? '已满级' : `🪙 ${cost}`}
          </button>
        </div>
      `;
    }).join('');

    this.lobbyEl.innerHTML = `
      <div class="lobby-container">
        <header class="lobby-header">
          <div>
            <div class="anima-eyebrow">OPERATION: ANIMA SQUAD · 2.5D PIXEL SURVIVOR</div>
            <h1>幻灵狂潮 <span>ANIMA SWARM</span></h1>
          </div>
          <div class="lobby-wallet">
            <div class="wallet-gold">🪙 战备金币：<strong>${save.gold}</strong></div>
            <div class="wallet-sub">出击 ${save.totalRuns} 次 · 胜利 ${save.victories} 次 · 最高歼敌 ${save.bestKills}</div>
          </div>
        </header>

        <div class="lobby-grid">
          <section class="lobby-panel">
            <h2>1. 选择出战幻灵特工</h2>
            <div class="champ-list">${champCardsHtml}</div>

            <div class="launch-bar">
              <div class="duration-picker">
                <span>战役节奏：</span>
                <button class="dur-btn ${this.selectedDuration === 240 ? 'active' : ''}" data-dur="240">⚡ 4分钟高能浓缩局 (推荐)</button>
                <button class="dur-btn ${this.selectedDuration === 420 ? 'active' : ''}" data-dur="420">🛡️ 7分钟标准完整局</button>
              </div>
              <button id="btn-launch-game" class="launch-btn" style="--accent: ${selectedChamp.accentColor}">
                立即出击 · ${selectedChamp.name} (${sigWeapon.name} + ${sigPassive.name})
              </button>
            </div>
          </section>

          <section class="lobby-panel meta-panel">
            <h2>2. 幻灵科技局外永久强化</h2>
            <div class="meta-list">${metaRowsHtml}</div>
          </section>
        </div>
      </div>
    `;

    this.lobbyEl.querySelectorAll<HTMLElement>('[data-champ]').forEach((card) => {
      card.addEventListener('click', () => {
        const cid = card.dataset.champ as ChampionId;
        this.callbacks.onSelectChampion(cid);
      });
    });

    this.lobbyEl.querySelectorAll<HTMLButtonElement>('[data-dur]').forEach((btn) => {
      btn.addEventListener('click', () => {
        this.selectedDuration = Number(btn.dataset.dur);
        this.renderLobby(save);
      });
    });

    this.lobbyEl.querySelectorAll<HTMLButtonElement>('[data-meta]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const id = btn.dataset.meta as MetaUpgradeId;
        this.callbacks.onBuyMetaUpgrade(id);
      });
    });

    this.lobbyEl.querySelector('#btn-launch-game')!.addEventListener('click', () => {
      this.callbacks.onStartRun(save.selectedChampion, this.selectedDuration);
    });
  }

  public enterMatchView(): void {
    this.lobbyEl.classList.add('hidden');
    this.hudEl.classList.remove('hidden');
    this.modalEl.classList.add('hidden');
    this.pauseEl.classList.add('hidden');
    this.resultEl.classList.add('hidden');
    this.activeModalRef = null;
    this.resultShownForOutcome = null;
  }

  public showBanner(ev: Extract<WorldFxEvent, { type: 'banner' }>): void {
    this.bannerEl.className = `hud-banner tone-${ev.tone}`;
    this.bannerEl.innerHTML = `
      <div class="banner-main">${ev.text}</div>
      ${ev.subtext ? `<div class="banner-sub">${ev.subtext}</div>` : ''}
    `;
    if (this.bannerTimeout) window.clearTimeout(this.bannerTimeout);
    this.bannerTimeout = window.setTimeout(() => {
      this.bannerEl.classList.add('hidden');
    }, 3600);
  }

  public syncHud(world: GameWorld, localPlayerId: PlayerId, isPaused: boolean): void {
    const summary = world.getSummary();
    const player = world.getLocalPlayer(localPlayerId);

    const mins = Math.floor(summary.elapsedTime / 60);
    const secs = Math.floor(summary.elapsedTime % 60);
    const bossMins = Math.floor(summary.targetBossTime / 60);
    const bossSecs = Math.floor(summary.targetBossTime % 60);
    this.timerText.textContent = `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
    this.waveText.textContent = summary.bossSpawned
      ? '⚠ 关底统帅决战中'
      : `第 ${summary.waveIndex} 波 · ${String(bossMins).padStart(2, '0')}:${String(bossSecs).padStart(2, '0')} 决战 Boss`;

    this.goldText.textContent = `${summary.sessionGold}`;
    this.killText.textContent = `${summary.killCount}`;

    const obj = world.getActiveObjective();
    if (obj) {
      this.objectiveBox.classList.remove('hidden');
      this.objectiveBox.dataset.kind = obj.kind;
      this.objTitle.textContent = obj.title;
      this.objDetail.textContent = obj.detail;
      this.objFill.style.width = `${Math.max(0, Math.min(100, obj.progress * 100)).toFixed(1)}%`;
    } else {
      this.objectiveBox.classList.add('hidden');
    }

    // Player vitals
    const hpPct = Math.max(0, Math.min(100, (player.hp / player.stats.maxHp) * 100));
    const shieldPct = Math.max(0, Math.min(100, (player.shield / player.stats.maxHp) * 100));
    this.hpFill.style.width = `${hpPct.toFixed(1)}%`;
    this.shieldFill.style.width = `${shieldPct.toFixed(1)}%`;
    this.hpLabel.textContent =
      player.shield >= 1
        ? `${Math.ceil(player.hp)} (+${Math.ceil(player.shield)} 护盾) / ${player.stats.maxHp}`
        : `${Math.ceil(player.hp)} / ${player.stats.maxHp}`;

    this.levelBadge.textContent = `Lv.${summary.teamLevel}`;
    this.expFill.style.width = `${Math.min(100, (summary.teamExp / summary.teamExpToNext) * 100).toFixed(1)}%`;

    this.aimBtn.textContent =
      player.aimMode === 'auto' ? '🎯 [C] 自动索敌' : '🖱️ [C] 鼠标手动瞄准';
    this.aimBtn.classList.toggle('manual-active', player.aimMode === 'manual');

    // E / R skill boxes
    this.updateSkillBox(this.skillEBox, 'E', summary.teamLevel >= 3, player.skillECooldown, '3级解锁');
    this.updateSkillBox(this.skillRBox, 'R', summary.teamLevel >= 6, player.skillRCooldown, '6级解锁');

    this.statsLine.textContent = `伤害 ${Math.round(player.stats.damageMul * 100)}% · 急速 ${Math.round(
      player.stats.abilityHaste
    )} · 暴击 ${Math.round(player.stats.critChance * 100)}% · 护甲 ${Math.round(
      player.stats.armor
    )} · 移速 ${player.stats.moveSpeed.toFixed(1)}`;

    // Weapons & Passives slots
    this.renderLoadoutSlots(player);

    // Level-up / Access Card / Yuumi Modal
    const topModal = world.pendingModals[0] ?? null;
    if (topModal !== this.activeModalRef) {
      this.activeModalRef = topModal;
      if (topModal) {
        this.renderSelectionModal(topModal);
      } else {
        this.modalEl.classList.add('hidden');
      }
    }

    // Pause screen
    if (isPaused && !topModal && summary.outcome === 'playing') {
      if (this.pauseEl.classList.contains('hidden')) {
        this.renderPauseOverlay(world, player.id);
      }
    } else {
      this.pauseEl.classList.add('hidden');
    }

    // Victory / Defeat Result screen
    if (summary.outcome !== 'playing' && this.resultShownForOutcome !== summary.outcome) {
      this.resultShownForOutcome = summary.outcome;
      this.renderResultOverlay(world, player.id);
    }
  }

  private updateSkillBox(
    box: HTMLElement,
    keyLabel: string,
    unlocked: boolean,
    cooldown: number,
    lockHint: string
  ): void {
    const cdSpan = box.querySelector('.skill-cd-text')!;
    if (!unlocked) {
      box.className = 'skill-key-box locked';
      cdSpan.textContent = lockHint;
      return;
    }
    if (cooldown > 0.05) {
      box.className = 'skill-key-box cooling';
      cdSpan.textContent = `${cooldown.toFixed(1)}s`;
    } else {
      box.className = 'skill-key-box ready';
      cdSpan.textContent = `${keyLabel} 就绪`;
    }
  }

  private renderLoadoutSlots(player: ReturnType<GameWorld['getLocalPlayer']>): void {
    const ownedPassives = new Set(player.passives.map((p) => p.id));
    let wHtml = '';
    for (let i = 0; i < MAX_WEAPON_SLOTS; i++) {
      const slot = player.weapons[i];
      if (!slot) {
        wHtml += `<div class="equip-slot empty"><span>空武器</span></div>`;
        continue;
      }
      const def = WEAPONS[slot.id];
      const pairedDef = PASSIVES[def.pairedPassive];
      const readyToEvolve = !slot.evolved && slot.level >= 5 && ownedPassives.has(def.pairedPassive);
      wHtml += `
        <div class="equip-slot ${slot.evolved ? 'evolved' : readyToEvolve ? 'evolve-ready' : ''}"
             style="--slot-color: ${def.accentColor}"
             title="${slot.evolved ? def.evolvedName : def.name} | 绑定被动：${pairedDef.name}">
          <div class="slot-name">${slot.evolved ? def.evolvedName : def.name}</div>
          <div class="slot-lv">${slot.evolved ? '★ 超武' : readyToEvolve ? 'Lv.5 待捡卡!' : `Lv.${slot.level}/5`}</div>
        </div>
      `;
    }
    this.weaponsGrid.innerHTML = wHtml;

    let pHtml = '';
    for (let i = 0; i < MAX_PASSIVE_SLOTS; i++) {
      const pSlot = player.passives[i];
      if (!pSlot) {
        pHtml += `<div class="equip-slot empty"><span>空被动</span></div>`;
        continue;
      }
      const def = PASSIVES[pSlot.id];
      pHtml += `
        <div class="equip-slot" style="--slot-color: ${def.accentColor}" title="${def.name}：${def.perLevelDesc}">
          <div class="slot-name">${def.shortName}</div>
          <div class="slot-lv">Lv.${pSlot.level}/5</div>
        </div>
      `;
    }
    this.passivesGrid.innerHTML = pHtml;
  }

  private renderSelectionModal(modal: PendingSelectionModal): void {
    this.modalEl.classList.remove('hidden');
    const cardsHtml = modal.choices
      .map(
        (c, idx) => `
        <button class="upgrade-card ${c.kind === 'weapon_evolve' ? 'card-evolve' : ''}"
                data-choice="${idx}"
                style="--accent: ${c.accentColor}">
          <div class="card-top-row">
            <span class="card-hotkey">[数字键 ${idx + 1}]</span>
            ${c.badgeText ? `<span class="card-badge">${c.badgeText}</span>` : ''}
          </div>
          <h3>${c.title}</h3>
          <div class="card-sub">${c.subtitle}</div>
          <p class="card-desc">${c.description}</p>
          ${c.synergyHint ? `<div class="card-synergy">${c.synergyHint}</div>` : ''}
        </button>
      `
      )
      .join('');

    this.modalEl.innerHTML = `
      <div class="modal-box mode-${modal.mode}">
        <div class="modal-header">
          <h2>${modal.title}</h2>
          <p>${modal.subtitle}</p>
        </div>
        <div class="upgrade-cards-row">${cardsHtml}</div>
      </div>
    `;

    this.modalEl.querySelectorAll<HTMLButtonElement>('[data-choice]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const idx = Number(btn.dataset.choice);
        this.callbacks.onChooseModalCard(idx);
      });
    });
  }

  private renderPauseOverlay(world: GameWorld, playerId: PlayerId): void {
    this.pauseEl.classList.remove('hidden');
    const player = world.getLocalPlayer(playerId);
    const ownedPassives = new Set(player.passives.map((p) => p.id));

    const evoRows = Object.values(WEAPONS)
      .map((w) => {
        const p = PASSIVES[w.pairedPassive];
        const hasW = player.weapons.find((s) => s.id === w.id);
        const hasP = ownedPassives.has(w.pairedPassive);
        return `
          <div class="recipe-row ${hasW?.evolved ? 'done' : hasW ? 'owned' : ''}">
            <span><strong>${w.name}</strong> ${hasW ? `(Lv.${hasW.level})` : ''}</span>
            <span>+</span>
            <span class="${hasP ? 'passive-ok' : ''}">${p.name} ${hasP ? '✓' : ''}</span>
            <span>➜</span>
            <strong style="color:${w.accentColor}">${w.evolvedName}</strong>
          </div>
        `;
      })
      .join('');

    const augTags =
      player.augments.length > 0
        ? player.augments.map((a) => `<span class="aug-chip">${AUGMENTS[a].name}</span>`).join('')
        : '<span class="hud-sub">暂未获取悠米海克斯强化</span>';

    this.pauseEl.innerHTML = `
      <div class="modal-box pause-box">
        <div class="modal-header">
          <h2>⏸ 战术终端已暂停（原版缺失的本地随时暂停！）</h2>
          <p>已持有悠米海克斯：${augTags}</p>
        </div>

        <div class="recipe-table-wrap">
          <h3>超武进化合成配方速查（满5级武器 + 1级对应被动 + 拾取精英金卡）</h3>
          <div class="recipe-grid">${evoRows}</div>
        </div>

        <div class="pause-actions">
          <button id="btn-resume" class="launch-btn">继续战斗 [Space / Esc]</button>
          <button id="btn-debug-boost" class="secondary-btn">⚡ 训练场：立即连升3级 + 投放权限卡</button>
          ${
            !world.bossSpawned
              ? `<button id="btn-debug-boss" class="secondary-btn danger-btn">🔥 训练场：立即召唤关底统帅 Boss</button>`
              : ''
          }
          <button id="btn-quit-lobby" class="secondary-btn">结算并返回大厅</button>
        </div>
      </div>
    `;

    this.pauseEl.querySelector('#btn-resume')!.addEventListener('click', () => {
      this.callbacks.onTogglePause();
    });
    this.pauseEl.querySelector('#btn-debug-boost')!.addEventListener('click', () => {
      this.callbacks.onDebugBoost();
    });
    this.pauseEl.querySelector('#btn-debug-boss')?.addEventListener('click', () => {
      this.callbacks.onDebugSpawnBoss();
    });
    this.pauseEl.querySelector('#btn-quit-lobby')!.addEventListener('click', () => {
      this.callbacks.onReturnToLobby();
    });
  }

  private renderResultOverlay(world: GameWorld, playerId: PlayerId): void {
    this.resultEl.classList.remove('hidden');
    const summary = world.getSummary();
    const player = world.getLocalPlayer(playerId);
    const isWin = summary.outcome === 'victory';
    const maxDmg = Math.max(1, ...player.weapons.map((w) => w.totalDamage));

    const dpsBars = player.weapons
      .slice()
      .sort((a, b) => b.totalDamage - a.totalDamage)
      .map((slot) => {
        const def = WEAPONS[slot.id];
        const pct = Math.round((slot.totalDamage / maxDmg) * 100);
        return `
          <div class="dps-row">
            <div class="dps-label">
              <strong>${slot.evolved ? `★ ${def.evolvedName}` : def.name}</strong>
              <span>${slot.totalDamage.toLocaleString()} 伤害</span>
            </div>
            <div class="dps-bar-bg">
              <div class="dps-bar-fill" style="width:${pct}%; background:${def.accentColor}"></div>
            </div>
          </div>
        `;
      })
      .join('');

    this.resultEl.innerHTML = `
      <div class="modal-box result-box ${isWin ? 'win' : 'lose'}">
        <div class="modal-header">
          <h2>${isWin ? '🏆 幻灵战队行动大捷！' : '💥 防线失守 · 行动结束'}</h2>
          <p>存活时间 ${(summary.elapsedTime / 60).toFixed(1)} 分钟 · 歼灭原初族 ${
            summary.killCount
          } 只 · 本局收获 🪙 <strong>+${summary.sessionGold}</strong> 金币</p>
        </div>

        <div class="dps-summary">
          <h3>武器伤害统计（DPS 贡献榜）</h3>
          ${dpsBars}
        </div>

        <div class="pause-actions">
          <button id="btn-back-lobby" class="launch-btn">收下金币 · 返回战备大厅强化天赋</button>
        </div>
      </div>
    `;

    this.resultEl.querySelector('#btn-back-lobby')!.addEventListener('click', () => {
      this.callbacks.onReturnToLobby();
    });
  }
}

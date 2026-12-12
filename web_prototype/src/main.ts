import { GameWorld } from './core/GameWorld';
import {
  MetaSaveData,
  canPurchaseMetaUpgrade,
  getMetaUpgradeCost,
  loadMetaSave,
  saveMetaSave,
} from './core/meta';
import { AimMode, ChampionId, MetaUpgradeId } from './core/types';
import { IGameTransport, LocalLoopbackTransport } from './net/transport';
import { AudioSynth } from './render/AudioSynth';
import { Renderer25D } from './render/Renderer25D';
import { UIManager } from './ui/UIManager';
import './style.css';

class AnimaSwarmApp {
  private metaSave: MetaSaveData;
  private renderer: Renderer25D;
  private audio: AudioSynth;
  private ui: UIManager;

  private world: GameWorld | null = null;
  private transport: IGameTransport | null = null;
  private readonly localPlayerId = 'p1';

  private keysDown = new Set<string>();
  private aimMode: AimMode = 'auto';
  private mouseClientX = window.innerWidth * 0.5;
  private mouseClientY = window.innerHeight * 0.5;
  private pendingCastE = false;
  private pendingCastR = false;
  private isPaused = false;
  private runRewardBanked = false;

  private lastFrameTime = performance.now();
  private simAccumulator = 0;
  private readonly FIXED_DT = 1 / 60;

  constructor() {
    this.metaSave = loadMetaSave();

    const canvasRoot = document.getElementById('game-canvas-container')!;
    const uiRoot = document.getElementById('ui-root')!;

    this.renderer = new Renderer25D(canvasRoot);
    this.audio = new AudioSynth();

    this.ui = new UIManager(uiRoot, {
      onStartRun: (champId, bossTime) => this.startRun(champId, bossTime),
      onSelectChampion: (champId) => {
        this.metaSave.selectedChampion = champId;
        saveMetaSave(this.metaSave);
        this.ui.renderLobby(this.metaSave);
      },
      onBuyMetaUpgrade: (upgradeId) => this.buyMetaUpgrade(upgradeId),
      onToggleAimMode: () => this.toggleAimMode(),
      onTogglePause: () => this.togglePause(),
      onToggleMute: () => {
        this.audio.muted = !this.audio.muted;
        return this.audio.muted;
      },
      onChooseModalCard: (idx) => {
        if (this.world) {
          this.world.applyModalChoice(idx);
        }
      },
      onReturnToLobby: () => this.finishAndReturnToLobby(),
      onDebugBoost: () => {
        if (this.world) {
          this.isPaused = false;
          this.world.debugBoostForTesting(this.localPlayerId);
        }
      },
      onDebugSpawnBoss: () => {
        if (this.world) {
          this.isPaused = false;
          this.world.spawnFinalBoss();
        }
      },
    });

    this.bindInputs();
    this.ui.renderLobby(this.metaSave);
    requestAnimationFrame(this.frameLoop);
  }

  private buyMetaUpgrade(id: MetaUpgradeId): void {
    if (!canPurchaseMetaUpgrade(this.metaSave, id)) return;
    const curLvl = this.metaSave.upgrades[id] ?? 0;
    const cost = getMetaUpgradeCost(id, curLvl);
    this.metaSave.gold -= cost;
    this.metaSave.upgrades[id] = curLvl + 1;
    saveMetaSave(this.metaSave);
    this.audio.play('level_up');
    this.ui.renderLobby(this.metaSave);
  }

  private startRun(championId: ChampionId, targetBossTime: number): void {
    this.transport?.disconnect();
    this.transport = new LocalLoopbackTransport(this.localPlayerId);

    this.world = new GameWorld({
      seed: Date.now() & 0xffffffff,
      players: [{ id: this.localPlayerId, name: '幻灵队长', championId }],
      metaSave: this.metaSave,
      targetBossTime,
    });

    this.aimMode = 'auto';
    this.isPaused = false;
    this.runRewardBanked = false;
    this.keysDown.clear();

    this.renderer.rebuildArenaForWorld(this.world);
    this.ui.enterMatchView();
  }

  private finishAndReturnToLobby(): void {
    this.bankRunRewardsIfNeeded();
    this.world = null;
    this.transport?.disconnect();
    this.transport = null;
    this.isPaused = false;
    this.ui.renderLobby(this.metaSave);
  }

  private bankRunRewardsIfNeeded(): void {
    if (!this.world || this.runRewardBanked) return;
    this.runRewardBanked = true;
    const summary = this.world.getSummary();
    this.metaSave.gold += summary.sessionGold;
    this.metaSave.totalRuns += 1;
    if (summary.outcome === 'victory') {
      this.metaSave.victories += 1;
    }
    if (summary.killCount > this.metaSave.bestKills) {
      this.metaSave.bestKills = summary.killCount;
    }
    saveMetaSave(this.metaSave);
  }

  private toggleAimMode(): void {
    this.aimMode = this.aimMode === 'auto' ? 'manual' : 'auto';
  }

  private togglePause(): void {
    if (!this.world) return;
    if (this.world.pendingModals.length > 0 || this.world.outcome !== 'playing') return;
    this.isPaused = !this.isPaused;
  }

  private bindInputs(): void {
    window.addEventListener('keydown', (e) => {
      const code = e.code;
      this.keysDown.add(code);

      if (!this.world) return;

      // Quick card selection 1 / 2 / 3 when modal is open
      if (this.world.pendingModals.length > 0) {
        if (code === 'Digit1' || code === 'Numpad1') this.world.applyModalChoice(0);
        if (code === 'Digit2' || code === 'Numpad2') this.world.applyModalChoice(1);
        if (code === 'Digit3' || code === 'Numpad3') this.world.applyModalChoice(2);
        return;
      }

      if (code === 'KeyC') {
        this.toggleAimMode();
      } else if (code === 'KeyE') {
        this.pendingCastE = true;
      } else if (code === 'KeyR') {
        this.pendingCastR = true;
      } else if (code === 'Space' || code === 'Escape' || code === 'Tab') {
        e.preventDefault();
        this.togglePause();
      }
    });

    window.addEventListener('keyup', (e) => {
      this.keysDown.delete(e.code);
    });

    window.addEventListener('blur', () => {
      this.keysDown.clear();
    });

    window.addEventListener('mousemove', (e) => {
      this.mouseClientX = e.clientX;
      this.mouseClientY = e.clientY;
    });

    window.addEventListener('contextmenu', (e) => {
      if (this.world) {
        e.preventDefault();
        this.toggleAimMode();
      }
    });
  }

  private sampleLocalInput(): void {
    if (!this.transport) return;

    let moveX = 0;
    let moveZ = 0;
    if (this.keysDown.has('KeyW') || this.keysDown.has('ArrowUp')) moveZ -= 1;
    if (this.keysDown.has('KeyS') || this.keysDown.has('ArrowDown')) moveZ += 1;
    if (this.keysDown.has('KeyA') || this.keysDown.has('ArrowLeft')) moveX -= 1;
    if (this.keysDown.has('KeyD') || this.keysDown.has('ArrowRight')) moveX += 1;

    const aimGround = this.renderer.screenToWorldGround(this.mouseClientX, this.mouseClientY);

    this.transport.submitLocalInput({
      moveX,
      moveZ,
      aimMode: this.aimMode,
      aimWorldX: aimGround.x,
      aimWorldZ: aimGround.z,
      castE: this.pendingCastE,
      castR: this.pendingCastR,
    });

    this.pendingCastE = false;
    this.pendingCastR = false;
  }

  private frameLoop = (now: number): void => {
    const rawDt = Math.min(0.1, (now - this.lastFrameTime) / 1000);
    this.lastFrameTime = now;

    if (this.world && this.transport) {
      if (!this.isPaused && this.world.pendingModals.length === 0 && this.world.outcome === 'playing') {
        this.simAccumulator += rawDt;
        while (this.simAccumulator >= this.FIXED_DT) {
          this.sampleLocalInput();
          const tickInputs = this.transport.consumeTickInputs();
          this.world.step(this.FIXED_DT, tickInputs);
          this.simAccumulator -= this.FIXED_DT;
        }
      } else {
        this.pendingCastE = false;
        this.pendingCastR = false;
      }

      if (this.world.outcome !== 'playing') {
        this.bankRunRewardsIfNeeded();
      }

      const fxEvents = this.world.consumeFxEvents();
      this.renderer.ingestFxEvents(
        fxEvents,
        (banner) => this.ui.showBanner(banner),
        (sfx) => this.audio.play(sfx)
      );

      this.renderer.render(this.world, this.localPlayerId, rawDt);
      this.ui.syncHud(this.world, this.localPlayerId, this.isPaused);
    } else {
      this.renderer.render(null, this.localPlayerId, rawDt);
    }

    requestAnimationFrame(this.frameLoop);
  };
}

new AnimaSwarmApp();

import { WorldFxEvent } from '../core/types';

/**
 * Zero-asset Web Audio API synthesizer for arcade Anima Squad sound effects.
 */
export class AudioSynth {
  private ctx: AudioContext | null = null;
  public muted = false;
  private lastHitTime = 0;
  private lastShootTime = 0;
  private expComboPitch = 0;
  private lastExpTime = 0;

  private ensureContext(): AudioContext | null {
    if (this.muted) return null;
    if (!this.ctx) {
      const AudioCtx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
      if (AudioCtx) {
        this.ctx = new AudioCtx();
      }
    }
    if (this.ctx && this.ctx.state === 'suspended') {
      this.ctx.resume().catch(() => {});
    }
    return this.ctx;
  }

  public play(sound: Extract<WorldFxEvent, { type: 'sfx' }>['sound']): void {
    const ctx = this.ensureContext();
    if (!ctx) return;
    const now = ctx.currentTime;

    switch (sound) {
      case 'shoot': {
        if (now - this.lastShootTime < 0.06) return;
        this.lastShootTime = now;
        this.tone(ctx, 'triangle', 520, 220, 0.055, 0.04);
        break;
      }
      case 'hit': {
        if (now - this.lastHitTime < 0.045) return;
        this.lastHitTime = now;
        this.tone(ctx, 'sine', 190, 95, 0.04, 0.035);
        break;
      }
      case 'crit': {
        if (now - this.lastHitTime < 0.045) return;
        this.lastHitTime = now;
        this.tone(ctx, 'sawtooth', 420, 180, 0.06, 0.045);
        break;
      }
      case 'pickup_exp': {
        if (now - this.lastExpTime > 0.5) {
          this.expComboPitch = 0;
        } else {
          this.expComboPitch = Math.min(10, this.expComboPitch + 1);
        }
        this.lastExpTime = now;
        const base = 520 + this.expComboPitch * 42;
        this.tone(ctx, 'sine', base, base * 1.18, 0.05, 0.035);
        break;
      }
      case 'pickup_gold': {
        this.tone(ctx, 'triangle', 880, 1320, 0.08, 0.05);
        break;
      }
      case 'level_up': {
        this.chord(ctx, [523.25, 659.25, 783.99, 1046.5], 0.08, 0.06);
        break;
      }
      case 'evolve': {
        this.chord(ctx, [440, 554.37, 659.25, 880, 1108.73], 0.12, 0.08);
        break;
      }
      case 'skill_e': {
        this.tone(ctx, 'sawtooth', 340, 680, 0.12, 0.06);
        break;
      }
      case 'skill_r': {
        this.tone(ctx, 'sawtooth', 220, 880, 0.24, 0.085);
        break;
      }
      case 'explosion': {
        this.tone(ctx, 'sawtooth', 140, 42, 0.22, 0.09);
        break;
      }
      case 'freeze': {
        this.tone(ctx, 'triangle', 1200, 480, 0.16, 0.06);
        break;
      }
      case 'boss_spawn': {
        this.chord(ctx, [110, 130.81, 164.81, 220], 0.28, 0.1);
        break;
      }
    }
  }

  private tone(
    ctx: AudioContext,
    type: OscillatorType,
    startFreq: number,
    endFreq: number,
    duration: number,
    gainVal: number
  ): void {
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(startFreq, ctx.currentTime);
    osc.frequency.exponentialRampToValueAtTime(Math.max(20, endFreq), ctx.currentTime + duration);

    gain.gain.setValueAtTime(gainVal, ctx.currentTime);
    gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + duration);

    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start();
    osc.stop(ctx.currentTime + duration);
  }

  private chord(ctx: AudioContext, freqs: number[], noteLen: number, gainVal: number): void {
    freqs.forEach((f, idx) => {
      const start = ctx.currentTime + idx * 0.055;
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(f, start);
      gain.gain.setValueAtTime(gainVal, start);
      gain.gain.exponentialRampToValueAtTime(0.001, start + noteLen * 2.2);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(start);
      osc.stop(start + noteLen * 2.2);
    });
  }
}

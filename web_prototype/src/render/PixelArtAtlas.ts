import * as THREE from 'three';
import { ChampionId, EnemyKind } from '../core/types';

export interface SpriteAnimationFrames {
  frames: THREE.Texture[];
  aspect: number;
}

/**
 * 2D Pixel-Art Sprite Atlas Registry for 2.5D Billboard characters & Primordian monsters.
 *
 * 1) Ships with crisp, hand-crafted 16x16 / 20x20 / 28x28 multi-frame pixel-art sprites
 *    with NearestFilter so every champion and monster looks distinct right out of the box.
 * 2) Exposes `loadExternalSpriteSheet()` so external PNG sprite sheets (`public/sprites/*.png`)
 *    can seamlessly override any built-in key later without touching game or renderer logic.
 */
export class PixelArtAtlas {
  private registry = new Map<string, SpriteAnimationFrames>();
  private textureLoader = new THREE.TextureLoader();

  constructor() {
    this.buildProceduralPixelSprites();
  }

  public getFrames(key: ChampionId | EnemyKind | 'boss_p2'): SpriteAnimationFrames {
    return this.registry.get(key) ?? this.registry.get('swarmling')!;
  }

  /**
   * Plug-in entry point for custom PNG sprite sheets (horizontal strip of `frameCount` frames).
   */
  public async loadExternalSpriteSheet(
    key: string,
    imageUrl: string,
    frameCount: number
  ): Promise<void> {
    const baseTex = await this.textureLoader.loadAsync(imageUrl);
    baseTex.magFilter = THREE.NearestFilter;
    baseTex.minFilter = THREE.NearestFilter;
    baseTex.colorSpace = THREE.SRGBColorSpace;

    const frames: THREE.Texture[] = [];
    for (let i = 0; i < frameCount; i++) {
      const clone = baseTex.clone();
      clone.needsUpdate = true;
      clone.repeat.set(1 / frameCount, 1);
      clone.offset.set(i / frameCount, 0);
      frames.push(clone);
    }

    const img = baseTex.image as { width?: number; height?: number };
    const fw = (img.width ?? 64) / frameCount;
    const fh = img.height ?? 64;
    this.registry.set(key, { frames, aspect: fw / fh });
  }

  private buildProceduralPixelSprites(): void {
    // 1. Battle Cat Jinx (16x18, 2 run/idle frames: cat-ear visor, twin neon braids, minigun)
    const jinxPalette: Record<string, string> = {
      O: '#151024',
      P: '#ff4fd8',
      B: '#3bf0ff',
      S: '#ffe0cc',
      D: '#2c2547',
      W: '#ffffff',
      Y: '#ffe066',
    };
    const jinxF1 = [
      '....PP....PP....',
      '...POOP..POOP...',
      '...PBBOOOOOBBP..',
      '..POSSSSSSSSOP..',
      '..POSBOSSSBSOP..',
      '..PBSSSSSSSSBP..',
      '..BB.OOOOOO.BB..',
      '.BB..ODPPDO..BB.',
      '.B...ODYYDO...B.',
      '.....ODDDDOOOOO.',
      '....OODDDDOPBBBO',
      '....O.DDDD.OOOOO',
      '......OPPO......',
      '.....OP..PO.....',
      '....OO....OO....',
      '....PP....PP....',
    ];
    const jinxF2 = [
      '....PP....PP....',
      '...POOP..POOP...',
      '...PBBOOOOOBBP..',
      '..POSSSSSSSSOP..',
      '..POSBOSSSBSOP..',
      '..PBSSSSSSSSBP..',
      '.BB..OOOOOO..BB.',
      '.B...ODPPDO...B.',
      '.....ODYYDOOOOO.',
      '....OODDDDOPBBBO',
      '....O.DDDD.OOOOO',
      '......OPPO......',
      '....OOP..POO....',
      '...OO......OO...',
      '...PP......PP...',
      '................',
    ];
    this.registerGridFrames('jinx', [jinxF1, jinxF2], jinxPalette);

    // 2. Battle Bunny Riven (18x18: tall white bunny ears, mint visor, giant glowing runic blade)
    const rivenPalette: Record<string, string> = {
      O: '#121824',
      W: '#f4f8ff',
      P: '#ff6fae',
      G: '#38f2af',
      S: '#ffe2cf',
      D: '#253047',
      C: '#a8ffdf',
    };
    const rivenF1 = [
      '...WW....WW.......',
      '...WPW..WPW....GG.',
      '...WWWWWWWW...GCOG',
      '..OWWWWWWWWO..GCOG',
      '..OWSSSSSSWO.GCCOG',
      '..OSSGSSSGSO.GCOG.',
      '...OSSSSSSO.GCCO..',
      '....ODGGDO..GCO...',
      '...OODDDDDOOOO....',
      '...O.DDDDDD.O.....',
      '.....ODGGDO.......',
      '....OOD..DOO......',
      '...OO......OO.....',
      '...GG......GG.....',
      '..................',
    ];
    const rivenF2 = [
      '....WW....WW......',
      '....WPW..WPW....GG',
      '...WWWWWWWW...GCOG',
      '..OWWWWWWWWO..GCOG',
      '..OWSSSSSSWO.GCCOG',
      '..OSSGSSSGSO.GCOG.',
      '...OSSSSSSO..GCO..',
      '....ODGGDO..OO....',
      '...OODDDDDOOO.....',
      '...O.DDDDDD.......',
      '.....ODGGDO.......',
      '.....OD..DO.......',
      '....OO....OO......',
      '....GG....GG......',
      '..................',
    ];
    this.registerGridFrames('riven', [rivenF1, rivenF2], rivenPalette);

    // 3. Battle Lion Leona (18x18: golden solar crest, heavy plate armor, radiant tower shield)
    const leonaPalette: Record<string, string> = {
      O: '#1b140c',
      Y: '#ffc845',
      L: '#fff3b0',
      R: '#ff6b35',
      S: '#ffd9be',
      A: '#4a3f55',
    };
    const leonaF1 = [
      '....YYYYYYYY......',
      '...YLLLLLLLLY.....',
      '..YOROOOOOORYO....',
      '..YOSSSSSSSSOY.YYY',
      '...OSROSSRSO..YLLY',
      '...OSSSSSSSSO.YLYY',
      '..OOYYYYYYYYOOYLLY',
      '.OOAYYLLLLYYAOYLLY',
      '.O.AYYYYYYYYAOYLLY',
      '...OAAAAAAAAO..YY.',
      '....OYY..YYO......',
      '...OOY....YOO.....',
      '...YY......YY.....',
      '..................',
    ];
    const leonaF2 = [
      '....YYYYYYYY......',
      '...YLLLLLLLLY.....',
      '..YOROOOOOORYO....',
      '..YOSSSSSSSSOY.YYY',
      '...OSROSSRSO..YLLY',
      '...OSSSSSSSSO.YLYY',
      '..OOYYYYYYYYOOYLLY',
      '.OOAYYLLLLYYAOYLLY',
      '...AYYYYYYYYAO.YY.',
      '...OAAAAAAAAO.....',
      '....OOY..YOO......',
      '.....OY..YO.......',
      '....YY....YY......',
      '..................',
    ];
    this.registerGridFrames('leona', [leonaF1, leonaF2], leonaPalette);

    // 4. Primordian Swarmling (14x12: abyssal bioluminescent void mite)
    const swarmPalette: Record<string, string> = {
      O: '#140b29',
      V: '#7b2cbf',
      M: '#c77dff',
      E: '#ff2a85',
      C: '#48cae4',
    };
    const swarmF1 = [
      '....OOOOOO....',
      '..OOVMMMMVOO..',
      '.OVMMCCCCMMVO.',
      '.OVVEOOOEVVVO.',
      'OOVVVVVVVVVVOO',
      'O.OVVOOOOOVVO.',
      '..OO.O..O.OO..',
      '.O...O..O...O.',
    ];
    const swarmF2 = [
      '..............',
      '....OOOOOO....',
      '..OOVMMMMVOO..',
      '.OVMMCCCCMMVO.',
      '.OVVEOOOEVVVO.',
      'OOVVVVVVVVVVOO',
      '.OO.VO..OV.OO.',
      'O...O....O...O',
    ];
    this.registerGridFrames('swarmling', [swarmF1, swarmF2], swarmPalette);

    // 5. Primordian Shellback (16x14: armored abyssal crab tank)
    const shellPalette: Record<string, string> = {
      O: '#101828',
      T: '#2ec4b6',
      B: '#3a0ca3',
      P: '#7209b7',
      E: '#ffbe0b',
    };
    const shellF1 = [
      '....TTTTTTTT....',
      '..TTPPPPPPPPTT..',
      '.TPPPBBBBBBPPPT.',
      'TPPBBOOOOOOBBPPT',
      'OPBBEOOOOOOEBBPO',
      'OPBBBBBBBBBBBBPO',
      'OOPPBBBBBBBBPPOO',
      'TT.OO..OO..OO.TT',
      'T..O...OO...O..T',
    ];
    const shellF2 = [
      '....TTTTTTTT....',
      '..TTPPPPPPPPTT..',
      '.TPPPBBBBBBPPPT.',
      'TPPBBOOOOOOBBPPT',
      'OPBBEOOOOOOEBBPO',
      'OPBBBBBBBBBBBBPO',
      '.OPPBBBBBBBBPPO.',
      '.TTOO..OO..OOTT.',
      '..O....OO....O..',
    ];
    this.registerGridFrames('shellback', [shellF1, shellF2], shellPalette);

    // 6. Deep-Sea Spitter (14x15: glowing crimson angler-spitter)
    const spitterPalette: Record<string, string> = {
      O: '#1a0b1e',
      R: '#ff2a6d',
      P: '#9d4edd',
      Y: '#ffee55',
      C: '#05d9e8',
    };
    const spitterF1 = [
      '......YY......',
      '.....YOO......',
      '...OOPPPPOO...',
      '..OPPRRRRPPPO.',
      '.OPPRYOOYRPPO.',
      '.OPPRROORRPPO.',
      '..OPPRCCRPPO..',
      '...OOPPPPOO...',
      '..OO.O..O.OO..',
      '.CC..CC..CC...',
    ];
    const spitterF2 = [
      '.....YY.......',
      '....YOO.......',
      '...OOPPPPOO...',
      '..OPPRRRRPPPO.',
      '.OPPRYOOYRPPO.',
      '.OPPRROORRPPO.',
      '..OPPRRRRPPO..',
      '...OOPPPPOO...',
      '...O.O..O.O...',
      '..CC..CC..CC..',
    ];
    this.registerGridFrames('spitter', [spitterF1, spitterF2], spitterPalette);

    // 7. Elite Abyssal Warlord (18x18: golden crown horns, heavy bio-carapace, glowing claws)
    const elitePalette: Record<string, string> = {
      O: '#160924',
      Y: '#ffd166',
      P: '#7209b7',
      M: '#b5179e',
      R: '#ff2a55',
      C: '#4cc9f0',
    };
    const eliteF1 = [
      '..YY..........YY..',
      '..YOO..YYYY..OOY..',
      '...OOPPMMMMPPOO...',
      '..OPPMMCCCCMMPO...',
      '.OPPMMRROORRMMPPO.',
      'RYPPMMMMMMMMMMPPYR',
      'ROOPPPPPPPPPPPPOOR',
      'R.OPPMMYYYYMMPPO.R',
      '..OPPPPPPPPPPPPO..',
      '...OOPP....PPOO...',
      '..OOYY......YYOO..',
      '..YYY........YYY..',
    ];
    const eliteF2 = [
      '...YY........YY...',
      '..YOO..YYYY..OOY..',
      '...OOPPMMMMPPOO...',
      '..OPPMMCCCCMMPO...',
      '.OPPMMRROORRMMPPO.',
      'RYPPMMMMMMMMMMPPYR',
      '.OOPPPPPPPPPPPPOO.',
      'R.OPPMMYYYYMMPPO.R',
      '..OPPPPPPPPPPPPO..',
      '....OPP....PPO....',
      '...OOYY....YYOO...',
      '...YYY......YYY...',
    ];
    this.registerGridFrames('elite_bruiser', [eliteF1, eliteF2], elitePalette);

    // 8. Final Boss: Primordian Aatrox Sovereign (22x20: abyssal wings, shark-helm, colossal darkin blade)
    const bossP1Palette: Record<string, string> = {
      O: '#12061c',
      V: '#5a189a',
      M: '#9d4edd',
      R: '#ff2a55',
      C: '#00f5d4',
      Y: '#ffd166',
    };
    const bossP2Palette: Record<string, string> = {
      O: '#1f0312',
      V: '#9b0032',
      M: '#ff2a55',
      R: '#ffee55',
      C: '#ff7b00',
      Y: '#ffffff',
    };
    const bossF1 = [
      'RR....YY......YY....RR',
      'RVO...YOO....OOY...OVR',
      'RVVO..OVMMMMMMVO..OVVR',
      'RVVVOOVMMCCCCMMVOOVVVR',
      '.RVVVOMMRROORRMVOVVVR.',
      '.ORVVVMMMMMMMMMMVVVRO.',
      '..OOVVVVVYYYYVVVVVOO..',
      '....OVVVVYYYYVVVVO..CC',
      '...OOVVVVVVVVVVVVOOCCC',
      '...O.VVVVOOOOOVVV.OCC.',
      '.....OVVO....OVVO.CC..',
      '....OOVO......OVOO....',
      '...RRRR........RRRR...',
    ];
    const bossF2 = [
      '.RR...YY......YY...RR.',
      'RVO...YOO....OOY...OVR',
      'RVVO..OVMMMMMMVO..OVVR',
      'RVVVOOVMMCCCCMMVOOVVVR',
      'RVVVVOMMRROORRMVOVVVVR',
      '.ORVVVMMMMMMMMMMVVVRO.',
      '..OOVVVVVYYYYVVVVVOOCC',
      '....OVVVVYYYYVVVVO.CCC',
      '...OOVVVVVVVVVVVVOCC..',
      '.....VVVVOOOOOVVV.C...',
      '....OOVVO....OVVOO....',
      '...OOVO........OVOO...',
      '...RRRR........RRRR...',
    ];
    this.registerGridFrames('boss_sovereign', [bossF1, bossF2], bossP1Palette);
    this.registerGridFrames('boss_p2', [bossF1, bossF2], bossP2Palette);
  }

  private registerGridFrames(
    key: string,
    grids: string[][],
    palette: Record<string, string>
  ): void {
    const h = grids[0].length;
    const w = grids[0][0].length;
    const scale = 8; // Render crisp upscaled texels + NearestFilter

    const frames = grids.map((grid) => {
      const canvas = document.createElement('canvas');
      canvas.width = w * scale;
      canvas.height = h * scale;
      const ctx = canvas.getContext('2d')!;
      ctx.clearRect(0, 0, canvas.width, canvas.height);

      for (let row = 0; row < h; row++) {
        const line = grid[row];
        for (let col = 0; col < w; col++) {
          const ch = line[col];
          if (ch === '.' || !palette[ch]) continue;
          ctx.fillStyle = palette[ch];
          ctx.fillRect(col * scale, row * scale, scale, scale);
        }
      }

      const tex = new THREE.CanvasTexture(canvas);
      tex.magFilter = THREE.NearestFilter;
      tex.minFilter = THREE.NearestFilter;
      tex.colorSpace = THREE.SRGBColorSpace;
      tex.needsUpdate = true;
      return tex;
    });

    this.registry.set(key, { frames, aspect: w / h });
  }
}

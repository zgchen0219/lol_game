import * as THREE from 'three';
import { GameWorld, WORLD_HALF_SIZE } from '../core/GameWorld';
import {
  EnemyState,
  GroundZoneState,
  PickupState,
  PlayerId,
  PlayerState,
  ProjectileState,
  WorldFxEvent,
} from '../core/types';
import { PixelArtAtlas } from './PixelArtAtlas';

interface BillboardEntityVisual {
  root: THREE.Group;
  spriteMesh: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshBasicMaterial>;
  shadowMesh: THREE.Mesh<THREE.CircleGeometry, THREE.MeshBasicMaterial>;
  shieldSphere?: THREE.Mesh<THREE.SphereGeometry, THREE.MeshBasicMaterial>;
  hpBarBg?: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshBasicMaterial>;
  hpBarFill?: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshBasicMaterial>;
  slicerBlades?: THREE.Mesh[];
}

interface ZoneVisual {
  root: THREE.Group;
  outerMesh: THREE.Mesh;
  fillMesh?: THREE.Mesh;
  pillarMesh?: THREE.Mesh;
  kind: GroundZoneState['kind'];
}

interface TransientMeshFx {
  mesh: THREE.Object3D;
  age: number;
  duration: number;
  onUpdate: (t: number, dt: number) => void;
}

interface FloatingTextItem {
  el: HTMLDivElement;
  x: number;
  y: number;
  z: number;
  vy: number;
  age: number;
  duration: number;
}

export class Renderer25D {
  private container: HTMLElement;
  private floatingLayer: HTMLDivElement;
  private scene: THREE.Scene;
  private camera: THREE.PerspectiveCamera;
  private renderer: THREE.WebGLRenderer;
  private raycaster = new THREE.Raycaster();
  private groundPlane = new THREE.Plane(new THREE.Vector3(0, 1, 0), 0);

  readonly atlas: PixelArtAtlas;

  private arenaGroup = new THREE.Group();
  private playerVisuals = new Map<PlayerId, BillboardEntityVisual>();
  private enemyVisuals = new Map<number, BillboardEntityVisual>();
  private projVisuals = new Map<number, THREE.Mesh>();
  private pickupVisuals = new Map<number, THREE.Mesh>();
  private zoneVisuals = new Map<number, ZoneVisual>();

  private aimReticle: THREE.Group;
  private playerAimArrow: THREE.Mesh;
  private transientFx: TransientMeshFx[] = [];
  private floatingTexts: FloatingTextItem[] = [];

  private shakeTimer = 0;
  private shakeIntensity = 0;
  private camFocusX = 0;
  private camFocusZ = 0;

  // Shared geometries for high FPS when hundreds of entities are active
  private unitPlaneGeo = new THREE.PlaneGeometry(1, 1);
  private shadowCircleGeo = new THREE.CircleGeometry(1, 20);
  private sphereGeo = new THREE.SphereGeometry(1, 12, 10);
  private boxGeo = new THREE.BoxGeometry(1, 1, 1);
  private octaGeo = new THREE.OctahedronGeometry(1, 0);

  constructor(container: HTMLElement) {
    this.container = container;
    this.atlas = new PixelArtAtlas();

    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(0x0b0e1a);
    this.scene.fog = new THREE.FogExp2(0x0b0e1a, 0.014);

    // Classic League of Legends / Swarm ~53° angled 2.5D camera
    this.camera = new THREE.PerspectiveCamera(
      42,
      window.innerWidth / window.innerHeight,
      0.5,
      140
    );
    this.camera.position.set(0, 23, 17.5);
    this.camera.lookAt(0, 0, 0);

    this.renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    this.renderer.setSize(window.innerWidth, window.innerHeight);
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;
    this.container.appendChild(this.renderer.domElement);

    // Floating crisp damage numbers overlay
    this.floatingLayer = document.createElement('div');
    this.floatingLayer.className = 'floating-damage-layer';
    this.container.appendChild(this.floatingLayer);

    this.setupLights();
    this.scene.add(this.arenaGroup);
    this.aimReticle = this.createAimReticle();
    this.scene.add(this.aimReticle);
    this.playerAimArrow = this.createDirectionArrow();
    this.scene.add(this.playerAimArrow);

    window.addEventListener('resize', this.handleResize);
  }

  private handleResize = (): void => {
    this.camera.aspect = window.innerWidth / window.innerHeight;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(window.innerWidth, window.innerHeight);
  };

  private setupLights(): void {
    const ambient = new THREE.AmbientLight(0x9bb2ff, 1.15);
    this.scene.add(ambient);

    const dirLight = new THREE.DirectionalLight(0xeef6ff, 1.3);
    dirLight.position.set(14, 28, 18);
    this.scene.add(dirLight);

    const rimLight = new THREE.DirectionalLight(0xff4fd8, 0.45);
    rimLight.position.set(-18, 12, -16);
    this.scene.add(rimLight);
  }

  private createAimReticle(): THREE.Group {
    const g = new THREE.Group();
    const ringGeo = new THREE.RingGeometry(0.45, 0.58, 24);
    ringGeo.rotateX(-Math.PI / 2);
    const mat = new THREE.MeshBasicMaterial({
      color: 0x3bf0ff,
      transparent: true,
      opacity: 0.85,
      side: THREE.DoubleSide,
    });
    g.add(new THREE.Mesh(ringGeo, mat));

    const dotGeo = new THREE.CircleGeometry(0.14, 12);
    dotGeo.rotateX(-Math.PI / 2);
    g.add(new THREE.Mesh(dotGeo, mat));
    g.position.y = 0.04;
    return g;
  }

  private createDirectionArrow(): THREE.Mesh {
    const shape = new THREE.Shape();
    shape.moveTo(0.65, 0);
    shape.lineTo(-0.2, 0.32);
    shape.lineTo(-0.05, 0);
    shape.lineTo(-0.2, -0.32);
    shape.closePath();

    const geo = new THREE.ShapeGeometry(shape);
    geo.rotateX(-Math.PI / 2);
    const mat = new THREE.MeshBasicMaterial({
      color: 0x38f2af,
      transparent: true,
      opacity: 0.75,
      side: THREE.DoubleSide,
    });
    const mesh = new THREE.Mesh(geo, mat);
    mesh.position.y = 0.04;
    return mesh;
  }

  /**
   * Projects mouse viewport coordinates onto the 3D XZ ground plane (Y = 0)
   * for pixel-accurate manual aiming in 2.5D space.
   */
  public screenToWorldGround(clientX: number, clientY: number): { x: number; z: number } {
    const ndc = new THREE.Vector2(
      (clientX / window.innerWidth) * 2 - 1,
      -(clientY / window.innerHeight) * 2 + 1
    );
    this.raycaster.setFromCamera(ndc, this.camera);
    const hit = new THREE.Vector3();
    if (this.raycaster.ray.intersectPlane(this.groundPlane, hit)) {
      return { x: hit.x, z: hit.z };
    }
    return { x: this.camFocusX, z: this.camFocusZ };
  }

  public rebuildArenaForWorld(world: GameWorld): void {
    this.clearDynamicVisuals();
    while (this.arenaGroup.children.length > 0) {
      this.arenaGroup.remove(this.arenaGroup.children[0]);
    }

    const arenaSpan = WORLD_HALF_SIZE * 2;

    // Textured sci-fi Anima Squad warehouse floor tile canvas
    const tileCanvas = document.createElement('canvas');
    tileCanvas.width = 128;
    tileCanvas.height = 128;
    const ctx = tileCanvas.getContext('2d')!;
    ctx.fillStyle = '#12182b';
    ctx.fillRect(0, 0, 128, 128);
    ctx.fillStyle = '#161e36';
    ctx.fillRect(4, 4, 56, 56);
    ctx.fillRect(68, 68, 56, 56);
    ctx.strokeStyle = '#233056';
    ctx.lineWidth = 2;
    ctx.strokeRect(0, 0, 128, 128);
    ctx.fillStyle = '#2d4275';
    ctx.fillRect(62, 62, 4, 4);

    const floorTex = new THREE.CanvasTexture(tileCanvas);
    floorTex.wrapS = THREE.RepeatWrapping;
    floorTex.wrapT = THREE.RepeatWrapping;
    floorTex.repeat.set(arenaSpan / 4, arenaSpan / 4);
    floorTex.magFilter = THREE.NearestFilter;
    floorTex.colorSpace = THREE.SRGBColorSpace;

    const floorGeo = new THREE.PlaneGeometry(arenaSpan, arenaSpan);
    floorGeo.rotateX(-Math.PI / 2);
    const floorMat = new THREE.MeshStandardMaterial({
      map: floorTex,
      roughness: 0.85,
      metalness: 0.15,
    });
    this.arenaGroup.add(new THREE.Mesh(floorGeo, floorMat));

    // Glowing holographic perimeter barrier
    const borderGeo = new THREE.EdgesGeometry(new THREE.BoxGeometry(arenaSpan, 1.8, arenaSpan));
    const borderMat = new THREE.LineBasicMaterial({ color: 0x3bf0ff, transparent: true, opacity: 0.45 });
    const borderLines = new THREE.LineSegments(borderGeo, borderMat);
    borderLines.position.y = 0.9;
    this.arenaGroup.add(borderLines);

    // Center Anima Squad emblem decal
    const centerRingGeo = new THREE.RingGeometry(3.6, 3.9, 36);
    centerRingGeo.rotateX(-Math.PI / 2);
    const centerRing = new THREE.Mesh(
      centerRingGeo,
      new THREE.MeshBasicMaterial({ color: 0x2c4270, transparent: true, opacity: 0.55 })
    );
    centerRing.position.y = 0.015;
    this.arenaGroup.add(centerRing);

    // 3D Warehouse Obstacles (crates, pillars, holographic terminals)
    for (const obs of world.obstacles) {
      const group = new THREE.Group();
      group.position.set(obs.x, 0, obs.z);

      const bodyColor =
        obs.theme === 'crate' ? 0x22304f : obs.theme === 'pillar' ? 0x28254b : 0x1d3b49;
      const accentColor =
        obs.theme === 'crate' ? 0xff9f1c : obs.theme === 'pillar' ? 0xff4fd8 : 0x38f2af;

      const bodyGeo = new THREE.BoxGeometry(obs.halfW * 2, obs.height, obs.halfD * 2);
      const bodyMat = new THREE.MeshStandardMaterial({
        color: bodyColor,
        roughness: 0.65,
        metalness: 0.35,
      });
      const bodyMesh = new THREE.Mesh(bodyGeo, bodyMat);
      bodyMesh.position.y = obs.height * 0.5;
      group.add(bodyMesh);

      // Neon top trim so players clearly perceive 3D obstacle bounds in top-down view
      const trimGeo = new THREE.EdgesGeometry(bodyGeo);
      const trimLines = new THREE.LineSegments(
        trimGeo,
        new THREE.LineBasicMaterial({ color: accentColor, transparent: true, opacity: 0.7 })
      );
      trimLines.position.y = obs.height * 0.5;
      group.add(trimLines);

      this.arenaGroup.add(group);
    }
  }

  private clearDynamicVisuals(): void {
    for (const v of this.playerVisuals.values()) this.scene.remove(v.root);
    this.playerVisuals.clear();

    for (const v of this.enemyVisuals.values()) this.scene.remove(v.root);
    this.enemyVisuals.clear();

    for (const m of this.projVisuals.values()) this.scene.remove(m);
    this.projVisuals.clear();

    for (const m of this.pickupVisuals.values()) this.scene.remove(m);
    this.pickupVisuals.clear();

    for (const z of this.zoneVisuals.values()) this.scene.remove(z.root);
    this.zoneVisuals.clear();

    for (const fx of this.transientFx) this.scene.remove(fx.mesh);
    this.transientFx.length = 0;

    for (const ft of this.floatingTexts) ft.el.remove();
    this.floatingTexts.length = 0;
  }

  public ingestFxEvents(
    events: WorldFxEvent[],
    onBanner: (ev: Extract<WorldFxEvent, { type: 'banner' }>) => void,
    onSfx: (sound: Extract<WorldFxEvent, { type: 'sfx' }>['sound']) => void
  ): void {
    for (const ev of events) {
      switch (ev.type) {
        case 'banner':
          onBanner(ev);
          break;
        case 'sfx':
          onSfx(ev.sound);
          break;
        case 'screen_shake':
          this.shakeIntensity = Math.max(this.shakeIntensity, ev.intensity);
          this.shakeTimer = Math.max(this.shakeTimer, ev.duration);
          break;
        case 'damage_text':
          this.spawnFloatingText(ev);
          break;
        case 'ring_pulse':
          this.spawnRingPulse(ev.x, ev.z, ev.radius, ev.color, ev.duration);
          break;
        case 'slash_arc':
          this.spawnSlashArc(ev.x, ev.z, ev.angle, ev.arc, ev.radius, ev.color);
          break;
        case 'chain_lightning':
          this.spawnChainLightning(ev.points, ev.color);
          break;
        case 'particles':
          this.spawnParticleBurst(ev.x, ev.y, ev.z, ev.color, ev.count, ev.speed);
          break;
      }
    }
  }

  public render(world: GameWorld | null, localPlayerId: PlayerId, dt: number): void {
    if (!world) {
      this.renderer.render(this.scene, this.camera);
      return;
    }

    const localPlayer = world.getLocalPlayer(localPlayerId);
    this.updateCamera(world, localPlayer, dt);

    this.syncPlayers(world);
    this.syncEnemies(world);
    this.syncZones(world);
    this.syncProjectiles(world);
    this.syncPickups(world);
    this.updateAimIndicators(localPlayer);
    this.updateTransientFx(dt);
    this.updateFloatingTexts(dt);

    this.renderer.render(this.scene, this.camera);
  }

  private updateCamera(world: GameWorld, player: PlayerState, dt: number): void {
    const smooth = 1 - Math.exp(-10 * dt);
    this.camFocusX += (player.x - this.camFocusX) * smooth;
    this.camFocusZ += (player.z - this.camFocusZ) * smooth;

    const bossZoom = world.bossSpawned ? 1.12 : 1.0;
    let shakeX = 0;
    let shakeZ = 0;
    if (this.shakeTimer > 0) {
      this.shakeTimer -= dt;
      shakeX = (Math.random() - 0.5) * 2 * this.shakeIntensity;
      shakeZ = (Math.random() - 0.5) * 2 * this.shakeIntensity;
      if (this.shakeTimer <= 0) this.shakeIntensity = 0;
    }

    this.camera.position.set(
      this.camFocusX + shakeX,
      22.5 * bossZoom,
      this.camFocusZ + 17.2 * bossZoom + shakeZ
    );
    this.camera.lookAt(this.camFocusX, 0, this.camFocusZ);
  }

  private updateAimIndicators(player: PlayerState): void {
    if (player.dead) {
      this.aimReticle.visible = false;
      this.playerAimArrow.visible = false;
      return;
    }

    const angle = Math.atan2(player.facingZ, player.facingX);
    this.playerAimArrow.visible = true;
    this.playerAimArrow.position.set(
      player.x + Math.cos(angle) * 1.35,
      0.04,
      player.z + Math.sin(angle) * 1.35
    );
    this.playerAimArrow.rotation.y = -angle;

    if (player.aimMode === 'manual') {
      this.aimReticle.visible = true;
      this.aimReticle.position.set(player.aimX, 0.05, player.aimZ);
    } else {
      this.aimReticle.visible = false;
    }
  }

  private syncPlayers(world: GameWorld): void {
    const activeIds = new Set<PlayerId>();

    for (const p of world.players) {
      activeIds.add(p.id);
      let vis = this.playerVisuals.get(p.id);
      if (!vis) {
        vis = this.createPlayerVisual(p);
        this.playerVisuals.set(p.id, vis);
        this.scene.add(vis.root);
      }

      const spriteSet = this.atlas.getFrames(p.championId);
      const frameIdx = Math.floor(p.animTime) % spriteSet.frames.length;
      vis.spriteMesh.material.map = spriteSet.frames[frameIdx];

      // Hurt flash / Riven R glow / Dead dim
      if (p.dead) {
        vis.spriteMesh.material.color.setHex(0x555566);
      } else if (p.hurtFlash > 0.2) {
        vis.spriteMesh.material.color.setHex(0xff7788);
      } else if (p.ultBuffTimer > 0) {
        vis.spriteMesh.material.color.setHex(0xb8ffe8);
      } else {
        vis.spriteMesh.material.color.setHex(0xffffff);
      }

      const scaleH = p.ultBuffTimer > 0 ? 2.45 : 2.15;
      const scaleW = scaleH * spriteSet.aspect;
      const flipSign = p.facingX < -0.05 ? -1 : 1;

      vis.root.position.set(p.x, 0, p.z);
      vis.spriteMesh.position.y = scaleH * 0.48 + p.y;
      vis.spriteMesh.scale.set(scaleW * flipSign, scaleH, 1);
      vis.spriteMesh.quaternion.copy(this.camera.quaternion);

      // Ground shadow shrinks slightly when jumping in 2.5D Y axis
      const shadowScale = Math.max(0.45, 0.95 - p.y * 0.14);
      vis.shadowMesh.scale.set(shadowScale, shadowScale * 0.75, 1);

      // Shield / Iceblast Armor translucent 3D bubble
      if (vis.shieldSphere) {
        if (!p.dead && (p.shield > 2 || p.iceArmorReady)) {
          vis.shieldSphere.visible = true;
          vis.shieldSphere.position.y = 1.0 + p.y;
          vis.shieldSphere.material.color.setHex(p.iceArmorReady ? 0x72efdd : 0x38f2af);
          vis.shieldSphere.material.opacity = p.iceArmorReady ? 0.32 : 0.22;
        } else {
          vis.shieldSphere.visible = false;
        }
      }

      // Sync Cyclonic Slicers orbiting 3D blades
      const slicerSlot = p.weapons.find((w) => w.id === 'cyclonic_slicers');
      if (slicerSlot && !p.dead) {
        const bladeCount = (slicerSlot.evolved ? 6 : 2 + Math.floor(slicerSlot.level / 2)) + p.stats.extraProjectiles;
        const orbitRadius = (slicerSlot.evolved ? 3.5 : 2.6) * p.stats.areaMul;
        if (!vis.slicerBlades) vis.slicerBlades = [];
        while (vis.slicerBlades.length < bladeCount) {
          const bladeGeo = new THREE.RingGeometry(0.22, 0.62, 6);
          bladeGeo.rotateX(-Math.PI / 2);
          const bladeMat = new THREE.MeshBasicMaterial({
            color: 0x7bf1a8,
            side: THREE.DoubleSide,
            transparent: true,
            opacity: 0.9,
          });
          const m = new THREE.Mesh(bladeGeo, bladeMat);
          vis.root.add(m);
          vis.slicerBlades.push(m);
        }
        vis.slicerBlades.forEach((mesh, idx) => {
          if (idx >= bladeCount) {
            mesh.visible = false;
            return;
          }
          mesh.visible = true;
          const a = slicerSlot.orbitAngle + (idx / bladeCount) * Math.PI * 2;
          mesh.position.set(Math.cos(a) * orbitRadius, 0.55, Math.sin(a) * orbitRadius);
          mesh.rotation.z = slicerSlot.orbitAngle * 3;
          const bScale = (slicerSlot.evolved ? 1.35 : 1.0) * p.stats.areaMul;
          mesh.scale.setScalar(bScale);
          (mesh.material as THREE.MeshBasicMaterial).color.setHex(
            slicerSlot.evolved ? 0x3bf0ff : 0x7bf1a8
          );
        });
      } else if (vis.slicerBlades) {
        vis.slicerBlades.forEach((m) => (m.visible = false));
      }
    }

    for (const [id, vis] of this.playerVisuals.entries()) {
      if (!activeIds.has(id)) {
        this.scene.remove(vis.root);
        this.playerVisuals.delete(id);
      }
    }
  }

  private createPlayerVisual(p: PlayerState): BillboardEntityVisual {
    const root = new THREE.Group();

    const shadowMat = new THREE.MeshBasicMaterial({
      color: 0x05070e,
      transparent: true,
      opacity: 0.55,
    });
    const shadowMesh = new THREE.Mesh(this.shadowCircleGeo, shadowMat);
    shadowMesh.rotation.x = -Math.PI / 2;
    shadowMesh.position.y = 0.02;
    root.add(shadowMesh);

    const spriteSet = this.atlas.getFrames(p.championId);
    const spriteMat = new THREE.MeshBasicMaterial({
      map: spriteSet.frames[0],
      transparent: true,
      alphaTest: 0.1,
      side: THREE.DoubleSide,
    });
    const spriteMesh = new THREE.Mesh(this.unitPlaneGeo, spriteMat);
    root.add(spriteMesh);

    const shieldMat = new THREE.MeshBasicMaterial({
      color: 0x38f2af,
      transparent: true,
      opacity: 0.22,
      wireframe: false,
    });
    const shieldSphere = new THREE.Mesh(this.sphereGeo, shieldMat);
    shieldSphere.scale.setScalar(1.25);
    shieldSphere.visible = false;
    root.add(shieldSphere);

    return { root, spriteMesh, shadowMesh, shieldSphere };
  }

  private syncEnemies(world: GameWorld): void {
    const activeIds = new Set<number>();

    for (const e of world.enemies) {
      activeIds.add(e.id);
      let vis = this.enemyVisuals.get(e.id);
      if (!vis) {
        vis = this.createEnemyVisual(e);
        this.enemyVisuals.set(e.id, vis);
        this.scene.add(vis.root);
      }

      const atlasKey = e.isBoss && e.bossPhase === 2 ? 'boss_p2' : e.kind;
      const spriteSet = this.atlas.getFrames(atlasKey);
      const animRate = e.freezeTimer > 0 || e.stunTimer > 0 ? 0 : 6;
      const frameIdx = Math.floor((world.elapsedTime + e.animSeed) * animRate) % spriteSet.frames.length;
      vis.spriteMesh.material.map = spriteSet.frames[frameIdx];

      if (e.hurtFlash > 0.2) {
        vis.spriteMesh.material.color.setHex(0xffffff);
        vis.spriteMesh.scale.multiplyScalar(1.04);
      } else if (e.freezeTimer > 0) {
        vis.spriteMesh.material.color.setHex(0x64dfdf);
      } else if (e.stunTimer > 0) {
        vis.spriteMesh.material.color.setHex(0xffe066);
      } else {
        vis.spriteMesh.material.color.setHex(0xffffff);
      }

      const baseH = e.isBoss ? 4.8 : e.isElite ? 3.2 : e.radius * 2.35;
      const baseW = baseH * spriteSet.aspect;
      const flip = e.vx < -0.05 ? -1 : 1;

      vis.root.position.set(e.x, 0, e.z);
      vis.spriteMesh.position.y = baseH * 0.46;
      vis.spriteMesh.scale.set(baseW * flip, baseH, 1);
      vis.spriteMesh.quaternion.copy(this.camera.quaternion);

      if (vis.hpBarBg && vis.hpBarFill) {
        const showBar = e.isElite || e.hp < e.maxHp;
        vis.hpBarBg.visible = showBar && !e.isBoss;
        vis.hpBarFill.visible = showBar && !e.isBoss;
        if (vis.hpBarBg.visible) {
          const ratio = Math.max(0.01, e.hp / e.maxHp);
          const barW = e.isElite ? 2.4 : 1.25;
          vis.hpBarBg.position.y = baseH + 0.35;
          vis.hpBarFill.position.y = baseH + 0.35;
          vis.hpBarBg.quaternion.copy(this.camera.quaternion);
          vis.hpBarFill.quaternion.copy(this.camera.quaternion);
          vis.hpBarFill.scale.set(barW * ratio, e.isElite ? 0.2 : 0.13, 1);
        }
      }
    }

    for (const [id, vis] of this.enemyVisuals.entries()) {
      if (!activeIds.has(id)) {
        this.scene.remove(vis.root);
        this.enemyVisuals.delete(id);
      }
    }
  }

  private createEnemyVisual(e: EnemyState): BillboardEntityVisual {
    const root = new THREE.Group();

    const shadowMat = new THREE.MeshBasicMaterial({
      color: e.isBoss ? 0x2b0718 : 0x05070e,
      transparent: true,
      opacity: 0.55,
    });
    const shadowMesh = new THREE.Mesh(this.shadowCircleGeo, shadowMat);
    shadowMesh.rotation.x = -Math.PI / 2;
    shadowMesh.position.y = 0.018;
    shadowMesh.scale.set(e.radius * 1.15, e.radius * 0.85, 1);
    root.add(shadowMesh);

    const spriteSet = this.atlas.getFrames(e.kind);
    const spriteMat = new THREE.MeshBasicMaterial({
      map: spriteSet.frames[0],
      transparent: true,
      alphaTest: 0.1,
      side: THREE.DoubleSide,
    });
    const spriteMesh = new THREE.Mesh(this.unitPlaneGeo, spriteMat);
    root.add(spriteMesh);

    const barW = e.isElite ? 2.4 : 1.25;
    const barH = e.isElite ? 0.2 : 0.13;
    const hpBarBg = new THREE.Mesh(
      this.unitPlaneGeo,
      new THREE.MeshBasicMaterial({ color: 0x111522, transparent: true, opacity: 0.85 })
    );
    hpBarBg.scale.set(barW + 0.06, barH + 0.05, 1);
    root.add(hpBarBg);

    const hpBarFill = new THREE.Mesh(
      this.unitPlaneGeo,
      new THREE.MeshBasicMaterial({ color: e.isElite ? 0xffbe0b : 0xff3b6b })
    );
    hpBarFill.scale.set(barW, barH, 1);
    root.add(hpBarFill);

    return { root, spriteMesh, shadowMesh, hpBarBg, hpBarFill };
  }

  private syncZones(world: GameWorld): void {
    const activeIds = new Set<number>();

    for (const z of world.zones) {
      activeIds.add(z.id);
      let vis = this.zoneVisuals.get(z.id);
      if (!vis) {
        vis = this.createZoneVisual(z);
        this.zoneVisuals.set(z.id, vis);
        this.scene.add(vis.root);
      }

      vis.root.position.set(z.x, 0.025, z.z);

      switch (z.kind) {
        case 'radiant_aura': {
          vis.outerMesh.scale.setScalar(z.radius);
          vis.outerMesh.rotation.z += 0.02;
          (vis.outerMesh.material as THREE.MeshBasicMaterial).color.setHex(z.color);
          break;
        }
        case 'boss_cone': {
          vis.root.rotation.y = -z.angle;
          if (vis.fillMesh) {
            const p = Math.max(0.05, z.progress);
            vis.fillMesh.scale.setScalar(p);
          }
          break;
        }
        case 'boss_circle':
        case 'leona_solar': {
          if (vis.fillMesh) {
            const p = Math.max(0.05, z.progress);
            vis.fillMesh.scale.setScalar(z.radius * p);
          }
          break;
        }
        case 'boss_line':
        case 'train_track': {
          vis.root.rotation.y = -z.angle;
          if (vis.fillMesh) {
            vis.fillMesh.scale.set(z.length, Math.max(0.1, z.width * z.progress), 1);
          }
          break;
        }
        case 'healing_beacon': {
          const ready = z.progress >= 1;
          (vis.outerMesh.material as THREE.MeshBasicMaterial).opacity = ready ? 0.65 : 0.2;
          if (vis.pillarMesh) {
            vis.pillarMesh.visible = ready;
            vis.pillarMesh.rotation.y += 0.03;
          }
          break;
        }
        case 'yuumi_zone':
        case 'belveth_trial': {
          vis.outerMesh.rotation.z += 0.025;
          if (vis.fillMesh) {
            vis.fillMesh.scale.setScalar(Math.max(0.08, z.radius * z.progress));
          }
          break;
        }
      }
    }

    for (const [id, vis] of this.zoneVisuals.entries()) {
      if (!activeIds.has(id)) {
        this.scene.remove(vis.root);
        this.zoneVisuals.delete(id);
      }
    }
  }

  private createZoneVisual(z: GroundZoneState): ZoneVisual {
    const root = new THREE.Group();

    if (z.kind === 'radiant_aura') {
      const ringGeo = new THREE.RingGeometry(0.86, 1.0, 40);
      ringGeo.rotateX(-Math.PI / 2);
      const outerMesh = new THREE.Mesh(
        ringGeo,
        new THREE.MeshBasicMaterial({ color: z.color, transparent: true, opacity: 0.55, side: THREE.DoubleSide })
      );
      const discGeo = new THREE.CircleGeometry(1, 32);
      discGeo.rotateX(-Math.PI / 2);
      const disc = new THREE.Mesh(
        discGeo,
        new THREE.MeshBasicMaterial({ color: z.color, transparent: true, opacity: 0.1 })
      );
      outerMesh.add(disc);
      root.add(outerMesh);
      return { root, outerMesh, kind: z.kind };
    }

    if (z.kind === 'boss_cone') {
      const outerGeo = new THREE.CircleGeometry(z.radius, 28, -z.arc * 0.5, z.arc);
      outerGeo.rotateX(-Math.PI / 2);
      const outerMesh = new THREE.Mesh(
        outerGeo,
        new THREE.MeshBasicMaterial({ color: 0xff2a55, transparent: true, opacity: 0.24, side: THREE.DoubleSide })
      );
      const fillGeo = new THREE.CircleGeometry(z.radius, 28, -z.arc * 0.5, z.arc);
      fillGeo.rotateX(-Math.PI / 2);
      const fillMesh = new THREE.Mesh(
        fillGeo,
        new THREE.MeshBasicMaterial({ color: 0xff2a55, transparent: true, opacity: 0.52, side: THREE.DoubleSide })
      );
      fillMesh.position.y = 0.005;
      root.add(outerMesh, fillMesh);
      return { root, outerMesh, fillMesh, kind: z.kind };
    }

    if (z.kind === 'boss_line' || z.kind === 'train_track') {
      const outerGeo = new THREE.PlaneGeometry(z.length, z.width);
      outerGeo.rotateX(-Math.PI / 2);
      const outerMesh = new THREE.Mesh(
        outerGeo,
        new THREE.MeshBasicMaterial({ color: z.color, transparent: true, opacity: 0.25, side: THREE.DoubleSide })
      );
      const fillGeo = new THREE.PlaneGeometry(1, 1);
      fillGeo.rotateX(-Math.PI / 2);
      const fillMesh = new THREE.Mesh(
        fillGeo,
        new THREE.MeshBasicMaterial({ color: z.color, transparent: true, opacity: 0.58, side: THREE.DoubleSide })
      );
      fillMesh.position.y = 0.006;
      root.add(outerMesh, fillMesh);
      return { root, outerMesh, fillMesh, kind: z.kind };
    }

    // Circular zones: boss_circle, leona_solar, jinx_trap, healing_beacon, yuumi_zone, belveth_trial
    const borderGeo = new THREE.RingGeometry(Math.max(0.2, z.radius - 0.18), z.radius, 36);
    borderGeo.rotateX(-Math.PI / 2);
    const outerMesh = new THREE.Mesh(
      borderGeo,
      new THREE.MeshBasicMaterial({ color: z.color, transparent: true, opacity: 0.85, side: THREE.DoubleSide })
    );
    root.add(outerMesh);

    const fillGeo = new THREE.CircleGeometry(1, 32);
    fillGeo.rotateX(-Math.PI / 2);
    const fillMesh = new THREE.Mesh(
      fillGeo,
      new THREE.MeshBasicMaterial({ color: z.color, transparent: true, opacity: 0.28, side: THREE.DoubleSide })
    );
    fillMesh.scale.setScalar(z.kind === 'jinx_trap' || z.kind === 'healing_beacon' ? z.radius : 0.1);
    root.add(fillMesh);

    let pillarMesh: THREE.Mesh | undefined;
    if (z.kind === 'healing_beacon' || z.kind === 'yuumi_zone' || z.kind === 'belveth_trial') {
      pillarMesh = new THREE.Mesh(
        this.octaGeo,
        new THREE.MeshBasicMaterial({ color: z.color, wireframe: true })
      );
      pillarMesh.scale.set(0.65, 1.3, 0.65);
      pillarMesh.position.y = 1.4;
      root.add(pillarMesh);
    }

    return { root, outerMesh, fillMesh, pillarMesh, kind: z.kind };
  }

  private syncProjectiles(world: GameWorld): void {
    const activeIds = new Set<number>();

    for (const proj of world.projectiles) {
      activeIds.add(proj.id);
      let mesh = this.projVisuals.get(proj.id);
      if (!mesh) {
        mesh = this.createProjectileMesh(proj);
        this.projVisuals.set(proj.id, mesh);
        this.scene.add(mesh);
      }

      mesh.position.set(proj.x, proj.y, proj.z);
      const angle = Math.atan2(proj.vz, proj.vx);
      if (proj.style === 'boomerang') {
        mesh.rotation.y += 0.35;
      } else {
        mesh.rotation.y = -angle;
      }
    }

    for (const [id, mesh] of this.projVisuals.entries()) {
      if (!activeIds.has(id)) {
        this.scene.remove(mesh);
        this.projVisuals.delete(id);
      }
    }
  }

  private createProjectileMesh(proj: ProjectileState): THREE.Mesh {
    const mat = new THREE.MeshBasicMaterial({ color: proj.color });
    if (proj.style === 'train_car') {
      const m = new THREE.Mesh(this.boxGeo, mat);
      m.scale.set(5.6, 1.9, proj.radius * 1.7);
      return m;
    }
    if (proj.style === 'jinx_rocket') {
      const m = new THREE.Mesh(this.boxGeo, mat);
      m.scale.set(1.9, 0.75, 0.75);
      return m;
    }
    if (proj.style === 'boomerang') {
      const ring = new THREE.RingGeometry(proj.radius * 0.45, proj.radius, 4);
      ring.rotateX(-Math.PI / 2);
      return new THREE.Mesh(ring, new THREE.MeshBasicMaterial({ color: proj.color, side: THREE.DoubleSide }));
    }
    if (proj.style === 'crossbow_bolt' || proj.style === 'uwu_laser') {
      const m = new THREE.Mesh(this.boxGeo, mat);
      m.scale.set(1.15, 0.2, 0.24);
      return m;
    }
    const m = new THREE.Mesh(this.sphereGeo, mat);
    m.scale.setScalar(proj.radius);
    return m;
  }

  private syncPickups(world: GameWorld): void {
    const activeIds = new Set<number>();

    for (const p of world.pickups) {
      activeIds.add(p.id);
      let mesh = this.pickupVisuals.get(p.id);
      if (!mesh) {
        mesh = this.createPickupMesh(p);
        this.pickupVisuals.set(p.id, mesh);
        this.scene.add(mesh);
      }

      const bob = Math.sin(p.age * 4.5 + p.id) * 0.14;
      mesh.position.set(p.x, (p.kind === 'access_card' ? 0.75 : 0.42) + bob, p.z);
      mesh.rotation.y += p.kind === 'access_card' ? 0.06 : 0.03;
    }

    for (const [id, mesh] of this.pickupVisuals.entries()) {
      if (!activeIds.has(id)) {
        this.scene.remove(mesh);
        this.pickupVisuals.delete(id);
      }
    }
  }

  private createPickupMesh(p: PickupState): THREE.Mesh {
    switch (p.kind) {
      case 'access_card': {
        // Shining golden Anima Evolution Access Card!
        const m = new THREE.Mesh(
          this.boxGeo,
          new THREE.MeshBasicMaterial({ color: 0xffe066 })
        );
        m.scale.set(0.85, 1.15, 0.16);
        return m;
      }
      case 'gold_coin': {
        const m = new THREE.Mesh(
          this.octaGeo,
          new THREE.MeshBasicMaterial({ color: 0xffc845 })
        );
        m.scale.set(0.32, 0.32, 0.32);
        return m;
      }
      case 'health_pack': {
        const m = new THREE.Mesh(
          this.boxGeo,
          new THREE.MeshBasicMaterial({ color: 0x38f2af })
        );
        m.scale.set(0.55, 0.55, 0.55);
        return m;
      }
      case 'magnet_orb': {
        const m = new THREE.Mesh(
          this.sphereGeo,
          new THREE.MeshBasicMaterial({ color: 0xff4fd8 })
        );
        m.scale.setScalar(0.52);
        return m;
      }
      case 'exp_large': {
        const m = new THREE.Mesh(
          this.octaGeo,
          new THREE.MeshBasicMaterial({ color: 0xff5ae2 })
        );
        m.scale.setScalar(0.45);
        return m;
      }
      case 'exp_medium': {
        const m = new THREE.Mesh(
          this.octaGeo,
          new THREE.MeshBasicMaterial({ color: 0x4deeea })
        );
        m.scale.setScalar(0.34);
        return m;
      }
      default: {
        const m = new THREE.Mesh(
          this.octaGeo,
          new THREE.MeshBasicMaterial({ color: 0x38bdf8 })
        );
        m.scale.setScalar(0.24);
        return m;
      }
    }
  }

  private spawnRingPulse(x: number, z: number, radius: number, color: number, duration: number): void {
    const geo = new THREE.RingGeometry(0.75, 1.0, 32);
    geo.rotateX(-Math.PI / 2);
    const mat = new THREE.MeshBasicMaterial({
      color,
      transparent: true,
      opacity: 0.9,
      side: THREE.DoubleSide,
    });
    const mesh = new THREE.Mesh(geo, mat);
    mesh.position.set(x, 0.08, z);
    this.scene.add(mesh);

    this.transientFx.push({
      mesh,
      age: 0,
      duration,
      onUpdate: (t) => {
        const curR = Math.max(0.2, radius * (0.25 + 0.75 * t));
        mesh.scale.setScalar(curR);
        mat.opacity = (1 - t) * 0.9;
      },
    });
  }

  private spawnSlashArc(
    x: number,
    z: number,
    angle: number,
    arc: number,
    radius: number,
    color: number
  ): void {
    const geo = new THREE.CircleGeometry(radius, 22, -arc * 0.5, arc);
    geo.rotateX(-Math.PI / 2);
    const mat = new THREE.MeshBasicMaterial({
      color,
      transparent: true,
      opacity: 0.78,
      side: THREE.DoubleSide,
    });
    const mesh = new THREE.Mesh(geo, mat);
    mesh.position.set(x, 0.12, z);
    mesh.rotation.y = -angle;
    this.scene.add(mesh);

    this.transientFx.push({
      mesh,
      age: 0,
      duration: 0.24,
      onUpdate: (t) => {
        mat.opacity = (1 - t) * 0.78;
      },
    });
  }

  private spawnChainLightning(
    points: Array<{ x: number; y: number; z: number }>,
    color: number
  ): void {
    const vectors: THREE.Vector3[] = [];
    for (let i = 0; i < points.length; i++) {
      const pt = points[i];
      vectors.push(new THREE.Vector3(pt.x, pt.y, pt.z));
      if (i < points.length - 1) {
        const next = points[i + 1];
        vectors.push(
          new THREE.Vector3(
            (pt.x + next.x) * 0.5 + (Math.random() - 0.5) * 0.7,
            pt.y + 0.25,
            (pt.z + next.z) * 0.5 + (Math.random() - 0.5) * 0.7
          )
        );
      }
    }
    const geo = new THREE.BufferGeometry().setFromPoints(vectors);
    const mat = new THREE.LineBasicMaterial({ color, transparent: true, opacity: 1 });
    const line = new THREE.Line(geo, mat);
    this.scene.add(line);

    this.transientFx.push({
      mesh: line,
      age: 0,
      duration: 0.2,
      onUpdate: (t) => {
        mat.opacity = 1 - t;
      },
    });
  }

  private spawnParticleBurst(
    x: number,
    y: number,
    z: number,
    color: number,
    count: number,
    speed: number
  ): void {
    const capped = Math.min(20, count);
    const group = new THREE.Group();
    group.position.set(x, y, z);
    const mat = new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 1 });
    const velocities: THREE.Vector3[] = [];

    for (let i = 0; i < capped; i++) {
      const m = new THREE.Mesh(this.boxGeo, mat);
      m.scale.setScalar(0.22);
      group.add(m);
      const a = Math.random() * Math.PI * 2;
      const spd = speed * (0.4 + Math.random() * 0.7);
      velocities.push(new THREE.Vector3(Math.cos(a) * spd, 2 + Math.random() * 4, Math.sin(a) * spd));
    }

    this.scene.add(group);
    this.transientFx.push({
      mesh: group,
      age: 0,
      duration: 0.38,
      onUpdate: (t, dt) => {
        group.children.forEach((child, idx) => {
          const v = velocities[idx];
          child.position.x += v.x * dt;
          child.position.y += v.y * dt;
          child.position.z += v.z * dt;
          v.y -= 14 * dt;
        });
        mat.opacity = 1 - t;
      },
    });
  }

  private updateTransientFx(dt: number): void {
    for (let i = this.transientFx.length - 1; i >= 0; i--) {
      const fx = this.transientFx[i];
      fx.age += dt;
      const t = Math.min(1, fx.age / fx.duration);
      fx.onUpdate(t, dt);
      if (fx.age >= fx.duration) {
        this.scene.remove(fx.mesh);
        this.transientFx.splice(i, 1);
      }
    }
  }

  private spawnFloatingText(ev: Extract<WorldFxEvent, { type: 'damage_text' }>): void {
    if (this.floatingTexts.length > 42 && !ev.isCrit && !ev.isPlayerHurt && !ev.label) {
      return;
    }

    const el = document.createElement('div');
    el.className = 'dmg-num';
    if (ev.label) {
      el.textContent = ev.label;
      el.classList.add('dmg-label');
    } else if (ev.isHeal) {
      el.textContent = `+${ev.amount}`;
      el.classList.add('dmg-heal');
    } else if (ev.isPlayerHurt) {
      el.textContent = `-${ev.amount}`;
      el.classList.add('dmg-hurt');
    } else if (ev.isCrit) {
      el.textContent = `${ev.amount}!`;
      el.classList.add('dmg-crit');
    } else {
      el.textContent = `${ev.amount}`;
    }

    this.floatingLayer.appendChild(el);
    this.floatingTexts.push({
      el,
      x: ev.x,
      y: ev.y,
      z: ev.z,
      vy: 2.2,
      age: 0,
      duration: 0.62,
    });
  }

  private updateFloatingTexts(dt: number): void {
    const projVec = new THREE.Vector3();
    for (let i = this.floatingTexts.length - 1; i >= 0; i--) {
      const item = this.floatingTexts[i];
      item.age += dt;
      if (item.age >= item.duration) {
        item.el.remove();
        this.floatingTexts.splice(i, 1);
        continue;
      }
      item.y += item.vy * dt;
      projVec.set(item.x, item.y, item.z).project(this.camera);
      const sx = (projVec.x * 0.5 + 0.5) * window.innerWidth;
      const sy = (-projVec.y * 0.5 + 0.5) * window.innerHeight;
      const opacity = 1 - item.age / item.duration;
      item.el.style.transform = `translate(-50%, -50%) translate(${sx.toFixed(1)}px, ${sy.toFixed(1)}px)`;
      item.el.style.opacity = opacity.toFixed(2);
    }
  }
}

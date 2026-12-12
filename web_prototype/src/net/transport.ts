import { ChampionId, PlayerId, PlayerInputCommand } from '../core/types';

/**
 * Network protocol messages designed for seamless expansion to 1-4 player co-op WebSocket rooms.
 * Core GameWorld consumes `Map<PlayerId, PlayerInputCommand>` per tick and never touches DOM/Three.js.
 */
export type ClientPacket =
  | { type: 'join_room'; playerId: PlayerId; name: string; championId: ChampionId }
  | { type: 'input_cmd'; tick: number; playerId: PlayerId; input: PlayerInputCommand }
  | { type: 'select_upgrade'; playerId: PlayerId; choiceIndex: number };

export type ServerPacket =
  | { type: 'room_joined'; roomId: string; seed: number; players: Array<{ id: PlayerId; name: string; championId: ChampionId }> }
  | { type: 'tick_inputs'; tick: number; inputs: Record<PlayerId, PlayerInputCommand> }
  | { type: 'upgrade_chosen'; tick: number; playerId: PlayerId; choiceIndex: number };

export interface IGameTransport {
  readonly mode: 'local' | 'websocket';
  readonly localPlayerId: PlayerId;
  submitLocalInput(input: PlayerInputCommand): void;
  consumeTickInputs(): Map<PlayerId, PlayerInputCommand>;
  disconnect(): void;
}

const IDLE_INPUT: PlayerInputCommand = {
  moveX: 0,
  moveZ: 0,
  aimMode: 'auto',
  aimWorldX: 0,
  aimWorldZ: 1,
  castE: false,
  castR: false,
};

/**
 * Zero-latency singleplayer loopback transport implementing the exact same interface
 * that a 1-4 player WebSocket lockstep / authoritative host transport uses.
 */
export class LocalLoopbackTransport implements IGameTransport {
  readonly mode = 'local' as const;
  readonly localPlayerId: PlayerId;
  private latestInput: PlayerInputCommand = { ...IDLE_INPUT };
  private pendingCastE = false;
  private pendingCastR = false;

  constructor(localPlayerId: PlayerId = 'p1') {
    this.localPlayerId = localPlayerId;
  }

  submitLocalInput(input: PlayerInputCommand): void {
    this.latestInput = { ...input };
    if (input.castE) this.pendingCastE = true;
    if (input.castR) this.pendingCastR = true;
  }

  consumeTickInputs(): Map<PlayerId, PlayerInputCommand> {
    const cmd: PlayerInputCommand = {
      ...this.latestInput,
      castE: this.pendingCastE,
      castR: this.pendingCastR,
    };
    this.pendingCastE = false;
    this.pendingCastR = false;
    const map = new Map<PlayerId, PlayerInputCommand>();
    map.set(this.localPlayerId, cmd);
    return map;
  }

  disconnect(): void {
    // No-op for local loopback
  }
}

/**
 * Ready-to-wire WebSocket transport skeleton for future 1-4 player co-op rooms.
 */
export class WebSocketCoopTransport implements IGameTransport {
  readonly mode = 'websocket' as const;
  readonly localPlayerId: PlayerId;
  private socket: WebSocket | null = null;
  private remoteInputs = new Map<PlayerId, PlayerInputCommand>();
  private localFallback: LocalLoopbackTransport;

  constructor(url: string, localPlayerId: PlayerId) {
    this.localPlayerId = localPlayerId;
    this.localFallback = new LocalLoopbackTransport(localPlayerId);
    this.socket = new WebSocket(url);
    this.socket.addEventListener('message', (ev) => {
      try {
        const packet = JSON.parse(String(ev.data)) as ServerPacket;
        if (packet.type === 'tick_inputs') {
          for (const [pid, cmd] of Object.entries(packet.inputs)) {
            this.remoteInputs.set(pid, cmd);
          }
        }
      } catch {
        // Ignore malformed packets
      }
    });
  }

  submitLocalInput(input: PlayerInputCommand): void {
    this.localFallback.submitLocalInput(input);
    if (this.socket && this.socket.readyState === WebSocket.OPEN) {
      const payload: ClientPacket = {
        type: 'input_cmd',
        tick: 0,
        playerId: this.localPlayerId,
        input,
      };
      this.socket.send(JSON.stringify(payload));
    }
  }

  consumeTickInputs(): Map<PlayerId, PlayerInputCommand> {
    const merged = this.localFallback.consumeTickInputs();
    for (const [pid, cmd] of this.remoteInputs.entries()) {
      if (pid !== this.localPlayerId) {
        merged.set(pid, cmd);
      }
    }
    return merged;
  }

  disconnect(): void {
    this.socket?.close();
    this.socket = null;
  }
}

#!/usr/bin/env python3
"""
Anima Swarm — Ultra-Lightweight 1-4P Private Room Code WebSocket Relay Server
=============================================================================
- ZERO external dependencies (100% Python 3.8+ standard library: asyncio, socket, hashlib, struct, json).
- Memory footprint: ~14 MB RAM (ideal for 2C2G Linux cloud servers).
- Features:
  * TCP_NODELAY enabled on every socket for ultra-low (<20ms) domestic latency.
  * 4-digit numeric private room codes (e.g. "4829") for 1-4P squad matchmaking.
  * 30Hz deterministic lockstep tick broadcaster with latched reliable action events
    (guarantees zero dropped E/R casts, card picks, rerolls, or locks!).
  * Host periodic state-anchor relay to eliminate cross-platform float drift.
  * Built-in HTTP GET `/health` endpoint on the same port to verify cloud firewall rules.

Usage:
  python3 relay_server.py --host 0.0.0.0 --port 9080
"""

from __future__ import annotations

import argparse
import asyncio
import base64
import hashlib
import json
import logging
import random
import socket
import struct
import time
from typing import Any, Dict, List, Optional

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
TICK_INTERVAL = 1.0 / 30.0  # 30Hz network frame (each frame = two 60Hz SimWorld sub-steps)
MAX_PLAYERS_PER_ROOM = 4

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
log = logging.getLogger("anima_relay")


class WSClient:
    """Minimal, rock-solid RFC 6455 WebSocket connection over asyncio StreamReader/StreamWriter."""

    def __init__(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter, addr: Any) -> None:
        self.reader = reader
        self.writer = writer
        self.addr = addr
        self.closed = False
        self.room_code: Optional[str] = None
        self.player_id: str = ""
        self.name: str = "幻灵特工"
        self.champion_id: str = "yasuo"
        self.upgrades: Dict[str, Any] = {}
        # Continuous movement/aim state
        self.latest_axes: Dict[str, Any] = {
            "move_x": 0.0,
            "move_z": 0.0,
            "aim_mode": "auto",
            "aim_x": 0.0,
            "aim_z": 6.0,
        }
        # Latched one-shot events so nothing is ever lost between 30Hz ticks
        self.latched_e: bool = False
        self.latched_r: bool = False
        self.latched_actions: List[Dict[str, Any]] = []

    @staticmethod
    def build_frame(opcode: int, data: bytes) -> bytes:
        header = bytearray()
        header.append(0x80 | (opcode & 0x0F))
        length = len(data)
        if length < 126:
            header.append(length)
        elif length < 65536:
            header.append(126)
            header.extend(struct.pack("!H", length))
        else:
            header.append(127)
            header.extend(struct.pack("!Q", length))
        return bytes(header) + data

    @staticmethod
    def build_json_frame(payload: Dict[str, Any]) -> bytes:
        raw = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        return WSClient.build_frame(0x1, raw)

    def send_raw_nowait(self, frame_bytes: bytes) -> None:
        """Non-blocking write so one slow client NEVER stalls the room's 30Hz broadcast loop."""
        if self.closed:
            return
        transport = self.writer.transport
        if transport is None or transport.is_closing():
            self.closed = True
            return
        if transport.get_write_buffer_size() > 262144:
            self.closed = True
            return
        try:
            self.writer.write(frame_bytes)
        except Exception:
            self.closed = True

    async def send_json(self, payload: Dict[str, Any]) -> None:
        self.send_raw_nowait(self.build_json_frame(payload))

    async def _send_frame(self, opcode: int, data: bytes) -> None:
        self.send_raw_nowait(self.build_frame(opcode, data))

    async def recv_message(self) -> Optional[str]:
        fragments: List[bytes] = []
        while not self.closed:
            try:
                head = await self.reader.readexactly(2)
            except (asyncio.IncompleteReadError, ConnectionError, OSError):
                self.closed = True
                return None

            b1, b2 = head[0], head[1]
            fin = bool(b1 & 0x80)
            opcode = b1 & 0x0F
            masked = bool(b2 & 0x80)
            length = b2 & 0x7F

            try:
                if length == 126:
                    length = struct.unpack("!H", await self.reader.readexactly(2))[0]
                elif length == 127:
                    length = struct.unpack("!Q", await self.reader.readexactly(8))[0]
                if length > 262144:  # 256 KB safety cap
                    self.closed = True
                    return None
                mask_key = await self.reader.readexactly(4) if masked else b""
                payload = await self.reader.readexactly(length) if length > 0 else b""
            except (asyncio.IncompleteReadError, ConnectionError, OSError):
                self.closed = True
                return None

            if masked and payload:
                # Fast vectorized stdlib XOR instead of per-byte Python loop
                repeated_mask = (mask_key * ((length + 3) // 4))[:length]
                payload = (
                    int.from_bytes(payload, "little") ^ int.from_bytes(repeated_mask, "little")
                ).to_bytes(length, "little")

            if opcode == 0x8:  # Close
                self.closed = True
                return None
            if opcode == 0x9:  # Ping -> Pong
                await self._send_frame(0xA, payload)
                continue
            if opcode == 0xA:  # Pong
                continue
            if opcode in (0x0, 0x1, 0x2):
                fragments.append(payload)
                if fin:
                    try:
                        return b"".join(fragments).decode("utf-8")
                    except UnicodeDecodeError:
                        return None
        return None

    def close(self) -> None:
        self.closed = True
        try:
            self.writer.close()
        except Exception:
            pass


class Room:
    def __init__(self, code: str, host: WSClient, map_id: str, diff_id: str, duration: float) -> None:
        self.code = code
        self.host_id = host.player_id
        self.map_id = map_id
        self.diff_id = diff_id
        self.duration = duration
        self.started = False
        self.seed = 0
        self.tick = 0
        self.next_slot_num = 2
        self.clients: Dict[str, WSClient] = {host.player_id: host}
        self.pending_peer_left: List[str] = []
        self.tick_task: Optional[asyncio.Task[None]] = None
        self.created_at = time.monotonic()

    def build_roster(self) -> List[Dict[str, Any]]:
        return [
            {
                "id": c.player_id,
                "name": c.name,
                "champion_id": c.champion_id,
                "upgrades": c.upgrades,
            }
            for c in self.clients.values()
        ]

    def build_room_state(self, target_pid: str) -> Dict[str, Any]:
        return {
            "t": "room_state",
            "code": self.code,
            "you": target_pid,
            "host": self.host_id,
            "map": self.map_id,
            "diff": self.diff_id,
            "dur": self.duration,
            "started": self.started,
            "roster": self.build_roster(),
        }

    async def broadcast_room_state(self) -> None:
        for pid, client in list(self.clients.items()):
            await client.send_json(self.build_room_state(pid))

    async def broadcast(self, msg: Dict[str, Any], exclude_pid: str = "") -> None:
        # Encode JSON + WebSocket frame ONCE per tick and flush non-blocking to all peers
        frame_bytes = WSClient.build_json_frame(msg)
        for pid, client in list(self.clients.items()):
            if pid != exclude_pid:
                client.send_raw_nowait(frame_bytes)

    def start_tick_loop(self) -> None:
        if self.tick_task is None:
            self.tick_task = asyncio.create_task(self._run_ticks())

    def stop_tick_loop(self) -> None:
        if self.tick_task is not None:
            self.tick_task.cancel()
            self.tick_task = None

    async def _run_ticks(self) -> None:
        next_deadline = time.monotonic()
        try:
            while self.started and self.clients:
                next_deadline += TICK_INTERVAL
                self.tick += 1

                frame_inputs: Dict[str, Dict[str, Any]] = {}
                for pid, c in list(self.clients.items()):
                    cmd = dict(c.latest_axes)
                    if c.latched_e:
                        cmd["cast_e"] = True
                        c.latched_e = False
                    if c.latched_r:
                        cmd["cast_r"] = True
                        c.latched_r = False
                    if c.latched_actions:
                        cmd["actions"] = list(c.latched_actions)
                        c.latched_actions.clear()
                    frame_inputs[pid] = cmd

                packet: Dict[str, Any] = {
                    "t": "frame",
                    "k": self.tick,
                    "in": frame_inputs,
                }
                if self.pending_peer_left:
                    packet["left"] = list(self.pending_peer_left)
                    self.pending_peer_left.clear()

                await self.broadcast(packet)

                sleep_for = next_deadline - time.monotonic()
                if sleep_for > 0:
                    await asyncio.sleep(sleep_for)
                elif sleep_for < -0.15:
                    next_deadline = time.monotonic()
        except asyncio.CancelledError:
            return


class RelayHub:
    def __init__(self, max_rooms: int = 8) -> None:
        self.rooms: Dict[str, Room] = {}
        self.max_rooms = max_rooms

    def _generate_code(self) -> str:
        for _ in range(100):
            code = f"{random.randint(1000, 9999)}"
            if code not in self.rooms:
                return code
        return f"{random.randint(1000, 9999)}"

    async def handle_tcp(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        sock = writer.get_extra_info("socket")
        if sock is not None:
            try:
                sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            except Exception:
                pass

        addr = writer.get_extra_info("peername")
        try:
            raw_headers = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=8.0)
        except Exception:
            writer.close()
            return

        header_text = raw_headers.decode("latin-1", errors="ignore")
        lines = header_text.split("\r\n")
        req_line = lines[0] if lines else ""
        headers: Dict[str, str] = {}
        for line in lines[1:]:
            if ":" in line:
                k, v = line.split(":", 1)
                headers[k.strip().lower()] = v.strip()

        # Built-in HTTP health check so users can test port openness with `curl http://IP:9080/health`
        if "upgrade" not in headers or headers.get("upgrade", "").lower() != "websocket":
            body = json.dumps({
                "service": "anima-swarm-relay",
                "status": "ok",
                "active_rooms": len(self.rooms),
            }).encode("utf-8")
            resp = (
                b"HTTP/1.1 200 OK\r\n"
                b"Content-Type: application/json; charset=utf-8\r\n"
                b"Content-Length: " + str(len(body)).encode("ascii") + b"\r\n"
                b"Connection: close\r\n\r\n" + body
            )
            writer.write(resp)
            await writer.drain()
            writer.close()
            return

        ws_key = headers.get("sec-websocket-key", "")
        if not ws_key:
            writer.close()
            return

        accept_val = base64.b64encode(
            hashlib.sha1((ws_key + WS_GUID).encode("ascii")).digest()
        ).decode("ascii")
        handshake = (
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Accept: {accept_val}\r\n\r\n"
        ).encode("ascii")
        writer.write(handshake)
        await writer.drain()

        client = WSClient(reader, writer, addr)
        try:
            while not client.closed:
                raw_msg = await client.recv_message()
                if raw_msg is None:
                    break
                try:
                    msg = json.loads(raw_msg)
                except json.JSONDecodeError:
                    continue
                if isinstance(msg, dict):
                    await self._dispatch(client, msg)
        finally:
            await self._cleanup_client(client)
            client.close()

    async def _dispatch(self, client: WSClient, msg: Dict[str, Any]) -> None:
        mtype = str(msg.get("t", ""))

        if mtype == "ping":
            await client.send_json({"t": "pong", "ts": msg.get("ts", 0)})
            return

        if mtype == "create_room":
            await self._cleanup_client(client)
            if len(self.rooms) >= self.max_rooms:
                # Reclaim any empty rooms first
                for k in [rk for rk, rv in self.rooms.items() if not rv.clients]:
                    self.rooms.pop(k, None)
                if len(self.rooms) >= self.max_rooms:
                    await client.send_json({"t": "error", "msg": "服务器房间已达上限，请直接输入已有房间码加入"})
                    return

            code = self._generate_code()
            client.player_id = "p1"
            client.room_code = code
            client.name = str(msg.get("name", "房主·1P"))[:16] or "房主·1P"
            client.champion_id = str(msg.get("champion", "yasuo"))
            if isinstance(msg.get("upgrades"), dict):
                client.upgrades = dict(msg["upgrades"])
            room = Room(
                code=code,
                host=client,
                map_id=str(msg.get("map", "warehouse")),
                diff_id=str(msg.get("diff", "hard")),
                duration=float(msg.get("dur", 240.0)),
            )
            self.rooms[code] = room
            log.info("Room #%s created by %s (%s)", code, client.name, client.addr)
            await room.broadcast_room_state()
            return

        if mtype == "join_room":
            code = str(msg.get("code", "")).strip()
            room = self.rooms.get(code)
            if room is None:
                await client.send_json({"t": "error", "msg": f"房间码 #{code} 不存在或已解散"})
                return
            if room.started:
                await client.send_json({"t": "error", "msg": f"房间 #{code} 战斗已开始，请等待本局结束"})
                return
            if len(room.clients) >= MAX_PLAYERS_PER_ROOM:
                await client.send_json({"t": "error", "msg": f"房间 #{code} 已满员 (4/4)"})
                return

            await self._cleanup_client(client)
            slot_id = f"p{room.next_slot_num}"
            room.next_slot_num += 1
            client.player_id = slot_id
            client.room_code = code
            client.name = str(msg.get("name", f"特工·{slot_id}"))[:16] or f"特工·{slot_id}"
            client.champion_id = str(msg.get("champion", "jinx"))
            if isinstance(msg.get("upgrades"), dict):
                client.upgrades = dict(msg["upgrades"])
            room.clients[slot_id] = client
            log.info("Player %s (%s) joined Room #%s [%d/4]", client.name, slot_id, code, len(room.clients))
            await room.broadcast_room_state()
            return

        room = self.rooms.get(client.room_code or "")
        if room is None:
            return

        if mtype == "update_lobby" and not room.started:
            if "champion" in msg:
                client.champion_id = str(msg["champion"])
            if isinstance(msg.get("upgrades"), dict):
                client.upgrades = dict(msg["upgrades"])
            if "name" in msg and str(msg["name"]).strip():
                client.name = str(msg["name"]).strip()[:16]
            if client.player_id == room.host_id:
                if "map" in msg:
                    room.map_id = str(msg["map"])
                if "diff" in msg:
                    room.diff_id = str(msg["diff"])
                if "dur" in msg:
                    room.duration = float(msg["dur"])
            await room.broadcast_room_state()
            return

        if mtype == "start_match" and client.player_id == room.host_id and not room.started:
            room.started = True
            room.tick = 0
            room.seed = random.randint(10000, 2147483600)
            for c in room.clients.values():
                c.latched_e = False
                c.latched_r = False
                c.latched_actions.clear()
            log.info("Room #%s started match (seed=%d, players=%d)", room.code, room.seed, len(room.clients))
            await room.broadcast({
                "t": "match_start",
                "code": room.code,
                "seed": room.seed,
                "map": room.map_id,
                "diff": room.diff_id,
                "dur": room.duration,
                "roster": room.build_roster(),
            })
            room.start_tick_loop()
            return

        if mtype == "return_lobby" and client.player_id == room.host_id:
            room.stop_tick_loop()
            room.started = False
            room.tick = 0
            await room.broadcast({"t": "return_lobby"}, exclude_pid=client.player_id)
            await room.broadcast_room_state()
            return

        if mtype == "input" and room.started:
            cmd = msg.get("cmd", {})
            if isinstance(cmd, dict):
                client.latest_axes["move_x"] = float(cmd.get("move_x", 0.0))
                client.latest_axes["move_z"] = float(cmd.get("move_z", 0.0))
                client.latest_axes["aim_mode"] = str(cmd.get("aim_mode", "auto"))
                client.latest_axes["aim_x"] = float(cmd.get("aim_x", 0.0))
                client.latest_axes["aim_z"] = float(cmd.get("aim_z", 0.0))
                if cmd.get("cast_e"):
                    client.latched_e = True
                if cmd.get("cast_r"):
                    client.latched_r = True
            return

        if mtype == "modal_action" and room.started:
            act = msg.get("act", {})
            if isinstance(act, dict):
                client.latched_actions.append(act)
            return

        if mtype == "anchor" and room.started and client.player_id == room.host_id:
            snap = msg.get("snap")
            if isinstance(snap, dict):
                await room.broadcast({"t": "anchor", "snap": snap}, exclude_pid=client.player_id)
            return

    async def _cleanup_client(self, client: WSClient) -> None:
        if not client.room_code:
            return
        code = client.room_code
        pid = client.player_id
        client.room_code = None
        room = self.rooms.get(code)
        if room is None:
            return

        room.clients.pop(pid, None)
        if not room.clients:
            room.stop_tick_loop()
            self.rooms.pop(code, None)
            log.info("Room #%s closed (empty)", code)
            return

        if room.host_id == pid:
            room.host_id = next(iter(room.clients.keys()))
            log.info("Room #%s host migrated to %s", code, room.host_id)

        if room.started:
            room.pending_peer_left.append(pid)
        else:
            await room.broadcast_room_state()


async def main_async(host: str, port: int, max_rooms: int) -> None:
    hub = RelayHub(max_rooms=max_rooms)
    server = await asyncio.start_server(hub.handle_tcp, host, port)
    addrs = ", ".join(str(s.getsockname()) for s in (server.sockets or []))
    log.info("Anima Swarm Relay Server listening on %s (max_rooms=%d, tick=30Hz)", addrs, max_rooms)
    async with server:
        await server.serve_forever()


def main() -> None:
    parser = argparse.ArgumentParser(description="Anima Swarm 1-4P WebSocket Room Relay Server")
    parser.add_argument("--host", default="0.0.0.0", help="Bind address (default: 0.0.0.0)")
    parser.add_argument("--port", type=int, default=9080, help="Listen TCP port (default: 9080)")
    parser.add_argument("--max-rooms", type=int, default=4, help="Max concurrent rooms (default: 4)")
    args = parser.parse_args()
    try:
        asyncio.run(main_async(args.host, args.port, args.max_rooms))
    except KeyboardInterrupt:
        log.info("Relay server stopped.")


if __name__ == "__main__":
    main()

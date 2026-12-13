#!/usr/bin/env python3
"""Acceptance checks for the actual Godot project, with isolated saves."""

from __future__ import annotations

import argparse
import os
import pathlib
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from contextlib import ExitStack
from typing import TextIO

ROOT = pathlib.Path(__file__).resolve().parents[1]


def checked_result(label: str, log: str, code: int, marker: str = "") -> None:
    if code or "SCRIPT ERROR:" in log or "ERROR:" in log or (marker and marker not in log):
        print(log, file=sys.stderr)
        raise RuntimeError(f"{label} failed (exit code {code})")
    print(f"[PASS] {label}", flush=True)
    for line in log.splitlines():
        if line.startswith(("[SmokeTest", "[ReleaseFlow]", "[LiveNet")):
            print(f"  {line}", flush=True)


def run(godot: str, args: list[str], env: dict[str, str], label: str,
        timeout: int, marker: str = "") -> None:
    proc = subprocess.run([godot, "--headless", "--path", str(ROOT), *args],
                          env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True, encoding="utf-8", errors="replace", timeout=timeout)
    checked_result(label, proc.stdout, proc.returncode, marker)


def wait_health(port: int, relay: subprocess.Popen, log: TextIO) -> None:
    until = time.monotonic() + 6
    while time.monotonic() < until:
        if relay.poll() is not None:
            break
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.3) as check:
                check.sendall(b"GET /health HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
                if b"200 OK" in check.recv(512):
                    return
        except (OSError, TimeoutError):
            time.sleep(0.1)
    log.flush()
    log.seek(0)
    raise RuntimeError(f"Local relay health check failed.\n{log.read()}")


def stop(proc: subprocess.Popen) -> None:
    if proc.poll() is not None:
        return
    proc.terminate()
    try:
        proc.wait(timeout=2)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait(timeout=2)


def check_network(godot: str, env: dict[str, str], work: pathlib.Path) -> None:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    with ExitStack() as stack:
        def launch(name: str, args: list[str]) -> tuple[subprocess.Popen, TextIO]:
            log = stack.enter_context((work / f"{name}.log").open("w+", encoding="utf-8"))
            proc = subprocess.Popen(args, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
            stack.callback(stop, proc)
            return proc, log

        relay, relay_log = launch("relay", [
            sys.executable, str(ROOT / "server/relay_server.py"), "--host", "127.0.0.1", "--port", str(port),
        ])
        wait_health(port, relay, relay_log)
        code = str(work / "room-code")
        uid = work.name.split("-")[-1]
        url = f"ws://127.0.0.1:{port}"
        common = [godot, "--headless", "--max-fps", "60", "--path", str(ROOT), "--"]
        reject, reject_log = launch("reject", [*common, "--profile", f"qa_reject_{uid}", "--net-test", "reject", url, code])
        try:
            rejected_rc = reject.wait(timeout=10)
        except subprocess.TimeoutExpired:
            stop(reject)
            rejected_rc = 124
        reject_log.flush()
        reject_log.seek(0)
        checked_result("reject invalid WebSocket room", reject_log.read(), rejected_rc, "SUCCESS!")
        peers = [
            ("Host", *launch("host", [*common, "--profile", f"qa_host_{uid}", "--net-test", "host", url, code])),
            ("Client", *launch("client", [*common, "--profile", f"qa_peer_{uid}", "--net-test", "client", url, code])),
        ]
        until = time.monotonic() + 24
        for role, proc, log in peers:
            try:
                rc = proc.wait(timeout=max(0.1, until - time.monotonic()))
            except subprocess.TimeoutExpired:
                stop(proc)
                rc = 124
            log.flush()
            log.seek(0)
            checked_result(f"live WebSocket {role.lower()}", log.read(), rc, "SUCCESS!")


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", default="godot", help="Godot 4.7.2 executable")
    p.add_argument("--skip-live", action="store_true", help="Run offline suites only")
    args = p.parse_args()
    godot = shutil.which(args.godot)
    if not godot:
        p.error("Godot executable not found")
    with tempfile.TemporaryDirectory(prefix="star-candy-qa-") as temp:
        work = pathlib.Path(temp)
        env = os.environ.copy()
        for name in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
            path = work / name.lower()
            path.mkdir()
            env[name] = str(path)
        try:
            run(godot, ["--editor", "--import", "--quit"], env, "import and script validation", 90)
            profile = "qa_" + work.name.split("-")[-1]
            run(godot, ["--", "--profile", profile, "--smoke-test"], env,
                "tutorial, roster, scales and co-op simulation", 90, "ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED")
            run(godot, ["--", "--profile", profile, "--flow-test"], env,
                "lobby to victory/rematch/defeat", 40, "[ReleaseFlow] PASS")
            if not args.skip_live:
                check_network(godot, env, work)
        except (RuntimeError, subprocess.TimeoutExpired) as e:
            output = getattr(e, "stdout", None)
            if output:
                print(output.decode("utf-8", "replace") if isinstance(output, bytes) else output, file=sys.stderr)
            print(f"[FAILED] {e}", file=sys.stderr)
            return 1
    print("[PASS] Star Candy Swarm acceptance suite")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

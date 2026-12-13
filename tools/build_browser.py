#!/usr/bin/env python3
"""Export the same game as a single offline Chrome/Edge HTML in a ZIP.

Use the official Godot editor and matching export templates; fonttools and a
SIL OFL licensed CJK font are required to make Chinese readable without OS fonts.
"""
from __future__ import annotations
import argparse
import base64
import gzip
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PRESET = """
[preset.3]

name="Browser Offline"
platform="Web"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter="server/*,tools/*,trailers/*,web_prototype/*,codex_collab/*,neon_collab/*,builds/*,README.md,docs/*,*.md,*.log"

[preset.3.options]

variant/extensions_support=false
variant/thread_support=false
vram_texture_compression/for_desktop=true
vram_texture_compression/for_mobile=false
html/export_icon=true
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
progressive_web_app/enabled=false
"""
INLINE_LOADER = """<script>
(() => {
  const files = new Map([...document.querySelectorAll('script[data-file]')].map(e => [e.dataset.file,e]));
  const lookup = url => files.get(String(url).split(/[/?#]/).at(-1));
  const bytes = el => Uint8Array.fromBase64 ? Uint8Array.fromBase64(el.textContent) : Uint8Array.from(atob(el.textContent), c => c.charCodeAt(0));
  const fetchRemote = window.fetch.bind(window);
  window.fetch = async (input,init) => {
    const el = lookup(input instanceof Request ? input.url : input);
    if (!el) return fetchRemote(input,init);
    const raw = bytes(el);
    const body = el.dataset.packed === '1' ? new Blob([raw]).stream().pipeThrough(new DecompressionStream('gzip')) : raw;
    return new Response(body, {headers:{'Content-Type':el.dataset.mime,'Content-Length':el.dataset.size}});
  };
  // A file:// document cannot register a service worker. The game is already
  // completely embedded and doesn't need one.
  if (location.protocol === 'file:' && navigator.serviceWorker) navigator.serviceWorker.getRegistration = async () => undefined;
  if (typeof AudioWorklet !== 'undefined') {
    const addModule = AudioWorklet.prototype.addModule;
    AudioWorklet.prototype.addModule = function (url,...args) {
      const el = lookup(url);
      return addModule.call(this, el ? 'data:text/javascript;base64,' + el.textContent : url, ...args);
    };
  }
})();
</script>"""
READ_ME = """星糖狂潮 · 离线浏览器版

1. 解压 ZIP。
2. 用最新版 Chrome 或 Edge 打开 StarCandySwarm.html；不需要安装 Godot。
3. 点「单人出击」。WASD 移动，E / R 技能，Esc 暂停，M 静音。
4. 默认省电模式（战斗 30 FPS 上限）；F9 或大厅右下角切换画面模式。

建议先用暮糖港玩 4 分钟。前期把怪引进机关，不要只站着普攻；
升级优先凑成一套武器与被动，进化后再追着清怪。
单人内容可离线运行。联机需要网络和中继，不属于离线游玩。
如果无声，请点一下游戏画面。
"""


def run(*command: str, env: dict[str, str] | None = None) -> None:
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
    if result.returncode or "SCRIPT ERROR:" in result.stdout:
        raise SystemExit(result.stdout)


def collect_chars(project: Path) -> str:
    fragments = [READ_ME, "".join(map(chr, range(32, 127)))]
    for p in project.rglob("*"):
        if p.is_file() and p.suffix in {".gd", ".tscn", ".tres", ".godot", ".csv", ".json"}:
            fragments.append(p.read_text(errors="replace"))
    return "".join(sorted(set("".join(fragments))))


def b64(raw: bytes) -> str:
    return base64.b64encode(raw).decode("ascii")


def embedded_html(out: Path) -> str:
    html = (out / "index.html").read_text()
    html = html.replace("<html>", '<html lang="zh-CN">', 1)
    html = re.sub(r"<title>.*?</title>", "<title>星糖狂潮 · 浏览器版</title>", html)
    html = html.replace('"ensureCrossOriginIsolationHeaders":true', '"ensureCrossOriginIsolationHeaders":false')
    for n in ("index.png", "index.icon.png", "index.apple-touch-icon.png"):
        pic = out / n
        if pic.exists():
            html = html.replace(f'"{n}"', f'"data:image/png;base64,{b64(pic.read_bytes())}"')
    parts = []
    for n, mime in (("index.wasm", "application/wasm"), ("index.pck", "application/octet-stream"),
                    ("index.audio.worklet.js", "text/javascript"), ("index.audio.position.worklet.js", "text/javascript")):
        p = out / n
        if not p.exists() and n.endswith("worklet.js"):
            continue
        raw = p.read_bytes()
        packed = n.endswith(".wasm")
        content = b64(gzip.compress(raw, mtime=0) if packed else raw)
        parts.append(f'<script type="application/octet-stream" data-file="{n}" data-mime="{mime}" data-size="{len(raw)}" data-packed="{int(packed)}">{content}</script>')
    glue = (out / "index.js").read_text().replace("</script", r"<\/script")
    assert '<script src="index.js"></script>' in html
    return html.replace('<script src="index.js"></script>', "\n".join([*parts, INLINE_LOADER, f"<script>{glue}</script>"]))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    arg_path = lambda s: Path(s).expanduser().resolve()
    parser.add_argument("--source", type=arg_path, default=ROOT)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--templates-data", type=arg_path, help="XDG data directory with installed export templates")
    parser.add_argument("--font", type=arg_path, required=True)
    parser.add_argument("--font-number", default="2", help="SC face number (for TTC)")
    parser.add_argument("--font-license", type=arg_path, required=True)
    parser.add_argument("--godot-license", type=arg_path, required=True)
    parser.add_argument("--godot-copyright", type=arg_path, required=True)
    parser.add_argument("--output", type=arg_path, required=True)
    args = parser.parse_args()
    # Read the output paths up front so repackaging does not mutate the checkout.
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="swarm-offline-") as temp:
        work = Path(temp)
        project = work / "project"
        out = work / "out"
        out.mkdir()
        shutil.copytree(args.source, project, ignore=shutil.ignore_patterns(".git", ".godot", "builds", "__pycache__", "node_modules"))
        config = project / "project.godot"
        text = config.read_text()
        text = text.replace("[rendering]", '[rendering]\n\nrenderer/rendering_method="gl_compatibility"\nrenderer/rendering_method.mobile="gl_compatibility"', 1)
        text = text.replace('"Forward Plus"', '"GL Compatibility"')
        text += '\n[gui]\n\ntheme/custom_font="res://assets/fonts/SwarmUI.otf"\n\n[audio]\n\ngeneral/default_playback_type.web=0\n'
        config.write_text(text)
        presets = project / "export_presets.cfg"
        presets.write_text(presets.read_text() + "\n" + PRESET)
        fonts = project / "assets/fonts"
        fonts.mkdir(exist_ok=True)
        chars = work / "glyphs.txt"
        chars.write_text(collect_chars(project))
        cmd = ["pyftsubset", str(args.font), f"--text-file={chars}", f"--output-file={fonts / 'SwarmUI.otf'}"]
        if args.font.suffix.lower() == ".ttc":
            cmd.append(f"--font-number={args.font_number}")
        run(*cmd)
        env = dict(os.environ, XDG_CACHE_HOME=str(work / "cache"), XDG_CONFIG_HOME=str(work / "config"))
        if args.templates_data:
            env["XDG_DATA_HOME"] = str(args.templates_data)
        else:
            env.setdefault("XDG_DATA_HOME", str(Path.home() / ".local/share"))
        run(args.godot, "--headless", "--path", str(project), "--editor", "--import", env=env)
        run(args.godot, "--headless", "--path", str(project), "--export-release", "Browser Offline", str(out / "index.html"), env=env)
        with zipfile.ZipFile(args.output, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            z.writestr("StarCandySwarm.html", embedded_html(out))
            z.writestr("开始游戏.txt", READ_ME)
            z.writestr("Godot-LICENSE.txt", args.godot_license.read_bytes())
            z.writestr("Godot-COPYRIGHT.txt", args.godot_copyright.read_bytes())
            z.writestr("NotoSansCJK-LICENSE.txt", args.font_license.read_bytes())
        with zipfile.ZipFile(args.output) as z:
            if z.testzip() is not None:
                raise SystemExit("ZIP CRC check failed")
    print(f"{args.output.name}: {args.output.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()

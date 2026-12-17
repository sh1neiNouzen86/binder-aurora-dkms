#!/usr/bin/env python3
"""Safe stdlib backend for the io.github.sh1neinouzen86.waydroid Omarchy bar plugin."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

PLUGIN_ID = "io.github.sh1neinouzen86.waydroid"
CONFIG_PATH = Path.home() / ".config" / "omarchy" / "waydroid-plugin.json"
SHELL_JSON = Path.home() / ".config" / "omarchy" / "shell.json"

VALID_POSITIONS = ("left", "center", "right", "top-right", "bottom-right")
VALID_SIZES = {
    "compact": (390, 760),
    "phone": (440, 860),
    "tablet": (760, 980),
}
VALID_BAR_SECTIONS = ("left", "centerBegin", "centerEnd", "right")
VALID_UI_PRESETS = (
    "xiaomi",
    "pixel",
    "pixel-dark",
    "samsung",
    "samsung-dark",
    "oneplus",
    "dex",
    "nothing",
    "minimal",
    "lineage",
)

DEFAULT_CONFIG = {
    "floating": True,
    "windowPos": "right",
    "sizePreset": "phone",
    "barSection": "right",
    "uiPreset": "samsung-dark",
}


def waydroid_bin() -> str:
    for candidate in ("/usr/local/bin/waydroid", "/usr/bin/waydroid"):
        if os.access(candidate, os.X_OK):
            return candidate
    return "waydroid"


def detect_bar_section() -> str:
    try:
        data = json.loads(SHELL_JSON.read_text(encoding="utf-8"))
        layout = data.get("bar", {}).get("layout", {})
        for sec in VALID_BAR_SECTIONS:
            for item in layout.get(sec, []):
                if isinstance(item, dict) and item.get("id") == PLUGIN_ID:
                    return sec
    except Exception:
        pass
    return "right"


def load_config() -> dict:
    cfg = dict(DEFAULT_CONFIG)
    try:
        raw = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            if isinstance(raw.get("floating"), bool):
                cfg["floating"] = raw["floating"]
            if raw.get("windowPos") in VALID_POSITIONS:
                cfg["windowPos"] = raw["windowPos"]
            if raw.get("sizePreset") in VALID_SIZES:
                cfg["sizePreset"] = raw["sizePreset"]
            if raw.get("barSection") in VALID_BAR_SECTIONS:
                cfg["barSection"] = raw["barSection"]
            if raw.get("uiPreset") in VALID_UI_PRESETS:
                cfg["uiPreset"] = raw["uiPreset"]
    except Exception:
        pass
    cfg["barSection"] = detect_bar_section() or cfg["barSection"]
    return cfg


def save_config(cfg: dict) -> None:
    CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = CONFIG_PATH.with_suffix(".tmp")
    tmp.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
    tmp.replace(CONFIG_PATH)


def run_cmd(argv: list[str], timeout: int = 15) -> subprocess.CompletedProcess:
    return subprocess.run(
        argv,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )


def get_waydroid_status() -> dict:
    res = run_cmd([waydroid_bin(), "status"], timeout=5)
    session = "STOPPED"
    container = "STOPPED"
    ip = ""
    for line in (res.stdout or "").splitlines():
        if line.startswith("Session:"):
            session = line.split(":", 1)[1].strip()[:32]
        elif line.startswith("Container:"):
            container = line.split(":", 1)[1].strip()[:32]
        elif line.startswith("IP address:"):
            val = line.split(":", 1)[1].strip()[:45]
            if val and val != "UNKNOWN":
                ip = val
    return {
        "session": session,
        "running": session == "RUNNING",
        "container": container,
        "ip": ip,
    }


def get_waydroid_window() -> dict | None:
    res = run_cmd(["hyprctl", "clients", "-j"], timeout=4)
    if res.returncode != 0:
        return None
    try:
        clients = json.loads(res.stdout)
    except Exception:
        return None
    for c in clients:
        if isinstance(c, dict) and c.get("class") == "Waydroid":
            return c
    return None


def get_active_monitor() -> tuple[int, int]:
    res = run_cmd(["hyprctl", "monitors", "-j"], timeout=4)
    if res.returncode == 0:
        try:
            monitors = json.loads(res.stdout)
            mon = next((m for m in monitors if m.get("focused")), monitors[0] if monitors else None)
            if mon:
                scale = float(mon.get("scale", 1.0)) or 1.0
                return int(mon.get("width", 1920) / scale), int(mon.get("height", 1080) / scale)
        except Exception:
            pass
    return 1920, 1080


def apply_window_layout(cfg: dict) -> tuple[bool, str]:
    win = get_waydroid_window()
    if not win:
        return True, "Saved layout (will apply when Waydroid window is open)."

    addr = str(win.get("address", ""))
    if not addr:
        return False, "Could not read Waydroid window address."
    window_ref = f"address:{addr}"
    is_floating = bool(win.get("floating", False))
    want_floating = bool(cfg["floating"])

    if not want_floating:
        if is_floating:
            run_cmd(["hyprctl", "dispatch", f'hl.dsp.window.float({{ window = "{window_ref}", action = "off" }})'])
        return True, "Waydroid tiled."

    mon_w, mon_h = get_active_monitor()
    req_w, req_h = VALID_SIZES.get(cfg["sizePreset"], VALID_SIZES["phone"])
    margin = 20
    top_bar = 44
    w = min(req_w, max(320, mon_w - margin * 2))
    h = min(req_h, max(480, mon_h - top_bar - margin * 2))

    pos = cfg["windowPos"]
    if pos == "left":
        x = margin
        y = max(top_bar, (mon_h - h) // 2)
    elif pos == "right":
        x = max(margin, mon_w - w - margin)
        y = max(top_bar, (mon_h - h) // 2)
    elif pos == "top-right":
        x = max(margin, mon_w - w - margin)
        y = top_bar
    elif pos == "bottom-right":
        x = max(margin, mon_w - w - margin)
        y = max(top_bar, mon_h - h - margin)
    else:  # center
        x = max(margin, (mon_w - w) // 2)
        y = max(top_bar, (mon_h - h) // 2)

    cmds = [
        f'hl.dsp.window.float({{ window = "{window_ref}", action = "on" }})',
        f'hl.dsp.window.resize({{ window = "{window_ref}", x = {w}, y = {h} }})',
        f'hl.dsp.window.move({{ window = "{window_ref}", x = {x}, y = {y} }})',
    ]
    batch = " ; ".join(f"dispatch {c}" for c in cmds)
    res = run_cmd(["hyprctl", "--batch", batch], timeout=5)
    if res.returncode != 0:
        for c in cmds:
            run_cmd(["hyprctl", "dispatch", c], timeout=4)
    return True, f"Floating {cfg['sizePreset']} at {pos} ({w}x{h})."


def cmd_status() -> int:
    cfg = load_config()
    wd = get_waydroid_status()
    win = get_waydroid_window()
    out = {
        "session": wd["session"],
        "running": wd["running"],
        "container": wd["container"],
        "ip": wd["ip"],
        "windowOpen": win is not None,
        "windowFloating": bool(win.get("floating", False)) if win else cfg["floating"],
        "config": cfg,
    }
    print(json.dumps(out))
    return 0


def cmd_start() -> int:
    subprocess.Popen(
        [waydroid_bin()],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    print("Starting Waydroid...")
    return 0


def cmd_stop() -> int:
    res = run_cmd([waydroid_bin(), "session", "stop"], timeout=20)
    if res.returncode != 0:
        print((res.stderr or res.stdout or "Failed to stop Waydroid").strip(), file=sys.stderr)
        return 1
    print("Waydroid session stopped.")
    return 0


def cmd_window(args: argparse.Namespace) -> int:
    cfg = load_config()
    if args.floating is not None:
        cfg["floating"] = args.floating == "on"
    if args.pos is not None:
        cfg["windowPos"] = args.pos
        cfg["floating"] = True
    if args.size is not None:
        cfg["sizePreset"] = args.size
        cfg["floating"] = True
    save_config(cfg)
    ok, msg = apply_window_layout(cfg)
    print(msg)
    return 0 if ok else 1


def cmd_bar_section(section: str) -> int:
    cfg = load_config()
    cfg["barSection"] = section
    save_config(cfg)
    omarchy_bin = shutil.which("omarchy") or "/usr/bin/omarchy"
    res = run_cmd([omarchy_bin, "bar", "move", PLUGIN_ID, "--section", section], timeout=10)
    if res.returncode != 0:
        res2 = run_cmd([omarchy_bin, "bar", "put", PLUGIN_ID, "--section", section], timeout=10)
        if res2.returncode != 0:
            print((res.stderr or res2.stderr or "Failed to move bar widget").strip(), file=sys.stderr)
            return 1
    print(f"Moved widget to bar section: {section}")
    return 0


def cmd_ui(preset: str) -> int:
    cfg = load_config()
    cfg["uiPreset"] = preset
    save_config(cfg)
    ui_bin = shutil.which("omarchy-install-waydroid-ui") or "/usr/bin/omarchy-install-waydroid-ui"
    if not os.access(ui_bin, os.X_OK):
        print("omarchy-install-waydroid-ui not installed.", file=sys.stderr)
        return 1
    res = run_cmd([ui_bin, preset], timeout=90)
    if res.returncode != 0:
        print((res.stderr or res.stdout or f"Failed to apply preset {preset}").strip(), file=sys.stderr)
        return 1
    print(f"Applied Android UI preset: {preset}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("status")
    sub.add_parser("start")
    sub.add_parser("stop")

    p_win = sub.add_parser("window")
    p_win.add_argument("--floating", choices=("on", "off"))
    p_win.add_argument("--pos", choices=VALID_POSITIONS)
    p_win.add_argument("--size", choices=tuple(VALID_SIZES.keys()))

    p_bar = sub.add_parser("bar-section")
    p_bar.add_argument("section", choices=VALID_BAR_SECTIONS)

    p_ui = sub.add_parser("ui")
    p_ui.add_argument("preset", choices=VALID_UI_PRESETS)

    args = parser.parse_args()
    if args.cmd == "status":
        return cmd_status()
    if args.cmd == "start":
        return cmd_start()
    if args.cmd == "stop":
        return cmd_stop()
    if args.cmd == "window":
        return cmd_window(args)
    if args.cmd == "bar-section":
        return cmd_bar_section(args.section)
    if args.cmd == "ui":
        return cmd_ui(args.preset)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())

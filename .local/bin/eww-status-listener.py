#!/usr/bin/env python3
import glob
import json
import os
import re
import shutil
import subprocess
import time


def run(cmd):
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=1.2)
        if res.returncode == 0:
            return res.stdout.strip()
    except Exception:
        pass
    return ""


def get_audio():
    out_pct, out_muted = 0, False
    in_pct, in_muted = 0, False

    if shutil.which("pactl"):
        vol_out = run(["pactl", "get-sink-volume", "@DEFAULT_SINK@"])
        m = re.search(r"(\d+)%", vol_out)
        if m:
            out_pct = int(m.group(1))
        mute_out = run(["pactl", "get-sink-mute", "@DEFAULT_SINK@"])
        out_muted = "yes" in mute_out.lower()

        vol_in = run(["pactl", "get-source-volume", "@DEFAULT_SOURCE@"])
        m = re.search(r"(\d+)%", vol_in)
        if m:
            in_pct = int(m.group(1))
        mute_in = run(["pactl", "get-source-mute", "@DEFAULT_SOURCE@"])
        in_muted = "yes" in mute_in.lower()

    return out_pct, out_muted, in_pct, in_muted


def get_brightness():
    paths = sorted(glob.glob("/sys/class/backlight/*"))
    for p in paths:
        cur_p = os.path.join(p, "brightness")
        max_p = os.path.join(p, "max_brightness")
        if os.path.exists(cur_p) and os.path.exists(max_p):
            try:
                cur = float(open(cur_p, encoding="utf-8").read().strip())
                mx = float(open(max_p, encoding="utf-8").read().strip())
                if mx > 0:
                    pct = int(round((cur / mx) * 100.0))
                    return True, max(0, min(100, pct))
            except Exception:
                pass
    return False, 0


def get_keyboard_layout():
    if shutil.which("setxkbmap"):
        q = run(["setxkbmap", "-query"])
        for line in q.splitlines():
            if line.strip().startswith("layout:"):
                val = line.split(":", 1)[1].strip()
                first = val.split(",")[0].strip() if val else "US"
                return (first or "US").upper()
    return "BR"


def get_network():
    if shutil.which("nmcli"):
        active = run(["nmcli", "-t", "-f", "TYPE,NAME,DEVICE", "connection", "show", "--active"])
        for line in active.splitlines():
            parts = line.split(":")
            if len(parts) >= 2:
                ctype = parts[0].strip().lower()
                cname = parts[1].strip()
                if "wireless" in ctype or "wifi" in ctype:
                    return "wifi", cname or "Wi-Fi"
                if "ethernet" in ctype:
                    return "ethernet", cname or "Cabo"

    # Fallback via /sys/class/net
    for iface in sorted(os.listdir("/sys/class/net")):
        if iface == "lo":
            continue
        operstate_p = f"/sys/class/net/{iface}/operstate"
        if os.path.exists(operstate_p):
            state = open(operstate_p, encoding="utf-8").read().strip()
            if state == "up":
                if os.path.exists(f"/sys/class/net/{iface}/wireless"):
                    return "wifi", iface
                return "ethernet", iface

    return "offline", "Off"


def main():
    last_out = ""
    while True:
        out_pct, out_muted, in_pct, in_muted = get_audio()
        has_bri, bri_pct = get_brightness()
        kbd = get_keyboard_layout()
        net_type, net_label = get_network()

        payload = {
            "out_vol": out_pct,
            "out_muted": out_muted,
            "in_vol": in_pct,
            "in_muted": in_muted,
            "has_brightness": has_bri,
            "brightness": bri_pct,
            "kbd": kbd,
            "net_type": net_type,
            "net_label": net_label,
        }
        out = json.dumps(payload, ensure_ascii=False)
        if out != last_out:
            print(out, flush=True)
            last_out = out
        time.sleep(0.35)


if __name__ == "__main__":
    main()

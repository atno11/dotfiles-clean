#!/usr/bin/env python3
import hashlib
import json
import os
import subprocess
import time
import urllib.request

COVER_DIR = "/tmp/eww-media-covers"
os.makedirs(COVER_DIR, exist_ok=True)
_last_art_url = ""
_last_cover_path = ""


def run(cmd):
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=1.5)
        if res.returncode == 0:
            return res.stdout.strip()
    except Exception:
        pass
    return ""


def get_cover_path(art_url):
    global _last_art_url, _last_cover_path
    if not art_url:
        return ""
    if art_url == _last_art_url and _last_cover_path and os.path.exists(_last_cover_path):
        return _last_cover_path
    if art_url.startswith("file://"):
        path = art_url[7:]
        _last_art_url = art_url
        _last_cover_path = path if os.path.exists(path) else ""
        return _last_cover_path
    if art_url.startswith("http://") or art_url.startswith("https://"):
        h = hashlib.md5(art_url.encode("utf-8")).hexdigest()
        dest = os.path.join(COVER_DIR, f"{h}.jpg")
        if os.path.exists(dest) and os.path.getsize(dest) > 0:
            _last_art_url = art_url
            _last_cover_path = dest
            return dest
        try:
            req = urllib.request.Request(art_url, headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(req, timeout=2.0) as resp:
                data = resp.read()
                if data:
                    with open(dest, "wb") as f:
                        f.write(data)
                    _last_art_url = art_url
                    _last_cover_path = dest
                    return dest
        except Exception:
            pass
    return _last_cover_path


def detect_source(player):
    p = (player or "").lower()
    if "spotify" in p:
        return "spotify"
    if any(k in p for k in ("youtube", "firefox", "chromium", "chrome", "brave", "vivaldi")):
        return "youtube"
    return "generic"


def parse_float(val, default=0.0):
    try:
        return float(val)
    except Exception:
        return default


def build_payload():
    players_raw = run(["playerctl", "-l"])
    players = [line.strip() for line in players_raw.splitlines() if line.strip()]
    if not players:
        return {
            "active": False,
            "source": "none",
            "player": "",
            "status": "Stopped",
            "title": "",
            "artist": "",
            "progress": 0,
            "art": "",
            "cover_path": "",
            "shuffle": "Off",
            "volume": 50,
        }

    chosen = players[0]
    for p in players:
        st = run(["playerctl", "-p", p, "status"])
        if st == "Playing":
            chosen = p
            break

    status = run(["playerctl", "-p", chosen, "status"]) or "Stopped"
    title = run(["playerctl", "-p", chosen, "metadata", "xesam:title"])
    artist = run(["playerctl", "-p", chosen, "metadata", "xesam:artist"])
    art = run(["playerctl", "-p", chosen, "metadata", "mpris:artUrl"])
    length_us = parse_float(run(["playerctl", "-p", chosen, "metadata", "mpris:length"]), 0.0)
    pos_s = parse_float(run(["playerctl", "-p", chosen, "position"]), 0.0)

    progress = 0
    if length_us > 0:
        progress = max(0, min(100, int((pos_s / (length_us / 1_000_000.0)) * 100)))

    shuffle_raw = run(["playerctl", "-p", chosen, "shuffle"])
    shuffle = "On" if shuffle_raw.strip().lower() in ("on", "true", "1") else "Off"

    vol_raw = parse_float(run(["playerctl", "-p", chosen, "volume"]), 0.5)
    volume = max(0, min(100, int(round(vol_raw * 100))))

    cover_path = get_cover_path(art)
    source = detect_source(chosen)

    return {
        "active": bool(title or status in ("Playing", "Paused")),
        "source": source,
        "player": chosen,
        "status": status,
        "title": title,
        "artist": artist,
        "progress": progress,
        "art": art,
        "cover_path": cover_path,
        "shuffle": shuffle,
        "volume": volume,
    }


def main():
    last_out = ""
    while True:
        payload = build_payload()
        out = json.dumps(payload, ensure_ascii=False)
        if out != last_out:
            print(out, flush=True)
            last_out = out
        time.sleep(0.5)


if __name__ == "__main__":
    main()

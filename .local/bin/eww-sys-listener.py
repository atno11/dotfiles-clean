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


def read_cpu_times():
    with open("/proc/stat", "r", encoding="utf-8") as f:
        line = f.readline()
    parts = [float(x) for x in line.split()[1:]]
    idle = parts[3] + (parts[4] if len(parts) > 4 else 0.0)
    total = sum(parts)
    return idle, total


def read_cpu_temp():
    # 1. Tenta hwmon com nome coretemp ou k10temp / zenpower
    for hw_dir in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        name_p = os.path.join(hw_dir, "name")
        if not os.path.exists(name_p):
            continue
        try:
            name = open(name_p, encoding="utf-8").read().strip().lower()
        except Exception:
            continue
        if any(k in name for k in ("k10temp", "zenpower", "coretemp", "cpu")):
            for inp in sorted(glob.glob(os.path.join(hw_dir, "temp*_input"))):
                try:
                    raw = float(open(inp, encoding="utf-8").read().strip())
                    c = int(round(raw / 1000.0 if raw > 200 else raw))
                    if 0 < c < 130:
                        return c
                except Exception:
                    pass

    # 2. Fallback em /sys/class/thermal
    for tz in sorted(glob.glob("/sys/class/thermal/thermal_zone*")):
        temp_p = os.path.join(tz, "temp")
        type_p = os.path.join(tz, "type")
        if not os.path.exists(temp_p):
            continue
        try:
            tz_type = open(type_p, encoding="utf-8").read().strip().lower() if os.path.exists(type_p) else ""
            if tz_type and not any(k in tz_type for k in ("x86_pkg", "cpu", "acpitz", "tctl", "soc")):
                continue
            raw = float(open(temp_p, encoding="utf-8").read().strip())
            c = int(round(raw / 1000.0 if raw > 200 else raw))
            if 0 < c < 130:
                return c
        except Exception:
            pass

    # 3. Fallback via lm-sensors
    if shutil.which("sensors"):
        out = run(["sensors"])
        for line in out.splitlines():
            if any(k in line.lower() for k in ("tctl", "tdie", "package id 0", "cpu")):
                m = re.search(r"([+-]?\d+(?:\.\d+)?)°C", line)
                if m:
                    return int(round(float(m.group(1))))

    return 0


def read_mem_usage():
    mem = {}
    with open("/proc/meminfo", "r", encoding="utf-8") as f:
        for line in f:
            key, val = line.split(":", 1)
            num = float(val.strip().split()[0])
            mem[key] = num
    total = mem.get("MemTotal", 1.0)
    avail = mem.get("MemAvailable", mem.get("MemFree", 0.0))
    used_pct = int(round(max(0.0, min(100.0, ((total - avail) / total) * 100.0))))
    used_gb = round((total - avail) / (1024 * 1024), 1)
    total_gb = round(total / (1024 * 1024), 1)
    return used_pct, f"{used_gb}/{total_gb}G"


def find_amd_gpu_device():
    for card_dir in sorted(glob.glob("/sys/class/drm/card[0-9]*")):
        dev = os.path.join(card_dir, "device")
        if not os.path.isdir(dev):
            continue
        busy_p = os.path.join(dev, "gpu_busy_percent")
        uevent_p = os.path.join(dev, "uevent")
        driver_is_amd = False
        if os.path.exists(uevent_p):
            try:
                uev = open(uevent_p, encoding="utf-8").read().lower()
                if "driver=amdgpu" in uev:
                    driver_is_amd = True
            except Exception:
                pass
        if os.path.exists(busy_p) or driver_is_amd:
            return dev
    return ""


def read_gpu_stats():
    amd_dev = find_amd_gpu_device()
    if amd_dev:
        gpu_pct = 0
        gpu_temp = 0

        busy_p = os.path.join(amd_dev, "gpu_busy_percent")
        if os.path.exists(busy_p):
            try:
                gpu_pct = int(round(float(open(busy_p, encoding="utf-8").read().strip())))
                gpu_pct = max(0, min(100, gpu_pct))
            except Exception:
                pass

        # Temperatura do edge/junction no hwmon da própria GPU
        hw_temps = sorted(glob.glob(os.path.join(amd_dev, "hwmon", "hwmon*", "temp*_input")))
        for tp in hw_temps:
            try:
                raw = float(open(tp, encoding="utf-8").read().strip())
                c = int(round(raw / 1000.0 if raw > 200 else raw))
                if 0 < c < 130:
                    gpu_temp = c
                    break
            except Exception:
                pass

        return gpu_pct, gpu_temp, "GPU"

    # Fallback NVIDIA via nvidia-smi
    if shutil.which("nvidia-smi"):
        out = run(["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu", "--format=csv,noheader,nounits"])
        if out:
            parts = [p.strip() for p in out.splitlines()[0].split(",")]
            try:
                pct = int(round(float(parts[0])))
                temp = int(round(float(parts[1]))) if len(parts) > 1 else 0
                return max(0, min(100, pct)), max(0, temp), "GPU"
            except Exception:
                pass

    return 0, 0, "GPU"


def main():
    prev_idle, prev_total = read_cpu_times()
    last_out = ""
    while True:
        time.sleep(1.0)
        curr_idle, curr_total = read_cpu_times()
        d_idle = curr_idle - prev_idle
        d_total = curr_total - prev_total
        prev_idle, prev_total = curr_idle, curr_total

        cpu_pct = 0
        if d_total > 0:
            cpu_pct = int(round(max(0.0, min(100.0, (1.0 - (d_idle / d_total)) * 100.0))))

        cpu_temp = read_cpu_temp()
        mem_pct, mem_label = read_mem_usage()
        gpu_pct, gpu_temp, gpu_label = read_gpu_stats()

        payload = {
            "cpu": cpu_pct,
            "cpu_temp": cpu_temp,
            "mem": mem_pct,
            "mem_text": mem_label,
            "gpu": gpu_pct,
            "gpu_temp": gpu_temp,
            "gpu_text": gpu_label,
        }
        out = json.dumps(payload, ensure_ascii=False)
        if out != last_out:
            print(out, flush=True)
            last_out = out


if __name__ == "__main__":
    main()

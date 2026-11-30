#!/usr/bin/env python3
"""Recorta la captura maestra del reflector en un PCAP por fase del Caso 6.

La captura maestra la produce tcpdump dentro del contenedor reflector.
Las fronteras temporales las escribe case6_udp.sh en /lab/cu6_phases.json.
"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

MASTER = "/captures/CU6_reflector_all.pcap"
PHASES = "/lab/cu6_phases.json"
OUT = Path("/captures")

NAMES = {
    "baseline": "CU6_01_udp_baseline.pcap",
    "dns_amp": "CU6_02_dns_amplification.pcap",
    "ntp_monlist": "CU6_03_ntp_monlist.pcap",
    "ssdp_mssearch": "CU6_04_ssdp_mssearch.pcap",
}


def main() -> None:
    phases = json.loads(Path(PHASES).read_text(encoding="utf-8"))
    if not Path(MASTER).exists():
        raise SystemExit(f"no existe la captura maestra {MASTER}")

    for key, out_name in NAMES.items():
        if key not in phases:
            continue
        start = phases[key]["inicio"]
        end = phases[key]["fin"]
        dest = OUT / out_name
        # frame.time_epoch tiene precisión de microsegundos y ambos
        # contenedores comparten el reloj del host, así que la ventana
        # coincide exactamente con la fase generada.
        cmd = [
            "tshark", "-r", MASTER,
            "-Y", f"frame.time_epoch >= {start} && frame.time_epoch <= {end}",
            "-w", str(dest),
        ]
        if dest.exists():
            dest.unlink()
        subprocess.run(cmd, capture_output=True, text=True, check=False)
        n = subprocess.run(
            ["tshark", "-r", str(dest), "-T", "fields", "-e", "frame.number"],
            capture_output=True, text=True, check=False,
        ).stdout.strip().splitlines()
        print(f"{out_name:<34} {len(n):>4} tramas")


if __name__ == "__main__":
    main()

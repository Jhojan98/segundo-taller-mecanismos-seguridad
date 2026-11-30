#!/usr/bin/env python3
"""Exporta los extractos de paquetes usados en las figuras de los casos 2 y 6.

Genera TSV con tabuladores a partir de las PCAP; figures.py los convierte en
paneles de terminal legibles para el informe.
"""

from __future__ import annotations

import subprocess

JOBS = [
    (
        "/captures/CU2_01_dns_baseline.pcap",
        "dns.flags.response==0",
        ["frame.number", "frame.time_relative", "ip.src", "ip.dst",
         "udp.srcport", "dns.qry.name", "dns.qry.type", "frame.len"],
        "/lab/cu2_baseline_packets.tsv",
    ),
    (
        "/captures/CU2_02_dns_tunnel.pcap",
        "dns.flags.response==0",
        ["frame.number", "frame.time_relative", "ip.src", "ip.dst",
         "udp.srcport", "dns.qry.name", "dns.qry.type", "frame.len"],
        "/lab/cu2_tunnel_packets.tsv",
    ),
    (
        "/captures/CU6_02_dns_amplification.pcap",
        "",
        ["frame.number", "frame.time_relative", "ip.src", "ip.dst",
         "udp.srcport", "udp.dstport", "frame.len", "ip.flags.mf",
         "ip.frag_offset", "_ws.col.Info"],
        "/lab/cu6_dns_packets.tsv",
    ),
    (
        "/captures/CU6_03_ntp_monlist.pcap",
        "",
        ["frame.number", "frame.time_relative", "ip.src", "ip.dst",
         "udp.srcport", "udp.dstport", "frame.len", "_ws.col.Info"],
        "/lab/cu6_ntp_packets.tsv",
    ),
    (
        "/captures/CU6_04_ssdp_mssearch.pcap",
        "",
        ["frame.number", "frame.time_relative", "ip.src", "ip.dst",
         "udp.srcport", "udp.dstport", "frame.len", "_ws.col.Info"],
        "/lab/cu6_ssdp_packets.tsv",
    ),
]


def main() -> None:
    for pcap, dfilter, fields, out in JOBS:
        cmd = ["tshark", "-r", pcap]
        if dfilter:
            cmd += ["-Y", dfilter]
        cmd += ["-T", "fields"]
        for f in fields:
            cmd += ["-e", f]
        res = subprocess.run(cmd, capture_output=True, text=True, check=False)
        lines = [ln for ln in res.stdout.splitlines() if ln.strip()]
        with open(out, "w", encoding="utf-8") as fh:
            for ln in lines:
                fh.write(ln.replace("\t", "\\") + "\n")
        print(f"{out:<40} {len(lines):>4} filas")


if __name__ == "__main__":
    main()

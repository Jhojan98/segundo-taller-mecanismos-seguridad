#!/usr/bin/env python3
"""Análisis cuantitativo del Caso 6 (reflexión/amplificación UDP).

Distingue peticiones y respuestas por dirección respecto del reflector
(172.28.50.53) y calcula el factor de amplificación en bytes y en tramas.
"""

from __future__ import annotations

import csv
import json
import subprocess
from collections import Counter

REFLECTOR = "172.28.50.53"
VICTIM = "172.28.50.20"

FILES = {
    "baseline": "/captures/CU6_01_udp_baseline.pcap",
    "dns_amp": "/captures/CU6_02_dns_amplification.pcap",
    "ntp_monlist": "/captures/CU6_03_ntp_monlist.pcap",
    "ssdp_mssearch": "/captures/CU6_04_ssdp_mssearch.pcap",
}
VICTIM_FILE = "/captures/CU6_05_victim_inbound.pcap"

FIELDS = [
    "frame.number", "frame.time_relative", "ip.src", "ip.dst", "ip.len",
    "frame.len", "udp.srcport", "udp.dstport", "dns.flags.response",
    "dns.qry.name", "dns.qry.type", "ip.flags.mf", "ip.frag_offset",
]


def parse_pcap(path: str):
    # Sin filtro de display: tshark atribuye el datagrama reensamblado a la
    # trama del último fragmento, de modo que filtrar por "udp" ocultaría
    # el primer fragmento y subestimaría el volumen de la respuesta.
    cmd = ["tshark", "-r", path, "-T", "fields"]
    for f in FIELDS:
        cmd += ["-e", f]
    out = subprocess.run(cmd, capture_output=True, text=True, check=False).stdout
    rows = []
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) < len(FIELDS):
            parts += [""] * (len(FIELDS) - len(parts))
        rows.append(dict(zip(FIELDS, parts)))
    return rows


def analyze(path: str, label: str):
    rows = parse_pcap(path)
    req = [r for r in rows if r["ip.dst"] == REFLECTOR]
    resp = [r for r in rows if r["ip.src"] == REFLECTOR]
    sizes = [int(r["frame.len"]) for r in rows if r["frame.len"]]
    duration = 0.0
    if rows:
        t = [float(r["frame.time_relative"]) for r in rows]
        duration = max(t) - min(t)

    req_bytes = sum(int(r["frame.len"]) for r in req if r["frame.len"])
    resp_bytes = sum(int(r["frame.len"]) for r in resp if r["frame.len"])
    fragments = sum(1 for r in resp if r["ip.flags.mf"] == "True" or
                    (r["ip.frag_offset"] and int(r["ip.frag_offset"]) > 0))
    dns_resp = sum(1 for r in resp if r["dns.flags.response"] == "True")
    ports = Counter(r["udp.dstport"] for r in req)
    proto = {"53": "DNS", "123": "NTP", "1900": "SSDP"}
    summary = {
        "archivo": path.split("/")[-1],
        "fase": label,
        "tramas": len(rows),
        "bytes": sum(sizes),
        "duracion_s": round(duration, 3),
        "tramas_por_s": round(len(rows) / duration, 1) if duration else 0,
        "kbps": round(8 * sum(sizes) / duration / 1000, 1) if duration else 0,
        "peticiones": len(req),
        "respuestas_tramas": len(resp),
        "mensajes_dns_respuesta": dns_resp,
        "bytes_peticiones": req_bytes,
        "bytes_respuestas": resp_bytes,
        "factor_amplificacion_bytes": round(resp_bytes / req_bytes, 1) if req_bytes else 0,
        "factor_amplificacion_tramas": round(len(resp) / len(req), 1) if req else 0,
        "bytes_peticion_promedio": round(req_bytes / len(req), 1) if req else 0,
        "bytes_respuesta_promedio": round(resp_bytes / len(resp), 1) if resp else 0,
        "victimas_unicas": sorted({r["ip.dst"] for r in resp}),
        "puertos_destino": {proto.get(k, k): v for k, v in ports.items()},
        "respuestas_fragmentadas": fragments,
    }
    return summary, rows


def victim_view(path: str):
    rows = parse_pcap(path)
    inbound = [r for r in rows if r["ip.src"] == REFLECTOR]
    sizes = [int(r["frame.len"]) for r in inbound if r["frame.len"]]
    duration = 0.0
    if rows:
        t = [float(r["frame.time_relative"]) for r in rows]
        duration = max(t) - min(t)
    return {
        "archivo": path.split("/")[-1],
        "fase": "Vista de la víctima",
        "tramas": len(inbound),
        "bytes": sum(sizes),
        "duracion_s": round(duration, 3),
        "tramas_por_s": round(len(inbound) / duration, 1) if duration else 0,
        "kbps": round(8 * sum(sizes) / duration / 1000, 1) if duration else 0,
        "puertos_origen": dict(Counter(r["udp.srcport"] for r in inbound)),
        "destinos_unicos": len({r["ip.dst"] for r in inbound}),
    }, rows


def main() -> None:
    summaries = []
    detail = []
    for key, path in FILES.items():
        summary, rows = analyze(path, key)
        summaries.append(summary)
        for r in rows:
            r["fase"] = key
            detail.append(r)

    victim, vrows = victim_view(VICTIM_FILE)
    summaries.append(victim)

    with open("/lab/cu6_summary.json", "w", encoding="utf-8") as fh:
        json.dump(summaries, fh, indent=2, ensure_ascii=False)
    if detail:
        with open("/lab/cu6_packets.csv", "w", newline="", encoding="utf-8") as fh:
            writer = csv.DictWriter(fh, fieldnames=list(detail[0].keys()))
            writer.writeheader()
            writer.writerows(detail)
    print(json.dumps(summaries, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()

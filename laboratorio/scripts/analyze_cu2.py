#!/usr/bin/env python3
"""Análisis cuantitativo del Caso 2 (DNS tunneling)."""

from __future__ import annotations

import csv
import json
import math
import subprocess
from collections import Counter

FILES = {
    "baseline": ("/captures/CU2_01_dns_baseline.pcap", "Resolución DNS legítima"),
    "tunnel": ("/captures/CU2_02_dns_tunnel.pcap", "Túnel DNS didáctico"),
    "burst": ("/captures/CU2_03_dns_burst.pcap", "Ráfaga legítima de nombres cortos"),
}
FIELDS = [
    "frame.number", "frame.time_relative", "ip.src", "ip.dst",
    "udp.srcport", "udp.dstport", "dns.flags.response", "dns.qry.name",
    "dns.qry.type", "frame.len",
]
TYPES = {"1": "A", "28": "AAAA", "16": "TXT", "5": "CNAME", "15": "MX"}


def parse_pcap(path: str):
    cmd = ["tshark", "-r", path, "-Y", "dns", "-T", "fields"]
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


def entropy(text: str) -> float:
    if not text:
        return 0.0
    counts = Counter(text)
    n = len(text)
    return -sum((c / n) * math.log2(c / n) for c in counts.values())


def analyze(path: str, label: str):
    rows = parse_pcap(path)
    queries = []
    responses = 0
    resp_bytes = 0
    for r in rows:
        is_response = r["dns.flags.response"] == "True"
        size = int(r["frame.len"]) if r["frame.len"] else 0
        if is_response:
            responses += 1
            resp_bytes += size
            continue
        qname = (r["dns.qry.name"] or "").rstrip(".")
        if not qname:
            continue
        labels = [x for x in qname.split(".") if x]
        left = labels[0] if labels else ""
        # Subdominio = todo lo que está a la izquierda del dominio base.
        sub = ".".join(labels[:-2]) if len(labels) > 2 else left
        queries.append({
            "frame": int(r["frame.number"]),
            "time": float(r["frame.time_relative"]),
            "src": r["ip.src"],
            "dst": r["ip.dst"],
            "qname": qname,
            "qtype": TYPES.get(r["dns.qry.type"], r["dns.qry.type"]),
            "qname_len": len(qname),
            "labels": len(labels),
            "left_len": len(left),
            "left_entropy": round(entropy(left), 3),
            "sub_entropy": round(entropy(sub), 3),
            "frame_len": size,
        })

    times = [q["time"] for q in queries]
    duration = (max(times) - min(times)) if len(times) > 1 else 0.0
    intervals = [round(b - a, 4) for a, b in zip(times, times[1:])]
    unique_q = {q["qname"] for q in queries}
    summary = {
        "archivo": path.split("/")[-1],
        "fase": label,
        "consultas": len(queries),
        "respuestas": responses,
        "consultas_unicas": len(unique_q),
        "ratio_unicas": round(len(unique_q) / len(queries), 3) if queries else 0,
        "tipos": dict(Counter(q["qtype"] for q in queries)),
        "qname_longitud_promedio": round(sum(q["qname_len"] for q in queries) / len(queries), 1) if queries else 0,
        "qname_longitud_max": max((q["qname_len"] for q in queries), default=0),
        "etiquetas_max": max((q["labels"] for q in queries), default=0),
        "etiqueta_izquierda_longitud_promedio": round(sum(q["left_len"] for q in queries) / len(queries), 1) if queries else 0,
        "entropia_etiqueta_promedio": round(sum(q["left_entropy"] for q in queries) / len(queries), 3) if queries else 0,
        "entropia_subdominio_promedio": round(sum(q["sub_entropy"] for q in queries) / len(queries), 3) if queries else 0,
        "duracion_s": round(duration, 3),
        "consultas_por_s": round(len(queries) / duration, 2) if duration else 0,
        "intervalo_promedio_ms": round(1000 * sum(intervals) / len(intervals), 1) if intervals else 0,
        "intervalo_desviacion_ms": round(1000 * (sum((x - sum(intervals) / len(intervals)) ** 2 for x in intervals) / len(intervals)) ** 0.5, 1) if intervals else 0,
        "bytes_consulta_promedio": round(sum(q["frame_len"] for q in queries) / len(queries), 1) if queries else 0,
        "bytes_respuesta_promedio": round(resp_bytes / responses, 1) if responses else 0,
        "origenes_unicos": len({q["src"] for q in queries}),
    }
    return summary, queries


def main() -> None:
    summaries = []
    all_queries = []
    for key, (path, label) in FILES.items():
        summary, queries = analyze(path, label)
        summaries.append(summary)
        for q in queries:
            q["fase"] = key
            all_queries.append(q)

    with open("/lab/cu2_summary.json", "w", encoding="utf-8") as fh:
        json.dump(summaries, fh, indent=2, ensure_ascii=False)
    with open("/lab/cu2_queries.csv", "w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=list(all_queries[0].keys()))
        writer.writeheader()
        writer.writerows(all_queries)
    print(json.dumps(summaries, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()

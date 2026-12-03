#!/usr/bin/env python3
"""Métricas de las capturas del laboratorio para el montaje de los casos.

Se ejecuta DENTRO del contenedor lab-analyst y usa `tshark` para leer las
capturas. No modifica los archivos: solo imprime un resumen en español.

Uso:
  python3 /scripts/montar/analisis.py cu1 handshake.pcap flood.pcap
  python3 /scripts/montar/analisis.py cu2 baseline.pcap tunnel.pcap burst.pcap
  python3 /scripts/montar/analisis.py cu4 benign.pcap flash.pcap flood.pcap
  python3 /scripts/montar/analisis.py cu5 captura.pcapng
  python3 /scripts/montar/analisis.py cu6 baseline.pcap dns.pcap ntp.pcap ssdp.pcap
  python3 /scripts/montar/analisis.py cu6 baseline.pcap dns.pcap ntp.pcap ssdp.pcap victima.pcap
  python3 /scripts/montar/analisis.py cu7 baseline.pcap sweep.pcap tunnel.pcap
  python3 /scripts/montar/analisis.py cu8 syn.pcap service.pcap udp.pcap
"""
import math
import statistics
import subprocess
import sys
from collections import Counter

SEP = "-" * 72

# La consola del contenedor es UTF-8; en Windows también forzamos UTF-8 para
# que las flechas y símbolos no rompan la salida si se ejecuta fuera de Docker.
for _flujo in (sys.stdout, sys.stderr):
    try:
        _flujo.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass


def morir(msg):
    print(msg)
    sys.exit(1)


def tshark(pcap, campos, filtro=None):
    cmd = ["tshark", "-r", pcap, "-T", "fields",
           "-E", "separator=\t", "-E", "occurrence=f"]
    if filtro:
        cmd += ["-Y", filtro]
    for c in campos:
        cmd += ["-e", c]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, errors="replace")
    except FileNotFoundError:
        morir("ERROR: no se encontró tshark dentro del contenedor.")
    if p.returncode != 0:
        morir(f"ERROR: tshark no pudo leer {pcap}\n{p.stderr.strip()}")
    filas = []
    for ln in p.stdout.splitlines():
        if not ln.strip():
            continue
        partes = ln.split("\t")
        if len(partes) < len(campos):
            partes += [""] * (len(campos) - len(partes))
        filas.append(dict(zip(campos, partes)))
    return filas


def tshark_texto(pcap, extra):
    cmd = ["tshark", "-r", pcap] + extra
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, errors="replace")
    except FileNotFoundError:
        morir("ERROR: no se encontró tshark dentro del contenedor.")
    if p.returncode != 0:
        morir(f"ERROR: tshark no pudo leer {pcap}\n{p.stderr.strip()}")
    return p.stdout


def flag(v):
    return str(v).strip().lower() in ("1", "true", "yes")


def afloat(v, defecto=0.0):
    try:
        return float(str(v).strip())
    except (TypeError, ValueError):
        return defecto


def entropia(datos):
    if not datos:
        return 0.0
    c = Counter(datos)
    n = len(datos)
    return -sum((v / n) * math.log2(v / n) for v in c.values())


def proporcion_imprimible(datos):
    if not datos:
        return 0.0
    return sum(1 for b in datos if 32 <= b <= 126) / len(datos)


def leer_payload_tshark(hexadecimal):
    s = str(hexadecimal or "").strip().replace(":", "").replace(" ", "")
    if not s:
        return b""
    try:
        return bytes.fromhex(s)
    except ValueError:
        return b""


def encabezado(titulo):
    print()
    print("=" * 72)
    print(titulo)
    print("=" * 72)


def tabla(cabeceras, filas):
    anchos = [len(str(c)) for c in cabeceras]
    for fila in filas:
        for i, valor in enumerate(fila):
            anchos[i] = max(anchos[i], len(str(valor)))
    formato = "  ".join(f"{{:<{w}}}" for w in anchos)
    print(formato.format(*cabeceras))
    print("  ".join("-" * w for w in anchos))
    for fila in filas:
        print(formato.format(*[str(v) for v in fila]))


# --------------------------------------------------------------------- Caso 1
def caso1(handshake, flood):
    encabezado("CASO 1 · Handshake TCP y SYN Flood")

    hs = tshark(handshake, ["frame.time_relative", "ip.src", "ip.dst",
                            "tcp.flags.syn", "tcp.flags.ack", "tcp.flags.reset"])
    syn = sum(1 for r in hs if flag(r["tcp.flags.syn"]) and not flag(r["tcp.flags.ack"]))
    synack = sum(1 for r in hs if flag(r["tcp.flags.syn"]) and flag(r["tcp.flags.ack"]))
    ack = sum(1 for r in hs if flag(r["tcp.flags.ack"]) and not flag(r["tcp.flags.syn"]))
    rst = sum(1 for r in hs if flag(r["tcp.flags.reset"]))
    print("\nHandshake capturado (tráfico propio del analista):")
    print(f"  SYN={syn}  SYN/ACK={synack}  ACK={ack}  RST={rst}")
    if syn and synack and ack:
        print("  Lectura: handshake de tres vías completo (SYN → SYN/ACK → ACK).")
        if rst:
            print(f"  Nota: {rst} RST adicional(es); pueden ser de otra conexión y no")
            print("  invalidan el handshake observado.")
    else:
        print("  Lectura: no se observó un handshake completo; repita la captura.")

    fl = tshark(flood, ["frame.time_relative", "ip.src", "ip.dst",
                        "tcp.flags.syn", "tcp.flags.ack", "tcp.flags.reset", "frame.len"])
    if not fl:
        morir("ERROR: la captura del flood está vacía.")

    syn_only = [r for r in fl if flag(r["tcp.flags.syn"]) and not flag(r["tcp.flags.ack"])]
    synack_fl = [r for r in fl if flag(r["tcp.flags.syn"]) and flag(r["tcp.flags.ack"])]
    rst_fl = [r for r in fl if flag(r["tcp.flags.reset"])]
    fuentes = Counter(r["ip.src"] for r in syn_only)
    inicio = min(afloat(r["frame.time_relative"]) for r in fl)
    fin = max(afloat(r["frame.time_relative"]) for r in fl)
    dur = max(fin - inicio, 1e-9)
    tasa = len(syn_only) / dur

    print("\nCaptura del flood (lado del analista):")
    print(f"  Tramas totales: {len(fl)}")
    print(f"  SYN sin ACK:    {len(syn_only)}")
    print(f"  SYN/ACK vistos: {len(synack_fl)}")
    print(f"  RST vistos:     {len(rst_fl)}")
    print(f"  Fuentes únicas: {len(fuentes)}")
    print(f"  Duración:       {dur:.1f} s")
    print(f"  Tasa de SYN:    {tasa:.0f} SYN/s")
    print("\n  Top 5 orígenes (direcciones RFC 5737, no enrutables):")
    for ip, n in fuentes.most_common(5):
        print(f"    {ip:16s} {n:6d} SYN")
    print("\n  Lectura: el analista ve los SYN que emite; las respuestas van a")
    print("  direcciones falsificadas y no vuelven por eth0. El volumen y la")
    print("  cantidad de orígenes distintos son la señal del flood.")


# --------------------------------------------------------------------- Caso 2
def _metricas_dns(pcap):
    filas = tshark(pcap, ["frame.time_relative", "dns.flags.response",
                          "dns.qry.name", "frame.len"], filtro="dns")
    q = [r for r in filas if not flag(r["dns.flags.response"])]
    r = [r for r in filas if flag(r["dns.flags.response"])]
    nombres = [x["dns.qry.name"].rstrip(".") for x in q if x["dns.qry.name"].strip()]
    unicos = len(set(nombres))
    largos = [len(n) for n in nombres]
    primeras = [n.split(".")[0] for n in nombres]
    ents = [entropia(p.encode("utf-8", "replace")) for p in primeras]
    tiempos = [afloat(x["frame.time_relative"]) for x in q]
    if len(tiempos) >= 2:
        dur = max(tiempos) - min(tiempos)
        difs = [b - a for a, b in zip(tiempos, tiempos[1:])]
        intervalo = statistics.mean(difs) * 1000 if difs else 0
    else:
        dur = 0
        intervalo = 0
    tasa = len(q) / dur if dur > 0 else 0
    bytes_q = statistics.mean([int(x["frame.len"]) for x in q]) if q else 0
    bytes_r = statistics.mean([int(x["frame.len"]) for x in r]) if r else 0
    return {
        "consultas": len(q),
        "respuestas": len(r),
        "unicos": unicos,
        "largo_prom": statistics.mean(largos) if largos else 0,
        "largo_max": max(largos) if largos else 0,
        "entropia": statistics.mean(ents) if ents else 0,
        "tasa": tasa,
        "intervalo": intervalo,
        "bytes_q": bytes_q,
        "bytes_r": bytes_r,
    }


def caso2(baseline, tunnel, burst):
    encabezado("CASO 2 · Túnel DNS sobre consultas TXT")
    escenarios = [("Línea base", baseline), ("Túnel", tunnel), ("Ráfaga", burst)]
    filas = []
    datos = {}
    for nombre, ruta in escenarios:
        m = _metricas_dns(ruta)
        datos[nombre] = m
        filas.append([nombre, m["consultas"], m["unicos"],
                      f"{m['largo_prom']:.0f}/{m['largo_max']}",
                      f"{m['entropia']:.2f}", f"{m['tasa']:.2f}",
                      f"{m['intervalo']:.0f}",
                      f"{m['bytes_q']:.0f}/{m['bytes_r']:.0f}"])
    tabla(["Escenario", "Cons.", "Únicas", "qname med/máx", "Entropía",
           "q/s", "Int. ms", "Bytes q/r"], filas)

    print("\nLectura:")
    t = datos["Túnel"]
    b = datos["Ráfaga"]
    print(f"  Túnel: nombres de hasta {t['largo_max']} caracteres, "
          f"entropía {t['entropia']:.2f} bits/carácter y {t['unicos']} nombres únicos.")
    print(f"  Ráfaga: {b['tasa']:.1f} consultas/s, pero nombres cortos "
          f"({b['largo_prom']:.0f} caracteres) y entropía {b['entropia']:.2f}.")
    print("  La frecuencia sola no distingue: hay que mirar longitud, entropía")
    print("  y unicidad del nombre. Un umbral aislado produce falsos positivos.")
    print("\n  Filtros para Wireshark: dns.qry.type == 16, dns.qry.name matches \"exfil\"")


# --------------------------------------------------------------------- Caso 4
def _ventanas_cu4(pcap, tam=5.0):
    filas = tshark(pcap, ["frame.time_relative", "ip.src", "ip.dst",
                          "tcp.flags.syn", "tcp.flags.ack"])
    grupos = {}
    for r in filas:
        t = afloat(r["frame.time_relative"])
        w = int(t // tam)
        grupos.setdefault(w, []).append(r)
    salida = []
    for w in sorted(grupos):
        g = grupos[w]
        syn = sum(1 for r in g if flag(r["tcp.flags.syn"]) and not flag(r["tcp.flags.ack"]))
        synack = sum(1 for r in g if flag(r["tcp.flags.syn"]) and flag(r["tcp.flags.ack"]))
        salida.append({
            "inicio": w * tam,
            "total": len(g),
            "syn": syn,
            "synack": synack,
            "conns_min": syn / tam * 60.0,
            "srcs": len(set(r["ip.src"] for r in g)),
            "syn_ratio": syn / len(g) if g else 0.0,
        })
    return salida


def caso4(benign, flash, flood):
    encabezado("CASO 4 · Anomalías en tráfico TCP/IP")
    benigno = _ventanas_cu4(benign)
    if len(benigno) < 2:
        morir("ERROR: la captura benigna es demasiado corta (se necesitan ≥ 2 ventanas de 5 s).")

    def media(k):
        return statistics.mean([v[k] for v in benigno])

    def desv(k):
        return statistics.pstdev([v[k] for v in benigno]) if len(benigno) > 1 else 0.0

    claves = ("conns_min", "srcs", "syn_ratio")
    mu = {k: media(k) for k in claves}
    sd = {k: max(desv(k), 1e-6) for k in claves}

    def evaluar(nombre, ruta):
        print(f"\n{nombre} ({ruta})")
        filas = []
        for v in _ventanas_cu4(ruta):
            z = max(abs((v[k] - mu[k]) / sd[k]) for k in claves)
            estado = "ANÓMALA" if z > 3 else "normal"
            z_txt = ">99" if z > 99 else f"{z:.1f}"
            filas.append([f"{v['inicio']:.0f}-{v['inicio'] + 5:.0f}s",
                          f"{v['conns_min']:.0f}", v["srcs"],
                          f"{v['syn_ratio'] * 100:.0f}%", z_txt, estado])
        tabla(["Ventana", "SYN/min", "Orígenes", "SYN", "z máx", "Estado"], filas)

    evaluar("Línea base benigna", benign)
    evaluar("Flash crowd legítimo", flash)
    evaluar("SYN flood", flood)

    print("\nLectura:")
    print("  La línea base fija el comportamiento normal (media y desviación).")
    print("  Una ventana se marca cuando alguna característica se aleja más de")
    print("  3 desviaciones. El flash crowd es el falso positivo esperable;")
    print("  el flood añade volumen y muchos orígenes distintos.")
    print("\n  Métricas completas del Isolation Forest (entorno de análisis):")
    print("    laboratorio/work/cu4/metricas.json")
    print("  En esta demostración se recalcula la línea base 3σ en vivo; el")
    print("  Isolation Forest requiere scikit-learn y no está en la imagen mínima.")


# --------------------------------------------------------------------- Caso 5
def caso5(pcap):
    encabezado("CASO 5 · Paquetes TCP RST en una captura de referencia")
    todos = tshark(pcap, ["frame.number"])
    tcp = tshark(pcap, ["frame.number", "ip.src", "ip.dst", "tcp.stream",
                        "tcp.flags.syn", "tcp.flags.ack", "tcp.flags.fin",
                        "tcp.flags.reset"], filtro="tcp")
    rst = [r for r in tcp if flag(r["tcp.flags.reset"])]
    fin = [r for r in tcp if flag(r["tcp.flags.fin"])]
    syn = [r for r in tcp if flag(r["tcp.flags.syn"]) and not flag(r["tcp.flags.ack"])]
    synack = [r for r in tcp if flag(r["tcp.flags.syn"]) and flag(r["tcp.flags.ack"])]
    flujos = set(r["tcp.stream"] for r in tcp if r["tcp.stream"].strip())

    print(f"\n  Tramas totales:       {len(todos)}")
    print(f"  Tramas TCP:           {len(tcp)}")
    print(f"  Flujos TCP distintos: {len(flujos)}")
    print(f"  SYN sin ACK:          {len(syn)}")
    print(f"  SYN/ACK:              {len(synack)}")
    print(f"  FIN:                  {len(fin)}")
    print(f"  RST:                  {len(rst)}")

    if rst:
        print("\n  Lectura: hay resets; revise los flujos y el contexto temporal.")
    else:
        print("\n  Lectura: no hay ningún RST. Los cierres son ordenados con FIN/ACK;")
        print("  no hay evidencia de inyección o desincronización en esta captura.")

    print("\n  Conversaciones TCP (extracto):")
    texto = tshark_texto(pcap, ["-q", "-z", "conv,tcp"])
    for ln in texto.splitlines()[:12]:
        if ln.strip():
            print("   " + ln.strip())


# --------------------------------------------------------------------- Caso 6
def _metricas_udp(pcap):
    filas = tshark(pcap, ["ip.src", "ip.dst", "frame.len",
                          "ip.flags.mf", "ip.frag_offset"], filtro="ip")
    req = [r for r in filas if r["ip.src"] != "172.28.50.53"]
    resp = [r for r in filas if r["ip.src"] == "172.28.50.53"]
    b_req = sum(int(r["frame.len"]) for r in req if r["frame.len"])
    b_resp = sum(int(r["frame.len"]) for r in resp if r["frame.len"])
    factor = (b_resp / b_req) if b_req else 0.0
    victimas = set(r["ip.dst"] for r in resp if r["ip.dst"])
    fragmentos = sum(1 for r in filas
                     if flag(r["ip.flags.mf"]) or afloat(r["ip.frag_offset"]) > 0)
    return {
        "tramas": len(filas),
        "bytes": b_req + b_resp,
        "req": len(req),
        "resp": len(resp),
        "factor": factor,
        "victimas": len(victimas),
        "fragmentos": fragmentos,
    }


def caso6(baseline, dns, ntp, ssdp, victima=None):
    encabezado("CASO 6 · Reflexión y amplificación UDP")
    escenarios = [("Línea base", baseline), ("DNS TXT", dns),
                  ("NTP monlist", ntp), ("SSDP", ssdp)]
    if victima:
        escenarios.append(("Víctima (entrante)", victima))
    filas = []
    for nombre, ruta in escenarios:
        m = _metricas_udp(ruta)
        factor = f"{m['factor']:.1f}x" if m["req"] else "solo resp."
        filas.append([nombre, m["tramas"], m["bytes"], m["req"], m["resp"],
                      factor, m["victimas"], m["fragmentos"]])
    tabla(["Escenario", "Tramas", "Bytes", "Pet.", "Resp.", "Factor",
           "Víctimas", "Fragmentos"], filas)

    print("\nLectura:")
    print("  El reflector (.53) responde a un origen falsificado (.20). El factor")
    print("  es bytes de respuesta / bytes de petición; DNS TXT amplifica más")
    print("  porque una consulta pequeña produce una respuesta de ~2.5 KB.")
    print("  La captura 'Víctima (entrante)' solo contiene respuestas: el host")
    print("  pasivo recibe tráfico que nunca solicitó.")
    print("\n  Defensa: cerrar reflectores abiertos, limitar respuestas y filtrar")
    print("  origen falsificado (BCP 38) en la red del atacante. Desde la víctima")
    print("  no se puede eliminar el fenómeno.")


# --------------------------------------------------------------------- Caso 7
def _metricas_icmp(pcap):
    filas = tshark(pcap, ["frame.time_relative", "ip.src", "ip.dst",
                          "icmp.type", "data.len", "data.data"], filtro="icmp")
    req = [r for r in filas if r["icmp.type"] == "8"]
    resp = [r for r in filas if r["icmp.type"] == "0"]
    destinos = set(r["ip.dst"] for r in req)
    largos = [afloat(r["data.len"]) for r in req]
    payloads = [leer_payload_tshark(r["data.data"]) for r in req]
    ents = [entropia(p) for p in payloads if p]
    print_ok = [proporcion_imprimible(p) for p in payloads if p]
    tiempos = [afloat(r["frame.time_relative"]) for r in req]
    dur = (max(tiempos) - min(tiempos)) if len(tiempos) >= 2 else 0
    return {
        "req": len(req),
        "resp": len(resp),
        "destinos": len(destinos),
        "largo_prom": statistics.mean(largos) if largos else 0,
        "largo_max": max(largos) if largos else 0,
        "entropia": statistics.mean(ents) if ents else 0,
        "imprimible": statistics.mean(print_ok) if print_ok else 0,
        "tasa": len(req) / dur if dur > 0 else 0,
    }


def caso7(baseline, sweep, tunnel):
    encabezado("CASO 7 · ICMP: línea base, barrido y túnel")
    escenarios = [("Línea base", baseline), ("Barrido", sweep), ("Túnel", tunnel)]
    filas = []
    datos = {}
    for nombre, ruta in escenarios:
        m = _metricas_icmp(ruta)
        datos[nombre] = m
        filas.append([nombre, m["req"], m["resp"], m["destinos"],
                      f"{m['largo_prom']:.0f}/{m['largo_max']:.0f}",
                      f"{m['entropia']:.2f}", f"{m['imprimible'] * 100:.0f}%",
                      f"{m['tasa']:.1f}"])
    tabla(["Escenario", "Echo req", "Echo rep", "Destinos",
           "Payload med/máx", "Entropía", "Imprimible", "req/s"], filas)

    print("\nLectura:")
    print(f"  Barrido: {datos['Barrido']['req']} echo requests a "
          f"{datos['Barrido']['destinos']} destinos distintos en pocos segundos.")
    print(f"  Túnel: payload promedio de {datos['Túnel']['largo_prom']:.0f} bytes "
          f"(máx. {datos['Túnel']['largo_max']:.0f}), frente a "
          f"{datos['Línea base']['largo_prom']:.0f} del ping normal.")
    print("  Una regla por tamaño y frecuencia separa el túnel del ping legítimo;")
    print("  el barrido se detecta por cantidad de destinos por origen.")


# --------------------------------------------------------------------- Caso 8
def _metricas_tcp_scan(pcap, etiqueta):
    filas = tshark(pcap, ["frame.time_relative", "ip.src", "ip.dst",
                          "tcp.srcport", "tcp.dstport",
                          "tcp.flags.syn", "tcp.flags.ack",
                          "tcp.flags.reset"], filtro="tcp")
    propios = [r for r in filas if r["ip.src"] == "172.28.50.10"]
    syn = [r for r in propios if flag(r["tcp.flags.syn"]) and not flag(r["tcp.flags.ack"])]
    synack = [r for r in filas if r["ip.src"] == "172.28.50.20"
              and flag(r["tcp.flags.syn"]) and flag(r["tcp.flags.ack"])]
    rst = [r for r in filas if r["ip.src"] == "172.28.50.20"
           and flag(r["tcp.flags.reset"])]
    puertos = set(r["tcp.dstport"] for r in syn if r["tcp.dstport"].strip())
    return {
        "etiqueta": etiqueta,
        "tramas": len(filas),
        "syn": len(syn),
        "synack": len(synack),
        "rst": len(rst),
        "puertos": len(puertos),
        # En un SYN/ACK el puerto del servicio viaja como origen; usar
        # tcp.dstport contaria los puertos efimeros del cliente y daria
        # un numero inflado de "abiertos".
        "abiertos": len(set(r["tcp.srcport"] for r in synack)),
    }


def caso8(syn_scan, service_scan, udp_scan):
    encabezado("CASO 8 · Escaneo de puertos y fingerprinting")
    a = _metricas_tcp_scan(syn_scan, "SYN scan 1-1024")
    b = _metricas_tcp_scan(service_scan, "Service scan")
    udp = tshark(udp_scan, ["ip.src", "ip.dst", "udp.dstport",
                            "icmp.type", "icmp.code"], filtro="udp or icmp")
    req_udp = [r for r in udp if r["ip.src"] == "172.28.50.10"]
    puertos_udp = set(r["udp.dstport"] for r in req_udp if r["udp.dstport"].strip())
    unreachable = sum(1 for r in udp
                      if r["icmp.type"] == "3" and r["icmp.code"] == "3")

    tabla(["Fase", "Tramas", "SYN", "SYN/ACK", "RST", "Puertos", "Abiertos"],
          [[a["etiqueta"], a["tramas"], a["syn"], a["synack"], a["rst"],
            a["puertos"], a["abiertos"]],
           [b["etiqueta"], b["tramas"], b["syn"], b["synack"], b["rst"],
            b["puertos"], b["abiertos"]],
           ["UDP scan", len(udp), "-", "-", unreachable, len(puertos_udp), "-"]])

    print("\nLectura:")
    print(f"  SYN scan: {a['syn']} SYN a {a['puertos']} puertos distintos; "
          f"{a['synack']} SYN/ACK y {a['rst']} RST del servidor.")
    print(f"  Service scan: {b['abiertos']} puertos abiertos identificados.")
    print(f"  UDP scan: {len(puertos_udp)} puertos sondeados, "
          f"{unreachable} ICMP port unreachable.")
    print("  Muchos SYN con pocos SYN/ACK y respuestas RST son la firma del barrido.")


# --------------------------------------------------------------------- main
def main():
    if len(sys.argv) < 3:
        morir(__doc__)

    caso = sys.argv[1].lower()
    args = sys.argv[2:]
    if caso == "cu1" and len(args) == 2:
        caso1(*args)
    elif caso == "cu2" and len(args) == 3:
        caso2(*args)
    elif caso == "cu4" and len(args) == 3:
        caso4(*args)
    elif caso == "cu5" and len(args) == 1:
        caso5(*args)
    elif caso == "cu6" and len(args) in (4, 5):
        caso6(*args)
    elif caso == "cu7" and len(args) == 3:
        caso7(*args)
    elif caso == "cu8" and len(args) == 3:
        caso8(*args)
    else:
        morir(__doc__)


if __name__ == "__main__":
    main()

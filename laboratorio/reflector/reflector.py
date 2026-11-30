#!/usr/bin/env python3
"""Reflector UDP didáctico para los casos 2 y 6.

Implementa tres servicios sobre la red aislada 172.28.50.0/24:

  * DNS/53   : resuelve nombres de lab.local y devuelve TXT de gran tamaño
               para big.lab.local, de modo que una consulta pequeña produce
               una respuesta desproporcionada (patrón de amplificación).
  * NTP/123  : responde al modo cliente (3) con 48 bytes y emula la antigua
               consulta privada monlist (modo 7, código 42) con 440 bytes.
  * SSDP/1900: responde a M-SEARCH con cuatro respuestas de ~600 bytes,
               equivalentes a cuatro dispositivos UPnP del segmento.

Ningún servicio sale de la red del laboratorio: labnet está declarada con
internal: true y los nombres resuelven solo dentro de 172.28.50.0/24.
"""

from __future__ import annotations

import os
import socket
import struct
import threading
import time

from dnslib import A, QTYPE, RR, TXT
from dnslib.server import BaseResolver, DNSLogger, DNSServer

LOG_PATH = "/var/log/reflector.log"
LOCK = threading.Lock()

# Respuesta TXT grande: 12 cadenas de 200 caracteres. Un TXT puede llevar
# varias cadenas y el total supera con holgura el MTU, por lo que la
# respuesta viaja fragmentada, igual que en la amplificación real.
BIG_CHUNKS = [
    ("AMPLIFICACION-DNS-" + "A" * 182)[:200] for _ in range(12)
]

SHORT_NAMES = {
    "www.lab.local": "172.28.50.20",
    "mail.lab.local": "172.28.50.20",
    "api.lab.local": "172.28.50.20",
    "cdn.lab.local": "172.28.50.20",
    "portal.lab.local": "172.28.50.20",
}


def log(proto: str, client: str, detail: str, size: int) -> None:
    stamp = time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime())
    with LOCK:
        with open(LOG_PATH, "a", encoding="utf-8") as fh:
            fh.write(f"{stamp} {proto} {client} {detail} {size}\n")


class LabResolver(BaseResolver):
    """Resuelve lab.local y simula el canal de un túnel DNS."""

    def resolve(self, request, handler):  # noqa: D401 - firma de dnslib
        qname = str(request.q.qname).rstrip(".").lower()
        qtype = QTYPE[request.q.qtype]
        reply = request.reply()
        client = handler.client_address[0]

        if qname == "big.lab.local" and qtype == "TXT":
            reply.add_answer(
                RR(rname=request.q.qname, rtype=QTYPE.TXT, rclass=1,
                   ttl=60, rdata=TXT(BIG_CHUNKS))
            )
        elif qname.endswith(".exfil.lab.local") and qtype == "TXT":
            # Canal de subida: el cliente codifica datos en las etiquetas.
            # El servidor solo confirma con un ACK corto.
            reply.add_answer(
                RR(rname=request.q.qname, rtype=QTYPE.TXT, rclass=1,
                   ttl=60, rdata=TXT("ACK-CU2"))
            )
        elif qname.endswith(".data.lab.local") and qtype == "TXT":
            # Canal de bajada: cuatro bloques de 180 bytes.
            reply.add_answer(
                RR(rname=request.q.qname, rtype=QTYPE.TXT, rclass=1,
                   ttl=60, rdata=TXT(["DESCARGA-" + "B" * 170] * 4))
            )
        elif qname in SHORT_NAMES and qtype in ("A", "TXT"):
            if qtype == "A":
                reply.add_answer(
                    RR(rname=request.q.qname, rtype=QTYPE.A, rclass=1,
                       ttl=300, rdata=A(SHORT_NAMES[qname]))
                )
            else:
                reply.add_answer(
                    RR(rname=request.q.qname, rtype=QTYPE.TXT, rclass=1,
                       ttl=300, rdata=TXT("lab-web-01"))
                )
        elif qname.endswith(".lab.local"):
            reply.header.rcode = 3  # NXDOMAIN
        else:
            reply.header.rcode = 3

        payload = reply.pack()
        log("dns", client, f"{qname} {qtype}", len(payload))
        return reply


def ntp_server() -> None:
    """NTP/123: modo cliente normal y monlist emulado."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind(("0.0.0.0", 123))
    while True:
        try:
            data, addr = sock.recvfrom(2048)
            if not data:
                continue
            mode = data[0] & 0x07
            if mode == 7:
                # monlist: cabecera de 8 bytes + 6 registros de 72 bytes = 440.
                seq = struct.unpack("!H", data[2:4])[0] if len(data) >= 4 else 0
                header = struct.pack("!BBHHH", 0x97, 0x80, seq, 0, 0)
                records = b""
                for i in range(6):
                    records += struct.pack("!IIII", 0xC0A83200 + i, 123,
                                           int(time.time()) - i * 60, i)
                    records += b"\x00" * 56
                resp = header + records
                sock.sendto(resp, addr)
                log("ntp-monlist", addr[0], "mode7 code42", len(resp))
            else:
                # Respuesta NTPv4 de servidor: exactamente 48 bytes.
                now = int(time.time()) + 2208988800
                ntp = struct.pack("!BBBBII4sQQQQ", 0x24, 2, 6, 0xEC,
                                  0, 0, b"LOCL", now, now, now, now)
                sock.sendto(ntp, addr)
                log("ntp-client", addr[0], f"mode{mode}", len(ntp))
        except Exception as exc:  # un paquete raro no debe tumbar el servicio
            print(f"ntp: {exc}", flush=True)


SSDP_RESPONSE = (
    "HTTP/1.1 200 OK\r\n"
    "CACHE-CONTROL: max-age=120\r\n"
    "EXT:\r\n"
    "LOCATION: http://172.28.50.20:8080/desc.xml\r\n"
    "SERVER: Linux/6.1 UPnP/1.1 Laboratorio/1.0\r\n"
    "ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n"
    "USN: uuid:lab-{n}-0000-0000-0000-000000000000::urn:schemas-upnp-org:device:MediaRenderer:1\r\n"
    "X-LAB-DEVICE: dispositivo-{n}\r\n"
    "\r\n"
)


def ssdp_server() -> None:
    """SSDP/1900: cuatro respuestas por cada M-SEARCH."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind(("0.0.0.0", 1900))
    while True:
        try:
            data, addr = sock.recvfrom(4096)
            text = data.decode("latin-1", errors="replace")
            if not text.upper().startswith("M-SEARCH"):
                log("ssdp-otro", addr[0], text.split("\r\n")[0][:40], len(data))
                continue
            total = 0
            for n in range(1, 5):
                body = SSDP_RESPONSE.format(n=n).encode("latin-1")
                sock.sendto(body, addr)
                total += len(body)
            log("ssdp-mssearch", addr[0], f"{len(data)}B->4 respuestas", total)
        except Exception as exc:
            print(f"ssdp: {exc}", flush=True)


def main() -> None:
    os.makedirs(os.path.dirname(LOG_PATH), exist_ok=True)
    threading.Thread(target=ntp_server, daemon=True).start()
    threading.Thread(target=ssdp_server, daemon=True).start()

    resolver = LabResolver()
    server = DNSServer(resolver, port=53, address="0.0.0.0",
                       logger=DNSLogger(prefix=False,
                                        log="-request,-reply,-truncated,-error"))
    server.start_thread()
    print("reflector listo: DNS/53, NTP/123, SSDP/1900", flush=True)
    while True:
        time.sleep(3600)


if __name__ == "__main__":
    main()

#!/bin/sh
# Reflector didáctico del Caso 6.
#
# Además de responder DNS, NTP y SSDP, conserva una captura continua de
# todo el tráfico UDP que ve la interfaz. El script de análisis recorta
# esa captura por ventanas de tiempo para producir un PCAP por fase.
set -eu

mkdir -p /captures /var/log

# -U escribe cada paquete sin esperar al búfer: si el contenedor se
# detiene, el archivo sigue siendo legible.
tcpdump -i eth0 -U -n -s 0 -w /captures/CU6_reflector_all.pcap 'udp' \
    >/var/log/tcpdump.log 2>&1 &

exec python3 /opt/reflector.py

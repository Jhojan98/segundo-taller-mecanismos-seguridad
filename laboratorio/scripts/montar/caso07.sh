#!/usr/bin/env bash
# =============================================================================
#  CASO 7 · ICMP: escaneo, payloads atípicos y posible túnel
# =============================================================================
#  Genera tres capturas en vivo: ping legítimo, barrido de hosts y payloads
#  sintéticos de gran tamaño que simulan un túnel ICMP.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

banner "CASO 7 · ICMP: línea base, barrido y túnel"
nota "Víctima: $VICTIMA · Analista: $ANALISTA"
nota "Los payloads del túnel son sintéticos y aleatorios: no son datos reales."
preparar_evidencia CU07
comando tcpdump
comando tshark
comando ping
pausa

paso "1/4 · Línea base: ping legítimo"
iniciar_captura "$EVID/01_baseline.pcap" "icmp"
ping -c 4 -W 1 "$VICTIMA" >"$EVID/01_ping.txt" 2>&1 || true
sleep 1
detener_captura
archivo "$EVID/01_baseline.pcap"
sed 's/^/  /' "$EVID/01_ping.txt"

paso "2/4 · Barrido ICMP a 172.28.50.1-40"
iniciar_captura "$EVID/02_sweep.pcap" "icmp"
python3 - <<'PY' >"$EVID/02_sweep.txt" 2>&1
from scapy.all import Ether, IP, ICMP, sendp

# La trama va a la MAC de difusión para no depender del ARP de hosts
# inexistentes; el host destino responde de forma normal.
for i in range(1, 41):
    sendp(Ether(dst="ff:ff:ff:ff:ff:ff") / IP(dst=f"172.28.50.{i}") / ICMP(),
          iface="eth0", verbose=False)
print("40 echo requests enviados a 172.28.50.1-40")
PY
sleep 2
detener_captura
archivo "$EVID/02_sweep.pcap"
cat "$EVID/02_sweep.txt" | sed 's/^/  /'

paso "3/4 · Túnel ICMP didáctico (15 payloads de ~900 bytes)"
iniciar_captura "$EVID/03_tunnel.pcap" "icmp"
python3 - <<'PY' >"$EVID/03_tunnel.txt" 2>&1
import base64
import random
import time

from scapy.all import IP, ICMP, Raw, send

rng = random.Random(2026)
for n in range(15):
    payload = base64.b64encode(bytes(rng.randrange(256) for _ in range(675)))
    send(IP(dst="172.28.50.20") / ICMP(type=8) / Raw(load=payload), verbose=False)
    print(f"echo {n + 1:02d}: payload={len(payload)} bytes")
    time.sleep(0.6)
PY
sleep 2
detener_captura
archivo "$EVID/03_tunnel.pcap"
head -5 "$EVID/03_tunnel.txt" | sed 's/^/  /'

paso "4/4 · Métricas y alertas"
python3 /scripts/montar/analisis.py cu7 \
	"$EVID/01_baseline.pcap" "$EVID/02_sweep.pcap" "$EVID/03_tunnel.pcap" \
	| tee "$EVID/04_metricas.txt"
nota "El barrido muestra 80 capturas para 40 paquetes porque el puente"
nota "virtual de Docker duplica la trama de difusión; el informe lo documenta."

suricata_pcap "$EVID/01_baseline.pcap" "$EVID/suricata_baseline" "Ping legítimo"
suricata_pcap "$EVID/02_sweep.pcap" "$EVID/suricata_sweep" "Barrido ICMP"
suricata_pcap "$EVID/03_tunnel.pcap" "$EVID/suricata_tunnel" "Túnel ICMP"

resumen_evidencia "Caso 7"
printf '\nLectura para la exposición:\n'
printf '  · El ping normal tiene payload pequeño y un solo destino.\n'
printf '  · El barrido se detecta por cantidad de destinos en pocos segundos.\n'
printf '  · El túnel usa payloads grandes y de alta entropía.\n'
printf '  · Mitigación: limitar ICMP, inspeccionar tamaño y frecuencia, y\n'
printf '    bloquear ICMP saliente no autorizado en el perímetro.\n'

#!/usr/bin/env bash
# =============================================================================
#  CASO 8 · Escaneo de puertos y fingerprinting de servicios
# =============================================================================
#  Ejecuta un SYN scan, un service scan y un UDP scan contra el host pasivo,
#  captura cada fase y muestra las respuestas que delatan el barrido.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

banner "CASO 8 · Escaneo de puertos y fingerprinting"
nota "Objetivo: $VICTIMA · Analista: $ANALISTA"
nota "Los escaneos se limitan al host del laboratorio."
preparar_evidencia CU08
comando tcpdump
comando tshark
comando nmap
pausa

paso "1/4 · SYN scan de los puertos 1-1024"
iniciar_captura "$EVID/01_syn_scan.pcap" "host $VICTIMA and tcp"
nmap -sS -Pn -n -p 1-1024 --min-rate 1500 --max-retries 1 "$VICTIMA" \
	-oN "$EVID/01_syn_scan.txt" >/dev/null 2>&1 || true
sleep 2
detener_captura
archivo "$EVID/01_syn_scan.pcap"

paso "2/4 · Fingerprinting de servicios abiertos"
iniciar_captura "$EVID/02_service_scan.pcap" "host $VICTIMA and tcp"
nmap -sT -sV -Pn -n -p 21,22,23,80,4444,8080 --version-all "$VICTIMA" \
	-oN "$EVID/02_service_scan.txt" >/dev/null 2>&1 || true
sleep 2
detener_captura
archivo "$EVID/02_service_scan.pcap"

paso "3/4 · UDP scan de servicios comunes"
iniciar_captura "$EVID/03_udp_scan.pcap" "host $VICTIMA and (udp or icmp)"
nmap -sU -Pn -n -p 53,123,161,500,5353 --max-retries 1 --host-timeout 30s "$VICTIMA" \
	-oN "$EVID/03_udp_scan.txt" >/dev/null 2>&1 || true
sleep 2
detener_captura
archivo "$EVID/03_udp_scan.pcap"

paso "4/4 · Métricas y alertas"
python3 /scripts/montar/analisis.py cu8 \
	"$EVID/01_syn_scan.pcap" "$EVID/02_service_scan.pcap" "$EVID/03_udp_scan.pcap" \
	| tee "$EVID/04_metricas.txt"

suricata_pcap "$EVID/01_syn_scan.pcap" "$EVID/suricata_syn" "SYN scan"
suricata_pcap "$EVID/02_service_scan.pcap" "$EVID/suricata_service" "Service scan"

resumen_evidencia "Caso 8"
printf '\nLectura para la exposición:\n'
printf '  · Muchos SYN a puertos distintos con pocos SYN/ACK = barrido.\n'
printf '  · Los RST del servidor confirman puertos cerrados.\n'
printf '  · El fingerprinting revela versiones y banners explotables.\n'
printf '  · Mitigación: cerrar puertos, limitar la tasa, IDS/IPS y mínimo privilegio.\n'

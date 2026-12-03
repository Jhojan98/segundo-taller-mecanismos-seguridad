#!/usr/bin/env bash
# =============================================================================
#  CASO 6 · UDP: reflexión y amplificación DNS, NTP o SSDP
# =============================================================================
#  Monta las capturas del reflector didáctico (172.28.50.53) y de la víctima
#  pasiva (172.28.50.20), y calcula el factor de amplificación de cada fase.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

banner "CASO 6 · Reflexión y amplificación UDP"
nota "Reflector: $REFLECTOR · Víctima pasiva: $VICTIMA · Analista: $ANALISTA"
nota "El origen se falsificó para que las respuestas llegaran a la víctima."
preparar_evidencia CU06
comando tshark
comando suricata
pausa

for f in CU6_01_udp_baseline.pcap CU6_02_dns_amplification.pcap \
	CU6_03_ntp_monlist.pcap CU6_04_ssdp_mssearch.pcap \
	CU6_05_victim_inbound.pcap; do
	archivo "$ENTRADA/$f"
	cp -f "$ENTRADA/$f" "$EVID/$f"
done

paso "1/5 · Comparar peticiones, respuestas y factor de amplificación"
python3 /scripts/montar/analisis.py cu6 \
	"$EVID/CU6_01_udp_baseline.pcap" \
	"$EVID/CU6_02_dns_amplification.pcap" \
	"$EVID/CU6_03_ntp_monlist.pcap" \
	"$EVID/CU6_04_ssdp_mssearch.pcap" \
	"$EVID/CU6_05_victim_inbound.pcap" \
	| tee "$EVID/01_metricas.txt"

paso "2/5 · Tamaño de las respuestas DNS amplificadas"
tshark -r "$EVID/CU6_02_dns_amplification.pcap" \
	-Y "ip.src==$REFLECTOR" -T fields -e frame.len 2>/dev/null \
	| sort -n | tail -5 | sed 's/^/  bytes: /' | tee "$EVID/02_tamanos_dns.txt"

paso "3/5 · Comprobar que la víctima recibió respuestas no solicitadas"
tshark -r "$EVID/CU6_05_victim_inbound.pcap" \
	-Y "ip.dst==$VICTIMA" -T fields -e ip.src 2>/dev/null \
	| sort | uniq -c | sed 's/^/  /' | tee "$EVID/03_origenes_victima.txt"

paso "4/5 · Consultas NTP monlist y SSDP en las capturas"
nota "NTP: una petición de 52 bytes puede recibir hasta 440 bytes (monlist)."
nota "SSDP: un M-SEARCH puede recibir una respuesta por cada dispositivo."
tshark -r "$EVID/CU6_04_ssdp_mssearch.pcap" \
	-Y 'udp.dstport==1900' -T fields -e ip.src -e ip.dst 2>/dev/null \
	| head -5 | sed 's/^/  /' || true

paso "5/5 · Validación con Suricata (reglas 1006001, 1006002 y 1006003)"
suricata_pcap "$EVID/CU6_01_udp_baseline.pcap" "$EVID/suricata_base" "Línea base UDP"
suricata_pcap "$EVID/CU6_02_dns_amplification.pcap" "$EVID/suricata_dns" "DNS amplificado"
suricata_pcap "$EVID/CU6_03_ntp_monlist.pcap" "$EVID/suricata_ntp" "NTP monlist"
suricata_pcap "$EVID/CU6_04_ssdp_mssearch.pcap" "$EVID/suricata_ssdp" "SSDP M-SEARCH"
nota "La línea base no alerta; las tres fases de amplificación sí."
nota "La respuesta DNS grande también dispara la regla de ráfaga DNS (1002003),"
nota "porque el reflector devuelve muchas respuestas en poco tiempo."

resumen_evidencia "Caso 6"
printf '\nLectura para la exposición:\n'
printf '  · La víctima recibe tráfico que nunca solicitó: eso es la reflexión.\n'
printf '  · DNS TXT amplifica más porque una consulta pequeña genera ~2.5 KB.\n'
printf '  · NTP monlist y SSDP multiplican por 5 y por 10 respectivamente.\n'
printf '  · Suricata detecta la respuesta grande, el monlist y el M-SEARCH.\n'
printf '  · Defensa: cerrar reflectores, limitar respuestas y aplicar BCP 38.\n'
printf '    Desde la víctima no se puede eliminar el origen falsificado.\n'

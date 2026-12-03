#!/usr/bin/env bash
# =============================================================================
#  CASO 2 · Túnel DNS sobre consultas TXT
# =============================================================================
#  Monta las tres capturas del caso (línea base, túnel y ráfaga legítima) y
#  calcula en vivo longitud, entropía, unicidad, cadencia y volumen.
#  Las capturas se generaron con un resolver didáctico en 172.28.50.53.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

banner "CASO 2 · Túnel DNS sobre consultas TXT"
nota "Resolver del laboratorio: $REFLECTOR:53 · Analista: $ANALISTA"
nota "Los nombres terminan en lab.local; no se consultó ningún dominio real."
preparar_evidencia CU02
comando tshark
comando suricata
pausa

for f in CU2_01_dns_baseline.pcap CU2_02_dns_tunnel.pcap CU2_03_dns_burst.pcap; do
	archivo "$ENTRADA/$f"
	cp -f "$ENTRADA/$f" "$EVID/$f"
done

paso "1/4 · Comparar los tres escenarios"
python3 /scripts/montar/analisis.py cu2 \
	"$EVID/CU2_01_dns_baseline.pcap" \
	"$EVID/CU2_02_dns_tunnel.pcap" \
	"$EVID/CU2_03_dns_burst.pcap" \
	| tee "$EVID/01_metricas.txt"

paso "2/4 · Muestra de nombres consultados en el túnel"
tshark -r "$EVID/CU2_02_dns_tunnel.pcap" \
	-Y 'dns.flags.response==0' -T fields -e dns.qry.name 2>/dev/null \
	| head -5 | sed 's/^/  /' | tee "$EVID/02_muestra_qnames.txt" || true

paso "3/4 · Muestra de la ráfaga legítima (control de falsos positivos)"
tshark -r "$EVID/CU2_03_dns_burst.pcap" \
	-Y 'dns.flags.response==0' -T fields -e dns.qry.name 2>/dev/null \
	| head -5 | sed 's/^/  /' | tee "$EVID/03_muestra_rafaga.txt" || true

paso "4/4 · Validación con Suricata (reglas 1002001, 1002002 y 1002003)"
suricata_pcap "$EVID/CU2_01_dns_baseline.pcap" "$EVID/suricata_base" "Línea base DNS"
suricata_pcap "$EVID/CU2_02_dns_tunnel.pcap" "$EVID/suricata_tunnel" "Túnel DNS"
suricata_pcap "$EVID/CU2_03_dns_burst.pcap" "$EVID/suricata_burst" "Ráfaga legítima"
nota "1002001/1002002 detectan el túnel por tamaño y por etiqueta Base32."
nota "1002003 es una regla de solo frecuencia: marca la ráfaga legítima."
nota "Ese falso positivo es el argumento del caso: la frecuencia aislada no basta."

resumen_evidencia "Caso 2"
printf '\nLectura para la exposición:\n'
printf '  · El túnel usa nombres largos (121 caracteres) y casi todos únicos.\n'
printf '  · La entropía alta revela contenido codificado (Base32/Base64).\n'
printf '  · La ráfaga legítima es más rápida, pero sus nombres son cortos.\n'
printf '  · Suricata marca el túnel y también la ráfaga por frecuencia: por eso\n'
printf '    la detección combina longitud, entropía, tipo y contexto.\n'

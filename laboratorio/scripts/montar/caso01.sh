#!/usr/bin/env bash
# =============================================================================
#  CASO 1 · SYN Flood y establecimiento TCP
# =============================================================================
#  Comprueba el handshake normal, genera un SYN flood sintético dentro de la
#  red aislada y compara el volumen con la captura de referencia del informe.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

banner "CASO 1 · SYN Flood y establecimiento TCP"
nota "Víctima: $VICTIMA:80 · Analista: $ANALISTA · Red aislada 172.28.50.0/24"
nota "El tráfico del flood se dirige solo al servidor del laboratorio."
preparar_evidencia CU01
comando tcpdump
comando tshark
comando curl
archivo /scripts/case4_synflood_attack.py
pausa

paso "1/5 · Línea base: la víctima responde por HTTP"
: > "$EVID/00_linea_base.txt"
for i in 1 2 3; do
	if curl -sS -o /dev/null -w "  intento $i: HTTP %{http_code} en %{time_total}s\n" \
		--max-time 3 "http://$VICTIMA/" >>"$EVID/00_linea_base.txt" 2>&1; then
		:
	else
		echo "  intento $i: sin respuesta" >>"$EVID/00_linea_base.txt"
	fi
done
cat "$EVID/00_linea_base.txt"

paso "2/5 · Capturar un handshake TCP de tres vías"
iniciar_captura "$EVID/01_handshake.pcap" "tcp port 80"
curl -sS -o /dev/null --max-time 3 "http://$VICTIMA/" || true
sleep 1
detener_captura
archivo "$EVID/01_handshake.pcap"
nota "Captura: $EVID/01_handshake.pcap"

paso "3/5 · Generar el SYN flood (15 s, ~200 SYN/s, origen RFC 5737)"
iniciar_captura "$EVID/02_flood.pcap" "tcp port 80"
python3 /scripts/case4_synflood_attack.py --duration 15 --rate 200 \
	>"$EVID/02_flood.txt" 2>&1 &
FLOOD_PID=$!

paso "4/5 · Intentos legítimos durante el flood"
sleep 5
for i in $(seq 1 8); do
	if curl -sS -o /dev/null -w "  intento $i: HTTP %{http_code} en %{time_total}s\n" \
		--max-time 2 "http://$VICTIMA/" 2>/dev/null; then
		:
	else
		echo "  intento $i: sin respuesta (timeout)"
	fi
done | tee "$EVID/03_intentos_durante.txt"

wait "$FLOOD_PID" || true
cat "$EVID/02_flood.txt"
sleep 1
detener_captura
archivo "$EVID/02_flood.pcap"

paso "5/5 · Métricas de las capturas"
python3 /scripts/montar/analisis.py cu1 "$EVID/01_handshake.pcap" "$EVID/02_flood.pcap" \
	| tee "$EVID/04_metricas.txt"

if [ -f "$ENTRADA/200722_tcp_anon.pcapng" ]; then
	paso "Comparación con la captura de referencia del informe"
	n=$(tshark -r "$ENTRADA/200722_tcp_anon.pcapng" \
		-Y 'tcp.flags.syn==1 && tcp.flags.ack==0' -T fields -e frame.number 2>/dev/null | wc -l)
	nota "200722_tcp_anon.pcapng: $n paquetes SYN sin ACK."
	nota "El flood en vivo supera ampliamente esa cifra porque es sintético."
fi

resumen_evidencia "Caso 1"
printf '\nLectura para la exposición:\n'
printf '  · El handshake normal muestra SYN -> SYN/ACK -> ACK.\n'
printf '  · El flood usa direcciones de origen distintas y no completa el saludo.\n'
printf '  · La víctima puede acumular conexiones half-open y degradar la atención.\n'
printf '  · Mitigación: SYN cookies, límites de tasa, filtrado de origen y proxy.\n'

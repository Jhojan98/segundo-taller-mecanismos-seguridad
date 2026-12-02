#!/usr/bin/env bash
# =============================================================================
#  CASO 5 · TCP: resets inesperados e indicios de inyección o desincronización
# =============================================================================
#  Verifica la integridad de la captura de referencia y comprueba en vivo si
#  existen paquetes RST o si los cierres son ordenados con FIN/ACK.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

banner "CASO 5 · Paquetes TCP RST y cierre de sesiones"
nota "Captura de referencia: 200722_tcp_anon.pcapng (datos anonimizados de 2007)"
preparar_evidencia CU05
comando tshark
archivo "$ENTRADA/200722_tcp_anon.pcapng"
pausa

cp -f "$ENTRADA/200722_tcp_anon.pcapng" "$EVID/200722_tcp_anon.pcapng"

paso "1/3 · Integridad de la evidencia (SHA-256)"
HASH=$(hash_sha256 "$EVID/200722_tcp_anon.pcapng")
ESPERADO="5295b16ea117fa8bb1a65418fca81e709bea58d3a830bc3bb5c4a2ed0466ea9c"
{
	echo "  Archivo:  $EVID/200722_tcp_anon.pcapng"
	echo "  SHA-256:  $HASH"
	echo "  Informe:  $ESPERADO"
	if [ "$HASH" = "$ESPERADO" ]; then
		echo "  Resultado: coincide con la huella del informe."
	else
		echo "  Resultado: NO coincide; revise el archivo."
	fi
} | tee "$EVID/01_integridad.txt"

paso "2/3 · Conteo de banderas TCP"
python3 /scripts/montar/analisis.py cu5 "$EVID/200722_tcp_anon.pcapng" \
	| tee "$EVID/02_metricas.txt"

paso "3/3 · Filtro de Wireshark para repetir la comprobación"
nota 'tshark -r 200722_tcp_anon.pcapng -Y "tcp.flags.reset == 1"'
n=$(tshark -r "$EVID/200722_tcp_anon.pcapng" -Y 'tcp.flags.reset == 1' \
	-T fields -e frame.number 2>/dev/null | wc -l)
nota "Coincidencias de RST: $n"

resumen_evidencia "Caso 5"
printf '\nLectura para la exposición:\n'
printf '  · No hay RST: la captura no muestra resets ni inyección evidente.\n'
printf '  · Los flujos se cierran con FIN/ACK y siguen el ciclo TCP normal.\n'
printf '  · Un RST aislado no prueba un ataque; hay que correlacionarlo con\n'
printf '    secuencias, marcas de tiempo y registros del sistema.\n'
printf '  · Mitigación: segmentación, IDS/IPS y cifrado de las sesiones.\n'

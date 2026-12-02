#!/usr/bin/env bash
# =============================================================================
#  CASO 3 · Exposición de servicios HTTP, FTP y otros servicios heredados
# =============================================================================
#  Inventaria los servicios del host del laboratorio, identifica versiones y
#  muestra por qué FTP, Telnet y HTTP sin cifrar son superficie de exposición.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

banner "CASO 3 · Servicios heredados y superficie de exposición"
nota "Objetivo: $VICTIMA · Servicios publicados: 21, 22, 23, 80, 4444 y 8080"
preparar_evidencia CU03
comando nmap
comando curl
pausa

paso "1/4 · Inventario de puertos y versiones (sin explotar nada)"
nmap -sT -sV -Pn -n --version-light --host-timeout 60s \
	-p 21,22,23,80,443,4444,8080 "$VICTIMA" \
	-oN "$EVID/01_nmap_servicios.txt" | tee "$EVID/01_nmap_servicios.consola.txt" || true

paso "2/4 · Banners de los servicios heredados"
nmap -Pn -n -p 21,23,4444,8080 --script=banner --script-timeout 8s \
	--host-timeout 45s "$VICTIMA" \
	-oN "$EVID/02_banners.txt" | tee "$EVID/02_banners.consola.txt" || true

paso "3/4 · Respuesta HTTP en claro"
curl -sS -D "$EVID/03_http_headers.txt" -o /dev/null --max-time 5 "http://$VICTIMA/" || true
cat "$EVID/03_http_headers.txt" | sed 's/^/  /'

paso "4/4 · Resumen de puertos abiertos"
grep -E '^[0-9]+/tcp' "$EVID/01_nmap_servicios.txt" | sed 's/^/  /' || true

resumen_evidencia "Caso 3"
printf '\nLectura para la exposición:\n'
printf '  · FTP/21 y Telnet/23 transmiten credenciales y datos sin cifrar.\n'
printf '  · HTTP/80 no protege confidencialidad ni integridad.\n'
printf '  · SSH/22 y HTTPS son las alternativas seguras; 4444/8080 deben justificarse.\n'
printf '  · Mitigación: cerrar servicios innecesarios, segmentar y exigir TLS.\n'
printf '\n  En el informe, el Caso 3 se complementa con el inventario local del\n'
printf '  equipo (netstat, servicios y cuentas de ejecución).\n'

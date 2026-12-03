#!/usr/bin/env bash
# =============================================================================
#  verificar.sh · Chequeo previo del laboratorio (se ejecuta en el host)
# =============================================================================
#  Comprueba, sin generar tráfico ofensivo, que todo lo necesario para la
#  defensa está en su sitio: Docker, imágenes, contenedores, herramientas,
#  capturas, reglas, certificados y la integridad de la evidencia de referencia.
#
#  Uso:
#    bash laboratorio/scripts/montar/verificar.sh
#
#  Código de salida: 0 si no hay fallos; 1 si falta algo crítico.
# =============================================================================
set -u

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RAIZ="$(cd "$AQUI/../../.." && pwd)"
ORIGEN="$RAIZ/Capturas PCAP/Originales"
CAPTURAS="$RAIZ/laboratorio/captures"

OK=0
FALLOS=0
AVISOS=0

ok()    { OK=$((OK + 1));    printf '  [OK]    %s\n' "$*"; }
fallo() { FALLOS=$((FALLOS + 1)); printf '  [FALTA] %s\n' "$*"; }
aviso() { AVISOS=$((AVISOS + 1)); printf '  [AVISO] %s\n' "$*"; }
seccion() { printf '\n--- %s ---\n' "$*"; }

printf '=================================================================\n'
printf '  Verificación previa · Segundo Taller de Mecanismos de Seguridad\n'
printf '=================================================================\n'
printf 'Repositorio: %s\n' "$RAIZ"

# ---------------------------------------------------------------- Docker
seccion "Docker"
if command -v docker >/dev/null 2>&1; then
	ok "docker está instalado ($(docker --version 2>/dev/null | cut -d, -f1))"
else
	fallo "docker no está en el PATH. Abra Docker Desktop."
fi
if docker info >/dev/null 2>&1; then
	ok "el motor de Docker responde"
else
	fallo "el motor de Docker no responde. Abra Docker Desktop y espere."
fi
if docker compose version >/dev/null 2>&1; then
	ok "docker compose disponible ($(docker compose version --short 2>/dev/null))"
else
	fallo "docker compose no está disponible"
fi

# ---------------------------------------------------------------- Imágenes
seccion "Imágenes y contenedores"
if docker image inspect lab-analyst >/dev/null 2>&1; then
	ok "imagen lab-analyst"
else
	fallo "imagen lab-analyst (ejecute: bash laboratorio/scripts/montar/montar.sh up)"
fi
if docker image inspect taller2-lab-victim >/dev/null 2>&1; then
	ok "imagen taller2-lab-victim"
else
	fallo "imagen taller2-lab-victim (ejecute: montar.sh up o montar.sh reconstruir)"
fi

for c in lab-analyst lab-victim lab-xmpp-insecure lab-xmpp-secure; do
	if docker ps --filter "name=^${c}$" --filter status=running -q 2>/dev/null | grep -q .; then
		ok "contenedor $c en ejecución"
	else
		fallo "contenedor $c detenido (ejecute: montar.sh up)"
	fi
done

# ---------------------------------------------------------------- Herramientas
seccion "Herramientas dentro de lab-analyst"
if docker ps --filter 'name=^lab-analyst$' --filter status=running -q 2>/dev/null | grep -q .; then
	for t in tshark tcpdump nmap suricata openssl python3 curl jq; do
		if docker exec lab-analyst sh -c "command -v $t" >/dev/null 2>&1; then
			ok "$t"
		else
			fallo "$t no está en lab-analyst"
		fi
	done
	if docker exec lab-analyst python3 -c 'import scapy, slixmpp' >/dev/null 2>&1; then
		ok "módulos Python scapy y slixmpp"
	else
		fallo "faltan scapy/slixmpp en lab-analyst (reconstruya la imagen)"
	fi
else
	aviso "no se pueden comprobar las herramientas: lab-analyst no está corriendo"
fi

# ---------------------------------------------------------------- Servicios
seccion "Servicios del laboratorio"
if docker ps --filter 'name=^lab-analyst$' --filter status=running -q 2>/dev/null | grep -q . &&
	docker ps --filter 'name=^lab-victim$' --filter status=running -q 2>/dev/null | grep -q .; then
	CODIGO=$(docker exec lab-analyst curl -sS -m 3 -o /dev/null -w '%{http_code}' \
		http://172.28.50.20/ 2>/dev/null || echo 000)
	if [ "$CODIGO" = "200" ]; then
		ok "víctima HTTP/80 responde 200"
	elif [ "$CODIGO" = "404" ]; then
		aviso "víctima HTTP/80 responde 404 (nginx vivo, pero sin índice; reconstruya la víctima)"
	else
		fallo "víctima HTTP/80 no responde (código $CODIGO)"
	fi
	if docker exec lab-analyst bash -c 'echo >/dev/tcp/172.28.50.30/5222' >/dev/null 2>&1; then
		ok "XMPP débil 172.28.50.30:5222 en escucha"
	else
		fallo "XMPP débil no responde (revise lab-xmpp-insecure)"
	fi
	if docker exec lab-analyst bash -c 'echo >/dev/tcp/172.28.50.31/5222' >/dev/null 2>&1; then
		ok "XMPP endurecido 172.28.50.31:5222 en escucha"
	else
		fallo "XMPP endurecido no responde (revise lab-xmpp-secure)"
	fi
else
	aviso "no se pueden comprobar los servicios: faltan contenedores"
fi

# ---------------------------------------------------------------- Evidencia
seccion "Capturas y evidencia"
for f in \
	200722_tcp_anon.pcapng \
	CU2_01_dns_baseline.pcap CU2_02_dns_tunnel.pcap CU2_03_dns_burst.pcap \
	CU6_01_udp_baseline.pcap CU6_02_dns_amplification.pcap \
	CU6_03_ntp_monlist.pcap CU6_04_ssdp_mssearch.pcap CU6_05_victim_inbound.pcap; do
	if [ -s "$ORIGEN/$f" ]; then
		ok "original: $f"
	else
		fallo "original: $f (revise 'Capturas PCAP/Originales')"
	fi
done
for f in \
	CU4_03_synflood_attack.pcap CU7_02_icmp_sweep.pcap CU7_03_icmp_tunnel.pcap \
	CU8_01_syn_scan.pcap CU10_07_https_tls12_insecure.pcap; do
	if [ -s "$CAPTURAS/$f" ]; then
		ok "captura: $f"
	else
		fallo "captura: $f (revise laboratorio/captures)"
	fi
done

if [ -s "$ORIGEN/200722_tcp_anon.pcapng" ] && command -v sha256sum >/dev/null 2>&1; then
	HASH=$(sha256sum "$ORIGEN/200722_tcp_anon.pcapng" | awk '{print $1}')
	ESPERADO="5295b16ea117fa8bb1a65418fca81e709bea58d3a830bc3bb5c4a2ed0466ea9c"
	if [ "$HASH" = "$ESPERADO" ]; then
		ok "SHA-256 de 200722_tcp_anon.pcapng coincide con el informe"
	else
		fallo "SHA-256 de 200722_tcp_anon.pcapng NO coincide (hash: $HASH)"
	fi
else
	aviso "no se pudo verificar el SHA-256 de la captura de referencia"
fi

# ---------------------------------------------------------------- Configuración
seccion "Reglas, certificados y scripts"
if [ -s "$RAIZ/laboratorio/suricata/local.rules" ]; then
	N=$(grep -c '^alert ' "$RAIZ/laboratorio/suricata/local.rules" 2>/dev/null || echo 0)
	ok "local.rules ($N reglas)"
else
	fallo "falta laboratorio/suricata/local.rules"
fi
for f in ca.crt secure.crt insecure.crt attacker.crt; do
	if [ -s "$RAIZ/laboratorio/xmpp/certs/$f" ]; then
		ok "certificado $f"
	else
		fallo "falta el certificado $f"
	fi
done
for f in caso01.sh caso02.sh caso03.sh caso04.sh caso05.sh \
	caso06.sh caso07.sh caso08.sh caso09.sh caso10.sh; do
	if [ -s "$RAIZ/laboratorio/scripts/montar/$f" ]; then
		ok "script $f"
	else
		fallo "falta el script $f"
	fi
done
if [ -s "$RAIZ/laboratorio/work/cu4/metricas.json" ]; then
	ok "métricas del Caso 4 (work/cu4/metricas.json)"
else
	aviso "no está work/cu4/metricas.json (el Caso 4 omitirá el resumen del IF)"
fi
if [ -s "$RAIZ/laboratorio/work/cu9/alertas_enriquecidas.json" ]; then
	ok "alertas del Caso 9 (work/cu9/alertas_enriquecidas.json)"
else
	aviso "no está work/cu9/alertas_enriquecidas.json"
fi

# ---------------------------------------------------------------- Host
seccion "Herramientas del host"
if command -v wireshark >/dev/null 2>&1 || [ -x "/c/Program Files/Wireshark/Wireshark.exe" ]; then
	ok "Wireshark instalado"
else
	aviso "Wireshark no encontrado; se puede instalar o usar tshark en el contenedor"
fi
if command -v cygpath >/dev/null 2>&1; then
	ok "Git Bash / cygpath disponible (rutas de Windows)"
else
	aviso "no se detectó Git Bash; el script maestro espera un entorno bash tipo Git Bash"
fi
if [ -d "$RAIZ/Bot" ] && [ -s "$RAIZ/Bot/docker-compose.yml" ]; then
	ok "Parte II: Bot/ con docker-compose.yml"
	if [ -s "$RAIZ/Bot/.env" ]; then
		ok "Parte II: Bot/.env existe"
	else
		aviso "Parte II: no existe Bot/.env (cópielo de .env.example para la demo)"
	fi
else
	aviso "no se encontró la Parte II (Bot/)"
fi

# ---------------------------------------------------------------- Resumen
printf '\n=================================================================\n'
printf '  Resultado: %d correctos · %d fallos · %d avisos\n' "$OK" "$FALLOS" "$AVISOS"
printf '=================================================================\n'
if [ "$FALLOS" -gt 0 ]; then
	printf 'Corrija los fallos y vuelva a ejecutar este chequeo.\n'
	exit 1
fi
printf 'Todo listo. Levante el laboratorio con:\n'
printf '  bash laboratorio/scripts/montar/montar.sh up\n'

#!/usr/bin/env bash
# =============================================================================
#  Montaje de los diez casos del Segundo Taller de Mecanismos de Seguridad
# =============================================================================
#  Este script se ejecuta en el EQUIPO ANFITRION (Git Bash, Linux o macOS).
#  Levanta la red aislada de Docker y ejecuta el caso elegido dentro del
#  contenedor `lab-analyst`. Cada caso deja sus capturas y resultados en
#  `laboratorio/work/montar/CUxx/`.
#
#  Uso:
#    bash laboratorio/scripts/montar/montar.sh            # menú interactivo
#    bash laboratorio/scripts/montar/montar.sh 4          # monta el Caso 4
#    bash laboratorio/scripts/montar/montar.sh 1 7 10     # varios casos
#    bash laboratorio/scripts/montar/montar.sh todos      # los diez, en orden
#    bash laboratorio/scripts/montar/montar.sh up         # solo levantar el lab
#    bash laboratorio/scripts/montar/montar.sh down       # apagar el lab
#    bash laboratorio/scripts/montar/montar.sh estado     # ver contenedores
#    bash laboratorio/scripts/montar/montar.sh limpiar    # borrar evidencias
#
#  Para una exposición sin pausas:
#    MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 4
# =============================================================================
set -euo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RAIZ="$(cd "$AQUI/../../.." && pwd)"
COMPOSE="$RAIZ/laboratorio/docker-compose.yml"
ORIGEN="$RAIZ/Capturas PCAP/Originales"

# Evita que Git Bash convierta /lab/... en C:/Program Files/Git/lab/...
export MSYS_NO_PATHCONV=1

# Docker en Windows necesita rutas de Windows para los archivos del host.
ruta_host() {
	if command -v cygpath >/dev/null 2>&1; then
		cygpath -w "$1"
	else
		printf '%s\n' "$1"
	fi
}
RAIZ_HOST="$(ruta_host "$RAIZ")"
COMPOSE_HOST="$(ruta_host "$COMPOSE")"
ORIGEN_HOST="$(ruta_host "$ORIGEN")"

linea() { printf '%s\n' "------------------------------------------------------------------------"; }
titulo() {
	printf '\n========================================================================\n'
	printf '  %s\n' "$*"
	printf '========================================================================\n'
}

lista_casos() {
	cat <<'EOF'
  1  SYN Flood y handshake TCP ................ en vivo
  2  Túnel DNS sobre TXT y ráfaga legítima ..... evidencia + métricas
  3  Servicios heredados y banners ............. en vivo
  4  Anomalías: baseline, flash crowd y flood .. en vivo
  5  TCP RST en captura de referencia .......... evidencia + métricas
  6  Reflexión/amplificación UDP ............... evidencia + métricas
  7  ICMP: baseline, barrido y túnel ........... en vivo
  8  Escaneo de puertos y fingerprinting ....... en vivo
  9  Correlación SIEM sobre alertas Suricata ... pipeline
 10  XMPP/TLS: débil, seguro y MITM ............ en vivo
EOF
}

ayuda() {
	titulo "Montaje de los diez casos"
	lista_casos
	cat <<EOF

Desde la raíz del repositorio:
  bash laboratorio/scripts/montar/montar.sh            menú interactivo
  bash laboratorio/scripts/montar/montar.sh 4          monta el Caso 4
  bash laboratorio/scripts/montar/montar.sh 1 7 10     monta varios casos
  bash laboratorio/scripts/montar/montar.sh todos      monta los diez, en orden

Comandos:
  up          levanta el laboratorio (víctima, XMPP y analista)
  down        apaga el laboratorio
  estado      muestra los contenedores del laboratorio
  reconstruir reconstruye las imágenes (si cambió un Dockerfile)
  limpiar     borra las evidencias de montar/ (no toca las capturas del repo)

Las evidencias quedan en:
  laboratorio/work/montar/CUxx/
EOF
}

compose() {
	if docker compose version >/dev/null 2>&1; then
		docker compose -f "$COMPOSE_HOST" "$@"
	else
		docker-compose -f "$COMPOSE_HOST" "$@"
	fi
}

hay_docker() {
	if ! docker info >/dev/null 2>&1; then
		echo
		echo "ERROR: el motor de Docker no está disponible."
		echo "Abra Docker Desktop (o el servicio de Docker) y espere a que inicie."
		return 1
	fi
}

imagenes_listas() {
	docker image inspect lab-analyst >/dev/null 2>&1 &&
		docker image inspect taller2-lab-victim >/dev/null 2>&1
}

construir_imagenes() {
	titulo "Construyendo las imágenes del laboratorio (solo la primera vez)"
	compose build analyst victim
}

reconstruir() {
	hay_docker || return 1
	titulo "Reconstruyendo las imágenes del laboratorio"
	compose build analyst victim
	arriba
}

# El Caso 9 puede usar el access.log real de nginx para mostrar la convergencia
# de fuentes (servidor web + IDS). Se copia del contenedor a work/ antes del caso.
respaldar_nginx() {
	mkdir -p "$RAIZ/laboratorio/work" 2>/dev/null || true
	docker cp lab-victim:/var/log/nginx/access.log \
		"$(ruta_host "$RAIZ/laboratorio/work/nginx_access.log")" >/dev/null 2>&1 || true
}

# El Caso 10 demuestra que el archivo MAM del servidor conserva el mensaje en
# claro. Se copia el archivo real de Prosody a la carpeta de evidencias.
respaldar_mam() {
	local destino="$RAIZ/laboratorio/work/montar/CU10"
	local destino_host
	mkdir -p "$destino" 2>/dev/null || true
	destino_host="$(ruta_host "$destino")"
	docker cp "lab-xmpp-insecure:/var/lib/prosody/lab%2elocal/archive/alice.list" \
		"$destino_host/08_mam_alice.list" >/dev/null 2>&1 || true
	if [ -s "$destino/08_mam_alice.list" ]; then
		docker exec lab-analyst sh -c \
			'grep -a -o "HOLA-BOB[^<\"]*" /lab/montar/CU10/08_mam_alice.list | sort -u' \
			>"$destino/08_mam_mensajes.txt" 2>/dev/null || true
		printf '\n  MAM del servidor (mensajes en claro):\n'
		sed 's/^/    /' "$destino/08_mam_mensajes.txt" 2>/dev/null || true
	fi
}

esperar_victima() {
	printf 'Esperando a la víctima'
	local i
	for i in $(seq 1 90); do
		# Cualquier respuesta HTTP (incluido 404) prueba que nginx está vivo.
		if docker exec lab-analyst curl -sS -m 2 -o /dev/null http://172.28.50.20/ >/dev/null 2>&1; then
			printf ' OK\n'
			return 0
		fi
		printf '.'
		sleep 1
	done
	printf '\n'
	echo "ERROR: la víctima no respondió en 90 s."
	echo "Revise: bash \"$AQUI/montar.sh\" estado"
	return 1
}

preparar_xmpp() {
	# La imagen de Prosody crea solo el usuario indicado en LOCAL. El Caso 10
	# necesita a alice (emisor) y bob (receptor) en el servidor débil.
	local i
	for i in $(seq 1 20); do
		if docker exec lab-analyst bash -c 'echo >/dev/tcp/172.28.50.30/5222' >/dev/null 2>&1; then
			break
		fi
		sleep 1
	done
	docker exec lab-xmpp-insecure prosodyctl register bob lab.local bob123 >/dev/null 2>&1 || \
		docker exec -u prosody lab-xmpp-insecure prosodyctl register bob lab.local bob123 >/dev/null 2>&1 || true
	docker exec lab-xmpp-insecure prosodyctl register alice lab.local alice123 >/dev/null 2>&1 || \
		docker exec -u prosody lab-xmpp-insecure prosodyctl register alice lab.local alice123 >/dev/null 2>&1 || true
}

copiar_entrada() {
	docker exec lab-analyst mkdir -p /lab/entrada /lab/montar >/dev/null 2>&1 || true
	local f
	for f in \
		200722_tcp_anon.pcapng \
		CU2_01_dns_baseline.pcap \
		CU2_02_dns_tunnel.pcap \
		CU2_03_dns_burst.pcap \
		CU6_01_udp_baseline.pcap \
		CU6_02_dns_amplification.pcap \
		CU6_03_ntp_monlist.pcap \
		CU6_04_ssdp_mssearch.pcap \
		CU6_05_victim_inbound.pcap \
		CU6_reflector_all.pcap; do
		if [ ! -f "$ORIGEN/$f" ]; then
			echo "AVISO: no se encontró $ORIGEN/$f"
			continue
		fi
		if ! docker exec lab-analyst test -f "/lab/entrada/$f" >/dev/null 2>&1; then
			docker cp "$ORIGEN_HOST/$f" "lab-analyst:/lab/entrada/$f" >/dev/null
		fi
	done
}

arriba() {
	hay_docker || return 1
	if ! imagenes_listas; then
		construir_imagenes
	fi
	titulo "Levantando el laboratorio aislado (172.28.50.0/24)"
	# Sin --build: las imágenes solo se construyen la primera vez o con
	# `montar.sh reconstruir`. Así el cambio entre casos es rápido en la demo.
	compose up -d victim xmpp-insecure xmpp-secure analyst
	esperar_victima
	preparar_xmpp
	copiar_entrada
	echo "Laboratorio listo."
}

abajo() {
	hay_docker || return 1
	titulo "Apagando el laboratorio"
	compose down --remove-orphans
}

estado() {
	hay_docker || return 1
	titulo "Contenedores del laboratorio"
	docker ps -a --filter name=lab- --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
}

limpiar() {
	hay_docker || true
	titulo "Borrando evidencias de montar/"
	docker exec lab-analyst rm -rf /lab/montar /lab/entrada >/dev/null 2>&1 || true
	rm -rf "$RAIZ/laboratorio/work/montar" "$RAIZ/laboratorio/work/entrada" 2>/dev/null || true
	rm -f "$RAIZ/laboratorio/work/nginx_access.log" 2>/dev/null || true
	echo "Listo. Las capturas originales del repositorio no se tocaron."
}

reiniciar_victima() {
	echo
	echo "Reiniciando la víctima para liberar conexiones half-open..."
	docker restart lab-victim >/dev/null
	esperar_victima
}

ejecutar_caso() {
	local n="$1"
	case "$n" in
		1|2|3|4|5|6|7|8|9|10) ;;
		*)
			echo "ERROR: '$n' no es un caso válido (1 a 10)."
			return 1
			;;
	esac

	arriba
	if [ "$n" = "9" ]; then
		respaldar_nginx
	fi
	local script
	script="$(printf '/scripts/montar/caso%02d.sh' "$n")"
	if [ -t 0 ] && [ -t 1 ]; then
		docker exec -it -e "MONTAR_SIN_PAUSA=${MONTAR_SIN_PAUSA:-0}" \
			lab-analyst bash "$script"
	else
		docker exec -e "MONTAR_SIN_PAUSA=${MONTAR_SIN_PAUSA:-0}" \
			lab-analyst bash "$script"
	fi

	if [ "$n" = "1" ] || [ "$n" = "4" ]; then
		reiniciar_victima
	fi
	if [ "$n" = "10" ]; then
		respaldar_mam
	fi
}

menu() {
	while true; do
		titulo "Segundo Taller · Montaje de casos"
		lista_casos
		cat <<'EOF'

  u) levantar el laboratorio      d) apagar
  e) estado                       l) limpiar evidencias
  r) reconstruir imágenes
  q) salir
EOF
		printf '\nCaso o comando: '
		local op
		if ! read -r op; then
			echo
			return 0
		fi
		case "$op" in
			q|Q) return 0 ;;
			u|U) arriba || true ;;
			d|D) abajo || true ;;
			e|E) estado || true ;;
			l|L) limpiar || true ;;
			r|R) reconstruir || true ;;
			'') ;;
			*)
				# Permite escribir varios casos separados por espacios.
				local fallo=0
				for c in $op; do
					ejecutar_caso "$c" || fallo=1
				done
				[ "$fallo" -eq 0 ] || true
				;;
		esac
		printf '\n'
	done
}

main() {
	local args=()
	local a
	for a in "$@"; do
		case "$a" in
			-h|--help|ayuda) ayuda; return 0 ;;
			--sin-pausa) export MONTAR_SIN_PAUSA=1 ;;
			*) args+=("$a") ;;
		esac
	done

	if [ "${#args[@]}" -eq 0 ]; then
		if [ -t 0 ]; then
			menu
		else
			ayuda
		fi
		return 0
	fi

	case "${args[0]}" in
		up) arriba ;;
		down) abajo ;;
		estado) estado ;;
		reconstruir|build) reconstruir ;;
		limpiar) limpiar ;;
		todos)
			echo "Se ejecutarán los diez casos seguidos. Esto puede tardar varios minutos."
			for n in 1 2 3 4 5 6 7 8 9 10; do
				ejecutar_caso "$n"
			done
			;;
		*)
			for a in "${args[@]}"; do
				ejecutar_caso "$a"
			done
			;;
	esac
}

main "$@"

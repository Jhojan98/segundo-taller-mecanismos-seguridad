#!/usr/bin/env bash
# =============================================================================
#  Funciones compartidas por los scripts de montaje (dentro de lab-analyst)
# =============================================================================
#  No se ejecuta directamente: cada caso hace `. /scripts/montar/_comun.sh`.
# =============================================================================

EVID_BASE="${EVID_BASE:-/lab/montar}"
ENTRADA="${ENTRADA:-/lab/entrada}"
VICTIMA="${VICTIMA:-172.28.50.20}"
ANALISTA="${ANALISTA:-172.28.50.10}"
REFLECTOR="${REFLECTOR:-172.28.50.53}"

CAP_PID=""

linea() {
	printf '%s\n' '------------------------------------------------------------------------'
}

banner() {
	printf '\n========================================================================\n'
	printf '  %s\n' "$*"
	printf '========================================================================\n'
}

paso() {
	printf '\n[%s] %s\n' "$(date +%H:%M:%S)" "$*"
}

nota() {
	printf '  %s\n' "$*"
}

pausa() {
	[ "${MONTAR_SIN_PAUSA:-0}" = "1" ] && return 0
	[ -t 0 ] || return 0
	printf '  [Enter para continuar] '
	read -r _ || true
}

archivo() {
	if [ ! -s "$1" ]; then
		echo "ERROR: falta el archivo $1 (o está vacío)"
		echo "       Ejecute primero: bash laboratorio/scripts/montar/montar.sh up"
		exit 1
	fi
}

comando() {
	if ! command -v "$1" >/dev/null 2>&1; then
		echo "ERROR: no está instalado '$1' en el contenedor del analista."
		exit 1
	fi
}

puerto_abierto() {
	timeout 2 bash -c "echo >/dev/tcp/$1/$2" 2>/dev/null
}

iniciar_captura() {
	# iniciar_captura <archivo.pcap> <filtro>
	tcpdump -i eth0 -n -s 0 -w "$1" "$2" >/dev/null 2>&1 &
	CAP_PID=$!
	sleep 1
}

detener_captura() {
	if [ -n "${CAP_PID:-}" ]; then
		kill "$CAP_PID" 2>/dev/null || true
		wait "$CAP_PID" 2>/dev/null || true
		CAP_PID=""
	fi
}

trap 'detener_captura' EXIT INT TERM

suricata_pcap() {
	# suricata_pcap <pcap> <directorio-salida> [etiqueta]
	local pcap="$1"
	local out="$2"
	local etiqueta="${3:-$(basename "$pcap")}"
	# Suricata agrega al eve.json existente; si se repite el caso, los
	# contadores se duplicarían. Cada corrida usa una carpeta limpia.
	rm -rf "$out"
	mkdir -p "$out"
	suricata -c /etc/suricata/suricata.yaml -r "$pcap" -S /suricata/local.rules \
		-l "$out" --runmode single -k none >"$out/run.log" 2>&1 || true
	local n
	n=$(awk '/"event_type":"alert"/ { c++ } END { print c + 0 }' "$out/eve.json" 2>/dev/null || echo 0)
	printf '  %-38s alertas: %s\n' "$etiqueta" "${n:-0}"
	if [ "${n:-0}" -gt 0 ]; then
		grep -o '"signature":"[^"]*"' "$out/eve.json" 2>/dev/null | \
			sed 's/"signature":"//; s/"$//' | sort | uniq -c | sed 's/^/      /' || true
	fi
}

hash_sha256() {
	sha256sum "$1" | awk '{ print $1 }'
}

# Crea el directorio de evidencias del caso y avisa dónde queda.
preparar_evidencia() {
	local caso="$1"
	EVID="$EVID_BASE/$caso"
	mkdir -p "$EVID"
	nota "Evidencias: $EVID"
}

# Resumen final común: lista los archivos generados.
resumen_evidencia() {
	local etiqueta="$1"
	paso "Evidencias de $etiqueta"
	ls -lh "$EVID" 2>/dev/null | sed 's/^/  /' || true
}

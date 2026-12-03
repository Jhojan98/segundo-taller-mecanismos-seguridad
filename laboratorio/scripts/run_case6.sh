#!/bin/sh
# Orquestador del Caso 6 (se ejecuta en el HOST, no dentro del contenedor).
#
#   sh laboratorio/scripts/run_case6.sh
#
# 1. reinicia el reflector para que la captura maestra empiece limpia;
# 2. abre una captura pasiva en la víctima;
# 3. genera el tráfico con origen falsificado desde el analista;
# 4. detiene la captura de la víctima y recorta la del reflector por fase;
# 5. calcula las métricas y exporta los extractos para las figuras.
set -eu

# Evita que Git Bash convierta /scripts/... y /captures/... en rutas Windows
# al pasarlas a `docker compose exec`.
export MSYS_NO_PATHCONV=1

cd "$(dirname "$0")/.."

docker compose up -d --force-recreate reflector
sleep 3

docker compose exec -T -d victim \
    tcpdump -i eth0 -U -n -s 0 -w /captures/CU6_05_victim_inbound.pcap 'udp'
sleep 2

docker compose exec -T analyst sh /scripts/case6_udp.sh

docker compose exec -T victim pkill -INT tcpdump || true
docker compose exec -T reflector pkill -INT tcpdump || true
sleep 2
docker compose exec -T reflector cp /tmp/CU6_reflector_all.pcap /captures/CU6_reflector_all.pcap

docker compose exec -T analyst python3 /scripts/split_cu6.py
docker compose exec -T analyst python3 /scripts/analyze_cu6.py
docker compose exec -T analyst python3 /scripts/export_cases.py

echo "Caso 6 listo: capturas en laboratorio/captures, metricas en laboratorio/work"

#!/usr/bin/env bash
# =============================================================================
#  CASO 4 · Detección de anomalías con IA/ML en tráfico TCP/IP
# =============================================================================
#  Genera tres escenarios: línea base benigna, flash crowd legítimo y SYN flood.
#  Recalcula la línea base 3σ en vivo y muestra las alertas de Suricata.
#  El resultado completo del Isolation Forest está en work/cu4/metricas.json.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

banner "CASO 4 · Anomalías en tráfico TCP/IP"
nota "Víctima: $VICTIMA:80 · Analista: $ANALISTA"
nota "La ráfaga legítima es una prueba de carga autorizada sobre el laboratorio."
preparar_evidencia CU04
comando tcpdump
comando tshark
comando curl
archivo /scripts/case4_benign_traffic.sh
archivo /scripts/case4_synflood_attack.py
pausa

paso "1/6 · Línea base benigna (20 s de HTTP con ritmo variable)"
iniciar_captura "$EVID/01_benigno.pcap" "tcp port 80"
bash /scripts/case4_benign_traffic.sh 20 >"$EVID/01_trafico_benigno.txt" 2>&1 || true
sleep 1
detener_captura
archivo "$EVID/01_benigno.pcap"
nota "Captura: $EVID/01_benigno.pcap"

paso "2/6 · Flash crowd legítimo (2 rondas de 100 peticiones concurrentes)"
iniciar_captura "$EVID/02_flash.pcap" "tcp port 80"
for r in 1 2; do
	nota "  ronda $r"
	pids=()
	for _ in $(seq 1 100); do
		curl -sS -o /dev/null --max-time 3 "http://$VICTIMA/" &
		pids+=("$!")
	done
	# Esperar solo a los curl; `wait` a secas esperaría también a tcpdump.
	wait "${pids[@]}"
	sleep 2
done
sleep 1
detener_captura
archivo "$EVID/02_flash.pcap"
nota "Captura: $EVID/02_flash.pcap"

paso "3/6 · SYN flood (15 s, ~200 SYN/s)"
iniciar_captura "$EVID/03_flood.pcap" "tcp port 80"
python3 /scripts/case4_synflood_attack.py --duration 15 --rate 200 \
	| tee "$EVID/03_flood.txt"
sleep 1
detener_captura
archivo "$EVID/03_flood.pcap"

paso "4/6 · Ventanas de 5 s y línea base 3σ"
python3 /scripts/montar/analisis.py cu4 \
	"$EVID/01_benigno.pcap" "$EVID/02_flash.pcap" "$EVID/03_flood.pcap" \
	| tee "$EVID/04_metricas.txt"

paso "5/6 · Resultado del Isolation Forest (pipeline del informe)"
if [ -f /lab/cu4/metricas.json ]; then
	python3 - <<'PY' | tee "$EVID/05_isolation_forest.txt"
import json

d = json.load(open("/lab/cu4/metricas.json", encoding="utf-8"))
print(f"  Ventanas: train={d['n_train']} validación={d['n_validation']} test={d['n_test']}")
for nombre, etiqueta in (("baseline_3sigma", "Línea base 3σ"),
                         ("isolation_forest", "Isolation Forest")):
    m = d[nombre]
    print(f"  {etiqueta:18s} precision={m['precision']:.3f} recall={m['recall']:.3f} "
          f"F1={m['f1']:.3f} PR-AUC={m['pr_auc']:.3f}")
for tipo, valores in d.items():
    if tipo.startswith("fp_rate_"):
        print(f"  Falsos positivos en {tipo.replace('fp_rate_', ''):12s} "
              f"3σ={valores['baseline_3sigma']:.3f} IF={valores['isolation_forest']:.3f}")
PY
else
	nota "No se encontró /lab/cu4/metricas.json; se omite el resumen del IF."
fi

paso "6/6 · Alertas de Suricata sobre las tres capturas"
suricata_pcap "$EVID/01_benigno.pcap" "$EVID/suricata_benigno" "Línea base benigna"
suricata_pcap "$EVID/02_flash.pcap" "$EVID/suricata_flash" "Flash crowd"
suricata_pcap "$EVID/03_flood.pcap" "$EVID/suricata_flood" "SYN flood"
nota "La regla CU4 (200 SYN/5s) solo debe dispararse en el flood."
nota "Si la línea base muestra alertas CU8, son de la regla de escaneo del"
nota "Caso 8 (30 SYN/10s): una regla gruesa de otro caso. Es un falso"
nota "positivo didáctico: el contexto y el umbral importan."

resumen_evidencia "Caso 4"
printf '\nLectura para la exposición:\n'
printf '  · La línea base define el comportamiento normal; el flood se separa\n'
printf '    por volumen de SYN y cantidad de orígenes distintos.\n'
printf '  · El flash crowd es el falso positivo esperable: mucha carga legítima.\n'
printf '  · El Isolation Forest mejora la precisión porque aprende la forma\n'
printf '    conjunta de las características, no un solo umbral.\n'
printf '  · Mitigación: límites de tasa, SYN cookies y validación con contexto.\n'

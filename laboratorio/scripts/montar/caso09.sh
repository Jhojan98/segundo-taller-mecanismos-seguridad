#!/usr/bin/env bash
# =============================================================================
#  CASO 9 · Priorización y correlación de alertas con IA y SIEM
# =============================================================================
#  Valida las reglas con Suricata en vivo y luego ejecuta el pipeline sobre los
#  EVE archivados del informe: normaliza, deduplica, correlaciona por host y
#  ventana, calcula un puntaje explicable y genera un prompt anonimizado y un
#  registro de validación humana. NO llama a un LLM ni ejecuta bloqueos.
#
#  Por qué se usan los EVE archivados: la captura CU8_01 de /captures se
#  recapturó a las 16:58, mientras que la corrida del informe fue a las 16:47.
#  Para reproducir la cifra exacta 93.6 hay que conservar las marcas de tiempo
#  originales. La validación en vivo (paso 1) muestra las mismas firmas.
#
#  La séptima alerta del informe (81.6) combinó Suricata con el access.log de
#  nginx de la corrida original; ese archivo no se conservó. El registro
#  humano y el JSON del informe siguen disponibles en /lab/cu9/.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

banner "CASO 9 · Correlación y priorización de alertas"
nota "Fuente: Suricata 7.0.7 · Analista: $ANALISTA · Activo crítico: $VICTIMA"
nota "La decisión final es humana; el pipeline solo prepara el triage."
preparar_evidencia CU09
comando suricata
comando tshark
archivo /scripts/analyze_cu9.py
pausa

mkdir -p "$EVID/eve"

paso "1/5 · Validación en vivo: Suricata sobre cinco capturas"
suricata_pcap /captures/CU7_02_icmp_sweep.pcap "$EVID/eve/cu7_sweep" "CU7 barrido ICMP"
suricata_pcap /captures/CU7_03_icmp_tunnel.pcap "$EVID/eve/cu7_tunnel" "CU7 túnel ICMP"
suricata_pcap /captures/CU8_01_syn_scan.pcap "$EVID/eve/cu8_syn" "CU8 SYN scan"
suricata_pcap /captures/CU4_03_synflood_attack.pcap "$EVID/eve/cu4_flood" "CU4 SYN flood"
suricata_pcap /captures/CU10_07_https_tls12_insecure.pcap "$EVID/eve/cu10_tls" "CU10 TLS 1.2 débil"
nota "Estas son las firmas que el IDS produce en vivo."
nota "La captura CU8 actual tiene otra marca de tiempo que la del informe;"
nota "por eso el paso 2 usa los EVE archivados para la cifra exacta."

paso "2/5 · Fuentes para la correlación"
EVE_REPORTE=(
	/lab/suricata_final/cu7_sweep/eve.json
	/lab/suricata_final/cu7_tunnel/eve.json
	/lab/suricata_final/cu8_syn/eve.json
	/lab/suricata_cu4/cu4_synflood/eve.json
	/lab/suricata_final/cu10_tls12_insecure/eve.json
)
FUENTES_OK=1
for f in "${EVE_REPORTE[@]}"; do
	[ -s "$f" ] || FUENTES_OK=0
done
if [ "$FUENTES_OK" = "1" ]; then
	FUENTES=("${EVE_REPORTE[@]}")
	nota "Se usan los EVE archivados del informe (16:47 y 05:42)."
else
	FUENTES=("$EVID"/eve/*/eve.json)
	nota "No están todos los EVE archivados; se usan los generados en vivo."
	nota "Los puntajes pueden variar porque las marcas de tiempo son otras."
fi
nota "La convergencia web+IDS (81.6) del informe usó el access.log original"
nota "de nginx, que no se conservó. El JSON con las 7 alertas está en /lab/cu9/."

paso "3/5 · Normalizar, deduplicar, correlacionar y puntuar"
python3 /scripts/analyze_cu9.py \
	--eve "${FUENTES[@]}" \
	--anomaly-hosts "$VICTIMA" \
	--out "$EVID/pipeline" \
	| tee "$EVID/02_pipeline.txt"

paso "4/5 · Alertas enriquecidas y validación humana"
if [ -f "$EVID/pipeline/alertas_enriquecidas.json" ]; then
	python3 - "$EVID/pipeline/alertas_enriquecidas.json" <<'PY' | tee "$EVID/03_alerta_principal.txt"
import json
import sys

datos = json.load(open(sys.argv[1], encoding="utf-8"))
if not datos:
    print("  No se generaron alertas.")
else:
    print(f"  {'Host':16} {'Ventana':26} {'Score':>6} {'Prioridad':10} {'Eventos':>7}")
    print(f"  {'-'*16} {'-'*26} {'-'*6} {'-'*10} {'-'*7}")
    for a in datos:
        print(f"  {a['host']:16} {a['window_start']:26} {a['score']:6.1f} "
              f"{a['prioridad']:10} {a.get('eventos', 0):7d}")
    a = max(datos, key=lambda x: x["score"])
    print("\n  Alerta principal:")
    print(f"    Host:       {a['host']}")
    print(f"    Ventana:    {a['window_start']}")
    print(f"    Prioridad:  {a['prioridad']}")
    print(f"    Puntaje:    {a['score']}")
    print(f"    Fuentes:    {a['fuentes']}")
    print(f"    Desglose:   {a['desglose']}")
    print(f"    Eventos:    {a.get('eventos', 0)}")
PY
fi

if [ -f "$EVID/pipeline/registro_validacion_humana.csv" ]; then
	nota "Registro de validación humana (encabezado):"
	head -3 "$EVID/pipeline/registro_validacion_humana.csv" | sed 's/^/  /'
fi

paso "5/5 · Prompt anonimizado para el LLM (no se envía a ningún LLM)"
if [ -f "$EVID/pipeline/prompt_llm_ejemplo.txt" ]; then
	nota "Prompt anonimizado (extracto):"
	head -20 "$EVID/pipeline/prompt_llm_ejemplo.txt" | sed 's/^/  /' \
		| tee "$EVID/04_prompt_extracto.txt"
fi

resumen_evidencia "Caso 9"
printf '\nLectura para la exposición:\n'
printf '  · Suricata en vivo produce las firmas: el pipeline las normaliza.\n'
printf '  · La correlación por host y ventana revela campañas, no alertas sueltas.\n'
printf '  · El puntaje es explicable: severidad, fuentes, firmas, volumen y ML.\n'
printf '  · La alerta 93.6 del informe se reproduce con los EVE archivados de\n'
printf '    CU7 + CU8 + CU4 + CU10 y el activo crítico 172.28.50.20 (bonus ML).\n'
printf '  · La séptima alerta (81.6) necesitó el access.log original de nginx;\n'
printf '    el JSON completo del informe está en /lab/cu9/alertas_enriquecidas.json.\n'
printf '  · El LLM solo resume y sugiere; la decisión y el registro son humanos.\n'
printf '  · Wazuh no se desplegó: la regla quedó como propuesta.\n'

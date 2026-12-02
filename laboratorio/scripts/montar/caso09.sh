#!/usr/bin/env bash
# =============================================================================
#  CASO 9 · Priorización y correlación de alertas con IA y SIEM
# =============================================================================
#  Ejecuta Suricata sobre capturas de otros casos, normaliza y deduplica las
#  alertas, las correlaciona por host y ventana, calcula un puntaje explicable
#  y genera un prompt anonimizado y un registro de validación humana.
#  El script NO llama a un LLM ni ejecuta bloqueos.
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

paso "1/3 · Generar alertas con Suricata sobre cuatro capturas"
suricata_pcap /captures/CU7_02_icmp_sweep.pcap "$EVID/eve/cu7_sweep" "CU7 barrido ICMP"
suricata_pcap /captures/CU7_03_icmp_tunnel.pcap "$EVID/eve/cu7_tunnel" "CU7 túnel ICMP"
suricata_pcap /captures/CU8_01_syn_scan.pcap "$EVID/eve/cu8_syn" "CU8 SYN scan"
suricata_pcap /captures/CU4_03_synflood_attack.pcap "$EVID/eve/cu4_flood" "CU4 SYN flood"

paso "2/3 · Normalizar, deduplicar, correlacionar y puntuar"
python3 /scripts/analyze_cu9.py \
	--eve "$EVID"/eve/*/eve.json \
	--out "$EVID/pipeline" \
	| tee "$EVID/02_pipeline.txt"

paso "3/3 · Alerta enriquecida, prompt anonimizado y validación humana"
if [ -f "$EVID/pipeline/alertas_enriquecidas.json" ]; then
	python3 - <<'PY' | tee "$EVID/03_alerta_principal.txt"
import json

ruta = "/lab/montar/CU09/pipeline/alertas_enriquecidas.json"
datos = json.load(open(ruta, encoding="utf-8"))
if not datos:
    print("  No se generaron alertas.")
else:
    a = max(datos, key=lambda x: x["score"])
    print(f"  Host:       {a['host']}")
    print(f"  Ventana:    {a['window_start']}")
    print(f"  Prioridad:  {a['prioridad']}")
    print(f"  Puntaje:    {a['score']}")
    print(f"  Fuentes:    {a['fuentes']}")
    print(f"  Desglose:   {a['desglose']}")
    print(f"  Alertas:    {len(a.get('alertas', []))}")
PY
fi

if [ -f "$EVID/pipeline/prompt_llm_ejemplo.txt" ]; then
	nota "Prompt anonimizado (extracto):"
	head -20 "$EVID/pipeline/prompt_llm_ejemplo.txt" | sed 's/^/  /' \
		| tee "$EVID/04_prompt_extracto.txt"
fi

if [ -f "$EVID/pipeline/registro_validacion_humana.csv" ]; then
	nota "Registro de validación humana (encabezado):"
	head -3 "$EVID/pipeline/registro_validacion_humana.csv" | sed 's/^/  /'
fi

resumen_evidencia "Caso 9"
printf '\nLectura para la exposición:\n'
printf '  · Suricata aporta eventos; el pipeline los normaliza y deduplica.\n'
printf '  · La correlación por host y ventana revela campañas, no alertas sueltas.\n'
printf '  · El puntaje es explicable: severidad, fuentes, firmas y volumen.\n'
printf '  · El LLM solo resume y sugiere; la decisión y el registro son humanos.\n'
printf '  · Wazuh no se desplegó en este caso: la regla quedó como propuesta.\n'

# Cómo montar cada caso del Segundo Taller

Guía completa: qué hace cada forma de montaje, **qué genera cada caso** (archivos y
resultados) y dónde quedan las evidencias.

**Requisito para los casos con Docker (1, 2, 4–10):** Docker Desktop abierto y corriendo.
El Caso 3 tiene dos variantes: la del informe (PowerShell del host, sin Docker) y la del
laboratorio (nmap contra la víctima Docker). Para la defensa se recomienda la del
laboratorio; la del informe se conserva en la Opción C.

> **Para la exposición:** la guía de defensa, preguntas probables y qué abrir en cada
> caso está en [`GUIA-DEFENSA.md`](GUIA-DEFENSA.md). Este documento explica el montaje;
> la guía explica cómo presentarlo.

```bash
# Desde la raíz del repositorio:
cd "segundo-taller-mecanismos-seguridad"
```

---

## Dónde quedan las evidencias

- **Script maestro / scripts de caso:** `laboratorio/work/montar/CU01…CU10/` (en el host;
  dentro del contenedor es `/lab/montar/CU01…CU10/`).
- **Scripts originales (`case2_dns.sh`, etc.):** `laboratorio/captures/` (PCAPs) y
  `laboratorio/work/` (resultados).
- **Cada caso termina imprimiendo un resumen** con los archivos generados y una
  "Lectura para la exposición" (frase sugerida para decir en clase).

---

## Opción A — Script maestro (la más fácil, recomendada)

Un solo comando levanta el laboratorio y ejecuta el caso que elijas. Se corre
**en el host** (Git Bash), no dentro de Docker.

```bash
bash laboratorio/scripts/montar/montar.sh            # menú interactivo
bash laboratorio/scripts/montar/montar.sh up         # solo levantar el laboratorio
bash laboratorio/scripts/montar/montar.sh estado     # ver contenedores
bash laboratorio/scripts/montar/montar.sh down       # apagar el laboratorio
bash laboratorio/scripts/montar/montar.sh reconstruir # reconstruir imágenes si cambió un Dockerfile
bash laboratorio/scripts/montar/montar.sh limpiar    # borrar evidencias generadas
bash laboratorio/scripts/montar/verificar.sh        # chequeo previo (Docker, imágenes, herramientas)
```

### Montar casos puntuales

```bash
bash laboratorio/scripts/montar/montar.sh 4            # solo el Caso 4
bash laboratorio/scripts/montar/montar.sh 1 7 10       # varios casos seguidos
bash laboratorio/scripts/montar/montar.sh todos        # los 10 en orden
```

### Sin pausas (para exponer)

Los scripts preguntan `[Enter para continuar]` entre pasos. Para que corran
seguidos sin pausa:

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 4
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh todos
```

### Qué hace el script automáticamente (antes de cada caso)

1. Verifica que Docker esté corriendo (si no, avisa).
2. Construye las imágenes `lab-analyst` y `taller2-lab-victim` solo si no existen
   (o si ejecuta `montar.sh reconstruir`). No reconstruye en cada caso.
3. Levanta los contenedores: `lab-victim`, `lab-xmpp-insecure`, `lab-xmpp-secure`
   y `lab-analyst`. No levanta `lab-reflector`: el Caso 6 analiza las capturas
   que ya están en `Capturas PCAP/Originales/`.
4. Espera a que la víctima responda.
5. Registra los usuarios `alice`/`bob` en el XMPP inseguro (los necesita el Caso 10).
6. Copia las capturas originales del repo al contenedor (`/lab/entrada/`).
7. Para el Caso 9 copia el `access.log` real de nginx a `laboratorio/work/`.
8. Ejecuta `casoXX.sh` dentro de `lab-analyst` y muestra las evidencias.
9. Para el Caso 10 copia el archivo MAM de Prosody a la carpeta de evidencias.

### Qué genera cada caso (resumen)

| Caso | Qué genera | Archivos clave en `work/montar/CU01…CU10/` |
|---|---|---|
| 1 | Handshake normal + SYN flood en vivo + comparación con PCAP de referencia | `01_handshake.pcap`, `02_flood.pcap`, `00_linea_base.txt`, `04_metricas.txt` |
| 2 | Copia las 3 PCAP del caso (baseline, túnel, ráfaga), calcula métricas y valida Suricata | `CU2_0*.pcap`, `01_metricas.txt`, `02_muestra_qnames.txt`, `03_muestra_rafaga.txt`, `suricata_*` |
| 3 | Escaneo de servicios de la víctima + banners + headers HTTP | `01_nmap_servicios.txt`, `02_banners.txt`, `03_http_headers.txt` |
| 4 | 3 escenarios en vivo: tráfico benigno, flash crowd, SYN flood | `01_benigno.pcap`, `02_flash.pcap`, `03_flood.pcap`, `04_metricas.txt`, `05_isolation_forest.txt`, carpetas `suricata_*` |
| 5 | Copia la PCAP de referencia y verifica integridad SHA-256 + cuenta RST | `200722_tcp_anon.pcapng`, `01_integridad.txt`, `02_metricas.txt` |
| 6 | Copia las 5 PCAP del reflector/víctima, calcula factores de amplificación y valida Suricata | `CU6_0*.pcap`, `01_metricas.txt`, `02_tamanos_dns.txt`, `03_origenes_victima.txt`, `suricata_*` |
| 7 | Ping normal + barrido ICMP + túnel ICMP, todo en vivo | `01_baseline.pcap`, `02_sweep.pcap`, `03_tunnel.pcap`, `04_metricas.txt`, `suricata_*` |
| 8 | SYN scan + service scan + UDP scan contra la víctima | `01_syn_scan.pcap/.txt`, `02_service_scan.pcap/.txt`, `03_udp_scan.pcap/.txt`, `04_metricas.txt`, `suricata_*` |
| 9 | Corre Suricata sobre PCAPs de otros casos, normaliza, deduplica, puntúa | `eve/*/eve.json`, `pipeline/alertas_enriquecidas.json`, `pipeline/prompt_llm_ejemplo.txt`, `pipeline/registro_validacion_humana.csv` |
| 10 | 2 servidores XMPP (débil y endurecido), mensaje real, MITM simulado, texto en claro y MAM | `01_insecure.pcap`, `02_secure.pcap`, `03_message.pcap`, `06_plaintext.pcap`, `04_tls_versions.txt`, `04_resumen_versiones.txt`, `05_mitm_*.txt`, `07_analisis.txt`, `08_mam_*` |

---

## Opción B — Manual: levantar Docker y ejecutar el script del caso

Si quieres control total o el script maestro falla:

```bash
# 1. Levantar el laboratorio completo
cd laboratorio
docker compose up -d --build

# 2. Entrar al contenedor analista (tiene tshark, nmap, suricata, scapy, tcpdump)
docker exec -it lab-analyst bash

# 3. Ya dentro, ejecutar el script del caso que quieras:
bash /scripts/montar/caso01.sh   # Caso 1: SYN flood en vivo
bash /scripts/montar/caso02.sh   # Caso 2: métricas del túnel DNS (usa PCAPs copiados)
bash /scripts/montar/caso03.sh   # Caso 3: escaneo de servicios de la víctima
bash /scripts/montar/caso04.sh   # Caso 4: 3 escenarios de anomalías
bash /scripts/montar/caso05.sh   # Caso 5: integridad + RST de la captura referencia
bash /scripts/montar/caso06.sh   # Caso 6: métricas de amplificación (usa PCAPs copiados)
bash /scripts/montar/caso07.sh   # Caso 7: ICMP baseline/sweep/tunnel en vivo
bash /scripts/montar/caso08.sh   # Caso 8: escaneos SYN/service/UDP en vivo
bash /scripts/montar/caso09.sh   # Caso 9: pipeline SIEM sobre PCAPs existentes
bash /scripts/montar/caso10.sh   # Caso 10: XMPP débil vs endurecido + MITM
```

> Las PCAPs de entrada de los casos 2, 5 y 6 deben estar en `/lab/entrada/` (el
> script maestro las copia automáticamente; si montas a mano, copia primero las
> de `Capturas PCAP/Originales/` a `laboratorio/work/entrada/`).

---

## Opción C — Solo análisis (sin generar tráfico nuevo)

Si solo quieres **mostrar resultados** sobre las capturas que ya existen en
`laboratorio/captures/` (no regenerar nada):

```bash
cd laboratorio
docker compose up -d analyst victim xmpp-insecure xmpp-secure
docker exec -it lab-analyst bash
```

### Qué genera/muestra cada comando de análisis

**Caso 1 — SYN Flood (captura de referencia `200722_tcp_anon.pcapng`)**

```bash
tshark -r /captures/200722_tcp_anon.pcapng \
  -Y 'tcp.flags.syn==1 && tcp.flags.ack==0' -T fields \
  -e frame.number -e ip.src -e tcp.srcport -e ip.dst -e tcp.dstport
# Muestra: cada SYN puro (inicios de conexión sin respuesta)

tshark -r /captures/200722_tcp_anon.pcapng -q -z conv,tcp
# Muestra: tabla de conversaciones TCP con # paquetes, bytes y duración
# -> Prueba de que el handshake se completó (2 SYN ↔ 2 SYN/ACK)

# Caso 5 (misma captura): contar RST
tshark -r /captures/200722_tcp_anon.pcapng \
  -Y 'tcp.flags.reset==1' -T fields -e frame.number | wc -l   # debe dar 0
```

**Caso 2 — Túnel DNS**

```bash
tshark -r /captures/CU2_02_dns_tunnel.pcap -Y 'dns.flags.response==0' \
  -T fields -e dns.qry.name | head -5
# Muestra: los nombres consultados (subdominios largos en Base32 = datos escondidos)

tshark -r /captures/CU2_02_dns_tunnel.pcap -Y 'dns.flags.response==0' \
  -T fields -e dns.qry.name | awk '{print length($0)}' | sort -n | tail -1
# Muestra: longitud máxima del nombre (121 chars = túnel; ~17 = normal)

tshark -r /captures/CU2_02_dns_tunnel.pcap -Y 'dns.flags.response==0' \
  -T fields -e dns.qry.type | sort | uniq -c
# Muestra: tipos de consulta (16 = TXT, el tipo que usa el túnel)

tshark -r /captures/CU2_03_dns_burst.pcap -Y 'dns.flags.response==0' \
  -T fields -e dns.qry.name | awk '{print length($0)}' | sort -n | tail -1
# Muestra: la ráfaga legítima tiene nombres cortos -> la frecuencia sola no distingue

# Validación con Suricata (reglas 1002001, 1002002 y 1002003):
for f in CU2_01_dns_baseline CU2_02_dns_tunnel CU2_03_dns_burst; do
  rm -rf /tmp/$f
  suricata -c /etc/suricata/suricata.yaml -r /captures/$f.pcap \
    -S /suricata/local.rules -l /tmp/$f --runmode single -k none >/dev/null 2>&1
  echo "$f: $(grep -c '"event_type":"alert"' /tmp/$f/eve.json) alertas"
done
# Muestra: base 0 | túnel 82 | ráfaga 1 (1002003 por frecuencia = falso positivo)
```

**Caso 3 — Servicios heredados (Windows, sin Docker)**

```powershell
# En PowerShell del host:
Get-NetTCPConnection -State Listen | Sort-Object LocalPort | Select-Object LocalAddress, LocalPort, OwningProcess
# Muestra: puertos en escucha y qué proceso los tiene (139, 445, 3306...)

Get-CimInstance Win32_Service | Select-Object Name, State, StartName | Sort-Object StartName
# Muestra: servicios y con qué cuenta corren (LocalSystem = privilegio alto)

Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4625} -MaxEvents 5
# Requiere PowerShell como administrador. Sin permisos da "unauthorized
# operation"; no es un fallo del laboratorio.
# Muestra: eventos de login fallido (4625); vacío = sin intentos en la muestra
```

Variante Docker (la que ejecuta `montar.sh 3`), útil para la defensa porque no
depende de la configuración del equipo:

```bash
docker exec -it lab-analyst nmap -sT -sV -Pn -n --version-light \
  -p 21,22,23,80,443,4444,8080 172.28.50.20
docker exec -it lab-analyst curl -sS -D - -o /dev/null http://172.28.50.20/
# Muestra: 21 FTP, 22 OpenSSH 9.7, 23 Telnet, 80 nginx, 4444 LAB-SVC, 8080 LabHTTP
#          443 cerrado y cabeceras HTTP sin TLS
```

**Caso 4 — IA / Isolation Forest**

```bash
# OJO: el contenedor analista es mínimo y NO trae numpy/pandas/scikit-learn.
# analyze_cu4.py --demo falla con ModuleNotFoundError. Para mostrar el
# resultado del informe usa el JSON que ya está calculado:
python3 -m json.tool /lab/cu4/metricas.json | head -40
# Muestra: baseline_3sigma F1=0.8955 fp=21 | isolation_forest F1=0.9677 fp=6
#          fp_rate_flash_crowd: 3σ=1.0 (100 %), IF=0.6667 (66.7 %)

# Si tu equipo (host) tiene las librerías instaladas, el modelo se puede
# ejecutar fuera del contenedor:
#   python -m pip install -r laboratorio/scripts/requirements-ml.txt
#   python laboratorio/scripts/analyze_cu4.py --demo --out laboratorio/work/prueba_cu4
```

**Caso 5 — TCP RST**

```bash
tshark -r /captures/200722_tcp_anon.pcapng \
  -Y 'tcp.flags.reset==1' -T fields -e frame.number | wc -l
# Muestra: 0 -> no hay resets, los cierres son ordenados (FIN/ACK)

tshark -r /captures/200722_tcp_anon.pcapng \
  -Y 'tcp.flags.fin==1' -T fields -e frame.number -e ip.src -e ip.dst
# Muestra: los FIN/ACK que cierran cada conversación limpiamente
```

**Caso 6 — Amplificación UDP**

```bash
tshark -r /captures/CU6_02_dns_amplification.pcap -Y dns \
  -T fields -e ip.src -e ip.dst | sort | uniq -c | sort -nr | head
# Muestra: quién consulta y quién recibe (la víctima recibe sin consultar)

tshark -r /captures/CU6_05_victim_inbound.pcap -q -z io,stat,0
# Muestra: 440 tramas / 379.320 bytes recibidos por la víctima en 11.7s

tshark -r /captures/CU6_03_ntp_monlist.pcap -Y 'ntp.flags.mode==7' \
  -T fields -e ip.src -e ip.dst | sort | uniq -c
# Muestra: peticiones NTP modo 7 (monlist) y sus respuestas amplificadas

python3 /scripts/analyze_cu6.py
# Genera: factores de amplificación por protocolo (DNS 34.7x, NTP 5.1x, SSDP 10.4x)

# Validación con Suricata (1006001 respuesta DNS grande, 1006002 monlist, 1006003 SSDP):
for f in CU6_01_udp_baseline CU6_02_dns_amplification CU6_03_ntp_monlist CU6_04_ssdp_mssearch; do
  rm -rf /tmp/$f
  suricata -c /etc/suricata/suricata.yaml -r /captures/$f.pcap \
    -S /suricata/local.rules -l /tmp/$f --runmode single -k none >/dev/null 2>&1
  echo "$f: $(grep -c '"event_type":"alert"' /tmp/$f/eve.json) alertas"
done
# Muestra: base 0 | DNS 8 | NTP 40 | SSDP 2
```

**Caso 7 — ICMP**

```bash
tshark -r /captures/CU7_01_baseline_icmp.pcap -Y icmp \
  -T fields -e icmp.type -e frame.len | sort | uniq -c
# Muestra: 4 echo request + 4 reply de ~98 bytes (línea base normal)

tshark -r /captures/CU7_02_icmp_sweep.pcap -Y 'icmp.type==8' \
  -T fields -e ip.dst | sort -u | wc -l
# Muestra: 40 destinos únicos en 0.7s -> barrido

tshark -r /captures/CU7_03_icmp_tunnel.pcap -Y 'icmp.type==8' \
  -T fields -e frame.len -e data.len | head
# Muestra: paquetes de 942 bytes con 900 bytes de payload Base64 -> túnel

python3 /scripts/analyze_cu7.py
cat /lab/cu7_summary.json
# Genera: entropía 5.95, cadencia 0.62s, 15 paquetes -> no es cifrado, es túnel
```

**Caso 8 — Escaneo de puertos**

```bash
python3 /scripts/analyze_cu8.py
cat /lab/cu8_summary.json
# Genera: 1024 SYN en 59ms (~17.400 SYN/s), 4 SYN-ACK, 1020 RST
#         abiertos: 21, 22, 23, 80

# En vivo contra la víctima del laboratorio:
nmap -sS -Pn -n -p 1-1024 --min-rate 1500 --max-retries 1 172.28.50.20
# Genera: escaneo SYN de puertos 1-1024 (rápido)

nmap -sT -sV -Pn -n -p 21,22,23,80,4444,8080 --version-all 172.28.50.20
# Genera: fingerprint de servicios (OpenSSH 9.7, nginx, FTP, Telnet, LabHTTP, 4444?)

nmap -sU -Pn -n -p 53,123,161,500,5353 --max-retries 1 --host-timeout 40s 172.28.50.20
# Genera: escaneo UDP (53/123/161/5353 responden unreachable; 500 queda ambiguo)
```

**Caso 9 — SIEM (pipeline, no hay tráfico que generar)**

```bash
python3 /scripts/analyze_cu9.py --demo --out /lab/prueba_cu9_demo
# Genera: pipeline completo con datos sintéticos (29 eventos -> 2 alertas)
#         Normaliza, deduplica, agrupa por host/ventana 120s, calcula score

python3 -m json.tool /lab/cu9/alertas_enriquecidas.json | head -40
# Muestra: el resultado REAL del informe (148 eventos -> 7 alertas)
#          Primera: 172.28.50.20, score 93.6, ALTA, 40 eventos, 10 firmas
```

**Caso 10 — XMPP / TLS**

```bash
python3 /scripts/analyze_cu10.py \
  /captures/CU10_05_xmpp_plaintext.pcap \
  /captures/CU10_03_xmpp_message.pcap
# Genera: evidencia de que sin TLS la contraseña viaja en claro
#         SASL PLAIN base64 -> decodifica a \x00alice\x00alice123
#         mensaje 'HOLA-BOB-SIN-TLS-2026' legible en la trama
#         Con TLS: 0 coincidencias del cuerpo y la contraseña

# Opcional en vivo (con contenedores xmpp arriba). -name lab.local es
# obligatorio: sin él, OpenSSL no completa el STARTTLS de XMPP.
printf '' | openssl s_client -connect 172.28.50.30:5222 -starttls xmpp \
  -name lab.local -servername lab.local -showcerts
# Muestra: certificado CN=localhost autofirmado vencido en 2022 y
#          "Verify return code: 10 (certificate has expired)".
#          OJO: el proceso igual termina con código 0; con
#          -verify_return_error termina con 1.

printf '' | openssl s_client -connect 172.28.50.31:5222 -starttls xmpp \
  -name lab.local -servername lab.local -CAfile /certs/ca.crt -verify_return_error
# Muestra: certificado válido con la CA local y "Verify return code: 0 (ok)".
#
# Versiones: ambos servidores rechazan TLS 1.0/1.1 con "alert protocol version"
# (alerta 70) y negocian TLS 1.2/1.3. La diferencia NO es la versión: es el
# certificado vencido/autofirmado, la autenticación en claro, el MAM y la
# administración expuesta del servidor débil.
```

---

## Tabla resumen por caso

| Caso | Tema | ¿Genera tráfico? | Script de montaje | Qué genera | Análisis |
|---|---|---|---|---|---|
| 1 | SYN Flood / handshake | Sí (en vivo) + referencia | `caso01.sh` | 2 PCAP + métricas | `tshark` + `analisis.py cu1` |
| 2 | Túnel DNS | Usa PCAPs existentes | `caso02.sh` | Copia 3 PCAP + métricas + Suricata | `analisis.py cu2` + reglas 1002001/2/3 |
| 3 | Servicios heredados | No (escanea víctima) | `caso03.sh` | nmap + banners + headers | `nmap`/`curl` |
| 4 | IA / Isolation Forest | Sí (3 escenarios) | `caso04.sh` | 3 PCAP + métricas + IF | `analisis.py cu4` + `analyze_cu4.py` |
| 5 | TCP RST | No (captura referencia) | `caso05.sh` | PCAP + hash + métricas | `analisis.py cu5` |
| 6 | Amplificación UDP | Usa PCAPs del reflector | `caso06.sh` | 5 PCAP + métricas + Suricata | `analisis.py cu6` + reglas 1006001/2/3 |
| 7 | ICMP | Sí (3 escenarios) | `caso07.sh` | 3 PCAP + métricas + Suricata | `analisis.py cu7` |
| 8 | Escaneo puertos | Sí (3 escaneos) | `caso08.sh` | 3 PCAP + nmap output + métricas | `analisis.py cu8` |
| 9 | SIEM / correlación | No (pipeline) | `caso09.sh` | eve.json + alertas enriquecidas + prompt | `analyze_cu9.py` (top 93.6 ALTA) |
| 10 | XMPP / TLS | Sí (2 servidores + MITM) | `caso10.sh` | 4 PCAP + s_client + MAM + análisis | `analyze_cu10.py` |

---

## Notas importantes

- **El Caso 6 tiene dos caminos, no los confundas:**
  `sh laboratorio/scripts/run_case6.sh` es el orquestador que **regenera** las
  capturas en vivo (reinicia el reflector, captura en la víctima, genera UDP con
  origen falsificado y divide las PCAP por fase). El script maestro `montar.sh`
  **no** llama a `run_case6.sh`: su `caso06.sh` trabaja con las capturas que ya
  están en `Capturas PCAP/Originales/`. Para la exposición, `montar.sh 6` es lo
  rápido y seguro; `run_case6.sh` solo si quieres volver a generar el tráfico.

- **El Caso 9 no genera tráfico nuevo**: corre Suricata sobre PCAPs de otros
  casos (CU7, CU8, CU4 y CU10), normaliza y deduplica las alertas, agrupa por
  host/ventana de 120s, calcula un puntaje explicable (severidad + convergencia
  de fuentes + firmas + volumen + anomalía ML + criticidad) y genera un prompt
  anonimizado para LLM + un CSV de validación humana. **No llama a ningún LLM
  ni ejecuta bloqueos.** Para la cifra exacta del informe usa los **EVE
  archivados** de `laboratorio/work/suricata_final/` y `work/suricata_cu4/`:
  la captura `CU8_01` de `laboratorio/captures/` se recapturó a las 16:58 y la
  del informe es de las 16:47, así que mezclarlas cambia la ventana. El paso 1
  del script valida las reglas en vivo; el paso 3 reproduce **93.6, ALTA** con
  `--anomaly-hosts 172.28.50.20`. La séptima alerta del informe (81.6) usó el
  `access.log` original de nginx, que no se conservó; el JSON con las 7 alertas
  está en `laboratorio/work/cu9/alertas_enriquecidas.json`.

- **`analisis.py`** es el módulo compartido que calcula las métricas de los
  casos 1, 2, 4, 5, 6, 7 y 8 a partir de las PCAP (ventanas de tráfico,
  entropía, proporción de SYN/RST/FIN, etc.). No lo ejecutas directo; lo llaman
  los `casoXX.sh`.

- **`suricata_pcap()`** (en `_comun.sh`) reprocesa cada PCAP con las reglas de
  `laboratorio/suricata/local.rules` y muestra cuántas alertas genera cada una.
  Los casos 2, 4, 6, 7, 8, 9 y 10 la usan. Las reglas DNS (1002001/2/3) y UDP
  (1006001/2/3) sí están en `local.rules` y se validan en los casos 2 y 6.

- **Si Docker Desktop se cierra a mitad de la demo:** vuelve a abrirlo, espera a
  que `docker info` responda y ejecuta `bash laboratorio/scripts/montar/montar.sh up`.
  Las evidencias ya generadas quedan en `laboratorio/work/montar/`.

- **Para limpiar** evidencias generadas sin tocar las capturas originales:
  `bash laboratorio/scripts/montar/montar.sh limpiar`

- **Si el puerto 3000 está ocupado** (Parte II): `FRONTEND_PORT=3001 docker compose up -d`
  dentro de `Bot/`.

---

## Estructura de archivos relacionada

```text
laboratorio/
├── docker-compose.yml          # 5 contenedores + red aislada 172.28.50.0/24
├── captures/                   # PCAPs de trabajo (montadas en /captures)
├── work/                       # Resultados (/lab en el contenedor)
│   └── montar/CUxx/            # Evidencias del script maestro por caso
├── entrada/                    # Copia de PCAPs originales para los casos
├── scripts/
│   ├── montar/
│   │   ├── montar.sh           # Script maestro (se corre en el host)
│   │   ├── _comun.sh           # Funciones compartidas (captura, suricata, hash)
│   │   ├── analisis.py         # Métricas de casos 1,2,4,5,6,7,8
│   │   └── caso01.sh ... caso10.sh   # Un script por caso
│   ├── case2_dns.sh            # Generadores originales por caso
│   ├── case4_*.sh / *.py
│   ├── case6_udp.sh / run_case6.sh   # run_case6.sh = orquestador en host
│   ├── case7_icmp.sh
│   ├── case8_scan.sh
│   ├── case10_tls.sh
│   ├── analyze_cu*.py          # Análisis Python por caso (4,6,7,8,9,10)
│   ├── analyze_cu2.py          # Análisis del túnel DNS
│   └── run_suricata.sh         # Reprocesa PCAPs con Suricata
└── suricata/local.rules        # Reglas de detección (casos 4,7,8,10)
```

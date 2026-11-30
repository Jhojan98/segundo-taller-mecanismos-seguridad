# Laboratorio de los casos 2 y 6 — guía de reproducción

Esta guía reconstruye, paso a paso, todo lo que se hizo para desarrollar los casos
**2 (DNS tunneling)** y **6 (reflexión/amplificación UDP)** del Segundo Taller de
Mecanismos de Seguridad: infraestructura, capturas, análisis, reglas de Suricata,
figuras, hashes y compilación del informe.

Todo el trabajo vive en `laboratorio/` (fuera de `secciones/`), de modo que el
documento LaTeX solo consume las figuras y las tablas que se generan aquí.

---

## 1. Qué se produce

| Salida | Ubicación |
|---|---|
| Capturas del Caso 2 | `laboratorio/captures/CU2_01…CU2_03` |
| Capturas del Caso 6 | `laboratorio/captures/CU6_01…CU6_05` + `CU6_reflector_all.pcap` |
| Métricas | `laboratorio/work/cu2_summary.json`, `cu6_summary.json`, CSV y TSV |
| Reglas y alertas | `laboratorio/suricata/local.rules`, `laboratorio/work/suricata_final/` |
| Figuras | `imagenes/Evidencias CU-2/` y `imagenes/Evidencias CU-6/` |
| Hashes | `laboratorio/evidencias_sha256.txt` y Anexo A del informe |
| Informe | `secciones/03-casos/02-dns-tunneling.tex` y `06-udp-reflexion.tex`; `main.pdf` |

---

## 2. Requisitos

- Docker Desktop en ejecución (probado con Docker 29.8.1 y Compose v5.5.1).
- Python 3.11 en el host con `matplotlib` y `numpy` (solo para las figuras).
- TeX Live 2026 con `latexmk`, `biber` y la clase `apa7` (solo para el PDF).
- Git Bash, WSL o PowerShell para los comandos del host.

```powershell
python -m pip install matplotlib numpy
```

> **Windows:** los scripts `.sh` deben conservar finales de línea LF. El archivo
> `.gitattributes` de la raíz ya lo fuerza. Si un script falla con
> `exec /entrypoint.sh: no such file or directory`, conviértalo a LF.

---

## 3. Estructura del laboratorio

```text
laboratorio/
  docker-compose.yml          # labnet 172.28.50.0/24, internal: true
  reflector/                  # DNS/53 + NTP/123 + SSDP/1900 + tcpdump continuo
  victim/                     # host pasivo y servicios de los casos 7-10
  analyst/                    # tshark, scapy, nmap, suricata, dig
  scripts/
    case2_dns.sh              # genera las 3 capturas del Caso 2
    case6_udp.sh              # genera el tráfico del Caso 6 y las fronteras de fase
    split_cu6.py              # recorta la captura maestra en un PCAP por fase
    analyze_cu2.py            # métricas de DNS (longitud, entropía, tasa…)
    analyze_cu6.py            # métricas de amplificación (bytes, factor, víctima)
    export_cases.py           # TSV de paquetes para las figuras
    run_case6.sh              # orquestador del Caso 6 (se ejecuta en el host)
    run_suricata.sh           # reprocesa todas las PCAP con las reglas locales
    figures.py                # genera las figuras de los casos 2, 6, 7, 8 y 10
  suricata/local.rules        # reglas 1002xxx (CU2) y 1006xxx (CU6)
  captures/                   # PCAP
  work/                       # JSON, CSV, TSV, logs y salidas de Suricata
```

### Direcciones

| Rol | IP | Servicios |
|---|---|---|
| Analista | `172.28.50.10` | tcpdump, tshark, Scapy, dig, Suricata |
| Víctima | `172.28.50.20` | host pasivo; en el Caso 6 recibe las respuestas |
| Reflector | `172.28.50.53` | DNS/53, NTP/123 (monlist), SSDP/1900 |
| XMPP inseguro | `172.28.50.30` | Caso 10 |
| XMPP endurecido | `172.28.50.31` | Caso 10 |

La red `labnet` está declarada con `internal: true`: no hay salida a Internet y
ningún nombre sale de `lab.local`.

---

## 4. Puesta en marcha

```powershell
cd laboratorio
docker compose up -d --build
docker compose ps
```

Deben quedar `lab-analyst`, `lab-victim`, `lab-reflector` y los dos Prosody en
estado `Up`. Verificación rápida del reflector:

```powershell
docker compose exec -T analyst dig @172.28.50.53 www.lab.local A +noall +answer
docker compose exec -T analyst dig @172.28.50.53 big.lab.local TXT +noall +answer
```

La primera consulta debe devolver `172.28.50.20`; la segunda, un TXT de ~2.455
bytes (el registro grande que se usa en el Caso 6).

---

## 5. Caso 2 — DNS tunneling

### 5.1 Generar las capturas

```powershell
docker compose exec -T analyst sh /scripts/case2_dns.sh
```

El script ejecuta tres fases y captura con `tcpdump` en `eth0`:

1. **Línea base:** 24 consultas A/AAAA/TXT a nombres cortos tomados de
   `www`, `mail`, `api`, `cdn` y `portal`, con intervalos irregulares.
2. **Túnel:** 80 consultas TXT con 100 caracteres Base32 en dos etiquetas de 50,
   contador de secuencia y dominio `exfil.lab.local`. Cadencia de 250 ms.
3. **Ráfaga legítima:** 60 consultas A a `host001…host060` en ~3,6 s (control de
   falsos positivos).

Salidas esperadas:

```text
CU2_01_dns_baseline.pcap      ~4,7 KB
CU2_02_dns_tunnel.pcap       ~33,1 KB
CU2_03_dns_burst.pcap        ~11,2 KB
```

También escribe `work/case2_dig.txt` con la salida real de `dig` (consulta
normal, consulta del túnel y TXT grande).

### 5.2 Analizar

```powershell
docker compose exec -T analyst python3 /scripts/analyze_cu2.py
```

Genera `work/cu2_summary.json` y `work/cu2_queries.csv`. Valores de referencia:

| Fase | Consultas | Únicas | qname medio | Entropía | Tasa (q/s) | Intervalo (ms) |
|---|---|---|---|---|---|---|
| Línea base | 24 | 4 | 14,1 | 1,56 | 3,91 | 266,7 ± 66,7 |
| Túnel | 80 | 80 | 121,0 | 4,49 | 3,55 | 285,2 ± 8,3 |
| Ráfaga | 60 | 60 | 17,0 | 2,71 | 16,61 | 61,2 ± 8,7 |

> En la captura final aparecieron cuatro de los cinco nombres del conjunto:
> `mail.lab.local` no fue seleccionado por la elección aleatoria con semilla fija.
> Por eso la tabla y el informe reportan 4 nombres únicos, no 5.

La lectura clave: la ráfaga legítima es **más rápida** que el túnel; lo que
distingue al túnel es la longitud y la entropía, no la frecuencia.

---

## 6. Caso 6 — reflexión y amplificación UDP

### 6.1 Orquestación automática (recomendada)

Desde la raíz del repositorio:

```bash
sh laboratorio/scripts/run_case6.sh
```

El script hace todo: reinicia el reflector (captura maestra limpia), abre una
captura pasiva en la víctima, genera el tráfico, detiene la captura, recorta por
fase, analiza y exporta los TSV.

### 6.2 Paso a paso manual (PowerShell)

```powershell
cd laboratorio

# 1. captura maestra limpia
docker compose restart reflector
Start-Sleep 3

# 2. captura pasiva en la víctima (segunda fuente de evidencia)
docker compose exec -T -d victim tcpdump -i eth0 -U -n -s 0 `
    -w /captures/CU6_05_victim_inbound.pcap 'udp'
Start-Sleep 2

# 3. tráfico: línea base + DNS + NTP + SSDP con origen falsificado
docker compose exec -T analyst sh /scripts/case6_udp.sh

# 4. cerrar la captura de la víctima
docker compose exec -T victim pkill -INT tcpdump
Start-Sleep 2

# 5. recortar la captura del reflector por fase
docker compose exec -T analyst python3 /scripts/split_cu6.py

# 6. métricas
docker compose exec -T analyst python3 /scripts/analyze_cu6.py
```

### 6.3 Qué hace cada fase

| Fase | Tráfico | Origen | Captura |
|---|---|---|---|
| `baseline` | 10 DNS + 1 NTP cliente + 1 M-SEARCH | real `.10` | `CU6_01` |
| `dns_amp` | 120 TXT `big.lab.local` | falsificado `.20` | `CU6_02` |
| `ntp_monlist` | 40 consultas modo 7, código 42 | falsificado `.20` | `CU6_03` |
| `ssdp_mssearch` | 40 M-SEARCH | falsificado `.20` | `CU6_04` |

`case6_udp.sh` escribe `work/cu6_phases.json` con las fronteras de tiempo. El
reflector captura todo el tráfico UDP en `CU6_reflector_all.pcap`; `split_cu6.py`
usa `tshark -Y "frame.time_epoch >= inicio && <= fin"` para producir un PCAP por
fase. Ambos contenedores comparten el reloj del host, así que la ventana coincide
exactamente.

### 6.4 Resultados de referencia

| Escenario | Tramas | Bytes | Pet. | Resp. | Factor (enlace) |
|---|---|---|---|---|---|
| Línea base | 27 | 3.344 | 12 | 15 | 2,5× |
| DNS | 360 | 312.480 | 120 | 240 | **34,7×** |
| NTP monlist | 80 | 23.040 | 40 | 40 | **5,1×** |
| SSDP | 200 | 61.760 | 40 | 160 | **10,4×** |
| Víctima | 440 | 379.320 | — | — | 0 consultas propias |

> **Cuidado al contar:** la respuesta DNS de 2.455 bytes se fragmenta en dos
> tramas (1.514 + 1.017). Si se filtra `tshark -Y udp`, el primer fragmento
> desaparece y el factor se subestima. El script analiza todas las tramas y
> clasifica por dirección respecto de `172.28.50.53`.

---

## 7. Reglas de detección y Suricata

```powershell
docker compose exec -T analyst sh /scripts/run_suricata.sh
```

Reprocesa todas las capturas (casos 2, 6, 7, 8 y 10) y resume las alertas.
Resultado esperado para estos dos casos:

```text
cu2_base:    sin alertas
cu2_tunnel:  80 × 1002002 + 2 × 1002001
cu2_burst:   1 × 1002003          <- falso positivo deliberado
cu6_base:    sin alertas
cu6_dns:     6 × 1006001 (+ 2 × 1002003, cruce con el Caso 2)
cu6_ntp:     40 × 1006002
cu6_ssdp:    2 × 1006003
```

| SID | Qué detecta |
|---|---|
| 1002001 | Consulta DNS > 100 bytes, umbral 20/10 s |
| 1002002 | Etiqueta Base32 de 40+ caracteres (`dns_query`) |
| 1002003 | Solo frecuencia: sirve para discutir el falso positivo |
| 1006001 | Respuesta DNS > 1.000 bytes, umbral 20/10 s por destino |
| 1006002 | NTP modo 7 con código 42 (monlist) |
| 1006003 | Ráfaga de M-SEARCH SSDP |

---

## 8. Figuras del informe

Desde la raíz del repositorio (requiere `matplotlib` y `numpy`):

```powershell
python laboratorio/scripts/figures.py
```

Genera las figuras de los casos 2, 6, 7, 8 y 10. Las de estos dos casos son:

| Figura | Archivo | Fuente |
|---|---|---|
| 2.1 | `01_topologia_lab.png` | esquema del laboratorio |
| 2.2 | `02_hashes_sha256.png` | manifiesto SHA-256 |
| 2.3 | `03_paquetes_tunel.png` | `work/cu2_tunnel_packets.tsv` |
| 2.4 | `04_dig_consulta.png` | `work/case2_dig.txt` |
| 2.5 | `05_longitud_entropia.png` | `work/cu2_summary.json` |
| 2.6 | `06_linea_tiempo.png` | `work/cu2_queries.csv` |
| 2.7 | `07_tasa_longitud.png` | `work/cu2_summary.json` |
| 2.8 | `08_suricata_alertas.png` | `work/suricata_final/cu2_*` |
| 6.1 | `01_topologia_lab.png` | esquema del reflector |
| 6.2 | `02_hashes_sha256.png` | manifiesto SHA-256 |
| 6.3 | `03_dns_amplificacion.png` | `work/cu6_dns_packets.tsv` |
| 6.4 | `04_ntp_monlist.png` | `work/cu6_ntp_packets.tsv` |
| 6.5 | `05_ssdp.png` | `work/cu6_ssdp_packets.tsv` |
| 6.6 | `06_amplificacion.png` | `work/cu6_summary.json` |
| 6.7 | `07_victima.png` | `work/cu6_summary.json` |
| 6.8 | `08_suricata_alertas.png` | `work/suricata_final/cu6_*` |

Los paneles de “terminal” se reconstruyen con la salida real de los comandos
(`dig`, `tshark`, Suricata); no son pantallazos del escritorio.

Si se regeneran las capturas, hay que volver a ejecutar `export_cases.py` antes
de `figures.py`, porque los TSV son la entrada de las listas de paquetes:

```powershell
docker compose exec -T analyst python3 /scripts/export_cases.py
```

---

## 9. Integridad de la evidencia

Las capturas del laboratorio se copian a `Capturas PCAP/Originales/` y a
`Capturas PCAP/Copias de Trabajo/`, y su SHA-256 se registra en
`laboratorio/evidencias_sha256.txt` con el formato `hash *archivo`.

El manifiesto cubre las **ocho capturas de los casos 2 y 6** (`CU2_01…03` y
`CU6_01…05`). `CU6_reflector_all.pcap` es la captura maestra de trabajo: tcpdump
la mantiene abierta y crece mientras el reflector esté en marcha, así que su
hash no es estable y **no se registra como evidencia**. Las capturas por fase,
que sí son estables, son las que se citan en el informe.

Para recalcular solo el bloque de los casos 2 y 6 (PowerShell, desde la raíz):

```powershell
$lineas = Get-Content laboratorio\evidencias_sha256.txt |
    Where-Object { $_ -notmatch 'CU2_|CU6_' }
$nuevas = docker compose -f laboratorio/docker-compose.yml exec -T analyst sh -c `
    "cd /captures && sha256sum CU2_*.pcap CU6_0*.pcap" |
    ForEach-Object {
        if ($_ -match '^([0-9a-f]{64})\s+(.+)$') { "$($matches[1]) *$($matches[2])" }
    }
@($lineas) + @($nuevas) | Set-Content laboratorio\evidencias_sha256.txt
```

El patrón `CU6_0*.pcap` deja fuera la captura maestra a propósito. Después hay
que actualizar la Tabla 41 del Anexo A (`secciones/11-anexos.tex`) con los hashes
truncados y los tamaños.

---

## 10. Compilar el informe

```powershell
latexmk -pdf main.tex
```

El PDF queda en `main.pdf`. Antes de cerrar, verificar que no haya referencias
rotas ni `??`:

```powershell
Select-String -Path main.log -Pattern "undefined|Overfull \\vbox"
```

Las secciones editables son:

- `secciones/03-casos/02-dns-tunneling.tex`
- `secciones/03-casos/06-udp-reflexion.tex`
- `secciones/04-registro-hallazgos.tex` (fila del consolidado)
- `secciones/11-anexos.tex` (Tabla 41, evidencias de los casos 2 y 6)
- `referencias.bib` (papers de arXiv y RFC 5905)

---

## 11. Problemas comunes

| Síntoma | Causa | Solución |
|---|---|---|
| `failed to connect to the docker API` | Docker Desktop apagado | Abrir Docker Desktop y esperar el motor |
| `exec /entrypoint.sh: no such file or directory` | Script con CRLF | Convertir a LF; `.gitattributes` ya lo previene |
| `dig: ... is not a legal name (label too long)` | Etiqueta > 63 caracteres | Repartir el Base32 en dos etiquetas de 50 |
| El Caso 6 no genera respuestas NTP | El hilo de NTP murió por un `struct.error` | `docker logs lab-reflector`; el código actual captura la excepción |
| `split_cu6.py` produce PCAP vacíos | Fronteras de fase desalineadas | Reiniciar el reflector justo antes de `case6_udp.sh` |
| Las figuras no cambian | `figures.py` lee TSV viejos | Ejecutar `export_cases.py` y luego `figures.py` |
| `tshark` muestra `True/False` y el script espera `1/0` | Cambio de formato en tshark 4.x | Los scripts ya comparan contra `"True"` |

---

## 12. Limpieza

```powershell
cd laboratorio
docker compose down            # conserva capturas y work/
docker compose down -v         # además borra la red y los volúmenes
```

No borrar `captures/` ni `work/` si se quieren conservar las evidencias y los
resultados que alimentan las figuras y el informe.

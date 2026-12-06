# Guía paso a paso · Caso 9 en vivo con Suricata

> **Para qué sirve esta guía.** Explica, desde cero, qué es Suricata en este
> laboratorio, dónde quedan los registros que genera, por qué **no** aparecen en
> `docker logs` y cómo producir en tiempo real las alertas del Caso 9 para
> pasarlas por el pipeline de correlación. Incluye el modo automático
> (`caso09_live.sh`) y el modo manual, para que pueda defender cada pieza.
>
> **Resultado verificado en este equipo:** la corrida en vivo generó **77
> alertas EVE**, de las cuales **40** cayeron en la ventana de
> `172.28.50.20`; el pipeline devolvió **93.6 ALTA** con las firmas
> `1007001`, `1007002` y `1008001`, exactamente el desglose del informe.
> Las marcas de tiempo son del **3 de diciembre de 2026**, no las de noviembre
> del informe: son datos nuevos.

---

## Contenido

1. [Resumen en 30 segundos](#1-resumen-en-30-segundos)
2. [Mapa de piezas del laboratorio](#2-mapa-de-piezas-del-laboratorio)
3. [¿Qué es Suricata y qué papel juega aquí?](#3-qué-es-suricata-y-qué-papel-juega-aquí)
4. [Los tres modos de ejecución](#4-los-tres-modos-de-ejecución)
5. [¿Dónde están los registros? La pregunta clave](#5-dónde-están-los-registros-la-pregunta-clave)
6. [Paso a paso A · Reproducir el 93.6 con replay](#6-paso-a-paso-a--reproducir-el-936-con-replay)
7. [Paso a paso B · Datos nuevos en tiempo real](#7-paso-a-paso-b--datos-nuevos-en-tiempo-real)
8. [Paso a paso C · Modo manual, pieza por pieza](#8-paso-a-paso-c--modo-manual-pieza-por-pieza)
9. [Cómo leer cada registro](#9-cómo-leer-cada-registro)
10. [Cómo se forma el 93.6](#10-cómo-se-forma-el-936)
11. [Docker logs: la respuesta larga](#11-docker-logs-la-respuesta-larga)
12. [Convergencia con nginx (la séptima alerta)](#12-convergencia-con-nginx-la-séptima-alerta)
13. [Problemas frecuentes](#13-problemas-frecuentes)
14. [Preguntas del profesor](#14-preguntas-del-profesor)
15. [Checklist de defensa](#15-checklist-de-defensa)
16. [Limpieza](#16-limpieza)
17. [Apéndice · Mapa de archivos y SIDs](#17-apéndice--mapa-de-archivos-y-sids)

---

## 1. Resumen en 30 segundos

- **Sí tiene Suricata:** versión **7.0.7 RELEASE**, instalada dentro del
  contenedor `lab-analyst` (Alpine 3.20), con soporte `AF_PACKET`.
- **No está corriendo como servicio:** el contenedor arranca con
  `sleep infinity` y Suricata se lanza bajo demanda, normalmente para leer una
  PCAP (`-r archivo.pcap`).
- **Por eso `docker logs` no muestra alertas:** `docker logs` lee la salida
  estándar del proceso 1 del contenedor, y ese proceso es `sleep`. Suricata
  escribe sus alertas en archivos dentro del volumen `./work:/lab`.
- **Dónde verlas:** en el host, bajo
  `laboratorio/work/montar/CU09_LIVE/` (modo en vivo) o
  `laboratorio/work/montar/CU09/` (modo replay del caso).
- **Cómo generar datos nuevos:**

  ```bash
  # 1. Laboratorio arriba
  bash laboratorio/scripts/montar/montar.sh up

  # 2. Suricata en vivo + tráfico + pipeline
  docker exec -e MONTAR_SIN_PAUSA=1 lab-analyst \
    bash /scripts/montar/caso09_live.sh
  ```

- **Resultado esperado:** 77 alertas EVE, 4 alertas correlacionadas y una
  principal de **93.6 ALTA** en `172.28.50.20`, con 40 eventos y tres firmas.
- **La cifra exacta del informe** se sigue reproduciendo con
  `montar.sh 9`, que usa los EVE archivados. La variante en vivo demuestra que
  el pipeline funciona con datos recién capturados, no que esté copiando el
  resultado.

---

## 2. Mapa de piezas del laboratorio

```text
                       Red Docker aislada 172.28.50.0/24
                       (internal: true: sin salida a Internet)

  +---------------------------+          +---------------------------+
  |  lab-analyst              |          |  lab-victim               |
  |  172.28.50.10             |          |  172.28.50.20             |
  |                           |          |                           |
  |  Suricata 7.0.7 (IDS)     |  tráfico |  nginx :80                |
  |  scapy / nmap / tcpdump   |--------->|  SSH :22, FTP :21         |
  |  python3 / jq             |          |  Telnet :23, 4444, 8080   |
  +---------------------------+          +---------------------------+
             |
             | escribe archivos en /lab (bind mount)
             v
  +---------------------------+
  |  laboratorio/work/        |  <- lo ve desde Windows
  |    montar/CU09_LIVE/      |
  |      eve.json             |
  |      fast.log             |
  |      stats.log            |
  |      pipeline/            |
  +---------------------------+
```

| Pieza | Qué aporta al Caso 9 |
|---|---|
| `lab-analyst` | Genera el tráfico (scapy/nmap), ejecuta Suricata y corre el pipeline |
| `lab-victim` | Activo crítico `172.28.50.20`; nginx deja el `access.log` |
| `suricata/local.rules` | Firmas del laboratorio (SIDs `1007xxx`, `1008xxx`, etc.) |
| `scripts/analyze_cu9.py` | Normaliza, deduplica, correlaciona y puntúa |
| `laboratorio/work/` | Volumen compartido donde quedan las evidencias |

**Convención de rutas:**

- En Windows (Git Bash): `laboratorio/work/...`
- Dentro del contenedor: `/lab/...`
- Son la misma carpeta porque `docker-compose.yml` monta `./work:/lab`.

---

## 3. ¿Qué es Suricata y qué papel juega aquí?

Suricata es un **IDS/IPS de red** open source. Compara el tráfico con reglas
(firmas) y, cuando una coincide, genera una alerta. En este taller se usa como
**IDS pasivo**: detecta y registra, pero **no bloquea**. La prueba está en el
propio EVE: `"action": "allowed"`.

### 3.1 Las reglas

El laboratorio usa un archivo pequeño y legible:

```text
laboratorio/suricata/local.rules   ->   /suricata/local.rules (en el contenedor)
```

Cada regla tiene un **SID** (signature ID). Las que importan al Caso 9:

| SID | Qué detecta | Caso | Severidad Suricata |
|---|---|---|---|
| `1007001` | Echo request ICMP con payload > 500 B (posible túnel) | CU7 | 1 (alta) |
| `1007002` | Ráfaga de echo requests (posible barrido ICMP) | CU7 | 2 (media) |
| `1008001` | Muchos SYN por origen (escaneo TCP) | CU8 | 2 (media) |
| `1008002` | Muchos RST de respuesta (barrido de puertos) | CU8 | 2 (media) |
| `1004001` | Ráfaga de SYN hacia el puerto 80 (posible SYN flood) | CU4 | 2 (media) |
| `1001002` | Certificado TLS autofirmado `CN=localhost` | CU10 | 1 (alta) |
| `1002001/2/3` | Consultas DNS largas, Base32 o ráfaga | CU2 | 1 o 2 |
| `1006001/2/3` | Respuesta DNS grande, NTP monlist, M-SEARCH SSDP | CU6 | 2 |

> **No invente SIDs.** Si el profesor pregunta por una firma, abra
> `local.rules` y léala. Ahí está el `msg`, el `sid`, el `classtype` y el
> umbral (`threshold`).

### 3.2 Los dos modos que usa el taller

| Modo | Bandera | Entrada | Marcas de tiempo | Uso |
|---|---|---|---|---|
| Replay de PCAP | `-r archivo.pcap` | Un archivo | Las del PCAP | Casos 1 a 10 con capturas |
| IDS en vivo | `-i eth0` | La interfaz | Las de ahora | Demo en tiempo real del Caso 9 |

Ambos escriben el mismo formato de salida: **EVE JSON** y **fast.log**.

### 3.3 Verificar que Suricata existe y qué versión es

```bash
docker exec lab-analyst suricata -V
# This is Suricata version 7.0.7 RELEASE

docker exec lab-analyst suricata --build-info | head -5
# Features: NFQ PCAP_SET_BUFF AF_PACKET ...
```

Si el comando responde `suricata: not found`, está ejecutándolo en el
contenedor equivocado o en el host. Suricata vive **solo** en `lab-analyst`.

### 3.4 Verificar que no hay una instancia corriendo

```bash
docker exec lab-analyst pgrep -a suricata
```

- Sin salida: no hay ninguna instancia.
- Con salida: hay un proceso; deténgalo antes de empezar otra demo.

Para detenerlo de forma ordenada:

```bash
docker exec lab-analyst sh -c 'kill -TERM $(pgrep suricata)'
```

> **No use `kill -9`.** Suricata necesita cerrar y vaciar `eve.json`; el
> `TERM` le permite hacerlo. Espere 2–4 segundos y confirme con `pgrep`.

---

## 4. Los tres modos de ejecución

### 4.1 Replay de una PCAP (lo que hacen los casos 1–10)

```bash
suricata -c /etc/suricata/suricata.yaml \
         -r /captures/CU8_01_syn_scan.pcap \
         -S /suricata/local.rules \
         -l /lab/montar/CU08/suricata_syn \
         --runmode single -k none
```

- `-r`: lee un archivo, no la red.
- `-S`: usa solo las reglas locales (no las miles de reglas de ET Open).
- `-l`: carpeta de salida.
- `--runmode single`: un solo hilo, adecuado para archivos.
- `-k none`: no valida checksums (el tráfico sintético puede traerlos mal).

### 4.2 Replay por lotes del Caso 9 (lo que hace `caso09.sh`)

El script del caso valida las reglas con cinco PCAPs:

```text
/captures/CU7_02_icmp_sweep.pcap
/captures/CU7_03_icmp_tunnel.pcap
/captures/CU8_01_syn_scan.pcap
/captures/CU4_03_synflood_attack.pcap
/captures/CU10_07_https_tls12_insecure.pcap
```

Eso genera EVE **nuevos** en `CU09/eve/`. Sin embargo, para la cifra exacta
**93.6** el script usa después los EVE **archivados** del informe
(`/lab/suricata_final/...`), porque la captura CU8 de `/captures` se recapturó
a las 16:58 y la del informe es de las 16:47. La diferencia de minuto cambia la
ventana de 120 s.

### 4.3 IDS en vivo (lo que hace `caso09_live.sh`)

```bash
suricata -i eth0 -c /etc/suricata/suricata.yaml \
         -S /suricata/local.rules \
         -l /lab/montar/CU09_LIVE -k none
```

- `-i eth0`: escucha la interfaz del analista.
- No hay `--runmode single`; Suricata crea varios hilos.
- Las marcas de tiempo son las del momento.
- El tráfico lo genera el propio analista con scapy y nmap.

> **Límite de Docker que debe saber:** Suricata en `lab-analyst` ve el tráfico
> que pasa por **su** `eth0` (lo que él envía y las respuestas que vuelven).
> No ve el tráfico unicast entre otros dos contenedores, porque el puente de
> Docker no lo entrega a su interfaz. Para el Caso 9 alcanza, porque el
> analista es el origen del barrido, del túnel y del escaneo. Si necesitara
> visibilidad total, habría que capturar en el puente del host o desplegar un
> sensor con acceso promiscuo.

---

## 5. ¿Dónde están los registros? La pregunta clave

### 5.1 Por qué `docker logs` sale vacío

`docker logs` muestra **stdout y stderr del proceso 1** del contenedor.

```bash
docker inspect -f '{{.Config.Cmd}}' lab-analyst
# [sleep infinity]

docker exec lab-analyst ps
# PID   USER     TIME  COMMAND
#     1 root     0:00 sleep infinity
```

El contenedor del analista no corre un servicio: es una caja de herramientas
que se queda dormida. Suricata se lanza cuando un script lo invoca y escribe en
archivos, no en la salida estándar.

En `lab-victim` pasa algo parecido: nginx se lanza en segundo plano y escribe en
`/var/log/nginx/access.log`, no en stdout. Por eso `docker logs lab-victim`
también sale vacío.

### 5.2 Tabla de registros y dónde verlos

| Registro | Ruta en el host | Ruta en el contenedor | Para qué sirve |
|---|---|---|---|
| EVE JSON (vivo) | `laboratorio/work/montar/CU09_LIVE/eve.json` | `/lab/montar/CU09_LIVE/eve.json` | Fuente estructurada del pipeline |
| Fast log (vivo) | `laboratorio/work/montar/CU09_LIVE/fast.log` | `/lab/montar/CU09_LIVE/fast.log` | Una línea legible por alerta |
| Stats (vivo) | `laboratorio/work/montar/CU09_LIVE/stats.log` | `/lab/montar/CU09_LIVE/stats.log` | Contadores del motor |
| Log del motor | `laboratorio/work/montar/CU09_LIVE/suricata.log` | `/lab/montar/CU09_LIVE/suricata.log` | Arranque, configuración, errores |
| EVE del replay | `laboratorio/work/montar/CU09/eve/<caso>/eve.json` | `/lab/montar/CU09/eve/<caso>/eve.json` | Validación con PCAPs |
| Pipeline | `laboratorio/work/montar/CU09_LIVE/pipeline/` | `/lab/montar/CU09_LIVE/pipeline/` | Alertas priorizadas, CSV y prompt |
| Nginx access | `laboratorio/work/nginx_access.log` | `/lab/nginx_access.log` | Fuente web para convergencia |
| Nginx en vivo | — | `/var/log/nginx/access.log` (en `lab-victim`) | Peticiones HTTP reales |

### 5.3 Cómo verlos en vivo desde Windows

**PowerShell** (deje la ventana abierta mientras corre la demo):

```powershell
Get-Content -Wait -Tail 20 `
  "laboratorio\work\montar\CU09_LIVE\fast.log"
```

**Git Bash:**

```bash
tail -f laboratorio/work/montar/CU09_LIVE/fast.log
```

**Dentro del contenedor** (recomendado para `jq`, que no está en Windows):

```bash
docker exec -it lab-analyst sh
# ya dentro:
tail -f /lab/montar/CU09_LIVE/fast.log
```

Para el `access.log` de nginx:

```bash
docker exec lab-victim tail -f /var/log/nginx/access.log
```

> **Docker Desktop:** la pestaña *Logs* de un contenedor también lee
> stdout/stderr. Para `lab-analyst` estará vacía. Use la terminal o abra la
> carpeta del volumen en el explorador de Windows.

---

## 6. Paso a paso A · Reproducir el 93.6 con replay

Este es el camino de la guía de defensa. No genera tráfico nuevo: reutiliza las
PCAP y los EVE archivados para que la cifra coincida con el informe.

### 6.1 Levantar el laboratorio

```bash
cd "/c/Users/jhoja/Documents/Universidad/Semestre 10/Mecanismos de Seguridad/Taller2"

bash laboratorio/scripts/montar/montar.sh up
bash laboratorio/scripts/montar/montar.sh estado
```

Debe ver `lab-analyst`, `lab-victim`, `lab-xmpp-insecure` y
`lab-xmpp-secure` en ejecución. El reflector no es necesario para el Caso 9.

### 6.2 Ejecutar el caso

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 9
```

El script hace cinco pasos:

1. Corre Suricata sobre cinco PCAPs (validación en vivo de las reglas).
2. Elige las fuentes EVE (archivadas o recién generadas).
3. Normaliza, deduplica, correlaciona y puntúa.
4. Imprime la tabla de alertas y el detalle de la principal.
5. Genera el prompt anonimizado.

### 6.3 Abrir la evidencia

| Archivo | Contenido |
|---|---|
| `laboratorio/work/montar/CU09/02_pipeline.txt` | Salida del pipeline |
| `laboratorio/work/montar/CU09/03_alerta_principal.txt` | Tabla y alerta principal |
| `laboratorio/work/montar/CU09/pipeline/alertas_enriquecidas.json` | JSON completo |
| `laboratorio/work/montar/CU09/pipeline/registro_validacion_humana.csv` | Plantilla de decisión humana |
| `laboratorio/work/montar/CU09/pipeline/prompt_llm_ejemplo.txt` | Prompt anonimizado |
| `laboratorio/work/montar/CU09/eve/*/eve.json` | EVE de la validación con PCAP |

### 6.4 Qué debe ver

```text
eventos crudos: 132 -> grupos tras deduplicar: 56 -> alertas por host/ventana: 6
[ALTA ]  93.6 172.28.50.20  fuentes=['suricata'] desglose={...}
[MEDIA]  66.0 172.28.50.20  ...
[MEDIA]  40.0 127.0.0.1    ...
[BAJA ]  37.0 172.28.50.10 ...
[BAJA ]  25.0 172.28.50.30 ...
[BAJA ]  25.0 172.28.50.40 ...
```

La séptima alerta del informe (**81.6**) no está en esta salida porque necesita
el `access.log` original de nginx. El JSON completo con las siete está en
`laboratorio/work/cu9/alertas_enriquecidas.json`:

```text
93.6 172.28.50.20  ALTA   40 eventos  ['suricata']
81.6 172.28.50.20  ALTA   16 eventos  ['suricata', 'webserver']
66.0 172.28.50.20  MEDIA  54 eventos  ['suricata']
40.0 127.0.0.1     MEDIA   1 evento   ['suricata']
37.0 172.28.50.10  BAJA   35 eventos  ['suricata']
25.0 172.28.50.30  BAJA    1 evento   ['suricata']
25.0 172.28.50.40  BAJA    1 evento   ['suricata']
```

### 6.5 Limitación que debe decir en voz alta

> “Este modo reproduce la cifra del informe porque usa los EVE archivados de la
> corrida original. La validación con las PCAP actuales se ejecuta en el paso 1,
> pero no se usa para el 93.6 porque la captura CU8 se recapturó a otra hora.
> Para demostrar que el pipeline funciona con datos nuevos, uso la variante en
> vivo.”

---

## 7. Paso a paso B · Datos nuevos en tiempo real

Este es el modo que responde “¿se puede ver en vivo?”. El script
`caso09_live.sh` arranca Suricata como IDS, genera tráfico, lo detiene y pasa el
EVE recién escrito al pipeline.

### 7.1 Requisito

El laboratorio debe estar arriba:

```bash
bash laboratorio/scripts/montar/montar.sh up
```

### 7.2 Ejecutar

```bash
docker exec -e MONTAR_SIN_PAUSA=1 lab-analyst \
  bash /scripts/montar/caso09_live.sh
```

Si quiere ver las pausas explicativas, omita `MONTAR_SIN_PAUSA=1`:

```bash
docker exec -it lab-analyst bash /scripts/montar/caso09_live.sh
```

### 7.3 Qué hace el script, en orden

| Paso | Acción | Resultado |
|---|---|---|
| 1/4 | Arranca `suricata -i eth0` en segundo plano | PID y `eve.json` en vivo |
| 2/4 | Genera barrido + túnel ICMP (`caso09_live_traffic.py`) | Alertas `1007002` y `1007001` |
| 3/4 | Ejecuta `nmap -sS` a 1024 puertos | Alertas `1008001` y `1008002` |
| 4/4 | Detiene Suricata y corre `analyze_cu9.py` | Alertas correlacionadas |

El script usa un `trap`: si lo interrumpe con `Ctrl+C`, también detiene
Suricata. Aun así, verifique con `pgrep` al final.

### 7.4 Salida esperada

```text
[14:27:03] 1/4 · Arrancando Suricata en modo IDS sobre eth0
  Suricata PID 503 escuchando en eth0
  EVE en vivo: /lab/montar/CU09_LIVE/eve.json
[14:27:06] 2/4 · Tráfico CU7: barrido + túnel ICMP
barrido ICMP: 40 echo requests enviados
tunel ICMP: echo 01/15 (900 bytes)
...
[14:27:19] 3/4 · Tráfico CU8: SYN scan a 172.28.50.20
[14:27:21] 4/4 · Deteniendo Suricata y ejecutando el pipeline
  Alertas EVE generadas: 77
            5 "signature":"CU7 ICMP echo request con payload grande (posible tunel)"
            4 "signature":"CU7 rafaga de echo requests (posible barrido ICMP)"
           34 "signature":"CU8 escaneo TCP SYN (muchos SYNs por origen)"
           34 "signature":"CU8 respuestas RST multiples (barrido de puertos)"
eventos crudos: 77 -> grupos tras deduplicar: 7 -> alertas por host/ventana: 4
[ALTA ]  93.6 172.28.50.20 ...
[BAJA ]  37.0 172.28.50.10 ...
[BAJA ]  25.0 172.28.50.30 ...
[BAJA ]  25.0 172.28.50.40 ...
```

### 7.5 Evidencia que deja

```text
laboratorio/work/montar/CU09_LIVE/
├── 01_pipeline.txt
├── 02_alerta_principal.txt
├── eve.json          <- alertas y flujos recién generados
├── fast.log          <- una línea por alerta
├── stats.log
├── suricata.log
└── pipeline/
    ├── alertas_enriquecidas.json
    ├── prompt_llm_ejemplo.txt
    └── registro_validacion_humana.csv
```

### 7.6 Cómo probar que es en vivo

Mire la marca de tiempo del EVE y compárela con la hora actual:

```bash
docker exec lab-analyst sh -c \
  'jq -r "select(.event_type==\"alert\") | .timestamp" \
   /lab/montar/CU09_LIVE/eve.json | head -3'
```

Debe devolver la fecha y hora de hoy (en la corrida de este equipo,
`2026-12-03T14:27:...`). El informe usa `2026-11-10T16:46:...`. Esa diferencia
prueba que no está leyendo el JSON archivado.

También puede ver la fecha de modificación del archivo en Windows:

```powershell
Get-Item "laboratorio\work\montar\CU09_LIVE\eve.json" |
  Select-Object FullName, Length, LastWriteTime
```

### 7.7 Advertencia importante sobre el puntaje

El 93.6 **no está garantizado en cada corrida**. Depende de que las tres firmas
(`1007001`, `1007002`, `1008001`) caigan en la **misma ventana fija de 120 s**
sobre `172.28.50.20` y de que el volumen ronde los 40 eventos. El script genera
todo en ~15 s, así que casi siempre cae en una sola ventana; pero si la corrida
empieza justo antes de un límite de ventana, puede partirse y el score bajar.

Si eso pasa:

1. Repita la corrida (las ventanas son fijas, no deslizantes).
2. Mire `window_start` en el JSON para confirmar si hubo dos ventanas.
3. Para la cifra exacta del informe, use `montar.sh 9` (EVE archivados).

---

## 8. Paso a paso C · Modo manual, pieza por pieza

Este es el modo “sin script”, para entender y poder explicar cada comando. Se
hace dentro del contenedor para evitar problemas de comillas entre PowerShell y
`jq`.

### 8.1 Entrar al analista

```bash
docker exec -it lab-analyst sh
```

Dentro, el prompt cambia. Todas las rutas siguientes son del contenedor.

### 8.2 Verificar que no hay Suricata corriendo

```sh
pgrep -a suricata || echo "libre"
```

Si hay un proceso, deténgalo:

```sh
kill -TERM $(pgrep suricata)
```

### 8.3 Preparar una carpeta limpia

```sh
rm -rf /lab/montar/CU09_MANUAL
mkdir -p /lab/montar/CU09_MANUAL
cd /lab/montar/CU09_MANUAL
```

### 8.4 Arrancar Suricata en vivo

```sh
suricata -i eth0 \
  -c /etc/suricata/suricata.yaml \
  -S /suricata/local.rules \
  -l /lab/montar/CU09_MANUAL \
  -k none > run.log 2>&1 &
```

Guarde el PID:

```sh
echo $! > suricata.pid
sleep 3
pgrep -a suricata
```

Debe ver `suricata` y, en `run.log`, algo como:

```text
i: suricata: This is Suricata version 7.0.7 RELEASE running in SYSTEM mode
i: threads: Threads created -> W: 12 FM: 1 FR: 1   Engine started.
```

Si no arrancó, lea `run.log` y `suricata.log`.

### 8.5 (Opcional) Ver el tráfico con tcpdump

En otra terminal del host:

```bash
docker exec lab-analyst tcpdump -i eth0 -n -c 20 'icmp or tcp'
```

Así comprueba que el tráfico sale por `eth0` y que Suricata tiene algo que
analizar.

### 8.6 Generar el tráfico del Caso 7

```sh
python3 /scripts/montar/caso09_live_traffic.py
```

Eso envía:

- 40 echo requests a `172.28.50.1-40` (barrido).
- 15 echo requests de 900 B a `172.28.50.20` cada 0.6 s (túnel).

### 8.7 Generar el tráfico del Caso 8

```sh
nmap -sS -Pn -n -p 1-1024 --min-rate 1500 --max-retries 1 172.28.50.20
```

Debe ver los puertos 21, 22, 23 y 80 abiertos, como en el informe.

### 8.8 Detener Suricata y esperar el volcado

```sh
kill -TERM "$(cat suricata.pid)"
sleep 3
pgrep -a suricata || echo "detenido"
```

No siga hasta ver `detenido`. Si el proceso sigue, espere otros dos segundos.

### 8.9 Contar y leer las alertas

```sh
grep -c '"event_type":"alert"' eve.json
```

En la corrida verificada: **77**.

Ver el resumen por firma:

```sh
grep -o '"signature":"[^"]*"' eve.json | sort | uniq -c | sort -rn
```

Ver las primeras alertas en formato tabla:

```sh
jq -r 'select(.event_type=="alert")
       | [.timestamp, .src_ip, .dest_ip, .alert.signature_id, .alert.signature]
       | @tsv' eve.json | head -10
```

Ver solo las alertas de la víctima:

```sh
jq -c 'select(.event_type=="alert" and .dest_ip=="172.28.50.20")
       | {t:.timestamp, sid:.alert.signature_id, sig:.alert.signature,
          sev:.alert.severity}' eve.json | head -10
```

### 8.10 Ejecutar el pipeline

```sh
python3 /scripts/analyze_cu9.py \
  --eve /lab/montar/CU09_MANUAL/eve.json \
  --anomaly-hosts 172.28.50.20 \
  --out /lab/montar/CU09_MANUAL/pipeline
```

Salida esperada:

```text
eventos crudos: 77 -> grupos tras deduplicar: 7 -> alertas por host/ventana: 4
[ALTA ]  93.6 172.28.50.20 ...
[BAJA ]  37.0 172.28.50.10 ...
[BAJA ]  25.0 172.28.50.30 ...
[BAJA ]  25.0 172.28.50.40 ...
```

### 8.11 Abrir los resultados

```sh
python3 -m json.tool pipeline/alertas_enriquecidas.json | head -60
head -3 pipeline/registro_validacion_humana.csv
head -20 pipeline/prompt_llm_ejemplo.txt
```

### 8.12 Salir del contenedor

```sh
exit
```

---

## 9. Cómo leer cada registro

### 9.1 EVE JSON: la fuente principal

`eve.json` es **una línea JSON por evento**. No es un array: se lee línea por
línea. Suricata mezcla tipos de evento:

```text
77   alert    <- los que usa el pipeline
1064 flow     <- conversaciones, aunque no haya alerta
3    stats    <- contadores periódicos del motor
```

Ejemplo real de alerta del túnel ICMP (`1007001`), embellecido:

```json
{
  "timestamp": "2026-12-03T14:27:10.791848+0000",
  "flow_id": 1095894561354232,
  "in_iface": "eth0",
  "event_type": "alert",
  "src_ip": "172.28.50.10",
  "dest_ip": "172.28.50.20",
  "proto": "ICMP",
  "icmp_type": 8,
  "alert": {
    "action": "allowed",
    "gid": 1,
    "signature_id": 1007001,
    "rev": 1,
    "signature": "CU7 ICMP echo request con payload grande (posible tunel)",
    "category": "Potential Corporate Privacy Violation",
    "severity": 1
  },
  "direction": "to_server"
}
```

Campos que debe saber explicar:

| Campo | Significado |
|---|---|
| `timestamp` | Hora del paquete que disparó la alerta |
| `event_type` | `alert`, `flow`, `stats`, `dns`, `tls`, `http`... |
| `src_ip` / `dest_ip` | Origen y destino del paquete |
| `proto` | `TCP`, `UDP`, `ICMP` |
| `in_iface` | Interfaz por la que entró (`eth0`) |
| `alert.signature_id` | SID de la regla (`1007001`) |
| `alert.signature` | Texto de la regla |
| `alert.severity` | 1 alta, 2 media, 3 baja |
| `alert.category` | Clasificación (`Attempted Information Leak`, etc.) |
| `alert.action` | `allowed`: es IDS, no IPS; no bloqueó |
| `flow_id` | Une los paquetes de una misma conversación |

Ejemplo real del SYN scan (`1008001`):

```json
{
  "timestamp": "2026-12-03T14:27:19.317537+0000",
  "event_type": "alert",
  "src_ip": "172.28.50.10",
  "dest_ip": "172.28.50.20",
  "proto": "TCP",
  "alert": {
    "action": "allowed",
    "signature_id": 1008001,
    "signature": "CU8 escaneo TCP SYN (muchos SYNs por origen)",
    "severity": 2
  }
}
```

### 9.2 Fast log: la vista de una línea

`fast.log` es para leer rápido, no para parsear:

```text
12/03/2026-14:27:10.791848  [**] [1:1007001:1] CU7 ICMP echo request con payload grande (posible tunel) [**] [Classification: Potential Corporate Privacy Violation] [Priority: 1] {ICMP} 172.28.50.10:8 -> 172.28.50.20:0
12/03/2026-14:27:19.317537  [**] [1:1008001:1] CU8 escaneo TCP SYN (muchos SYNs por origen) [**] [Classification: Attempted Information Leak] [Priority: 2] {TCP} 172.28.50.10:38561 -> 172.28.50.20:299
```

Formato:

```text
fecha-hora  [**] [gid:sid:rev] mensaje [**] [Classification: ...] [Priority: N] {proto} src:puerto -> dst:puerto
```

- `gid` es el grupo de reglas (1 = local).
- `sid` es la firma.
- `rev` es la revisión de la firma.
- `Priority` es la severidad de Suricata.

### 9.3 Stats log: contadores, no alertas

`stats.log` se escribe cada cierto intervalo. Sirve para ver si Suricata está
procesando y si hay pérdidas:

```text
capture.kernel_packets    | ...
capture.kernel_drops      | ...
decoder.pkts              | ...
flow.memuse               | ...
```

Si `capture.kernel_drops` crece mucho, el sensor no da abasto. En este
laboratorio no debería pasar.

### 9.4 Log del motor: por qué no arrancó

`suricata.log` y `run.log` son los primeros que debe mirar si algo falla:

```text
i: suricata: This is Suricata version 7.0.7 RELEASE running in SYSTEM mode
i: detect: 13 signatures processed.
i: threads: Threads created -> W: 12 FM: 1 FR: 1   Engine started.
```

Un error típico:

```text
E: af-packet: failed to find interface eth0
```

Significa que el contenedor no tiene `eth0` o que se lanzó desde otro sitio.
Verifique con:

```sh
cat /proc/net/dev
```

### 9.5 Nginx access log: la fuente web

Formato combinado, una línea por petición:

```text
172.28.50.10 - - [03/Dec/2026:14:27:22 +0000] "GET / HTTP/1.1" 200 37 "-" "curl/8.14.1" "-"
```

Campos: IP del cliente, usuario, fecha, petición, código HTTP, bytes, referer,
user-agent.

Para verlo en vivo:

```bash
docker exec lab-victim tail -f /var/log/nginx/access.log
```

Para copiarlo al volumen compartido:

```bash
docker cp lab-victim:/var/log/nginx/access.log \
  laboratorio/work/nginx_access.log
```

En PowerShell, la ruta de destino va entre comillas:

```powershell
docker cp lab-victim:/var/log/nginx/access.log "laboratorio\work\nginx_access.log"
```

### 9.6 Pipeline: alertas enriquecidas

`pipeline/alertas_enriquecidas.json` es un array de alertas ordenadas por
score. La principal de la corrida en vivo:

```json
{
  "host": "172.28.50.20",
  "window_start": "2026-12-03T14:26:00+00:00",
  "score": 93.6,
  "prioridad": "ALTA",
  "desglose": {
    "severidad_maxima": 40,
    "convergencia_fuentes": 0,
    "firmas_distintas": 10,
    "volumen": 8,
    "anomalia_ML": 20
  },
  "multiplicador_criticidad": 1.2,
  "fuentes": ["suricata"],
  "firmas": ["1007001", "1007002", "1008001"],
  "eventos": 40,
  "accion_sugerida": "REVISION HUMANA; no bloquear automaticamente"
}
```

`registro_validacion_humana.csv` es la plantilla que el analista llena a mano:

```csv
host,ventana,score,prioridad,analista,decision,evidencia_verificada,falso_positivo,reversible,notas
172.28.50.20,2026-12-03T14:26:00+00:00,93.6,ALTA,,,,,,
```

`prompt_llm_ejemplo.txt` es el texto anonimizado; el script **no** lo envía a
ningún LLM:

```text
Eres un asistente de triage SOC. Resume en 5 lineas y sugiere pasos de
INVESTIGACION (no de bloqueo). Si algo no esta en los datos, di 'no determinable'.
Datos anonimizados:
{
  "score": 93.6,
  "prioridad": "ALTA",
  ...
  "host": "LAB_...",
  "firmas": ["SIG_...", ...]
}
```

---

## 10. Cómo se forma el 93.6

El pipeline aplica una fórmula **explicable**, no un modelo caja negra:

```text
score = min(100, (severidad_máxima
                  + convergencia_fuentes
                  + firmas_distintas
                  + volumen
                  + anomalía_ML) * multiplicador_criticidad)
```

Para la alerta principal de la corrida en vivo:

| Componente | Valor | Por qué |
|---|---:|---|
| `severidad_maxima` | 40 | La regla `1007001` tiene severidad 1 → 40 puntos |
| `convergencia_fuentes` | 0 | Solo hay una fuente: `suricata` |
| `firmas_distintas` | 10 | Tres firmas distintas: `1007001`, `1007002`, `1008001` → 5 × 2 |
| `volumen` | 8 | 40 eventos en la ventana; `40 // 5 = 8`, con tope 20 |
| `anomalía_ML` | 20 | Se declara con `--anomaly-hosts 172.28.50.20` |
| **Suma** | **78** | |
| `multiplicador_criticidad` | 1.2 | `172.28.50.20` es activo crítico del laboratorio |
| **Score** | **93.6** | `78 × 1.2 = 93.6` |

### 10.1 De dónde salen los 40 eventos

En la corrida verificada:

```text
34 alertas 1008001 (SYN scan)       -> destino 172.28.50.20
 5 alertas 1007001 (túnel ICMP)     -> destino 172.28.50.20
 1 alerta  1007002 (barrido ICMP)   -> destino 172.28.50.20
----
40 eventos en la ventana de .20
```

Las **34 alertas `1008002`** (RST del servidor) se agrupan bajo
`172.28.50.10`, porque el destino de esos paquetes es el analista. Por eso
aparece la alerta de **37.0** en `.10`, no en `.20`.

### 10.2 Mapa de severidades

| `alert.severity` de Suricata | Puntos |
|---:|---:|
| 1 (alta) | 40 |
| 2 (media) | 25 |
| 3 (baja) | 10 |

### 10.3 Prioridades

| Score | Prioridad |
|---:|---|
| ≥ 70 | ALTA |
| 40–69.9 | MEDIA |
| < 40 | BAJA |

### 10.4 Qué significa el bonus ML

`--anomaly-hosts 172.28.50.20` **no ejecuta Isolation Forest**. Es una entrada
que representa “el detector del Caso 4 marcó este host”. El modelo real y sus
métricas están en `laboratorio/work/cu4/metricas.json`. Sea transparente:

> “El pipeline del Caso 9 no reentrena el modelo; recibe la marca de anomalía
> como un dato de entrada, igual que recibiría una alerta de otro sensor. El
> Isolation Forest se evaluó en el Caso 4 con F1 0,968.”

### 10.5 Por qué la cifra coincide con el informe

Porque se reprodujo la misma **convergencia**: tres firmas del mismo tipo,
sobre el mismo activo crítico, dentro de una ventana de 120 s, con un volumen
de 40 eventos. La fórmula es determinista. Lo que cambia es la evidencia:
timestamps, `flow_id` y líneas del EVE son nuevas. No es una copia del JSON del
informe.

---

## 11. Docker logs: la respuesta larga

### 11.1 Qué muestra `docker logs`

`docker logs <contenedor>` lee lo que el **proceso 1** escribe en stdout y
stderr. No lee archivos, no entra al sistema de archivos y no conoce a los
procesos hijos que redirigen su salida a un archivo.

### 11.2 Caso `lab-analyst`

```bash
docker inspect -f '{{.Config.Cmd}}' lab-analyst
# [sleep infinity]
```

- Proceso 1: `sleep infinity`.
- Suricata: no es un servicio; se lanza con `docker exec` o con un script.
- Salida: `run.log`, `eve.json`, `fast.log`, `stats.log`, `suricata.log`.
- Resultado: `docker logs lab-analyst` vacío.

### 11.3 Caso `lab-victim`

```bash
docker inspect -f '{{.Config.Cmd}}' lab-victim
# [/entrypoint.sh]
```

- `entrypoint.sh` lanza nginx en segundo plano.
- nginx escribe en `/var/log/nginx/access.log`, no en stdout.
- Resultado: `docker logs lab-victim` vacío.
- Para verlo: `docker exec lab-victim tail -f /var/log/nginx/access.log`.

### 11.4 ¿Cuándo sí funcionaría `docker logs`?

Si el servicio corriera en primer plano y escribiera a stdout, por ejemplo:

```dockerfile
CMD ["nginx", "-g", "daemon off;"]
```

o si Suricata se lanzara como proceso 1 con la salida a consola. En este
laboratorio se eligió el volumen `./work:/lab` porque es más cómodo para abrir
los JSON desde Windows y para que el pipeline los lea.

### 11.5 La regla mental

```text
¿Es un servicio en primer plano?     -> docker logs
¿Es un proceso lanzado bajo demanda? -> archivo en el volumen
¿Es nginx en segundo plano?          -> archivo dentro del contenedor
```

---

## 12. Convergencia con nginx (la séptima alerta)

La alerta **81.6** del informe combinó Suricata con el `access.log` de nginx.
El pipeline la reproduce si le pasa `--nginx`. En vivo se puede hacer así:

### 12.1 Generar una ráfaga HTTP

Con Suricata detenido o corriendo, desde el analista:

```bash
docker exec lab-analyst sh -c \
  'for i in $(seq 1 120); do curl -s -o /dev/null http://172.28.50.20/; done'
```

Eso deja ~120 peticiones del mismo cliente en pocos segundos. El pipeline
considera “ráfaga” cuando hay **≥ 100 peticiones por IP en 120 s**
(`--http-burst`, por defecto 100).

### 12.2 Copiar el access.log

```bash
docker cp lab-victim:/var/log/nginx/access.log \
  laboratorio/work/nginx_access.log
```

### 12.3 Correr el pipeline con las dos fuentes

```bash
docker exec lab-analyst python3 /scripts/analyze_cu9.py \
  --eve /lab/montar/CU09_LIVE/eve.json \
  --nginx /lab/nginx_access.log \
  --anomaly-hosts 172.28.50.20 \
  --out /lab/montar/CU09_LIVE/pipeline_web
```

### 12.4 Qué mirar

En `pipeline_web/alertas_enriquecidas.json`, la alerta de `.20` debe incluir:

```json
"fuentes": ["suricata", "webserver"],
"desglose": {
  "convergencia_fuentes": 15,
  ...
}
```

El score sube 15 puntos y probablemente queda en **100** por el tope. Eso es
correcto: dos fuentes independientes confirman el mismo host/ventana, y el
sistema no deja que un solo factor lo domine.

> **Cuidado con las ventanas.** La ráfaga HTTP debe caer en la misma ventana de
> 120 s que las alertas de Suricata. Hágalo inmediatamente después del escaneo.
> Si corre primero el HTTP y luego espera mucho, la convergencia no se da.

> **El 81.6 exacto del informe** sigue estando en
> `laboratorio/work/cu9/alertas_enriquecidas.json`; ese JSON usó el access.log
> original de la corrida de noviembre, que no se conservó como archivo.

---

## 13. Problemas frecuentes

| Síntoma | Causa probable | Solución |
|---|---|---|
| `suricata: not found` | Ejecutó el comando en Windows o en otro contenedor | Use `docker exec lab-analyst ...` |
| `docker logs lab-analyst` vacío | Es lo esperado: PID 1 es `sleep infinity` | Lea `eve.json`/`fast.log` en `laboratorio/work/` |
| `docker logs lab-victim` vacío | nginx escribe a `/var/log/nginx/access.log` | `docker exec lab-victim tail -f ...` |
| `ERROR: Suricata no arrancó` | Interfaz, permisos o instancia previa | `cat run.log`, `pgrep -a suricata`, `cat /proc/net/dev` |
| `pgrep` muestra dos Suricata | Quedó una corrida anterior | `kill -TERM $(pgrep suricata)` y espere |
| EVE vacío o incompleto | Suricata sigue corriendo o no se detuvo bien | `kill -TERM`, espere 3 s, vuelva a leer |
| No hay alertas ICMP | El tráfico no salió por `eth0` | Use `tcpdump -i eth0 -n icmp` para verificar |
| No hay alertas del scan | Nmap no corrió o el destino no es `.20` | Repita el comando y revise el EVE por `dest_ip` |
| El score no da 93.6 | La ventana de 120 s se partió o falta una firma | Repita; revise `window_start`; use `montar.sh 9` para la cifra exacta |
| `jq: not found` en Windows | `jq` está en el contenedor, no en Windows | `docker exec -it lab-analyst sh` y ejecute allí |
| `docker cp` falla por ruta | Comillas o ruta de Windows | Use Git Bash o comillas en PowerShell |
| `permission denied` al escribir en `work/` | Permisos del volumen en Windows | Ejecute como su usuario normal; no use `sudo` |
| El laboratorio no está arriba | Docker Desktop cerrado o `montar.sh down` | `bash laboratorio/scripts/montar/montar.sh up` |
| Se olvidó de detener Suricata | El `trap` no se ejecutó | `docker exec lab-analyst sh -c 'kill -TERM $(pgrep suricata)'` |

---

## 14. Preguntas del profesor

| Pregunta | Respuesta corta |
|---|---|
| **¿Suricata está corriendo?** | No como servicio. Se lanza bajo demanda; en la demo en vivo lo arranco con `-i eth0`, genero tráfico y lo detengo. |
| **¿Dónde ve las alertas?** | En `eve.json` y `fast.log`, dentro de `laboratorio/work/montar/CU09_LIVE/`. |
| **¿Por qué no aparecen en `docker logs`?** | Porque `docker logs` lee stdout/stderr del PID 1, y el PID 1 del analista es `sleep infinity`. Suricata escribe archivos. |
| **¿Qué diferencia hay entre `eve.json` y `fast.log`?** | EVE es JSON estructurado, con flujos y metadatos, y es lo que consume el pipeline. `fast.log` es una línea legible por alerta. |
| **¿Cómo sabe que los datos son nuevos?** | Por el `timestamp` del EVE y el `window_start` del pipeline: son de hoy, no de noviembre. Además, `eve.json` se acaba de escribir. |
| **¿Por qué el 93.6 coincide con el informe?** | Porque se repitió la misma convergencia: tres firmas sobre `.20` en una ventana de 120 s, 40 eventos, activo crítico 1.2. La fórmula es determinista; la evidencia es nueva. |
| **¿No está copiando el JSON del informe?** | No. `caso09_live.sh` solo lee `/lab/montar/CU09_LIVE/eve.json`, que Suricata acaba de escribir. No toca `/lab/cu9/` ni `/lab/suricata_final/`. |
| **¿Dónde está el modelo de ML?** | El pipeline del Caso 9 no lo ejecuta; recibe la marca con `--anomaly-hosts`. El modelo y sus métricas están en el Caso 4 (`metricas.json`). |
| **¿Suricata bloquea?** | No. Es IDS: `"action": "allowed"`. La decisión es humana y el pipeline no ejecuta bloqueos. |
| **¿Ve todo el tráfico de la red?** | No. En Docker solo ve lo que pasa por su `eth0`: el tráfico que genera y sus respuestas. Para visibilidad total haría falta capturar en el puente del host o un sensor promiscuo. |
| **¿Qué pasa si hay mucho tráfico?** | Suricata puede perder paquetes; `stats.log` lo reporta en `capture.kernel_drops`. En el laboratorio el volumen es bajo. |
| **¿Por qué usar `-S`?** | Para cargar solo las reglas del laboratorio y que el resultado sea reproducible; no las miles de reglas de ET Open. |
| **¿Por qué `-k none`?** | Porque el tráfico sintético puede tener checksums incorrectos; no queremos que Suricata descarte esos paquetes. |
| **¿Qué es un SID?** | El identificador de la firma. `1007001` es el túnel ICMP; `1008001`, el escaneo SYN. |
| **¿Qué significa severidad 1?** | Alta. En el pipeline vale 40 puntos; la 2 vale 25 y la 3 vale 10. |

---

## 15. Checklist de defensa

Antes de presentar el Caso 9:

- [ ] Docker Desktop abierto y `docker info` responde.
- [ ] `bash laboratorio/scripts/montar/montar.sh up` ejecutado.
- [ ] `docker exec lab-analyst suricata -V` muestra 7.0.7.
- [ ] `docker exec lab-analyst pgrep -a suricata` no muestra nada antes de empezar.
- [ ] `docker exec -e MONTAR_SIN_PAUSA=1 lab-analyst bash /scripts/montar/caso09_live.sh` termina sin error.
- [ ] `laboratorio/work/montar/CU09_LIVE/02_alerta_principal.txt` muestra 93.6 ALTA.
- [ ] Tiene abierto `eve.json` o `fast.log` para mostrar una alerta real.
- [ ] Sabe explicar el desglose `40 + 0 + 10 + 8 + 20 = 78 × 1.2 = 93.6`.
- [ ] Sabe decir por qué `docker logs` está vacío.
- [ ] Tiene el plan B: `MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 9`.
- [ ] Suricata quedó detenido después de la demo.

---

## 16. Limpieza

Detener cualquier Suricata que haya quedado:

```bash
docker exec lab-analyst sh -c 'pgrep suricata && kill -TERM $(pgrep suricata) || true'
```

Borrar solo la evidencia en vivo:

```bash
docker exec lab-analyst rm -rf /lab/montar/CU09_LIVE
```

Borrar todas las evidencias generadas por `montar.sh` (cuidado: incluye
CU01–CU10):

```bash
bash laboratorio/scripts/montar/montar.sh limpiar
```

Apagar el laboratorio:

```bash
bash laboratorio/scripts/montar/montar.sh down
```

Las capturas originales de `Capturas PCAP/Originales/` y los resultados del
informe en `laboratorio/work/cu9/` no se tocan con `limpiar`.

---

## 17. Apéndice · Mapa de archivos y SIDs

### 17.1 Archivos relevantes

```text
laboratorio/
├── docker-compose.yml                 # red aislada y volúmenes
├── analyst/Dockerfile                 # suricata 7.0.7, nmap, tshark, jq, scapy
├── victim/
│   ├── Dockerfile
│   └── entrypoint.sh                  # nginx, SSH, banners
├── suricata/
│   └── local.rules                    # firmas 1002xxx, 1004xxx, 1006xxx, 1007xxx, 1008xxx, 1001xxx
├── scripts/
│   ├── analyze_cu9.py                 # pipeline de correlación
│   └── montar/
│       ├── _comun.sh                  # funciones suricata_pcap, captura, etc.
│       ├── caso09.sh                  # replay + EVE archivados
│       ├── caso09_live.sh             # NUEVO: IDS en vivo + pipeline
│       └── caso09_live_traffic.py     # NUEVO: barrido + túnel ICMP
└── work/
    ├── montar/
    │   ├── CU09/                      # evidencia del replay
    │   │   ├── eve/<caso>/eve.json
    │   │   └── pipeline/
    │   └── CU09_LIVE/                 # evidencia en vivo
    │       ├── eve.json
    │       ├── fast.log
    │       ├── stats.log
    │       ├── suricata.log
    │       └── pipeline/
    ├── cu9/                            # JSON del informe con 7 alertas
    └── nginx_access.log                # copia del access.log de la víctima
```

### 17.2 SIDs que puede necesitar en la defensa

| SID | Mensaje | Severidad | Puntos en el pipeline |
|---|---|---:|---:|
| `1007001` | Túnel ICMP (payload > 500 B) | 1 | 40 |
| `1007002` | Barrido ICMP | 2 | 25 |
| `1008001` | Escaneo SYN | 2 | 25 |
| `1008002` | RST múltiples | 2 | 25 |
| `1004001` | SYN flood al puerto 80 | 2 | 25 |
| `1001002` | Certificado TLS autofirmado | 1 | 40 |
| `1002001` | Consulta DNS > 100 B | 2 | 25 |
| `1002002` | Etiqueta Base32 larga | 2 | 25 |
| `1002003` | Ráfaga de consultas DNS | 2 | 25 |
| `1006001` | Respuesta DNS grande | 2 | 25 |
| `1006002` | NTP monlist | 2 | 25 |
| `1006003` | Ráfaga M-SEARCH SSDP | 2 | 25 |

### 17.3 Comandos de una página

```bash
# Verificar Suricata
docker exec lab-analyst suricata -V

# Ver la regla del túnel ICMP
docker exec lab-analyst grep 1007001 /suricata/local.rules

# Modo replay (cifra exacta del informe)
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 9

# Modo en vivo (datos nuevos)
docker exec -e MONTAR_SIN_PAUSA=1 lab-analyst bash /scripts/montar/caso09_live.sh

# Ver la alerta principal
Get-Content laboratorio\work\montar\CU09_LIVE\02_alerta_principal.txt

# Ver el EVE en vivo
docker exec -it lab-analyst sh
jq -r 'select(.event_type=="alert") | [.timestamp,.src_ip,.dest_ip,.alert.signature_id,.alert.signature] | @tsv' \
  /lab/montar/CU09_LIVE/eve.json | head -10

# Ver el fast.log en vivo
docker exec lab-analyst tail -f /lab/montar/CU09_LIVE/fast.log

# Ver el access.log de nginx
docker exec lab-victim tail -f /var/log/nginx/access.log

# Detener Suricata
docker exec lab-analyst sh -c 'kill -TERM $(pgrep suricata)'
```

---

**Frase de cierre para el Caso 9:**

> “Suricata produce la evidencia; el pipeline la normaliza y la prioriza; el
> analista la valida. La alerta no se copia del informe: se reconstruye con
> datos nuevos, y por eso puedo mostrar la hora, el `flow_id` y el archivo EVE
> que la sostienen.”

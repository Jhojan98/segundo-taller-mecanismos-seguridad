# Guía de defensa · Segundo Taller de Mecanismos de Seguridad

> **Para qué sirve esta guía.** El profesor puede preguntar por cualquiera de los
> diez casos y pedir que lo repita en vivo. Esta guía dice, caso por caso:
> qué comando ejecutar, qué aplicación abrir, qué mostrar en pantalla, qué decir,
> qué preguntas pueden salir y cómo responder, y qué hacer si algo falla.
>
> El montaje técnico está en [`MONTAR-CASES.md`](MONTAR-CASES.md). Esta guía es
> para **presentar**, no para instalar por primera vez.

---

## 0. Resumen en 60 segundos

- El laboratorio es una **red Docker aislada** (`172.28.50.0/24`, `internal: true`)
  con un analista, una víctima, dos servidores XMPP y un reflector didáctico.
- Los diez casos se ejecutan con un solo comando:
  `bash laboratorio/scripts/montar/montar.sh N`.
- Cada caso deja capturas, métricas y alertas en
  `laboratorio/work/montar/CUxx/`.
- La defensa no necesita Internet (salvo la Parte II del bot). Las capturas
  originales y los resultados del informe están en el repositorio.
- La idea que debe quedar: **detectar no es bloquear**; una alerta se explica
  con evidencia, contexto y validación humana.

### Mapa rápido: si el profesor dice…

| Si pregunta por… | Vaya a | Comando |
|---|---|---|
| “Muéstreme un flood” | Caso 1 | `montar.sh 1` |
| “¿Cómo detecta un túnel DNS?” | Caso 2 | `montar.sh 2` |
| “¿Qué servicios están expuestos?” | Caso 3 | `montar.sh 3` |
| “¿Cómo usa IA?” | Caso 4 | `montar.sh 4` |
| “¿Hay resets en la captura?” | Caso 5 | `montar.sh 5` |
| “¿Cómo amplifican DNS/NTP/SSDP?” | Caso 6 | `montar.sh 6` |
| “¿Cómo distingue un ping de un túnel?” | Caso 7 | `montar.sh 7` |
| “¿Cómo se ve un escaneo?” | Caso 8 | `montar.sh 8` |
| “¿Cómo prioriza las alertas?” | Caso 9 | `montar.sh 9` |
| “¿Qué protege TLS?” | Caso 10 | `montar.sh 10` |
| “¿Y el bot de Telegram?” | Parte II | Sección 7 |

---

## 1. Qué debe tener preparado

### 1.1 Software imprescindible

| Aplicación | Para qué | Cómo comprobarla |
|---|---|---|
| **Docker Desktop** | Levantar la red y los contenedores | `docker info` responde |
| **Git Bash** | Ejecutar `montar.sh` en Windows y traducir rutas | `bash --version` |
| **Wireshark** | Abrir las PCAP y aplicar filtros | Abrir una PCAP de `laboratorio/work/montar/` |
| **Navegador** | PDF del informe, Swagger y panel web | Abrir `main.pdf` |
| **Editor de texto** | Ver JSON, CSV y archivos MAM | VS Code o Notepad++ |
| **PowerShell (administrador)** | Variante del Caso 3 del informe | `Get-NetTCPConnection` |
| **Telegram** (solo Parte II) | Demo del bot y del panel | Tener el token de BotFather |

> **Opcional:** `docker stats` en otra terminal para mostrar que el laboratorio
> no consume recursos; `curl` del host para la Parte II.

### 1.2 Treinta minutos antes

```bash
# En Git Bash, desde la raíz del repositorio:
cd "/c/Users/jhoja/Documents/Universidad/Semestre 10/Mecanismos de Seguridad/Taller2"
# (ajuste la ruta si movió o clonó el repositorio en otro lugar)

# 1. Chequeo completo (Docker, imágenes, herramientas, capturas, hashes)
bash laboratorio/scripts/montar/verificar.sh

# 2. Levantar el laboratorio
bash laboratorio/scripts/montar/montar.sh up

# 3. Prueba rápida de que la víctima responde 200 y el XMPP está arriba
bash laboratorio/scripts/montar/montar.sh estado

# 4. Opcional: precalentar las evidencias rápidas (1, 2, 5, 6, 7, 8 y 9).
#    Deje el 4 y el 10 para el vivo si quiere mostrar la generación de tráfico.
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 1 2 5 6 7 8 9
```

Si `verificar.sh` da un fallo, corríjalo antes de seguir. Los avisos no impiden
la demo, pero los fallos sí.

### 1.3 Cinco minutos antes: qué ventanas dejar abiertas

| Ventana | Contenido |
|---|---|
| **1. Git Bash** | Raíz del repositorio; aquí se ejecuta `montar.sh` |
| **2. Wireshark** | Vacío o con la PCAP del caso que va a mostrar |
| **3. Navegador** | `main.pdf` en la página del caso; pestañas de Swagger/panel si aplica |
| **4. Docker Desktop** | Vista de contenedores `lab-*` (prueba visual de la topología) |
| **5. Editor** | `laboratorio/work/montar/` abierto en el caso correspondiente |
| **6. Telegram** | Solo si el profesor pide la Parte II |

### 1.4 Qué no necesita

- No necesita atacar nada real: todo ocurre en la red interna de Docker.
- No necesita permisos de administrador, salvo la variante del Caso 3 del
  informe (eventos de seguridad de Windows).
- No necesita Internet para los diez casos. Solo la Parte II (Telegram) y la
  primera descarga de imágenes de Docker.

### 1.5 Qué tener preparado por si falla la red del aula

- Las imágenes `lab-analyst` y `taller2-lab-victim` ya construidas
  (`docker image ls`).
- Las capturas originales en `Capturas PCAP/Originales/` y en
  `laboratorio/captures/`.
- Los resultados del informe en `laboratorio/work/` (métricas, JSON, CSV).
- El PDF `main.pdf` con las figuras de cada caso.
- Una copia de esta guía y de `MONTAR-CASES.md` en el escritorio.

---

## 2. Topología del laboratorio

```text
                    Red Docker aislada 172.28.50.0/24
                    (internal: true: sin salida a Internet)

  +-------------------+        +---------------------------+
  |  lab-analyst      |        |  lab-victim               |
  |  172.28.50.10     |        |  172.28.50.20             |
  |  tshark, nmap,    |<------>|  nginx:80, SSH:22,        |
  |  suricata, scapy, |        |  FTP:21, Telnet:23,       |
  |  openssl, python3 |        |  LAB-SVC:4444, HTTP:8080  |
  +-------------------+        +---------------------------+
          |                              |
          |                              |
  +-------------------+        +---------------------------+
  |  lab-reflector    |        |  lab-xmpp-insecure        |
  |  172.28.50.53     |        |  172.28.50.30:5222        |
  |  DNS:53, NTP:123, |        |  certificado vencido      |
  |  SSDP:1900        |        +---------------------------+
  +-------------------+        +---------------------------+
                               |  lab-xmpp-secure          |
                               |  172.28.50.31:5222        |
                               |  CA local, TLS 1.2+       |
                               +---------------------------+
```

| Contenedor | IP | Rol | Puertos |
|---|---|---|---|
| `lab-analyst` | `172.28.50.10` | Analista: captura, escanea, analiza | — |
| `lab-victim` | `172.28.50.20` | Víctima pasiva con servicios | 21, 22, 23, 80, 4444, 8080 |
| `lab-xmpp-insecure` | `172.28.50.30` | XMPP débil, certificado vencido | 5222, 5280/5281 |
| `lab-xmpp-secure` | `172.28.50.31` | XMPP endurecido, CA local | 5222 |
| `lab-reflector` | `172.28.50.53` | DNS/NTP/SSDP didáctico | 53, 123, 1900 |

**Comandos de operación:**

```bash
bash laboratorio/scripts/montar/montar.sh up        # levantar
bash laboratorio/scripts/montar/montar.sh estado    # ver contenedores
bash laboratorio/scripts/montar/montar.sh down      # apagar
bash laboratorio/scripts/montar/montar.sh limpiar   # borrar evidencias generadas
bash laboratorio/scripts/montar/montar.sh reconstruir # si cambió un Dockerfile
```

**Dónde queda todo:**

```text
laboratorio/work/montar/CU01 … CU10/   Evidencias de cada caso
laboratorio/work/nginx_access.log      Copia del access.log (Caso 9)
laboratorio/work/cu4/metricas.json     Métricas del Isolation Forest
laboratorio/work/cu9/                  JSON, prompt y CSV del informe
laboratorio/captures/                  PCAP de trabajo
Capturas PCAP/Originales/              PCAP originales
```

---

## 3. Cómo se ejecuta un caso

### Opción A — recomendada para la defensa

```bash
# Un caso, con pausas para explicar:
bash laboratorio/scripts/montar/montar.sh 7

# Un caso, sin pausas (para que corra seguido):
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 7

# Varios casos:
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 1 7 10
```

El script levanta el laboratorio si hace falta, ejecuta el caso dentro de
`lab-analyst` y deja las evidencias en `laboratorio/work/montar/CUxx/`.

### Opción B — manual, si quiere control total

```bash
cd laboratorio
docker compose up -d
docker exec -it lab-analyst bash
# dentro:
bash /scripts/montar/caso07.sh
```

### Opción C — solo mostrar resultados (sin regenerar tráfico)

Útil si el tiempo aprieta o si algo falla. Consulte los comandos de análisis de
[`MONTAR-CASES.md`](MONTAR-CASES.md#opción-c--solo-análisis-sin-generar-tráfico-nuevo).

---

## 4. Guion de 10 minutos (si el profesor no elige un caso)

| Minuto | Qué hacer | Qué abre |
|---|---|---|
| 0:00–1:00 | Presentar el problema y la topología | Docker Desktop + diagrama de esta guía |
| 1:00–3:00 | **Caso 7 (ICMP)**: baseline, barrido y túnel | Git Bash + Wireshark |
| 3:00–5:00 | **Caso 10 (XMPP/TLS)**: claro vs cifrado y MITM | Git Bash + Wireshark |
| 5:00–8:00 | **Caso 9 (SIEM)**: 93.6 ALTA y validación humana | Git Bash + editor JSON |
| 8:00–10:00 | Cierre: límites, ética y mejoras | PDF |

Si el profesor pide un caso específico, vaya directo a su sección. No hace falta
ejecutar los diez.

---

## 5. Guía por caso

### Caso 1 — SYN Flood y handshake TCP

**Qué pregunta responde:** ¿cómo se ve un handshake normal y cómo se distingue
un SYN Flood?

**Comando**

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 1
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | Salida del caso (`04_metricas.txt` se imprime al final) |
| Wireshark | `laboratorio/work/montar/CU01/01_handshake.pcap` → filtro `tcp.flags.syn == 1 or tcp.flags.ack == 1` |
| Wireshark | `laboratorio/work/montar/CU01/02_flood.pcap` → filtro `tcp.flags.syn == 1 && tcp.flags.ack == 0` |
| PDF | Página del Caso 1 (figuras 02, 03 y 06) |

**Qué decir (60–90 s)**

- La captura del handshake muestra `SYN → SYN/ACK → ACK`; en la corrida limpia
  se ve `SYN=1`, `SYN/ACK=1`, `ACK` y `RST=0`.
- El flood sintético envió **~2 480 SYN en 15 s (~166 SYN/s)** desde **254
  direcciones distintas** del bloque RFC 5737 (`203.0.113.0/24`).
- Los SYN no completan el saludo: el servidor responde a direcciones
  falsificadas que no existen; el analista ve los SYN, no las respuestas.
- En la captura de referencia del informe (`200722_tcp_anon.pcapng`) solo hay
  **2 SYN** y un handshake normal: el informe concluye que **no hay evidencia
  de SYN Flood** en esa muestra.
- La demo en vivo añade un flood **sintético** para contrastar; no es un ataque
  real ni satura la víctima (por eso los `curl` siguen dando 200).

**Qué mostrar, en orden**

1. Ejecute el caso y deje que termine.
2. Abra `01_handshake.pcap` y muestre el trío SYN/SYN-ACK/ACK.
3. Abra `02_flood.pcap`, aplique el filtro de SYN puro y muestre la columna de
   origen con muchas IP distintas.
4. Muestre `Statistics → Conversations` en la captura de referencia.
5. Cierre con la mitigación: SYN cookies, límite de tasa, backlog, proxy y
   filtrado de origen (BCP 38).

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Por qué la víctima no se cae? | 166 SYN/s es poco para nginx/Alpine; la demo muestra la **firma**, no la saturación. Para saturar haría falta más tasa, menos backlog o menos recursos. |
| ¿Cómo se detecta en producción? | Relación SYN/SYN-ACK, conexiones half-open, diversidad de orígenes, picos sostenidos; no un solo paquete. |
| ¿Por qué RFC 5737? | Son direcciones reservadas para documentación; no son enrutables y no pertenecen a nadie. |
| ¿Qué diferencia hay con el Caso 4? | El Caso 1 analiza el handshake y el flood; el Caso 4 compara detección estadística/ML con flash crowd y flood. |
| ¿Qué haría con un SYN Flood real? | SYN cookies, rate limiting, proxies, scrubbing, BCP 38 y coordinación con el ISP. |

**Si algo falla**

```bash
# Mostrar la captura de referencia y contar SYN
docker exec -it lab-analyst tshark -r /captures/200722_tcp_anon.pcapng \
  -Y 'tcp.flags.syn==1 && tcp.flags.ack==0' -T fields -e frame.number
# Mostrar conversaciones
docker exec -it lab-analyst tshark -r /captures/200722_tcp_anon.pcapng -q -z conv,tcp
```

**Evidencia de respaldo:** `laboratorio/work/montar/CU01/` y figuras
`imagenes/Evidencias CU-1/`.

---

### Caso 2 — Túnel DNS sobre TXT

**Qué pregunta responde:** ¿cómo se distingue un túnel DNS de una ráfaga
legítima de consultas?

**Comando**

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 2
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | Tabla de métricas y alertas de Suricata |
| Wireshark | `laboratorio/work/montar/CU02/CU2_02_dns_tunnel.pcap` → filtro `dns.qry.type == 16` |
| Wireshark | Columna `dns.qry.name` visible; ordenar por longitud |
| Wireshark | `CU2_03_dns_burst.pcap` → filtro `dns` |
| PDF | Página del Caso 2 (figuras 05, 06 y 07) |

**Qué decir (60–90 s)**

- Línea base: **24 consultas**, 4 nombres únicos, 14 caracteres, entropía
  **1,56**.
- Túnel: **80 consultas TXT**, 80 nombres únicos, **121 caracteres**, entropía
  **4,49** (Base32).
- Ráfaga legítima: **60 consultas en 3,6 s (16,6 q/s)**, pero nombres de 17
  caracteres y entropía **2,71**.
- La ráfaga es **más rápida** que el túnel: un detector de frecuencia sola
  habría marcado la ráfaga y dejado pasar el túnel.
- Suricata: **0** alertas en la base, **82** en el túnel (1002001/1002002) y
  **1** en la ráfaga (1002003, falso positivo por frecuencia).
- Conclusión: la detección combina longitud, entropía, tipo de registro,
  unicidad y contexto; un umbral aislado no basta.

**Qué mostrar, en orden**

1. Tabla de métricas de los tres escenarios.
2. Muestra de qnames del túnel (los nombres largos en Base32).
3. Muestra de la ráfaga (nombres cortos).
4. Alertas de Suricata: 82 vs 1, y explique que la regla 1002003 es el falso
   positivo didáctico.
5. Cierre: no bloquear DNS; monitorear y correlacionar.

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Por qué TXT? | Permite transportar texto en la respuesta; el túnel usa el qname para subir datos y TXT para bajarlos. |
| ¿Por qué no bloquear UDP/53? | Rompe la resolución de nombres de toda la red; la detección debe ser selectiva. |
| ¿La entropía 4,49 es alta? | Para Base32 el techo es ~5 bits/carácter; es alta para esa codificación, no para un flujo cifrado. |
| ¿Por qué 121 caracteres? | Dos etiquetas de 50 + contador + `exfil.lab.local`; el límite por etiqueta es 63. |
| ¿Qué pasa con DoH/DoT? | El contenido va cifrado; se necesitan logs del resolver, telemetría del endpoint o inspección TLS. |
| ¿Cómo se elige el umbral? | Se calibra con la línea base y la ráfaga del mismo entorno; no hay un umbral universal. |

**Si algo falla**

```bash
docker exec -it lab-analyst python3 /scripts/montar/analisis.py cu2 \
  /lab/entrada/CU2_01_dns_baseline.pcap \
  /lab/entrada/CU2_02_dns_tunnel.pcap \
  /lab/entrada/CU2_03_dns_burst.pcap
```

**Evidencia de respaldo:** `laboratorio/work/cu2_summary.json`, `work/cu2_queries.csv`
y figuras `imagenes/Evidencias CU-2/`.

---

### Caso 3 — Servicios heredados y superficie de exposición

**Qué pregunta responde:** ¿qué servicios están expuestos, con qué versiones y
cuáles no deberían estarlo?

**Comando (variante del laboratorio, recomendada)**

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 3
```

**Variante del informe (Windows, sin Docker):** abra PowerShell como
administrador y ejecute:

```powershell
Get-NetTCPConnection -State Listen | Sort-Object LocalPort |
  Select-Object LocalAddress, LocalPort, OwningProcess
Get-CimInstance Win32_Service | Select-Object Name, State, StartName |
  Sort-Object StartName
Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4625} -MaxEvents 5
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | `01_nmap_servicios.txt`, `02_banners.txt`, `03_http_headers.txt` |
| Git Bash | `docker exec -it lab-analyst curl -sS -D - -o /dev/null http://172.28.50.20/` |
| PowerShell | Variante del informe (si se la piden) |
| PDF | Página del Caso 3 (tablas de servicios y riesgo) |

**Qué decir (60–90 s)**

- Inventario del laboratorio: **21 FTP**, **22 SSH (OpenSSH 9.7)**, **23
  Telnet**, **80 nginx**, **443 cerrado**, **4444 LAB-SVC/0.1**, **8080
  LabHTTP/0.9**.
- FTP, Telnet y HTTP transmiten credenciales/datos sin cifrar; 4444 y 8080 son
  servicios de prueba sin justificación operativa.
- El informe complementa con el equipo Windows: puertos 139/445/3306 en
  escucha, servicios bajo `LocalSystem` y ausencia de eventos 4625 en la
  muestra.
- La decisión no es “cerrar todo”: es **justificar cada servicio** y reducir la
  superficie; SSH y HTTPS son las alternativas seguras.
- Limitación: el inventario es de un laboratorio, no de producción; las
  versiones y banners son deliberados.

**Qué mostrar, en orden**

1. `01_nmap_servicios.txt`: tabla de puertos/versiones.
2. `02_banners.txt`: banners de FTP, Telnet, 4444 y 8080.
3. `03_http_headers.txt`: HTTP 200 sin TLS.
4. Si piden la variante Windows, ejecute los tres comandos de PowerShell.
5. Cierre con la tabla de exposición: mantener, cerrar, migrar o restringir.

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Por qué SSH está abierto? | Administración remota; se controla con claves, MFA y restricción por origen, no se elimina sin necesidad. |
| ¿Qué es el puerto 4444? | Un servicio de banner del laboratorio (`LAB-SVC/0.1`); Nmap no lo clasifica. En producción se cierra si no está justificado. |
| ¿Por qué 443 está cerrado? | El laboratorio no configuró HTTPS en la víctima; el Caso 10 cubre TLS en XMPP/HTTPS. |
| ¿Qué riesgo tiene Telnet? | Credenciales y comandos en claro; se reemplaza por SSH. |
| ¿Qué pasa con 139/445? | Son del equipo Windows del informe, no del contenedor; se filtran en el perímetro y se limitan a la red local. |
| ¿Cómo prioriza? | Necesidad operativa, exposición, versión, cifrado y Privilegios de la cuenta que ejecuta el servicio. |

**Si algo falla**

```bash
docker exec -it lab-analyst nmap -sT -sV -Pn -n -p 21,22,23,80,443,4444,8080 172.28.50.20
```

**Evidencia de respaldo:** `laboratorio/work/montar/CU03/` y figuras
`imagenes/Evidencias CU-3/`.

---

### Caso 4 — Detección de anomalías con Isolation Forest

**Qué pregunta responde:** ¿cómo se separa una anomalía real de una ráfaga
legítima de carga?

**Comando** (tarda ~70 s: línea base 20 s + flash crowd + flood 15 s)

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 4
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | Salida de las ventanas 5 s, métricas 3σ e Isolation Forest |
| Wireshark | `CU04/01_benigno.pcap` (IO Graph), `02_flash.pcap`, `03_flood.pcap` |
| Wireshark | Filtro `tcp.flags.syn == 1 && tcp.flags.ack == 0` en el flood |
| Editor | `laboratorio/work/cu4/metricas.json` |
| Visor/PDF | `imagenes/Evidencias CU-4/03_scores_iforest.png`, `04_matrices_confusion.png`, `05_curva_pr.png` |

**Qué decir (90 s)**

- Tres escenarios: línea base benigna, **flash crowd** legítimo y SYN flood.
- La línea base 3σ marca el flash crowd (`z = 12,5`) y el flood (`z > 99`):
  no distingue intención.
- El flood tiene **100 % SYN**, ~240 orígenes distintos por ventana y
  ~9 700 SYN/min.
- Isolation Forest del informe: **F1 0,968** vs **0,896** de 3σ; falsos
  positivos **6** vs **21**; en el flash crowd, FP **66,7 %** vs **100 %**.
- El flash crowd sigue siendo el falso positivo esperable: la detección debe
  persistir en varias ventanas y pasar por revisión humana.
- Limitación: el modelo se entrenó con ventanas de 1 s del laboratorio; los
  números en vivo (ventanas de 5 s) no son idénticos a los del informe.

**Qué mostrar, en orden**

1. La tabla de ventanas 5 s: benigno normal, flash anómalo, flood anómalo.
2. `05_isolation_forest.txt`: F1 y tasas de FP.
3. `metricas.json` y las figuras de scores/matriz/PR.
4. Wireshark: en el flood, filtro SYN puro y `Statistics → Endpoints` para
   ver la cantidad de orígenes.
5. Cierre: ML no reemplaza el contexto; el flash crowd es el caso de estudio.

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Por qué Isolation Forest? | Es no supervisado, multivariado y funciona bien con pocas anomalías; no necesita etiquetas de ataque. |
| ¿Por qué no solo 3σ? | Un umbral por variable no captura la forma conjunta; el flash crowd lo dispara. |
| ¿Cómo evitan fuga de datos? | División temporal: 540 train, 90 validación, 363 test; el escalado y el umbral se calibran solo con train/validación. |
| ¿Por qué F1 y PR-AUC? | Hay desbalance de clases; la exactitud global engaña. |
| ¿Qué harían en producción? | Persistencia, ventanas deslizantes, contexto de negocio, allowlist de campañas y revisión humana antes de bloquear. |
| ¿Por qué los números en vivo no son los del informe? | El informe usa ventanas de 1 s y un pipeline Python con sklearn; la demo usa 5 s y 3σ en vivo; el modelo completo está en `metricas.json`. |

**Si algo falla**

```bash
# Mostrar el resultado ya calculado (no requiere sklearn)
docker exec -it lab-analyst python3 -m json.tool /lab/cu4/metricas.json
# Si el host tiene Python con sklearn:
python -m pip install -r laboratorio/scripts/requirements-ml.txt
python laboratorio/scripts/analyze_cu4.py --demo --out laboratorio/work/prueba_cu4
```

**Evidencia de respaldo:** `laboratorio/work/cu4/` (métricas y figuras) y
`imagenes/Evidencias CU-4/`.

---

### Caso 5 — TCP RST y cierre de sesiones

**Qué pregunta responde:** ¿hay resets inesperados o los cierres son ordenados?

**Comando**

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 5
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | `01_integridad.txt` y `02_metricas.txt` |
| Wireshark | `CU05/200722_tcp_anon.pcapng` → filtro `tcp.flags.reset == 1` (0 resultados) |
| Wireshark | Filtro `tcp.flags.fin == 1`; `Follow TCP Stream` en un flujo |
| PDF | Página del Caso 5 (figuras 02–04) |

**Qué decir (60 s)**

- SHA-256 del archivo: `5295b16e…0466ea9c`; coincide con el informe.
- La captura tiene **35 tramas**, **2 flujos TCP**, **2 SYN**, **2 SYN/ACK**,
  **4 FIN** y **0 RST**.
- Los flujos se abren con handshake y se cierran con FIN/ACK: no hay evidencia
  de inyección ni desincronización en esta muestra.
- Un RST aislado no prueba un ataque: puede ser un puerto cerrado, una
  aplicación que cae, un firewall o un reinicio. Hay que correlacionarlo con
  secuencias, tiempos y logs.
- Limitación: muestra pequeña y anonimizada de 2007; no representa una red
  corporativa actual.

**Qué mostrar, en orden**

1. Hash y comparación con el informe.
2. Filtro `tcp.flags.reset == 1`: Wireshark no devuelve nada.
3. Filtro FIN y un `Follow TCP Stream` para ver el cierre ordenado.
4. `Statistics → Conversations` con los dos flujos.
5. Cierre: RST no es sinónimo de ataque; contexto y correlación.

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Qué causa un RST benigno? | Puerto cerrado, caída de la aplicación, firewall, reinicio del equipo o pérdida de estado. |
| ¿Cómo se ve un RST malicioso? | RST en medio de una sesión establecida, con secuencia/ACK inconsistente, desde un tercero o repetido en muchos flujos. |
| ¿Por qué verificar el hash? | Integridad y cadena de custodia: si el archivo cambia, la evidencia no sirve. |
| ¿Qué haría si el hash no coincide? | No analizaría esa copia; pediría/recapturaría el original y documentaría la incidencia. |
| ¿Qué relación tiene con TLS? | TLS protege la integridad del contenido; un RST sigue siendo visible en la red. |

**Si algo falla**

```bash
docker exec -it lab-analyst tshark -r /captures/200722_tcp_anon.pcapng \
  -Y 'tcp.flags.reset==1' -T fields -e frame.number | wc -l
```

**Evidencia de respaldo:** `laboratorio/work/montar/CU05/` y figuras
`imagenes/Evidencias CU-5/`.

---

### Caso 6 — Reflexión y amplificación UDP

**Qué pregunta responde:** ¿cómo un atacante usa DNS, NTP o SSDP para enviar
tráfico a una víctima que nunca lo solicitó?

**Comando**

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 6
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | Tabla de factores y alertas de Suricata |
| Wireshark | `CU06/CU6_02_dns_amplification.pcap` → filtro `dns` |
| Wireshark | `CU6_05_victim_inbound.pcap` → filtro `ip.dst == 172.28.50.20` |
| PDF | Página del Caso 6 (figuras 03–07) |

**Qué decir (90 s)**

- Línea base: factor **2,5×**; una respuesta DNS normal ya es mayor que la
  consulta. El factor aislado no basta.
- DNS TXT: **120 consultas** → **240 respuestas fragmentadas**, **312 480
  bytes**, factor **34,7×**.
- NTP monlist: **40** peticiones → **40** respuestas, factor **5,1×** (8,5×
  sobre la carga).
- SSDP: **40 M-SEARCH** → **160** respuestas, factor **10,4×**.
- La víctima recibió **440 tramas / 379 320 bytes** y **0 consultas propias**:
  eso prueba la reflexión.
- Suricata: 0 en la base, 8 en DNS, 40 en NTP, 2 en SSDP.
- Defensa: cerrar reflectores, limitar respuestas y aplicar BCP 38 en la red
  del atacante; desde la víctima no se elimina el origen falsificado.

**Qué mostrar, en orden**

1. Tabla de factores.
2. Wireshark: una consulta DNS pequeña y su respuesta grande fragmentada.
3. Wireshark en la captura de la víctima: solo respuestas, sin consultas.
4. Alertas de Suricata (`1006001`, `1006002`, `1006003`).
5. Cierre: reflexión = dirección falsificada; amplificación = respuesta mayor.

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Por qué la base tiene factor 2,5×? | La respuesta DNS incluye la pregunta y los registros; es asimetría normal. |
| ¿Por qué se fragmenta? | La respuesta TXT supera la MTU de 1500 bytes y se parte en dos tramas. |
| ¿Qué es NTP monlist? | Un comando privado (modo 7, código 42) que devolvía hasta 440 bytes por una petición de 52; está deshabilitado por defecto en versiones modernas. |
| ¿Por qué SSDP multiplica por 4? | El reflector emula cuatro dispositivos; cada M-SEARCH recibe una respuesta por dispositivo. |
| ¿Puede la víctima defenderse? | No elimina el origen falsificado; necesita filtrado upstream (BCP 38), rate limiting y cerrar reflectores. |
| ¿Cómo se detecta? | Respuestas no solicitadas, asimetría, fragmentación, NTP modo 7 y ráfagas de M-SEARCH. |

**Si algo falla**

```bash
docker exec -it lab-analyst python3 /scripts/analyze_cu6.py
docker exec -it lab-analyst cat /lab/cu6_summary.json
```

**Evidencia de respaldo:** `laboratorio/work/montar/CU06/`, `work/cu6_summary.json`
y figuras `imagenes/Evidencias CU-6/`.

---

### Caso 7 — ICMP: barrido y túnel

**Qué pregunta responde:** ¿cómo se distingue un `ping` normal de un barrido o
de un túnel ICMP?

**Comando**

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 7
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | Tabla de métricas y alertas de Suricata |
| Wireshark | `CU07/01_baseline.pcap` → filtro `icmp` |
| Wireshark | `CU07/02_sweep.pcap` → filtro `icmp.type == 8`; columna `ip.dst` |
| Wireshark | `CU07/03_tunnel.pcap` → filtro `icmp.type == 8`; columnas `frame.len` y `data.len` |
| PDF | Página del Caso 7 (figuras 03–07) |

**Qué decir (90 s)**

- Línea base: **4 echo request / 4 reply**, payload de **40 bytes**, entropía
  **5,32**, un solo destino.
- Barrido: **40 destinos únicos en 0,7 s**, solo 4 respuestas; la captura
  muestra 80 paquetes porque el puente Docker duplica la trama de difusión
  (el informe lo documenta).
- Túnel: **15 payloads de 900 bytes** Base64, entropía **5,95**, **100 %**
  imprimible, cadencia **0,62 s**, un solo destino.
- Suricata: 0 en la base, 4 en el barrido, 5 en el túnel.
- La entropía sola no distingue (5,95 no es cifrado); la combinación de tamaño,
  cadencia, destinos y contenido sí.
- Defensa: limitar ICMP, inspeccionar tamaño/frecuencia y bloquear ICMP
  saliente no autorizado en el perímetro.

**Qué mostrar, en orden**

1. Tabla de métricas.
2. Wireshark: barrido con muchos destinos y payload vacío.
3. Wireshark: túnel con payload grande y Base64 visible.
4. Alertas de Suricata.
5. Cierre: el `ping` normal es pequeño y a un destino; el túnel es grande,
   regular y hacia un mismo host.

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Por qué 80 paquetes si envié 40? | El puente virtual de Docker replica la trama de difusión; el informe lo explica y cuenta 40 destinos únicos. |
| ¿Por qué no bloquear todo ICMP? | Se rompe el diagnóstico y el descubrimiento de MTU; se limita y se inspecciona. |
| ¿Por qué la entropía no es 7,2? | El payload es Base64 (texto), no cifrado; su entropía ronda 6 bits/byte. |
| ¿Cómo se detecta un túnel? | Payload grande, regularidad, un solo destino, alta proporción de imprimibles y volumen sostenido. |
| ¿Qué diferencia hay con el Caso 1? | Ambos son disponibilidad/reconocimiento, pero ICMP no tiene puertos ni handshake; la huella es otra. |

**Si algo falla**

```bash
docker exec -it lab-analyst python3 /scripts/analyze_cu7.py
docker exec -it lab-analyst cat /lab/cu7_summary.json
```

**Evidencia de respaldo:** `laboratorio/work/montar/CU07/` y figuras
`imagenes/Evidencias CU-7/`.

---

### Caso 8 — Escaneo de puertos y fingerprinting

**Qué pregunta responde:** ¿cómo se ve un escaneo y qué información entrega el
fingerprinting?

**Comando**

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 8
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | `01_syn_scan.txt`, `02_service_scan.txt`, `03_udp_scan.txt`, `04_metricas.txt` |
| Wireshark | `CU08/01_syn_scan.pcap` → filtro `tcp.flags.syn == 1 && tcp.flags.ack == 0` |
| Wireshark | `CU08/02_service_scan.pcap` → `Statistics → Conversations` |
| PDF | Página del Caso 8 (figuras 02–06) |

**Qué decir (90 s)**

- SYN scan: **1 024 SYN** a 1 024 puertos, **4 SYN/ACK**, **1 020 RST**; la
  captura cubre ~59 ms de tráfico y los abiertos son **21, 22, 23 y 80**.
- Service scan: **6 puertos abiertos** con versiones/banners: OpenSSH 9.7,
  nginx, Laboratorio FTP 1.0, Laboratorio Telnet 0.9, LAB-SVC/0.1 y
  LabHTTP/0.9.
- UDP scan: 5 puertos sondeados, **7 ICMP port unreachable**; el 500 queda
  `open|filtered` (sin respuesta, no prueba que esté abierto).
- Suricata: **34 alertas de 1008001** y **34 de 1008002** en el SYN scan; 14
  en el service scan.
- El 4444 no lo clasifica Nmap (`krb524?`): un servicio no estándar sin
  justificación es superficie de exposición.
- Defensa: cerrar puertos, limitar tasa, IDS/IPS y mínimo privilegio.

**Qué mostrar, en orden**

1. Tabla de métricas de las tres fases.
2. Wireshark: SYN scan con puertos destino crecientes y RST del servidor.
3. `02_service_scan.txt`: versiones y banners.
4. Alertas de Suricata: 34 + 34.
5. Cierre: el escaneo deja una huella muy reconocible; el fingerprinting
   convierte esa huella en riesgo concreto.

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Diferencia entre `-sS` y `-sT`? | `-sS` es half-open (SYN, no completa); `-sT` completa la conexión con el sistema operativo. |
| ¿Por qué 1 020 RST? | Los puertos cerrados responden RST; 4 abiertos responden SYN/ACK. |
| ¿Por qué el UDP es ambiguo? | Un puerto abierto puede no responder; la ausencia de ICMP no prueba que esté abierto. |
| ¿Qué es fingerprinting? | Enviar sondas específicas para obtener banner/versión y así inferir el software. |
| ¿Cómo se detecta? | Umbral de SYN por origen, muchos puertos únicos, proporción RST/SYN-ACK, ventanas cortas. |
| ¿Qué se hace con 4444/8080? | Justificar o cerrar; en el laboratorio son didácticos, en producción son riesgo. |

**Si algo falla**

```bash
docker exec -it lab-analyst nmap -sS -Pn -n -p 1-1024 --min-rate 1500 --max-retries 1 172.28.50.20
docker exec -it lab-analyst nmap -sT -sV -Pn -n -p 21,22,23,80,4444,8080 --version-all 172.28.50.20
```

**Evidencia de respaldo:** `laboratorio/work/montar/CU08/` y figuras
`imagenes/Evidencias CU-8/`.

---

### Caso 9 — Correlación y priorización de alertas

**Qué pregunta responde:** ¿cómo se pasa de muchas alertas sueltas a una alerta
priorizada, explicable y validada por una persona?

**Comando**

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 9
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | Tabla de alertas y desglose del puntaje |
| Editor | `CU09/pipeline/alertas_enriquecidas.json` |
| Editor | `CU09/pipeline/registro_validacion_humana.csv` |
| Editor | `CU09/pipeline/prompt_llm_ejemplo.txt` |
| PDF | Página del Caso 9 (tabla de prioridades y pipeline) |

**Qué decir (90 s)**

- El pipeline recibe EVE de Suricata, normaliza, deduplica y correlaciona por
  **host destino + ventana de 120 s**.
- La alerta principal del informe: **172.28.50.20, ventana 16:46, score 93.6,
  ALTA, 40 eventos, 3 firmas** (1007001, 1007002, 1008001) + **20 puntos de
  anomalía ML** + multiplicador **1,2**.
- Desglose: `40 (severidad) + 0 (fuentes) + 10 (firmas) + 8 (volumen) + 20 (ML)
  = 78 × 1,2 = 93,6`.
- Otras alertas: **66,0** (SYN flood CU4, 54 eventos), **40,0** (certificado
  TLS), **37,0** (barrido/respuestas), **25,0** (ruido).
- La séptima alerta del informe (**81,6**) combinó Suricata con el
  `access.log` de nginx: es la convergencia de fuentes que eleva la prioridad.
- El registro humano decide **escalar, investigar o descartar**; el LLM solo
  resume y sugiere investigación, **no bloquea**.
- Limitación: el Caso 9 no tiene Wazuh ni Zeek desplegados; la regla de Wazuh
  quedó como propuesta.

**Qué mostrar, en orden**

1. Tabla de alertas ordenadas por score.
2. Abra `alertas_enriquecidas.json` y muestre el desglose de la primera.
3. Abra `registro_validacion_humana.csv`: columnas de analista, decisión, FP y
   reversibilidad (vacías en la demo; en el informe están llenas).
4. Muestre el prompt anonimizado: host `LAB_...`, firmas `SIG_...`.
5. Cierre: la alerta se explica; la decisión es humana y reversible.

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Por qué 93,6? | Severidad 40 + 2 firmas extra (10) + volumen 8 + ML 20 = 78; criticidad 1,2 → 93,6. |
| ¿Por qué no bloquear automáticamente? | Un score alto puede ser un flash crowd; el registro muestra decisiones humanas y reversibilidad. |
| ¿Por qué ventanas de 120 s? | Agrupa campañas sin mezclar eventos lejanos; es un parámetro ajustable. |
| ¿Qué es la convergencia de fuentes? | Dos fuentes independientes (IDS y servidor web) que coinciden en host/ventana; suma 15 puntos. |
| ¿El LLM ve datos reales? | No: el prompt usa seudónimos con sal y hashes; no se envía a ningún LLM en el script. |
| ¿Qué pasa si el LLM alucina? | Se contrasta con la evidencia; el registro humano y la regla “no determinable” lo limitan. |
| ¿Por qué no Wazuh? | No se desplegó; la regla es una propuesta y no está validada. |

**Si algo falla**

```bash
# Demo sintética del pipeline (29 eventos -> 2 alertas)
docker exec -it lab-analyst python3 /scripts/analyze_cu9.py --demo --out /lab/prueba_cu9_demo
# Resultado real del informe (7 alertas, incluida 81,6)
docker exec -it lab-analyst python3 -m json.tool /lab/cu9/alertas_enriquecidas.json | head -60
```

**Evidencia de respaldo:** `laboratorio/work/montar/CU09/`, `work/cu9/` y PDF.

> **Nota importante:** el script usa los **EVE archivados** del informe para
> reproducir 93,6 porque la captura CU8 de `laboratorio/captures/` se recapturó
> a las 16:58 y la del informe es de las 16:47. El paso 1 valida las reglas en
> vivo; el paso 3 reproduce la cifra exacta. La alerta 81,6 necesita el
> `access.log` original de nginx, que no se conservó como archivo; el JSON con
> las 7 alertas está en `laboratorio/work/cu9/alertas_enriquecidas.json`.
>
> **Si le preguntan por la séptima alerta (81,6):**
>
> ```bash
> docker exec -it lab-analyst python3 -c \
>   "import json; d=json.load(open('/lab/cu9/alertas_enriquecidas.json')); \
>    print([a for a in d if a['score'] == 81.6])"
> ```
>
> Muestra la convergencia `suricata` + `webserver` del informe. En vivo, si
> ejecutó el Caso 4, el `access.log` nuevo está en
> `laboratorio/work/nginx_access.log`; puede pasarlo al pipeline con
> `--nginx` para reproducir el mismo tipo de convergencia (el score puede
> variar porque las marcas de tiempo son otras).

---

### Caso 10 — XMPP, TLS y cifrado de extremo a extremo

**Qué pregunta responde:** ¿qué protege TLS, qué no protege y qué pasa si el
cliente no valida el certificado?

**Comando** (tarda ~1,5 min)

```bash
MONTAR_SIN_PAUSA=1 bash laboratorio/scripts/montar/montar.sh 10
```

**Qué abrir**

| Aplicación | Archivo / filtro |
|---|---|
| Git Bash | Salida de certificados, versiones TLS, MITM y análisis |
| Wireshark | `CU10/06_plaintext.pcap` → filtro `tcp.port == 5222`; `Follow TCP Stream` |
| Wireshark | `CU10/03_message.pcap` → buscar `HOLA` (0 coincidencias) |
| Editor | `CU10/04_resumen_versiones.txt`, `08_mam_mensajes.txt`, `05_mitm_*` |
| PDF | Página del Caso 10 (figuras 03–11) |

**Qué decir (90 s)**

- Servidor débil: certificado `CN=localhost`, autofirmado y **vencido en 2022**;
  OpenSSL devuelve **código 10** (`certificate has expired`).
- Servidor endurecido: `CN=lab.local`, cadena hasta la CA local, vigente;
  OpenSSL devuelve **código 0** (`ok`).
- Ambos servidores **rechazan TLS 1.0/1.1** (alerta 70) y negocian **TLS
  1.2/1.3**; la diferencia no es la versión, es el certificado y la
  configuración.
- El mensaje real llegó a bob (`RECEIVED:HOLA-BOB-...`).
- En la captura TLS: **0 coincidencias** del cuerpo y de `alice123`; solo se
  ven SNI y registros cifrados.
- Sin STARTTLS: SASL PLAIN `AGFsaWNlAGFsaWNlMTIz` → `\x00alice\x00alice123`
  y el cuerpo `HOLA-BOB-SIN-TLS-2026` en claro.
- MITM: sin validación el handshake **se completa** (`exit 0`); con
  `-CAfile` y `-verify_return_error` **se rechaza** (`exit 1`).
- El archivo MAM del servidor conserva ambos mensajes en claro: **TLS no es
  E2EE**; el operador del servidor puede leer.

**Qué mostrar, en orden**

1. Certificado débil vs endurecido (`01_insecure_sclient.txt`,
   `02_secure_sclient.txt`).
2. `04_resumen_versiones.txt`: rechazadas/aceptadas.
3. Wireshark en `06_plaintext.pcap`: Follow TCP Stream y la credencial en
   Base64 + el mensaje.
4. Wireshark en `03_message.pcap`: búsqueda de `HOLA` sin resultados.
5. `05_mitm_sin_validacion.txt` vs `05_mitm_con_validacion.txt`.
6. `08_mam_mensajes.txt`: el servidor conserva el texto.
7. Cierre: TLS protege el tránsito; la validación del certificado es
   imprescindible; E2EE protege frente al servidor.

**Preguntas probables**

| Pregunta | Respuesta corta |
|---|---|
| ¿Diferencia TLS vs E2EE? | TLS termina en el servidor; E2EE solo el destinatario descifra. MAM lo demuestra: el servidor guarda el texto. |
| ¿Por qué TLS 1.0/1.1 se rechazan? | Prosody/OpenSSL modernos no permiten versiones obsoletas; la alerta 70 lo confirma. |
| ¿Por qué `Verification: OK` en TLS 1.0? | Ese mensaje valida el certificado antes del rechazo del protocolo; la conexión igual se rechaza con alerta 70. |
| ¿Qué es STARTTLS? | Una orden XMPP para negociar TLS dentro de la sesión; sin ella, la autenticación y el mensaje van en claro. |
| ¿Por qué SASL PLAIN es peligroso sin TLS? | Base64 es reversible, no cifrado; la contraseña queda expuesta. |
| ¿Por qué TLS 1.3 oculta el certificado al IDS? | En TLS 1.3 el certificado va cifrado; un IDS pasivo solo ve SNI. En TLS 1.2 la regla `tls.cert_subject` sí lo detecta. |
| ¿Cómo se mitiga? | Certificado confiable y vigente, TLS 1.2+, validación estricta, HSTS, MAM cifrado y E2EE (OMEMO). |

**Si algo falla**

```bash
docker exec -it lab-analyst python3 /scripts/analyze_cu10.py \
  /captures/CU10_05_xmpp_plaintext.pcap /captures/CU10_03_xmpp_message.pcap
docker exec -it lab-analyst openssl s_client -connect 172.28.50.31:5222 \
  -starttls xmpp -name lab.local -servername lab.local -CAfile /certs/ca.crt

# Copiar el archivo MAM a mano (si ejecutó caso10.sh dentro del contenedor):
docker cp "lab-xmpp-insecure:/var/lib/prosody/lab%2elocal/archive/alice.list" \
  laboratorio/work/montar/CU10/08_mam_alice.list
docker exec lab-analyst sh -c \
  'grep -a -o "HOLA-BOB[^<\"]*" /lab/montar/CU10/08_mam_alice.list | sort -u'
```

**Evidencia de respaldo:** `laboratorio/work/montar/CU10/`, `Capturas PCAP/Originales/CU10_*`
y figuras `imagenes/Evidencias CU-10/`.

---

## 6. Preguntas transversales del profesor

| Pregunta | Respuesta |
|---|---|
| **¿Por qué una red Docker aislada?** | Reproducibilidad, control y ética: no se ataca nada real, no hay salida a Internet y se puede repetir. |
| **¿Por qué direcciones RFC 5737?** | `203.0.113.0/24` está reservado para documentación; no es enrutable y no pertenece a nadie. |
| **¿Por qué SHA-256?** | Integridad y cadena de custodia; si la captura cambia, la evidencia no es válida. |
| **¿Detección o mitigación?** | El taller propone detección y medidas; no se activan bloqueos automáticos. La decisión es humana. |
| **¿Por qué hay falsos positivos?** | El flash crowd del Caso 4 y la ráfaga DNS del Caso 2 demuestran que la frecuencia o el volumen solos no bastan. |
| **¿Por qué Suricata?** | Open source, reglas claras, salida EVE JSON y validación con PCAP; se complementa con tshark y Python. |
| **¿Por qué no Wazuh?** | No se desplegó; la regla de correlación quedó como propuesta y el informe lo dice explícitamente. |
| **¿Cómo se garantiza la reproducibilidad?** | Scripts, versiones fijadas, capturas y hashes, resultados en `work/` y un comando por caso. |
| **¿Cuál es la limitación principal?** | Tráfico sintético, red pequeña y aislada, muestras cortas; no reproduce una red de producción. |
| **¿Cómo se relaciona con CIA?** | SYN flood/ICMP/UDP afectan disponibilidad; DNS/XMPP afectan confidencialidad; RST/escaneo afectan integridad y reconocimiento. |
| **¿Qué caso fue el más difícil?** | Caso 4 (falsos positivos y fuga de datos) y Caso 9 (correlación y puntaje explicable). |
| **¿Qué mejorarían?** | Más fuentes (Zeek, firewall, endpoint), ventanas deslizantes, tuning, Wazuh validado, E2EE y pruebas de regresión. |

### Si no sabe la respuesta

No invente. Use esta estructura:

1. **Hecho observado:** “La captura muestra X.”
2. **Hipótesis:** “Podría deberse a Y, pero no lo puedo confirmar con esta muestra.”
3. **Qué faltaría:** “Para confirmarlo necesitaría Z (logs, otra captura, telemetría).”
4. **Limitación:** “El laboratorio es sintético y aislado; no generalizo a producción.”

Esa respuesta vale más que una cifra inventada. El informe usa la misma postura:
distingue evidencia, hipótesis y “no determinable”.

---

## 7. Parte II — Bot de Telegram y panel web (si preguntan)

La Parte II es el MVP **Ubicación Compartida**. Si el profesor pregunta por la
aplicación, no mezcle la demo forense con el bot: son dos bloques.

### 7.1 Preparación

```bash
cd Bot
# Cree .env a partir de la plantilla y complete:
#   TELEGRAM_BOT_TOKEN=...
#   POSTGRES_PASSWORD=...
#   JWT_SECRET_KEY=...
cp .env.example .env        # Git Bash
docker compose up -d --build
docker compose ps
```

URLs:

| Servicio | URL |
|---|---|
| Panel web | http://localhost:3000 |
| API / Swagger | http://localhost:8000/docs |
| Health | http://localhost:8000/api/health |

### 7.2 Recorrido de 5 minutos

1. En Telegram: `/start` (registro).
2. `/vincular` (código de invitación).
3. Desde una segunda cuenta: `/start` y `/vincular CODIGO`; la primera cuenta
   recibe **Autorizar/Rechazar**.
4. `/compartir` y enviar la ubicación con el botón nativo.
5. `/web` → código de un solo uso → panel `http://localhost:3000`.
6. Panel: mapa, historial, autorizaciones, **Revocar** y **Detener
   compartición**.
7. `/permisos` y `/detener` en el bot.

### 7.3 Qué decir

- La ubicación **solo** se registra cuando el usuario pulsa el botón nativo y
  confirma; no hay rastreo en segundo plano.
- Hay **doble consentimiento**: autorización activa **y** el propietario debe
  tener la compartición habilitada; si falta uno, la API responde `403`.
- Las invitaciones son aleatorias, de un solo uso y caducan.
- El panel usa JWT vinculado al `telegram_id`; el código `/web` caduca.
- PostgreSQL no está publicado; el bot corre en el mismo proceso que FastAPI.
- Limitaciones: sin E2EE, sin purga programada, autenticación web de MVP.

### 7.4 Si no hay Internet o token

- Muestre `http://localhost:8000/docs` (Swagger) y `curl
  http://localhost:8000/api/health`.
- Muestre las pruebas: `docker compose exec backend pytest`.
- Explique el diseño con `Bot/README.md` y `Bot/bot.md`.
- No invente una demo de Telegram sin token: sea transparente.

---

## 8. Problemas frecuentes y solución

| Síntoma | Causa probable | Solución |
|---|---|---|
| `ERROR: el motor de Docker no está disponible` | Docker Desktop cerrado | Abra Docker Desktop, espere y repita |
| `imagen lab-analyst` falta | Primera ejecución o imagen borrada | `montar.sh up` o `montar.sh reconstruir` |
| Víctima responde 404 | Imagen vieja de la víctima | `montar.sh reconstruir` (ya corregido: debe dar 200) |
| XMPP no responde | Prosody aún arrancando | Espere, `docker logs lab-xmpp-insecure`, `montar.sh up` |
| Puerto 3000 ocupado (Parte II) | Otro servicio | `FRONTEND_PORT=3001 docker compose up -d` en `Bot/` |
| Wireshark no abre la PCAP | Archivo aún en escritura o ruta | Detenga la captura; abra desde `laboratorio/work/montar/...` |
| `ModuleNotFoundError: sklearn` | El contenedor es mínimo | Use `metricas.json`; el modelo completo se corre en el host |
| Caso 9 no da 93,6 | Se usaron EVE en vivo con otra marca de tiempo | Deje que el script use los EVE archivados; no mezcle capturas |
| Caso 10 TLS 1.0 dice “Verification: OK” | Ese OK es del certificado | La conexión se rechaza después con alerta 70; use el resumen |
| `permission denied` en una PCAP | Permisos de Windows/Docker | Use `docker cp` o ejecute Git Bash como usuario normal |
| Git Bash convierte `/lab/...` | Path conversion | `montar.sh` ya exporta `MSYS_NO_PATHCONV=1` |
| El caso 1 dice “handshake incompleto” | Tráfico de otro caso en paralelo | Ejecute un caso a la vez; el análisis ya tolera RST ajenos |

---

## 9. Lista de verificación final

Antes de salir al salón:

- [ ] Docker Desktop abierto y `docker info` responde.
- [ ] `verificar.sh` sin fallos (los avisos se aceptan).
- [ ] `montar.sh up` ejecutado y contenedores `lab-*` en ejecución.
- [ ] Víctima responde `200`.
- [ ] Wireshark instalado y una PCAP de prueba abierta.
- [ ] `main.pdf` abierto en la página del primer caso.
- [ ] `laboratorio/work/montar/` abierto en el explorador.
- [ ] Git Bash en la raíz del repositorio.
- [ ] `MONTAR_SIN_PAUSA=1` a mano para no quedar esperando `[Enter]`.
- [ ] Si hay Parte II: `Bot/.env` con token, dos cuentas de Telegram y panel
      probado.
- [ ] Plan B: capturas originales y resultados de `work/` disponibles.
- [ ] Cargador, adaptador HDMI y copia de esta guía.

---

## 10. Chuleta de una página

| Caso | Comando | Archivo estrella | Dato para decir |
|---|---|---|---|
| 1 | `montar.sh 1` | `CU01/02_flood.pcap` | 2 480 SYN, 254 orígenes, 166 SYN/s |
| 2 | `montar.sh 2` | `CU02/CU2_02_dns_tunnel.pcap` | 121 caracteres, entropía 4,49, 82 alertas |
| 3 | `montar.sh 3` | `CU03/01_nmap_servicios.txt` | 21, 22, 23, 80, 4444 y 8080 abiertos |
| 4 | `montar.sh 4` | `CU04/05_isolation_forest.txt` | F1 0,968 vs 0,896; FP 6 vs 21 |
| 5 | `montar.sh 5` | `CU05/200722_tcp_anon.pcapng` | 0 RST, 4 FIN, hash coincide |
| 6 | `montar.sh 6` | `CU06/CU6_02_dns_amplification.pcap` | DNS 34,7×; víctima 379 320 bytes |
| 7 | `montar.sh 7` | `CU07/03_tunnel.pcap` | 15 × 900 B, entropía 5,95, 0,62 s |
| 8 | `montar.sh 8` | `CU08/01_syn_scan.pcap` | 1 024 SYN, 4 abiertos, 1 020 RST |
| 9 | `montar.sh 9` | `CU09/pipeline/alertas_enriquecidas.json` | 93,6 ALTA, 40 eventos, 3 firmas |
| 10 | `montar.sh 10` | `CU10/06_plaintext.pcap` | SASL en claro; TLS 0 coincidencias |

**Frase de cierre para cualquier caso:**

> “La evidencia muestra la firma; el contexto decide si es ataque. Por eso el
> laboratorio separa detección, análisis y mitigación, y por eso la decisión
> final es humana.”

### Filtros de Wireshark que debe saber de memoria

| Para ver… | Filtro |
|---|---|
| SYN puros (inicios de conexión) | `tcp.flags.syn == 1 && tcp.flags.ack == 0` |
| SYN/ACK (respuestas del servidor) | `tcp.flags.syn == 1 && tcp.flags.ack == 1` |
| Resets | `tcp.flags.reset == 1` |
| Cierres ordenados | `tcp.flags.fin == 1` |
| Una conversación | `tcp.stream eq N` o clic derecho → Follow TCP Stream |
| Consultas DNS | `dns.flags.response == 0` |
| TXT (túnel DNS) | `dns.qry.type == 16` |
| Nombres largos | `dns.qry.name matches "[A-Z2-7]{40,}"` |
| ICMP eco | `icmp.type == 8` |
| ICMP respuesta | `icmp.type == 0` |
| XMPP | `tcp.port == 5222` |
| Tráfico de un host | `ip.addr == 172.28.50.20` |

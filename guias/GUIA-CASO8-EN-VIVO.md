# Guía paso a paso · Caso 8 · Lectura de un escaneo de puertos

> Interprete el escaneo ya capturado, relacione las respuestas con el estado de los puertos y explique el alcance de los banners de servicio.

## Contenido

1. [Qué se demuestra](#1-qué-se-demuestra)
2. [Qué necesita y dónde está la evidencia](#2-qué-necesita-y-dónde-está-la-evidencia)
3. [Ruta rápida para la exposición](#3-ruta-rápida-para-la-exposición)
4. [Análisis manual paso a paso](#4-análisis-manual-paso-a-paso)
5. [Resultados y cómo interpretarlos](#5-resultados-y-cómo-interpretarlos)
6. [Problemas frecuentes](#6-problemas-frecuentes)
7. [Preguntas del profesor](#7-preguntas-del-profesor)
8. [Lista de verificación y cierre](#8-lista-de-verificación-y-cierre)

## 1. Qué se demuestra

Un SYN/ACK de vuelta es coherente con un puerto TCP en escucha. Un RST de vuelta es coherente con un puerto cerrado en este escenario. Para UDP, un ICMP de puerto inalcanzable da evidencia de cierre; el silencio es ambiguo. Las respuestas de aplicación permiten asignar un servicio probable a un puerto.

## 2. Qué necesita y dónde está la evidencia

Abra PowerShell en la raíz de `Taller2`. Para el análisis con interfaz gráfica use Wireshark y abra la PCAP desde **File → Open**. Los filtros de estas guías son de visualización, se pegan en la barra superior y se aplican con Enter. Si necesita adaptar la ruta de TShark, use la de su instalación.

```powershell
$tshark = "C:/Program Files/Wireshark/tshark.exe"
& $tshark -v | Select-Object -First 1
$originales = "Capturas PCAP/Originales"
```

Revise las PCAP `CU8_` originales y el [resumen calculado](../laboratorio/work/cu8_summary.json). La captura SYN acota el análisis a los puertos 1–1024. La evidencia de versiones cubre otros puertos adicionales en un archivo separado. Al comparar con EVE del informe conserve la distinción entre captura y corrida archivada.


## 3. Ruta rápida para la exposición

1. Abra `CU8_01_syn_scan.pcap`. Muestre un SYN saliente, un SYN/ACK de vuelta y un RST de vuelta.
2. Compare 1.024 destinos TCP con 4 respuestas de puerto abierto y 1.020 de puerto cerrado.
3. Abra [03_nmap_servicios.png](../imagenes/Evidencias%20CU-8/03_nmap_servicios.png) para mostrar qué evidencia apoya los nombres de servicio.
4. Abra `CU8_03_udp_scan.pcap` y filtre `icmp.type == 3 && icmp.code == 3`. Despliegue el encabezado citado por ICMP.

## 4. Análisis manual paso a paso

### A. Verificar y filtrar por sentido

```powershell
Get-ChildItem -LiteralPath $originales -Filter "CU8_*.pcap" | Get-FileHash -Algorithm SHA256
$pcap = Join-Path $originales "CU8_01_syn_scan.pcap"
$abiertos = 'ip.src == 172.28.50.20 && tcp.flags.syn == 1 && tcp.flags.ack == 1'
$cerrados = 'ip.src == 172.28.50.20 && tcp.flags.reset == 1'
& $tshark -r $pcap -Y $abiertos -T fields -e frame.number -e tcp.srcport
$rst = & $tshark -r $pcap -Y $cerrados -T fields -e frame.number
"RST desde el host evaluado: $(@($rst).Count)"
```

Compare los hashes con [01_hashes_sha256.png](../imagenes/Evidencias%20CU-8/01_hashes_sha256.png). El filtro de origen en el conteo de RST deja fuera las tramas de cierre enviadas en el sentido contrario. En Wireshark, elija una respuesta con SYN/ACK y confirme el puerto origen antes de buscar su petición.

### B. Identificar servicios y alcance UDP

En `CU8_02_service_scan.pcap` seleccione el puerto 80 con `tcp.port == 80` y revise detalles de aplicación. Compare los servicios etiquetados en [el resultado archivado](../laboratorio/work/case8_service_scan.txt) con lo que aparece en [03_nmap_servicios.png](../imagenes/Evidencias%20CU-8/03_nmap_servicios.png). Una etiqueta tentativa como la del 4444 debe quedar anotada como tal.

```powershell
$udp = Join-Path $originales "CU8_03_udp_scan.pcap"
& $tshark -r $udp -Y 'icmp.type == 3 && icmp.code == 3' -T fields -e frame.number -e ip.src -e ip.dst -e udp.dstport
Get-Content -LiteralPath laboratorio/work/case8_udp_scan.txt
```

Para leer qué puerto fue rechazado, expanda dentro de ICMP la copia de la cabecera del datagrama que provocó el error. El puerto 500 queda ambiguo en los resultados archivados.

### Consultar los registros archivados de Suricata

Cada línea de `eve.json` contiene un objeto JSON. `event_type` separa las alertas de los registros de flujo y otros eventos. `alert.signature_id` (SID) identifica la regla. Estos registros quedaron guardados en `laboratorio/work/` y se pueden leer desde Windows.

```powershell
$root = "laboratorio/work/suricata_final"
foreach ($fase in "cu8_syn") {
    $alertas = @(Get-Content -LiteralPath "$root/$fase/eve.json" |
        ForEach-Object { $_ | ConvertFrom-Json } |
        Where-Object { $_.event_type -eq "alert" })
    "$fase -> $($alertas.Count) alertas"
    $alertas | Group-Object { $_.alert.signature_id } | Select-Object Name, Count
}
```


## 5. Resultados y cómo interpretarlos

| Evidencia | Lectura |
|---|---|
| 1.024 puertos destino en la captura SYN | Cobertura del intervalo definido en ese archivo |
| 4 SYN/ACK del host evaluado | Respuestas de apertura en 21, 22, 23 y 80 |
| 1.020 RST del host evaluado | Respuestas de cierre para los puertos restantes de esa muestra |
| 4.214 tramas TCP en la PCAP de servicios | Pruebas de identificación sobre 21, 22, 23, 80, 4444 y 8080 |
| 7 ICMP de puerto inalcanzable | Respuestas ICMP contadas por trama. Un puerto puede aparecer más de una vez |
| 68 alertas archivadas | 34 de `1008001` y 34 de `1008002` |

La captura SYN dura aproximadamente 59 ms. El informe distingue unas 17.400 solicitudes SYN/s del ritmo total cercano a 34.800 tramas/s. Un banner es evidencia de identificación aproximada y puede responder a intermediación o configuración personalizada.

## 6. Problemas frecuentes

| Síntoma | Qué comprobar |
|---|---|
| 4444 y 8080 no aparecen en la primera captura | Use la captura de servicios. Ambos están fuera de 1–1024. |
| El conteo de RST da más de 1.020 | Limite el origen a `172.28.50.20`. |
| Un puerto UDP no genera respuesta | Mantenga su estado ambiguo y cite la evidencia disponible. |
| El número de alertas cambia frente a otro EVE | Revise archivo de origen, intervalo y versión de reglas. |

## 7. Preguntas del profesor

- **¿Qué separa el Caso 3 del 8?** El Caso 3 mira sockets y propietarios desde el equipo. El 8 interpreta lo que un observador ve en la red.
- **¿Un puerto abierto prueba una vulnerabilidad?** Prueba alcance bajo las condiciones observadas. Revise software, configuración y controles para evaluar riesgo.
- **¿Por qué hay RST legítimos aquí y cero en el Caso 5?** Aquí se intentaron conexiones a puertos cerrados. Allí se estudiaron sesiones que sí se establecieron y cerraron mediante FIN.
- **¿Qué debe hacer el dueño del servicio?** Contrastar los puertos observados con el inventario autorizado y limitar los innecesarios.
- **¿Por qué interesa el sentido de los flags?** Permite distinguir peticiones de respuestas y reconocer quién emitió cada reset.

## 8. Lista de verificación y cierre

- [ ] Señalar cuatro puertos TCP con SYN/ACK y mostrar el filtro de sentido.
- [ ] Explicar el alcance distinto de la captura de servicios.
- [ ] Mostrar un ICMP de puerto inalcanzable y el caso UDP ambiguo.
- [ ] Mantener disponibles los logs y la gráfica archivada hasta el cierre.

> «La captura muestra qué respondió a cada intento. El inventario de servicios y la exposición se sostienen con respuestas observadas y quedan acotados al alcance de la evidencia».

Fuente del informe. [Caso 8](../secciones/03-casos/08-escaneo-puertos.tex)

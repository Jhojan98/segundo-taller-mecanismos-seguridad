# Guía paso a paso · Caso 7 · Barrido ICMP y payload atípico

> Inspeccione tres capturas ICMP y distinga diagnóstico, exploración de múltiples destinos y un túnel simulado. El contraste usa dirección, longitud, contenido y cadencia.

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

ICMP echo request (tipo 8) y echo reply (tipo 0) sirven para diagnóstico. Muchos destinos en un intervalo breve sugieren un barrido. Una secuencia sostenida de peticiones con carga grande y estructurada a un mismo destino sugiere un uso atípico de ICMP.

## 2. Qué necesita y dónde está la evidencia

Abra PowerShell en la raíz de `Taller2`. Para el análisis con interfaz gráfica use Wireshark y abra la PCAP desde **File → Open**. Los filtros de estas guías son de visualización, se pegan en la barra superior y se aplican con Enter. Si necesita adaptar la ruta de TShark, use la de su instalación.

```powershell
$tshark = "C:/Program Files/Wireshark/tshark.exe"
& $tshark -v | Select-Object -First 1
$originales = "Capturas PCAP/Originales"
```

Use las tres capturas `CU7_`, el [resumen JSON](../laboratorio/work/cu7_summary.json) y la [serie temporal](../imagenes/Evidencias%20CU-7/05_linea_tiempo.png). El Caso 9 reutiliza las firmas archivadas de barrido y carga atípica para correlacionar eventos.


## 3. Ruta rápida para la exposición

1. Abra `CU7_01_baseline_icmp.pcap`. Aplique `icmp` y muestre cuatro pares petición/respuesta.
2. Abra `CU7_02_icmp_sweep.pcap`. Aplique `icmp.type == 8`, ordene por destino y muestre que hay 40 destinos únicos.
3. Abra `CU7_03_icmp_tunnel.pcap`. Filtre `icmp.type == 8` y expanda el campo **Data** de una trama. Compare 900 bytes de carga con los 40 bytes de la base.
4. Muestre la cadencia y los EVE archivados para distinguir la regla de barrido de la de carga grande.

## 4. Análisis manual paso a paso

### A. Verificar las entradas y contar destinos

```powershell
Get-ChildItem -LiteralPath $originales -Filter "CU7_*.pcap" | Get-FileHash -Algorithm SHA256
$barrido = Join-Path $originales "CU7_02_icmp_sweep.pcap"
$destinos = & $tshark -r $barrido -Y 'icmp.type == 8' -T fields -e ip.dst
$destinos | Group-Object | Select-Object -First 8 Name, Count
"Destinos únicos: $(@($destinos | Sort-Object -Unique).Count)"
```

Compare las huellas con [02_hashes_sha256.png](../imagenes/Evidencias%20CU-7/02_hashes_sha256.png). Hay 80 tramas de petición para 40 destinos únicos en la captura del barrido. La deduplicación por destino responde a la pregunta de cobertura. El número bruto sigue siendo relevante para explicar el contador del IDS.

### B. Contrastar longitud y cadencia

```powershell
$tunel = Join-Path $originales "CU7_03_icmp_tunnel.pcap"
& $tshark -r $tunel -Y 'icmp.type == 8' -T fields -e frame.number -e frame.time_relative -e ip.dst -e frame.len -e data.len | Select-Object -First 8
Get-Content -Raw laboratorio/work/cu7_summary.json | ConvertFrom-Json |
    Select-Object fase, echo_request, echo_reply, destinos_unicos_echo_request, longitud_payload_promedio, intervalo_promedio_s
```

`frame.len` incluye cabeceras. La métrica de carga ICMP del resumen excluye cabeceras. Para visualizar tiempos, grafique `icmp.type == 8` en **Statistics → I/O Graphs**. La carga de muestra es imprimible y compatible con Base64. Entropía, imprimibilidad y longitud se pueden revisar en [06_longitud_entropia.png](../imagenes/Evidencias%20CU-7/06_longitud_entropia.png).

### Consultar los registros archivados de Suricata

Cada línea de `eve.json` contiene un objeto JSON. `event_type` separa las alertas de los registros de flujo y otros eventos. `alert.signature_id` (SID) identifica la regla. Estos registros quedaron guardados en `laboratorio/work/` y se pueden leer desde Windows.

```powershell
$root = "laboratorio/work/suricata_final"
foreach ($fase in "cu7_base", "cu7_sweep", "cu7_tunnel") {
    $alertas = @(Get-Content -LiteralPath "$root/$fase/eve.json" |
        ForEach-Object { $_ | ConvertFrom-Json } |
        Where-Object { $_.event_type -eq "alert" })
    "$fase -> $($alertas.Count) alertas"
    $alertas | Group-Object { $_.alert.signature_id } | Select-Object Name, Count
}
```


## 5. Resultados y cómo interpretarlos

| Fase | Peticiones de eco | Respuestas | Destinos de las peticiones | Carga por petición | Alertas |
|---|---:|---:|---:|---:|---|
| Diagnóstico | 4 | 4 | 1 | 40 B | 0 |
| Barrido | 80 | 4 | 40 | 0 B | 4 de `1007002` |
| Túnel simulado | 15 | 15 | 1 | 900 B | 5 de `1007001` |

La muestra de túnel tiene un intervalo medio de 0,623 s y tramas de 942 bytes. El analizador agrupa las peticiones del túnel bajo una sola clave de unicidad. Para comparar volumen en esta fase use las 15 tramas observadas. La regla de barrido cuenta peticiones, por lo que los destinos distintos deben corroborarse con el PCAP.

## 6. Problemas frecuentes

| Síntoma | Qué comprobar |
|---|---|
| La tabla da 84 paquetes en el barrido | Separar peticiones `icmp.type == 8` de respuestas `icmp.type == 0`. |
| El barrido da 80 destinos al contar líneas | Agrupe por dirección y cuente claves distintas. |
| Wireshark muestra 942 bytes y el informe 900 | Consulte la longitud de trama y la carga por separado. |
| El EVE muestra menos alertas que peticiones | Cada alerta representa una coincidencia emitida tras aplicar la lógica de su regla. |

## 7. Preguntas del profesor

- **¿Bastan muchos echo request para confirmar un barrido?** Corrobore diversidad de destinos y ventana. Una comprobación de salud también puede producir frecuencia alta.
- **¿Qué hace sospechosa la tercera fase?** Carga de longitud estable y elevada, estructura imprimible y cadencia hacia un destino.
- **¿Base64 equivale a cifrado?** Es una codificación. La entropía ayuda a describir la muestra.
- **¿Qué control aplicaría?** Limitar ICMP innecesario por segmento y ajustar el monitoreo a los usos diagnósticos autorizados.
- **¿Qué retiene el EVE para el SIEM?** Hora, origen, destino, SID y contexto de flujo cuando está disponible.

## 8. Lista de verificación y cierre

- [ ] Mostrar un par diagnóstico, el conteo de destinos y una petición de carga atípica.
- [ ] Explicar tramas duplicadas, longitud de payload y diferencia entre SIDs.
- [ ] Tener a mano las figuras y el JSON. Cerrar los archivos después de mostrar los resultados.

> «El barrido se distingue por la cobertura de destinos. El túnel simulado se distingue por la carga de 900 bytes y la cadencia hacia un único destino».

Fuente del informe. [Caso 7](../secciones/03-casos/07-icmp.tex)

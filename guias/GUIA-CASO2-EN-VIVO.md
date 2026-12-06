# Guía paso a paso · Caso 2 · Detección de túnel DNS

> Compare una línea base, una muestra de túnel y una ráfaga legítima. La longitud, el tipo y la estructura de los nombres explican el hallazgo mejor que la frecuencia aislada.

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

DNS permite distinguir consultas de respuestas mediante su cabecera. Un registro TXT tiene usos legítimos. En este caso, las consultas de la muestra de túnel presentan nombres excepcionalmente largos y un patrón repetido de etiquetas. La ráfaga legítima sirve como control frente a la hipótesis de que toda actividad rápida es maliciosa.

## 2. Qué necesita y dónde está la evidencia

Abra PowerShell en la raíz de `Taller2`. Para el análisis con interfaz gráfica use Wireshark y abra la PCAP desde **File → Open**. Los filtros de estas guías son de visualización, se pegan en la barra superior y se aplican con Enter. Si necesita adaptar la ruta de TShark, use la de su instalación.

```powershell
$tshark = "C:/Program Files/Wireshark/tshark.exe"
& $tshark -v | Select-Object -First 1
$originales = "Capturas PCAP/Originales"
```

Use las tres PCAP con prefijo `CU2_` en [Originales](../Capturas%20PCAP/Originales/). El [resumen JSON](../laboratorio/work/cu2_summary.json) conserva el conteo y los atributos calculados. El [CSV](../laboratorio/work/cu2_queries.csv) incluye consultas individuales. La topología del informe figura en [01_topologia_lab.png](../imagenes/Evidencias%20CU-2/01_topologia_lab.png).


## 3. Ruta rápida para la exposición

1. Abra `CU2_01_dns_baseline.pcap` y filtre `dns.flags.response == 0`. Muestre una consulta corta A o AAAA.
2. Abra `CU2_02_dns_tunnel.pcap` y aplique el mismo filtro. Expanda **Domain Name System → Queries** y señale el nombre largo y el tipo TXT.
3. Abra `CU2_03_dns_burst.pcap`. Señale que los nombres siguen cortos aun cuando aumenta la tasa.
4. Abra [07_tasa_longitud.png](../imagenes/Evidencias%20CU-2/07_tasa_longitud.png) y compare las tres fases. Cierre con la alerta de frecuencia de la ráfaga.

## 4. Análisis manual paso a paso

### A. Integridad y extracción de consultas

Compare los hashes con [02_hashes_sha256.png](../imagenes/Evidencias%20CU-2/02_hashes_sha256.png). Cada línea de TShark lista trama, tiempo, nombre y tipo de consulta. El tipo 1 es A, 28 es AAAA y 16 es TXT.

```powershell
Get-ChildItem -LiteralPath $originales -Filter "CU2_*.pcap" | Get-FileHash -Algorithm SHA256
foreach ($pcap in Get-ChildItem -LiteralPath $originales -Filter "CU2_*.pcap") {
    $pcap.Name
    & $tshark -r $pcap.FullName -Y 'dns.flags.response == 0' -T fields -e frame.number -e frame.time_relative -e dns.qry.name -e dns.qry.type |
        Select-Object -First 5
}
```

### B. Comparar métricas de estructura y tiempo

```powershell
$resumen = Get-Content -Raw laboratorio/work/cu2_summary.json | ConvertFrom-Json
$resumen | Select-Object fase, consultas, consultas_unicas, qname_longitud_max, consultas_por_s | Format-Table -AutoSize
$resumen | Select-Object fase, entropia_etiqueta_promedio, intervalo_desviacion_ms | Format-Table -AutoSize
```

La entropía de Shannon resume la diversidad de caracteres de la etiqueta. Compárela usando la misma unidad y el mismo campo en todos los grupos. En Wireshark puede superponer la serie `dns.flags.response == 0` en los gráficos de cada captura usando el mismo intervalo.

### Consultar los registros archivados de Suricata

Cada línea de `eve.json` contiene un objeto JSON. `event_type` separa las alertas de los registros de flujo y otros eventos. `alert.signature_id` (SID) identifica la regla. Estos registros quedaron guardados en `laboratorio/work/` y se pueden leer desde Windows.

```powershell
$root = "laboratorio/work/suricata_final"
foreach ($fase in "cu2_base", "cu2_tunnel", "cu2_burst") {
    $alertas = @(Get-Content -LiteralPath "$root/$fase/eve.json" |
        ForEach-Object { $_ | ConvertFrom-Json } |
        Where-Object { $_.event_type -eq "alert" })
    "$fase -> $($alertas.Count) alertas"
    $alertas | Group-Object { $_.alert.signature_id } | Select-Object Name, Count
}
```


## 5. Resultados y cómo interpretarlos

| Fase | Consultas / nombres únicos | Longitud máxima | Consultas/s | Alertas EVE |
|---|---:|---:|---:|---:|
| Base | 24 / 4 | 16 | 3,91 | 0 |
| Túnel | 80 / 80 | 121 | 3,55 | 82 |
| Ráfaga legítima | 60 / 60 | 17 | 16,61 | 1 |

El túnel es más lento que ambos controles según la tasa media del resumen. En el archivo EVE del túnel hay 80 coincidencias del patrón de etiqueta `1002002` y 2 de tamaño `1002001`. La ráfaga dispara `1002003` por frecuencia. Explique por qué una consulta puede corresponder a varias firmas y por qué las alertas y consultas pertenecen a conteos distintos.

## 6. Problemas frecuentes

| Síntoma | Qué comprobar |
|---|---|
| El conteo es aproximadamente el doble | Incluyó respuestas. Agregue `dns.flags.response == 0`. |
| La ráfaga también da alerta | Revise el SID. La firma de frecuencia admite falsos positivos en tráfico legítimo. |
| Una consulta TXT corta aparece en la base | TXT tiene usos válidos. Compare estructura, longitud y variedad de nombres. |
| PowerShell muestra nombres de consulta cortados | Use `Select-Object -First 1` sobre la salida o abra el valor completo en el árbol de Wireshark. |

## 7. Preguntas del profesor

- **¿Qué diferencia mejor las muestras?** La longitud y estructura de los nombres junto con tipo, cadencia y variedad.
- **¿Qué puede parecer un túnel sin serlo?** Identificadores de CDN, telemetría o nombres generados por aplicaciones legítimas.
- **¿La entropía prueba cifrado?** Mide diversidad de caracteres. El contexto y el contenido justifican inferencias adicionales.
- **¿Cómo reducir falsos positivos?** Calibrar por dominio y origen y correlacionar con los registros del resolver.
- **¿Qué defendería en producción?** Uso de resolvers administrados, registro de consultas y revisión de anomalías por activo.

## 8. Lista de verificación y cierre

- [ ] Abrir las tres PCAP y verificar que el filtro cuenta consultas.
- [ ] Mostrar 121 caracteres en el túnel y 17 como máximo en la ráfaga.
- [ ] Consultar los tres EVE y explicar la alerta de frecuencia.
- [ ] Tener la gráfica y el JSON archivados a mano. Cerrar las capturas cuando termine.

> «La ráfaga legítima consulta más rápido. En la muestra de túnel la hipótesis se apoya en nombres largos, variados y estructurados, junto con las alertas de contenido».

Fuente del informe. [Caso 2](../secciones/03-casos/02-dns-tunneling.tex)

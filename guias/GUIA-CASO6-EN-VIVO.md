# Guía paso a paso · Caso 6 · Reflexión y amplificación UDP

> Reconstruya desde evidencia archivada la diferencia entre cambiar el destinatario de una respuesta y aumentar el volumen que recibe. Compare DNS, NTP y SSDP.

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

La reflexión dirige respuestas de un servicio intermediario a la víctima. La amplificación se mide al comparar el volumen de respuestas con el de peticiones. El laboratorio dejó una captura de referencia, tres fases por protocolo y una vista de lo recibido por la víctima.

## 2. Qué necesita y dónde está la evidencia

Abra PowerShell en la raíz de `Taller2`. Para el análisis con interfaz gráfica use Wireshark y abra la PCAP desde **File → Open**. Los filtros de estas guías son de visualización, se pegan en la barra superior y se aplican con Enter. Si necesita adaptar la ruta de TShark, use la de su instalación.

```powershell
$tshark = "C:/Program Files/Wireshark/tshark.exe"
& $tshark -v | Select-Object -First 1
$originales = "Capturas PCAP/Originales"
```

Busque las PCAP `CU6_` en [Originales](../Capturas%20PCAP/Originales/). Use el [resumen JSON](../laboratorio/work/cu6_summary.json) y la [topología del reflector](../imagenes/Evidencias%20CU-6/01_topologia_lab.png). En la topología, el reflector es `172.28.50.53` y la víctima es `172.28.50.20`.


## 3. Ruta rápida para la exposición

1. Abra `CU6_02_dns_amplification.pcap`. Filtre `dns || ip.flags.mf == 1 || ip.frag_offset > 0` y muestre una petición y su respuesta fragmentada.
2. Enseñe [06_amplificacion.png](../imagenes/Evidencias%20CU-6/06_amplificacion.png) y explique cómo se calcula el factor.
3. Abra `CU6_05_victim_inbound.pcap`. Compare el destino de las respuestas con el sentido de las peticiones en la captura anterior.
4. Revise las alertas archivadas de DNS, NTP y SSDP.

## 4. Análisis manual paso a paso

### A. Revisar integridad y campos de red

```powershell
Get-ChildItem -LiteralPath $originales -Filter "CU6_*.pcap" | Get-FileHash -Algorithm SHA256
$dns = Join-Path $originales "CU6_02_dns_amplification.pcap"
$filtro = 'dns || ip.flags.mf == 1 || ip.frag_offset > 0'
& $tshark -r $dns -Y $filtro -T fields -e frame.number -e ip.src -e ip.dst -e ip.id -e ip.frag_offset -e frame.len | Select-Object -First 12
```

Compare las huellas con [02_hashes_sha256.png](../imagenes/Evidencias%20CU-6/02_hashes_sha256.png). Agrupe los fragmentos de una respuesta por direcciones e identificador IP dentro de su contexto temporal. Un mensaje puede contarse una vez a nivel DNS y ocupar varias tramas en la red.

### B. Contrastar las vistas

```powershell
$victima = Join-Path $originales "CU6_05_victim_inbound.pcap"
& $tshark -r $victima -q -z endpoints,ip
$json = Get-Content -Raw laboratorio/work/cu6_summary.json
$resumen = ($json -replace '""\s*:', '"sin_puerto":') | ConvertFrom-Json
$resumen | Select-Object fase, peticiones, respuestas_tramas, bytes_peticiones, bytes_respuestas, factor_amplificacion_bytes | Format-Table -AutoSize
```

Use `udp.port == 123` para revisar la fase NTP y `udp.port == 1900` para SSDP en sus archivos respectivos. En la vista de la víctima cuente también los fragmentos IP sin cabecera UDP visible. El comando renombra a `sin_puerto` la clave vacía que registra esos fragmentos en el JSON, para poder leerlo en PowerShell. En la captura DNS, `ip.src` en la petición es la dirección declarada en el encabezado. La atribución del origen real se sustenta al correlacionar las vistas y la topología.

### Consultar los registros archivados de Suricata

Cada línea de `eve.json` contiene un objeto JSON. `event_type` separa las alertas de los registros de flujo y otros eventos. `alert.signature_id` (SID) identifica la regla. Estos registros quedaron guardados en `laboratorio/work/` y se pueden leer desde Windows.

```powershell
$root = "laboratorio/work/suricata_final"
foreach ($fase in "cu6_base", "cu6_dns", "cu6_ntp", "cu6_ssdp") {
    $alertas = @(Get-Content -LiteralPath "$root/$fase/eve.json" |
        ForEach-Object { $_ | ConvertFrom-Json } |
        Where-Object { $_.event_type -eq "alert" })
    "$fase -> $($alertas.Count) alertas"
    $alertas | Group-Object { $_.alert.signature_id } | Select-Object Name, Count
}
```


## 5. Resultados y cómo interpretarlos

| Fase | Peticiones | Tramas de respuesta | Bytes de petición → respuesta | Factor por bytes |
|---|---:|---:|---|---:|
| Línea base | 12 | 15 | 956 → 2.388 | 2,5× |
| DNS | 120 | 240 | 8.760 → 303.720 | 34,7× |
| NTP | 40 | 40 | 3.760 → 19.280 | 5,1× |
| SSDP | 40 | 160 | 5.440 → 56.320 | 10,4× |

Para DNS, `303720 / 8760 ≈ 34,7`. La víctima recibió 440 tramas y 379.320 bytes en 11,698 s en la captura de entrada. NTP muestra amplificación en bytes con igual número de peticiones y respuestas. En el EVE de DNS hay 6 alertas `1006001` y 2 de frecuencia DNS `1002003`. NTP dio 40 de `1006002` y SSDP 2 de `1006003`.

## 6. Problemas frecuentes

| Síntoma | Qué comprobar |
|---|---|
| La suma en DNS queda corta | Incluya fragmentos que no presentan otro encabezado UDP y mida en `frame.len`. |
| Muchos paquetes tienen puerto de origen vacío | Revise fragmentación IP. Los fragmentos posteriores heredan el contexto del datagrama. |
| La fase DNS muestra ocho alertas pero solo seis de amplificación | Agrupe por SID. Dos son de la regla de frecuencia de consultas. |
| El factor de tramas difiere del factor por bytes | Compruebe qué unidad presenta cada columna. |

## 7. Preguntas del profesor

- **¿Qué distingue reflexión y amplificación?** El destino de la respuesta explica la reflexión. La razón entre volúmenes explica la amplificación.
- **¿Cuál es el factor más alto observado?** DNS, con 34,7× en bytes.
- **¿Por qué fragmentación no implica más mensajes DNS?** Cada datagrama puede repartirse en varias tramas.
- **¿Qué medidas aplican al reflector?** Limitar el alcance de los servicios, desactivar funciones innecesarias y controlar tasas de respuesta.
- **¿Qué hace el filtrado contra suplantación?** Restringe el origen permitido en el borde y reduce peticiones con origen falsificado.

## 8. Lista de verificación y cierre

- [ ] Revisar la fase base, una respuesta fragmentada y la vista de la víctima.
- [ ] Mostrar numerador, denominador y unidad del factor DNS.
- [ ] Explicar por qué EVE debe agruparse por SID.
- [ ] Dejar abiertos el resumen y las gráficas como respaldo hasta terminar la exposición.

> «La dirección de las respuestas explica la reflexión. El cociente de bytes demuestra cuánto se amplificó el volumen en cada fase».

Fuente del informe. [Caso 6](../secciones/03-casos/06-udp-reflexion.tex)

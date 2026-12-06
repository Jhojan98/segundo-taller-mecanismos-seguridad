# Guía paso a paso · Caso 5 · TCP RST y cierre de sesiones

> Demuestre cómo se investiga un cierre abrupto y cómo se documenta un resultado de cero coincidencias. En la captura del informe ambos flujos terminan con FIN/ACK.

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

FIN anuncia el cierre ordenado de una dirección del flujo. RST interrumpe la sesión o rechaza un segmento cuando el estado TCP lo requiere. Para evaluar un RST se examinan el momento, el emisor, los puertos, el estado del flujo y los registros de aplicación o firewall.

## 2. Qué necesita y dónde está la evidencia

Abra PowerShell en la raíz de `Taller2`. Para el análisis con interfaz gráfica use Wireshark y abra la PCAP desde **File → Open**. Los filtros de estas guías son de visualización, se pegan en la barra superior y se aplican con Enter. Si necesita adaptar la ruta de TShark, use la de su instalación.

```powershell
$tshark = "C:/Program Files/Wireshark/tshark.exe"
& $tshark -v | Select-Object -First 1
$originales = "Capturas PCAP/Originales"
```

Use [200722_tcp_anon.pcapng](../Capturas%20PCAP/Originales/200722_tcp_anon.pcapng). El [Caso 1](GUIA-CASO1-EN-VIVO.md) usa el mismo archivo para estudiar la apertura. Para la defensa tenga disponibles [02_paquetes_rst.png](../imagenes/Evidencias%20CU-5/02_paquetes_rst.png) y [04_distribucion_temporal_rst.png](../imagenes/Evidencias%20CU-5/04_distribucion_temporal_rst.png).


## 3. Ruta rápida para la exposición

1. Aplique `tcp.flags.reset == 1` y muestre el contador de paquetes mostrados en Wireshark. Debe marcar **0**.
2. Aplique `tcp.flags.fin == 1`. Muestre los FIN en ambos sentidos de las dos conversaciones.
3. Aplique `tcp.stream == 1`. Desplácese al final y señale FIN, ACK, FIN y ACK en contexto. El primer FIN lo envía el servidor en ese flujo.
4. Aclare que el resultado cubre los dos flujos observados durante el intervalo de la captura.

## 4. Análisis manual paso a paso

### A. Verificar identidad y guardar el conteo

```powershell
$pcap = Join-Path $originales "200722_tcp_anon.pcapng"
Get-FileHash -LiteralPath $pcap -Algorithm SHA256
$rst = & $tshark -r $pcap -Y 'tcp.flags.reset == 1' -T fields -e frame.number
if ($LASTEXITCODE -ne 0) { throw "TShark no pudo leer la captura." }
"RST: $(@($rst | Where-Object { $_ }).Count)"
```

Compare el hash con [01_hash_original.png](../imagenes/Evidencias%20CU-5/01_hash_original.png). Revisar el código de salida permite distinguir un conteo de cero de un error de lectura.

### B. Identificar quién inicia cada cierre

```powershell
& $tshark -r $pcap -Y 'tcp.flags.fin == 1' -T fields -e frame.number -e tcp.stream -e ip.src -e tcp.srcport -e tcp.dstport -e tcp.flags
& $tshark -r $pcap -Y 'tcp.stream == 1' -T fields -e frame.number -e frame.time_relative -e tcp.seq -e tcp.ack -e tcp.flags | Select-Object -Last 8
```

Seleccione un FIN y expanda **Transmission Control Protocol**. Observe los flags y números de secuencia y confirmación. En la lista completa, FIN y ACK pueden compartir una trama. Use **Statistics → I/O Graphs** con series `tcp`, `tcp.flags.fin == 1` y `tcp.flags.reset == 1` para ubicar los cierres.

### C. Qué habría que corroborar si sí apareciera un RST

Identifique el flujo y verifique si el RST llegó tras un SYN o durante una sesión establecida. Compare la hora con los registros de la aplicación y del firewall. Si hay dos puntos de captura, contraste si el segmento se ve a ambos lados. Documente qué evidencia respalda cada hipótesis y qué datos faltan.

## 5. Resultados y cómo interpretarlos

| Flujo | Puerto de cliente | Tramas con FIN | Primer FIN | RST |
|---|---:|---|---|---:|
| 0 | 7875 | 6 y 7 | Cliente | 0 |
| 1 | 7876 | 32 y 34 | Servidor | 0 |

Los cierres se observan en ambos sentidos. El campo `tcp.stream` es un índice asignado por Wireshark dentro de este archivo. Para comparar evidencia entre herramientas, registre también direcciones, puertos y hora.

## 6. Problemas frecuentes

| Síntoma | Qué comprobar |
|---|---|
| No aparecen paquetes y parece que la PCAP está vacía | Quite el filtro y confirme que vuelve el tráfico. Después aplique otra vez el filtro RST. |
| El gráfico de RST queda vacío | Es el resultado esperado. Añada la serie de FIN para tener una referencia visual. |
| El FIN aparece con ACK | Abra los flags. Un segmento puede confirmar datos y anunciar su cierre en la misma trama. |
| Se está leyendo una captura del Caso 8 | Verifique el nombre y hash. En aquella evidencia sí hay respuestas RST a puertos cerrados. |

## 7. Preguntas del profesor

- **¿Por qué habría un RST legítimo?** Un puerto cerrado o una aplicación que aborta una conexión pueden provocarlo.
- **¿Cuándo sospecharía una interrupción anómala?** Si resets repetidos en sesiones establecidas coinciden con fallos de aplicación o con diferencias entre puntos de captura.
- **¿Qué prueba un FIN?** La intención de cerrar ese sentido. Para reconstruir la terminación busque el FIN del otro extremo y los ACK.
- **¿TLS impide que haya RST?** TLS protege datos de aplicación. El control de la conexión sigue en TCP.
- **¿Puede concluir que esa red jamás sufrió resets?** El conteo solo cubre los flujos y el intervalo capturados.

## 8. Lista de verificación y cierre

- [ ] Mostrar el contador de cero con la captura correcta abierta.
- [ ] Señalar los FIN de los dos flujos y explicar el sentido de cada cierre.
- [ ] Tener abierta la gráfica archivada como respaldo. Cerrar Wireshark al terminar.

> «Encontré cero RST y pude seguir el cierre ordenado de los dos flujos mediante FIN y ACK. La conclusión se limita a esta captura».

Fuente del informe. [Caso 5](../secciones/03-casos/05-tcp-resets.tex)

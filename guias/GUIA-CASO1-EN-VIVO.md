# Guía paso a paso · Caso 1 · SYN Flood y establecimiento TCP

> Reconstruya en directo dos conexiones TCP a partir de la captura del informe. La evidencia muestra dos handshakes completos y tráfico de aplicación.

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

TCP abre una conexión con SYN → SYN/ACK → ACK. El servidor puede mantener la solicitud pendiente hasta que llegue el tercer paso. Una inundación SYN sostenida puede presionar esa cola. En esta muestra puede seguir cada inicio hasta su confirmación y comprobar la transferencia posterior.

## 2. Qué necesita y dónde está la evidencia

Abra PowerShell en la raíz de `Taller2`. Para el análisis con interfaz gráfica use Wireshark y abra la PCAP desde **File → Open**. Los filtros de estas guías son de visualización, se pegan en la barra superior y se aplican con Enter. Si necesita adaptar la ruta de TShark, use la de su instalación.

```powershell
$tshark = "C:/Program Files/Wireshark/tshark.exe"
& $tshark -v | Select-Object -First 1
$originales = "Capturas PCAP/Originales"
```

La captura es [200722_tcp_anon.pcapng](../Capturas%20PCAP/Originales/200722_tcp_anon.pcapng). El cliente es `192.168.200.135`; el servidor es `192.168.200.21:2000`. Comparten captura con el [Caso 5](GUIA-CASO5-EN-VIVO.md), que examina los cierres. Tenga a mano [la captura del handshake](../imagenes/Evidencias%20CU-1/04_handshake_TCP.png) y [la tabla de conversaciones](../imagenes/Evidencias%20CU-1/05_statics_tcp.png).


## 3. Ruta rápida para la exposición

1. Abra la PCAP y filtre `tcp.flags.syn == 1 && tcp.flags.ack == 0`. Señale las tramas **1 y 9**.
2. Cambie el filtro a `tcp.flags.syn == 1 && tcp.flags.ack == 1`. Señale las tramas **2 y 10** y los puertos invertidos.
3. En la trama 2 haga clic derecho y seleccione **Follow → TCP Stream**. Cierre la ventana de contenido y vuelva a la lista de paquetes. Se conserva el filtro de flujo para mostrar el tercer ACK.
4. Use **Statistics → Conversations → TCP** tras quitar el filtro. Explique las dos conexiones independientes.

## 4. Análisis manual paso a paso

### A. Comprobar la integridad

```powershell
$pcap = Join-Path $originales "200722_tcp_anon.pcapng"
Get-FileHash -LiteralPath $pcap -Algorithm SHA256
```

Compare con [01_hash_original.png](../imagenes/Evidencias%20CU-1/01_hash_original.png). El hash ayuda a reconocer esta versión del archivo. La procedencia se conserva registrando de dónde salió.

### B. Contar inicios y examinar cada flujo

```powershell
$inicio = 'tcp.flags.syn == 1 && tcp.flags.ack == 0'
$respuesta = 'tcp.flags.syn == 1 && tcp.flags.ack == 1'
foreach ($filtro in $inicio, $respuesta) {
    & $tshark -r $pcap -Y $filtro -T fields -e frame.number -e ip.src -e tcp.srcport -e ip.dst -e tcp.dstport -e tcp.stream
}
& $tshark -r $pcap -Y 'tcp.stream == 0' -T fields -e frame.number -e tcp.flags -e tcp.seq -e tcp.ack -e tcp.len
& $tshark -r $pcap -q -z conv,tcp
```

En la tabla del flujo, confirme que el ACK del cliente sigue al SYN/ACK y que su valor reconoce el SYN del servidor. Las tramas posteriores con `tcp.len > 0` muestran transferencia. Repita con `tcp.stream == 1` para el otro puerto de cliente.

### C. Separar el pico de tráfico de los inicios

En **Statistics → I/O Graphs**, mantenga una serie para `tcp` y cree otra para los SYN de inicio. Use intervalos de un segundo. Ubique el comienzo de la segunda conexión cerca del segundo 9. El conteo de toda la serie TCP incluye datos, confirmaciones y cierres. La serie SYN mide solo intentos de inicio.

## 5. Resultados y cómo interpretarlos

| Flujo | Cliente → servidor | Tramas SYN / SYN-ACK | Duración aproximada |
|---|---|---|---:|
| 0 | `:7875 → :2000` | 1 / 2 | 2,74 s |
| 1 | `:7876 → :2000` | 9 / 10 | 18,63 s |

La razón global de SYN a SYN/ACK es 2/2. La comprobación decisiva es el emparejamiento por flujo y el tercer paso. En producción también interesan la tasa por ventana, la cola de pendientes y el impacto sobre la disponibilidad. Para mostrar estados del equipo actual puede usar `Get-NetTCPConnection`. Es una observación del host al momento de consultar.

## 6. Problemas frecuentes

| Síntoma | Qué comprobar |
|---|---|
| La tabla muestra una sola conexión | Quite el filtro de flujo y revise si la ventana de conversaciones limita los resultados al filtro actual. |
| Aparecen cuatro coincidencias con el filtro SYN | Agregue `tcp.flags.ack == 0` para contar los inicios. |
| Los números de secuencia empiezan en cero | Wireshark muestra números relativos por defecto. Compare dentro de cada flujo. |
| El gráfico sube y parece indicar un ataque | Compare la serie TCP total con la de SYN nuevos y muestre los ACK posteriores. |

## 7. Preguntas del profesor

- **¿Qué mide el SYN backlog?** Solicitudes de conexión aún pendientes de completar en el servidor.
- **¿Por qué hay que ver el tercer ACK?** Un SYN/ACK solo confirma que el servidor respondió. El ACK siguiente completa el intercambio observado.
- **¿Qué puede producir un pico legítimo?** Usuarios simultáneos, arranque coordinado de clientes o reintentos tras una caída.
- **¿Qué defensa limita el costo de las conexiones pendientes?** SYN cookies y controles de tasa ajustados a la línea base del servicio.
- **¿Qué queda fuera del hallazgo?** El estado histórico de la cola del servidor y el tráfico fuera del intervalo de captura.

## 8. Lista de verificación y cierre

- [ ] Mostrar el hash y abrir la PCAP correcta.
- [ ] Señalar dos inicios, dos respuestas y el ACK final en cada flujo.
- [ ] Comparar el pico TCP con la serie de SYN.
- [ ] Mostrar la evidencia archivada si Wireshark falla y cerrar la captura al terminar.

> «Reconstruí dos handshakes completos. El pico coincide con tráfico legítimo de los flujos observados, y la muestra carece de indicadores de un SYN Flood activo».

Fuente del informe. [Caso 1](../secciones/03-casos/01-syn-flood.tex)

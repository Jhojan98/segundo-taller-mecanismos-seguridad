# Guía paso a paso · Caso 10 · XMPP, STARTTLS, certificados y cifrado

> Siga la negociación TLS, compare los certificados del laboratorio y muestre el alcance del cifrado de transporte con capturas y registros archivados.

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

XMPP negocia STARTTLS sobre un flujo que inicialmente transporta XML. Tras completar el handshake TLS, el observador de red ve tráfico cifrado. La validación del certificado autentica al servidor a partir de la cadena y la identidad esperada. El cifrado de transporte cubre el tramo cliente-servidor y el servidor puede seguir leyendo y archivando mensajes si la aplicación no usa cifrado de extremo a extremo.

## 2. Qué necesita y dónde está la evidencia

Abra PowerShell en la raíz de `Taller2`. Para el análisis con interfaz gráfica use Wireshark y abra la PCAP desde **File → Open**. Los filtros de estas guías son de visualización, se pegan en la barra superior y se aplican con Enter. Si necesita adaptar la ruta de TShark, use la de su instalación.

```powershell
$tshark = "C:/Program Files/Wireshark/tshark.exe"
& $tshark -v | Select-Object -First 1
$originales = "Capturas PCAP/Originales"
```

La [topología](../imagenes/Evidencias%20CU-10/01_topologia_lab.png) compara Prosody en `172.28.50.30:5222` y `172.28.50.31:5222` dentro de la red Docker. Use `CU10_05_xmpp_plaintext.pcap` como contraste en claro, `CU10_03_xmpp_message.pcap` para una sesión de mensaje con TLS y `CU10_01`/`CU10_02` para la negociación de los perfiles. Las PCAP HTTPS 07 y 08 son comparaciones auxiliares de certificados en TLS 1.2.


## 3. Ruta rápida para la exposición

1. Muestre [03_starttls_handshake.png](../imagenes/Evidencias%20CU-10/03_starttls_handshake.png) y señale la transición de XML a TLS.
2. Compare [04_certificado_vencido.png](../imagenes/Evidencias%20CU-10/04_certificado_vencido.png) con [05_certificado_valido.png](../imagenes/Evidencias%20CU-10/05_certificado_valido.png). Hable de cadena, vigencia, identidad y resultado de verificación.
3. Abra la figura [06_cifrado_vs_claro.png](../imagenes/Evidencias%20CU-10/06_cifrado_vs_claro.png). En la muestra sin TLS es visible el contenido de aplicación. En la sesión cifrada aparecen registros TLS.
4. Abra [08_mam_servidor.png](../imagenes/Evidencias%20CU-10/08_mam_servidor.png) para explicar qué pudo archivar el servidor. Muestre el resultado archivado de validación frente al intermediario.

## 4. Análisis manual paso a paso

### A. Verificar entradas y localizar negociación

```powershell
Get-ChildItem -LiteralPath $originales -Filter "CU10_*.pcap" | Get-FileHash -Algorithm SHA256
$mensaje = Join-Path $originales "CU10_03_xmpp_message.pcap"
& $tshark -r $mensaje -Y 'tcp.port == 5222 && tls.handshake' -T fields -e frame.number -e ip.src -e tls.handshake.type | Select-Object -First 12
```

Compare los hashes con [02_hashes_sha256.png](../imagenes/Evidencias%20CU-10/02_hashes_sha256.png). En Wireshark siga las tramas en orden. Los tipos de handshake 1 y 2 son Client Hello y Server Hello. Si el disector no reconoce TLS después de STARTTLS, abra la evidencia archivada de handshake y contraste las marcas y el orden.

### B. Inspeccionar la prueba archivada de confianza

```powershell
$work = "laboratorio/work"
Select-String -Path "$work/case10_insecure_sclient.txt","$work/case10_secure_sclient.txt" -Pattern 'subject=','issuer=','Verify return code'
Select-String -Path "$work/case10_tls_versions.txt" -Pattern '^=====','alert number 70','^New,'
```

Compare el certificado autofirmado y vencido con el firmado por la CA local. Revise el nombre esperado además del resultado de la cadena. En las pruebas, los dos perfiles negociaron TLS 1.2 y 1.3 y rechazaron 1.0 y 1.1. La presencia de una línea `Protocol` por sí sola se interpreta junto con el cifrado negociado y las alertas de protocolo.

### C. Verificación directa del perfil endurecido

Si el laboratorio ya está arriba, este comando comprueba el handshake del servidor endurecido y verifica cadena y nombre. Ejecútelo desde PowerShell.

```powershell
docker exec lab-analyst sh -c 'timeout 12 openssl s_client -connect 172.28.50.31:5222 -starttls xmpp -name lab.local -servername lab.local -CAfile /certs/ca.crt -verify_hostname lab.local -verify_return_error </dev/null'
```

`-name` indica el dominio en el diálogo STARTTLS de XMPP. `-servername` fija SNI. `-verify_hostname` solicita la comprobación de identidad y `-verify_return_error` hace fallar la verificación si detecta un error. Busque `Verify return code: 0 (ok)` y una versión negociada. Si los contenedores están apagados, use los dos resultados archivados del paso anterior.

### D. Comparar tres puntos de observación

| Evidencia | Punto de observación | Qué demuestra |
|---|---|---|
| [Contraste de la sesión en claro](../imagenes/Evidencias%20CU-10/06_cifrado_vs_claro.png) | Captura de red | El texto de aplicación es legible en la condición sin TLS. |
| `CU10_03_xmpp_message.pcap` | Captura de red | El tramo de la sesión con TLS contiene registros cifrados de aplicación. |
| [Registro MAM](../imagenes/Evidencias%20CU-10/08_mam_servidor.png) | Extremo servidor | La aplicación en el servidor pudo archivar el mensaje. |
| [Evidencia de validación con intermediario](../imagenes/Evidencias%20CU-10/09_mitm_validacion.png) | Cliente y verificación de confianza | El ensayo documenta aceptación sin validación estricta y rechazo al exigir confianza. |

SASL PLAIN usa una representación Base64 para transportar campos. Durante la exposición basta con indicar que la evidencia de prueba muestra exposición de autenticación sin TLS.

### Consultar los registros archivados de Suricata

Cada línea de `eve.json` contiene un objeto JSON. `event_type` separa las alertas de los registros de flujo y otros eventos. `alert.signature_id` (SID) identifica la regla. Estos registros quedaron guardados en `laboratorio/work/` y se pueden leer desde Windows.

```powershell
$root = "laboratorio/work/suricata_final"
foreach ($fase in "cu10_tls12_insecure", "cu10_tls12_secure") {
    $alertas = @(Get-Content -LiteralPath "$root/$fase/eve.json" |
        ForEach-Object { $_ | ConvertFrom-Json } |
        Where-Object { $_.event_type -eq "alert" })
    "$fase -> $($alertas.Count) alertas"
    $alertas | Group-Object { $_.alert.signature_id } | Select-Object Name, Count
}
```


## 5. Resultados y cómo interpretarlos

| Comprobación | Perfil débil | Perfil endurecido |
|---|---|---|
| Certificado en logs XMPP | Autofirmado, vencido | Cadena de la CA local validada en la prueba |
| Versiones en la prueba | TLS 1.2 y 1.3 | TLS 1.2 y 1.3 |
| Conexión con autenticación en claro | Evidencia en la sesión de prueba sin TLS | Configurado para exigir cifrado de cliente |
| SID `1001002` en HTTPS TLS 1.2 auxiliar | 1 alerta | 0 alertas |

La firma `1001002` coincide por el sujeto `CN=localhost` del certificado de prueba. Para decidir si un certificado merece confianza se necesitan validaciones de cadena, vigencia e identidad. TLS 1.3 cifra buena parte del handshake tras Server Hello, de modo que la visibilidad del certificado cambia en una captura pasiva.

## 6. Problemas frecuentes

| Síntoma | Qué comprobar |
|---|---|
| Error de Docker o de conexión | Compruebe si `lab-analyst` y `lab-xmpp-secure` están activos. Use los logs archivados si la demo queda offline. |
| `s_client` establece una sesión aunque informa error | Revise el código de verificación y use `-verify_return_error` en la prueba directa. |
| `Cipher is (NONE)` en 1.0 o 1.1 | La negociación falló. Consulte la alerta de versión del mismo bloque. |
| No se ve el certificado en la PCAP del mensaje | Compruebe la versión negociada y use los logs o las PCAP auxiliares TLS 1.2. |
| La firma no se dispara en el perfil endurecido | La regla espera el sujeto del certificado de prueba débil. |

## 7. Preguntas del profesor

- **¿Qué aporta STARTTLS?** Eleva una conexión de aplicación existente a un canal protegido.
- **¿Qué verifica la CA local?** La cadena de confianza en la PKI del laboratorio. El cliente también debe verificar el nombre y aceptar un certificado vigente.
- **¿Por qué MAM puede guardar el cuerpo?** El servidor es un extremo TLS y procesa el mensaje una vez recibido.
- **¿Qué protege el cifrado de extremo a extremo?** El contenido se cifra entre los clientes finales, de modo que el servidor carece de las claves para leerlo.
- **¿Por qué comparar versiones y certificados por separado?** Ambos perfiles negociaron versiones modernas. La verificación y la política de autenticación explican las diferencias observadas.

## 8. Lista de verificación y cierre

- [ ] Mostrar la transición STARTTLS y las dos evidencias de certificado.
- [ ] Distinguir el tramo de transporte del almacenamiento MAM.
- [ ] Explicar por qué el SID auxiliar se interpreta junto con otras pruebas.
- [ ] Tener los logs archivados a mano. Cerrar las ventanas al terminar.

> «Verifiqué dos propiedades distintas del canal: que cifra el tráfico y que autentica la identidad esperada. El registro MAM demuestra por qué aún importa el cifrado de extremo a extremo».

Fuente del informe. [Caso 10](../secciones/03-casos/10-xmpp-tls.tex)

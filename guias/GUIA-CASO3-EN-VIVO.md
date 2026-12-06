# Guía paso a paso · Caso 3 · Servicios heredados y exposición local

> Haga un inventario en directo del equipo Windows y confróntelo con las seis evidencias del informe. Puede mostrar puertos, procesos, cuentas de servicio y registros con comandos de consulta.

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

Un puerto en escucha pertenece a un proceso y está vinculado a una o más interfaces. Su alcance depende también del firewall y del camino de red. El informe registró servicios nativos y encontró el puerto 139 asociado al PID 4 en interfaces específicas. La prueba IPv6 de bucle local del informe tuvo resultados distintos según el puerto.

## 2. Qué necesita y dónde está la evidencia

Use PowerShell en Windows. La consulta del registro **Security** puede requerir una consola con permisos de lectura de seguridad. Las [seis imágenes del Caso 3](../imagenes/Evidencias%20CU-3/) conservan los resultados del equipo original. El inventario en directo refleja los procesos, adaptadores y políticas del equipo actual.

| Evidencia del informe | Qué consultar |
|---|---|
| [01_puertos_escucha.png](../imagenes/Evidencias%20CU-3/01_puertos_escucha.png) | Dirección, puerto y PID de sockets en escucha |
| [02_servicios_sistema.png](../imagenes/Evidencias%20CU-3/02_servicios_sistema.png) | Lista y estado de servicios |
| [03_identificacion_servicios.png](../imagenes/Evidencias%20CU-3/03_identificacion_servicios.png) | Correlación de servicio y proceso |
| [04_comprobacion_exposicion.png](../imagenes/Evidencias%20CU-3/04_comprobacion_exposicion.png) | Conectividad al bucle local IPv6 |
| [05_eventos_autenticacion.png](../imagenes/Evidencias%20CU-3/05_eventos_autenticacion.png) | Eventos 4625 en el ámbito consultado |
| [06_cuentas_privilegios.png](../imagenes/Evidencias%20CU-3/06_cuentas_privilegios.png) | Cuenta configurada para ejecutar cada servicio |

## 3. Ruta rápida para la exposición

1. Ejecute `Get-NetTCPConnection -State Listen`. Elija una fila con un proceso identificable.
2. Recorra dirección local → PID → servicio → cuenta. Señale si la dirección es de bucle local o pertenece a una interfaz.
3. Compruebe ese puerto en bucle local cuando el vínculo de escucha lo permita.
4. Consulte los 4625 de un intervalo acotado y explique si hubo coincidencias o falta de permisos.

## 4. Análisis manual paso a paso

### A. Inventario de sockets y adaptadores

```powershell
$escuchas = Get-NetTCPConnection -State Listen
$escuchas | Sort-Object LocalPort, LocalAddress | Select-Object LocalAddress, LocalPort, OwningProcess | Format-Table
Get-NetIPAddress | Select-Object InterfaceAlias, AddressFamily, IPAddress
```

`127.0.0.1` y `::1` son bucle local. `0.0.0.0` denota escucha en el conjunto de interfaces IPv4 y `::` es el comodín IPv6. Una dirección concreta limita el vínculo a la interfaz correspondiente. Para UDP use `Get-NetUDPEndpoint`, que lista endpoints sin estado TCP de escucha.

### B. Relacionar PID y cuenta

```powershell
$servicios = Get-CimInstance Win32_Service -Filter "State = 'Running'"
$elegida = $escuchas | Where-Object { $_.OwningProcess -in $servicios.ProcessId } | Select-Object -First 1
if ($null -ne $elegida) {
    $elegida | Select-Object LocalAddress, LocalPort, OwningProcess
    Get-Process -Id $elegida.OwningProcess
    $servicios | Where-Object ProcessId -eq $elegida.OwningProcess | Select-Object Name, DisplayName, StartName, ProcessId
}
```

Un mismo PID puede hospedar varios servicios. Explique por qué el cruce acota el responsable y cuándo hace falta revisar configuración del servicio. Examine `StartName` para evaluar si el privilegio asignado corresponde a su función.

### C. Consultar alcance local y eventos

```powershell
Test-NetConnection -ComputerName ::1 -Port 139 -InformationLevel Detailed
Get-NetFirewallProfile | Select-Object Name, Enabled, DefaultInboundAction
$desde = (Get-Date).AddHours(-24)
Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4625; StartTime = $desde } -MaxEvents 10 |
    Select-Object TimeCreated, Id, ProviderName
```

Use el puerto 139 para repetir la comprobación local del informe. Para la fila que eligió, utilice el número de esa fila y el bucle local de la familia apropiada. Esta prueba valida el alcance desde el propio equipo. Al proyectar la consulta de seguridad, muestre hora e ID y mantenga los campos de identidad fuera de la vista.

## 5. Resultados y cómo interpretarlos

| Observación | Interpretación defendible |
|---|---|
| 139 asociado al PID 4 en interfaces específicas del informe | Se observó escucha local. Su accesibilidad externa exige corroboración de política y alcance. |
| El 139 falló desde `::1` en el informe | La prueba cubre IPv6 de bucle local en ese momento. |
| Varios servicios con `LocalSystem` | Conviene revisar las necesidades de privilegio y el impacto de un compromiso. |
| La consulta 4625 no encontró coincidencias | La observación se limita al registro, política de auditoría, intervalo y filtro consultados. |
| Puerto tradicional de HTTP o FTP | Es una pista. La identificación de protocolo o versión requiere evidencia adicional. |

## 6. Problemas frecuentes

| Síntoma | Qué comprobar |
|---|---|
| `Access is denied` en `Get-WinEvent` | Use una sesión con permiso de lectura o muestre la evidencia archivada. |
| El PID desaparece al consultarlo | Repita la consulta de sockets. El proceso pudo terminar entre ambos comandos. |
| `TcpTestSucceeded : False` aunque hay escucha | Revise familia IPv4/IPv6, dirección de vínculo, puerto y política local. |
| El inventario en vivo difiere del informe | Anote equipo y hora. Use las imágenes para citar el resultado histórico. |
| Un PID devuelve varios servicios | Revise la configuración y el ejecutable antes de atribuir el puerto a uno. |

## 7. Preguntas del profesor

- **¿Escucha y accesibilidad significan lo mismo?** Escucha es un estado local. La accesibilidad se comprueba desde una ruta y un origen específicos.
- **¿Qué prioriza para remediar?** Servicio innecesario, alcance, criticidad, privilegio y tratamiento de datos.
- **¿Qué significa 4625?** Registro de un intento de inicio de sesión fallido cuando la auditoría lo registra.
- **¿Un servicio con `LocalSystem` se debe cambiar automáticamente?** Primero se verifican dependencias y permisos requeridos, luego se prueba una cuenta de menor alcance.
- **¿Puede afirmar que FTP en claro estaba presente?** La evidencia del host examinado identificó sockets y procesos. El informe dejó ese punto indeterminado.

## 8. Lista de verificación y cierre

- [ ] Mostrar el cruce de una dirección y puerto con PID, servicio y cuenta.
- [ ] Distinguir vínculo de escucha, prueba local y alcance de red.
- [ ] Delimitar el intervalo de la búsqueda de 4625 y el estado de permisos.
- [ ] Tener las seis capturas a mano. Finalizar la sesión administrativa si se abrió para la consulta.

> «Documenté el alcance de la escucha, los propietarios de los puertos y sus cuentas de ejecución. Con esa evidencia puedo priorizar qué configuración revisar».

Fuente del informe. [Caso 3](../secciones/03-casos/03-servicios-heredados.tex)

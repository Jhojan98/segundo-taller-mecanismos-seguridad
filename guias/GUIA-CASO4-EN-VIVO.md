# Guía paso a paso · Caso 4 · Detección de anomalías con Isolation Forest

> Recalcule las métricas desde tres capturas archivadas. Compare una línea base de tres sigmas con Isolation Forest, incluida la ráfaga legítima que produce falsos positivos.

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

El detector resume la telemetría TCP en ventanas de un segundo. Tres sigmas señala una ventana cuando alguna característica estandarizada se aleja más de tres desviaciones de la media. Isolation Forest asigna una mayor puntuación de anomalía a las observaciones que se aíslan con menos particiones.

## 2. Qué necesita y dónde está la evidencia

Abra PowerShell en la raíz de `Taller2`. Para el análisis con interfaz gráfica use Wireshark y abra la PCAP desde **File → Open**. Los filtros de estas guías son de visualización, se pegan en la barra superior y se aplican con Enter. Si necesita adaptar la ruta de TShark, use la de su instalación.

```powershell
$tshark = "C:/Program Files/Wireshark/tshark.exe"
& $tshark -v | Select-Object -First 1
$originales = "Capturas PCAP/Originales"
```

Para recalcular necesita Python y las bibliotecas de [requirements-ml.txt](../laboratorio/scripts/requirements-ml.txt). El [archivo de métricas archivado](../laboratorio/work/cu4/metricas.json), su [CSV de características](../laboratorio/work/cu4/features.csv) y sus [gráficas](../laboratorio/work/cu4/) sirven como respaldo. Las tres PCAP empiezan por `CU4_`.


## 3. Ruta rápida para la exposición

1. Abra `features.csv` y muestre una ventana etiquetada `benigno`, `flash_crowd` o `ataque` y sus características.
2. Abra [03_scores_iforest.png](../imagenes/Evidencias%20CU-4/03_scores_iforest.png) y señale el umbral calibrado. Muestre el solapamiento entre ventanas benignas y la ráfaga legítima.
3. Abra [04_matrices_confusion.png](../imagenes/Evidencias%20CU-4/04_matrices_confusion.png) y compare 21 frente a 6 falsos positivos.
4. Muestre la tasa específica de error en la ráfaga: 100 % y 66,7 %.

## 4. Análisis manual paso a paso

### A. Preparar el entorno y verificar las entradas

```powershell
Get-ChildItem -LiteralPath $originales -Filter "CU4_*.pcap" | Get-FileHash -Algorithm SHA256
$env:Path = "$(Split-Path -Parent $tshark);$env:Path"
$python = "python"
& $python -c "import numpy, pandas, sklearn, matplotlib"
```

Compare las huellas con [01_hashes_sha256.png](../imagenes/Evidencias%20CU-4/01_hashes_sha256.png). Si faltan las bibliotecas, puede prepararlas antes de la exposición en un entorno virtual mediante `python -m venv .venv-cu4` y `.venv-cu4/Scripts/python.exe -m pip install -r laboratorio/scripts/requirements-ml.txt`. Asigne a `$python` la ruta de ese ejecutable o use `$python = "python"` si las bibliotecas ya están instaladas.

### B. Ejecutar el modelo sobre las PCAP

```powershell
$benigno = Join-Path $originales "CU4_01_benign.pcap"
$rafaga = Join-Path $originales "CU4_02_flash_crowd.pcap"
$muestra = Join-Path $originales "CU4_03_synflood_attack.pcap"
$salida = "laboratorio/work/montar/CU04_RECALCULO"
& $python laboratorio/scripts/analyze_cu4.py --benign $benigno --flash $rafaga --attack $muestra --window 1 --out $salida
Get-Content -Raw "$salida/metricas.json"
Import-Csv "$salida/features.csv" | Group-Object split, kind | Format-Table Name, Count -AutoSize
```

El analizador lee archivos con TShark, agrupa tráfico TCP por ventana y aproxima tasa de conexiones, bytes por flujo, duración, razones de flags, relación SYN/SYN-ACK y orígenes únicos. Ajusta el escalador y el modelo con ventanas benignas de entrenamiento. Calibra en validación benigna el percentil 99 del puntaje. La evaluación agrega ventanas benignas reservadas, ráfaga legítima y muestra de ataque. El script excluye flujos que cruzan fronteras entre particiones benignas.

### C. Ubicar la evidencia que responde cada pregunta

| Archivo | Qué explica |
|---|---|
| `features.csv` | Atributos, etiqueta y partición por ventana |
| `metricas.json` | Prueba completa y falso positivo por tipo benigno |
| `scores.png` | Distribución de puntuaciones con umbral |
| `confusion.png` | Aciertos y errores en el punto de decisión |
| `pr_curve.png` | Precisión y exhaustividad al variar el umbral |

La variante `--demo` construye filas sintéticas en memoria. Úsela para ilustrar el pipeline y cite las cifras del informe con las PCAP. La evidencia de la [alerta Suricata](../imagenes/Evidencias%20CU-4/07_suricata_syn.png) procede de una regla de tasa SYN al servidor web, con lógica distinta del modelo.

## 5. Resultados y cómo interpretarlos

| Método | VP | FP | FN | VN | Precisión | F1 | FP en ráfaga |
|---|---:|---:|---:|---:|---:|---:|---:|
| Tres sigmas | 90 | 21 | 0 | 252 | 0,8108 | 0,8955 | 100 % |
| Isolation Forest | 90 | 6 | 0 | 267 | 0,9375 | 0,9677 | 66,7 % |

Ambos recuperaron 90/90 positivos en la muestra. Isolation Forest redujo los falsos positivos globales y todavía marcó dos de cada tres ventanas de la ráfaga legítima. El valor `pr_auc` del script se calcula como *average precision*. Puede valer 1 en la muestra aunque el punto de decisión elegido tenga falsos positivos. La prevalencia positiva fue 90/363, aproximadamente 24,8 %.

## 6. Problemas frecuentes

| Síntoma | Qué comprobar |
|---|---|
| `ModuleNotFoundError` | Confirme que ejecuta el mismo Python en que instaló las bibliotecas. |
| Python no encuentra `tshark` | Añada su carpeta al PATH de la sesión antes de ejecutar el script. |
| Las métricas difieren de las archivadas | Confirme PCAP, ventana y versiones de dependencias. Compare el conteo por partición y categoría. |
| No aparece una ventana de tiempo sin tráfico | El agregador crea filas a partir de las ventanas presentes en la captura. |

## 7. Preguntas del profesor

- **¿Por qué conservar el flash crowd?** Prueba si el detector confunde concurrencia legítima con ataque.
- **¿Por qué separar temporalmente el benigno?** Evita calibrar con el conjunto de prueba y reduce el riesgo de compartir evidencia de un flujo entre particiones.
- **¿Qué representa un falso negativo?** Una ventana de ataque etiquetada que quedó por debajo del umbral.
- **¿Qué haría para revisar si mejora en producción?** Etiquetaría tráfico representativo de distintos horarios y activos y mediría errores con las prevalencias operativas.
- **¿Qué relación tiene con el Caso 9?** Allí se trata la marca de anomalía como una entrada con la que enriquecer el puntaje.

## 8. Lista de verificación y cierre

- [ ] Confirmar las tres entradas y ejecutar o abrir los resultados archivados.
- [ ] Mostrar separación entrenamiento, validación y prueba.
- [ ] Comparar matrices y el falso positivo de la ráfaga.
- [ ] Guardar las salidas en `CU04_RECALCULO` si necesita citarlas. Cerrar los visores al terminar.

> «El modelo redujo los falsos positivos de 21 a 6 en la muestra. La ráfaga legítima sigue siendo el control que más cuesta distinguir en el umbral elegido».

Fuente del informe. [Caso 4](../secciones/03-casos/04-anomalias-ml.tex)

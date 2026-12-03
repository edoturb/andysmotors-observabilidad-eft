# Cost Explorer: configuración equivalente

> **Actualización EFT (diciembre de 2026):** en la sesión de la EFT la página de inicio de *Administración de facturación y costos*
> sí abrió y mostró el resumen de costos (`../../evidencias/estaticas/40-billing-resumen-costos.png`). El texto de abajo es de la EP4, donde
> el acceso estaba restringido; se conserva como configuración de referencia para una cuenta de producción.

AWS Academy Learner Lab **deshabilita la consola de Billing y Cost Explorer**
para las cuentas de estudiante (restricción documentada explícitamente en el
enunciado de la EP4). Esta sección documenta la configuración que se usaría
en una **cuenta real** para aislar el gasto de observabilidad de AndysMotors,
como pide la sección 5 del informe.

## Evidencia de la restricción en Learner Lab

Captura a incluir en el informe: la consola de **Billing and Cost Management**
mostrando el mensaje de acceso restringido / la opción deshabilitada para el
rol del estudiante (o, si la cuenta ni siquiera muestra el enlace, un
screenshot del panel principal de AWS Academy donde no aparece "Billing"
entre los servicios accesibles).

## Configuración que se usaría en una cuenta real

| Parámetro de Cost Explorer | Valor propuesto | Por qué |
|---|---|---|
| **Granularidad** | Diaria (no mensual) | Permite correlacionar un pico de costo con un cambio puntual (por ejemplo, un despliegue que subió la frecuencia de métricas) |
| **Agrupar por (Group by)** | Etiqueta `CentroDeCostos` (dimensión principal), luego `Plataforma` | Responde directamente la pregunta de la gerencia: "qué parte corresponde a observabilidad" (`CC-OBSERVABILIDAD`) vs. al resto del negocio |
| **Filtro de servicio** | `Amazon CloudWatch` únicamente | Aísla el costo de la telemetría del resto del gasto de AndysMotors (EC2, RDS, etc.) |
| **Filtro de etiqueta** | `Proyecto = andys-motors` | Excluye cualquier otro proyecto que comparta la cuenta |
| **Tipo de gráfico** | Barras apiladas por `CentroDeCostos`, con una línea de tendencia de 7 días | Para distinguir un costo puntual de una tendencia sostenida (que es justamente el síntoma que reportó la gerencia de Finanzas) |
| **Informe guardado (Saved report)** | `AndysMotors - Costo de Observabilidad` | Para que la revisión mensual (ver sección 8.3 del informe) sea un informe reutilizable, no una consulta manual cada vez |
| **Cost Allocation Tags requeridas** | `Entorno`, `Responsable`, `CentroDeCostos`, `Proyecto`, `Plataforma` (activadas según `../tagging/tag-policy.json`, sección C) | Sin activarlas, Cost Explorer no puede agrupar por ninguna de ellas |

## Qué reemplaza esto en el Learner Lab

Como no hay Cost Explorer, el "costo observado" de esta auditoría se
construye con **AWS/Usage + Metric Math** (ver `metric-math-costo.md`), que
sí está disponible en cualquier cuenta, incluida la del laboratorio. La
diferencia conceptual: Metric Math aquí aproxima el costo de **una sola
dimensión** (las llamadas a `PutMetricData`), mientras que Cost Explorer en
una cuenta real agregaría **todas** las dimensiones de costo de CloudWatch
(métricas, logs, dashboards, alarmas) ya facturadas, por etiqueta.

## Por qué Metric Math y Cost Explorer son complementarios, no sustitutos

Resumen de `4.2.1_PPT_AWS_Cost_Explorer` (material oficial de la unidad,
EA4/ACT4.2), relevante para la sección 1 (Introducción y Estado del Arte)
del informe:

- **Latencia de facturación (24-48 h).** Cost Explorer refleja el gasto real
  con un retraso de uno a dos días: es una herramienta **forense/retroactiva**
  ("qué pasó"), no de defensa en tiempo real. Por eso la auditoría de esta
  EP4 usa dos mecanismos distintos y complementarios:
  - **CloudWatch (Metric Math + alarma de presupuesto):** defensa **en
    tiempo real** — detecta un desvío de costo en el mismo período de 5
    minutos en que ocurre (ver `../alarma-presupuesto/`).
  - **Cost Explorer (equivalente documentado en esta página):** análisis
    **forense/mensual** — confirma, agrupado por etiqueta, dónde terminó
    cayendo ese gasto una vez facturado.
- **Usage Type como granularidad mínima.** Dentro de un mismo servicio (por
  ejemplo CloudWatch), Cost Explorer permite filtrar por el *Usage Type*
  específico (p. ej. aislar únicamente el uso de `PutMetricData` del resto
  de las llamadas a la API). Esto es exactamente lo que hace el metric
  `AWS/Usage` + dimensión `Resource=PutMetricData` usado en
  `metric-math-costo.md`: es el mismo nivel de granularidad, solo que
  disponible en tiempo real en lugar de con latencia de facturación.
- **El "No Tagged" como señal de gobernanza fallida.** Un bucket de costo
  "sin etiquetar" en Cost Explorer no es solo un problema de prolijidad: es
  la evidencia de que la Tag Policy/SCP propuesta en
  `../tagging/tag-policy.json` **no se está aplicando preventivamente**. Por
  eso la sección 2 de este trabajo no se limita a auditar con el CLI
  (`auditar-tags.sh`), sino que propone el control preventivo (SCP) que
  evita que aparezca ese bucket en primer lugar.
- **Recomendaciones de optimización de Cost Explorer (Savings Plans /
  Reserved Instances) no aplican a este caso.** Esas recomendaciones son
  para cargas de cómputo (EC2) con patrones de uso 24/7 predecibles; el
  objeto de esta auditoría es el costo de **telemetría** (CloudWatch), cuyo
  ahorro no viene de comprometer capacidad reservada sino de corregir
  cardinalidad, frecuencia y retención (Hallazgos 1-3, `hallazgos.md`).
- **El ciclo FinOps ("bucle infinito") como marco conceptual del informe.**
  El PPT cierra con el ciclo *diseñar → monitorear (CloudWatch) → revisar
  tendencias (Cost Explorer) → optimizar → repetir*, con la meta de que el
  costo de infraestructura crezca **lineal o menos que lineal** respecto a
  los ingresos ("escalabilidad elástica"). Esta auditoría instancia ese
  ciclo completo: Hallazgos (diagnóstico) → Escenario B (diseño optimizado)
  → alarma de presupuesto (monitoreo continuo) → proceso FinOps mensual
  (sección 8.3 del informe, revisión recurrente).

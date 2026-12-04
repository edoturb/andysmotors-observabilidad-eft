# AndysMotors · Plan de mejora de observabilidad

**Informe Técnico Ejecutivo** · Evaluación Final Transversal · ADY1103 Monitoreo y Observabilidad
Estudiante: Eduardo Urbina M. · Docente: Patricio Sánchez · Diciembre de 2026
Repositorio: <https://github.com/edoturb/andysmotors-observabilidad-eft>

---

## Declaración de uso de Inteligencia Artificial

Se declara que **sí** se utilizó IA.

- **Herramienta:** Claude (Anthropic), modalidad conversacional.
- **Propósito (lo más relevante):**
  1. **Grafana y Prometheus:** apoyo en la configuración comentada de Prometheus, las consultas PromQL y el generador de los tres dashboards.
  2. **AWS:** apoyo en los scripts de CloudWatch (logs, filtros métricos, alarma y SNS, dashboard unificado) y en el etiquetado y la auditoría de tags.

  El despliegue en AWS Academy, la ejecución de la simulación, las capturas y la validación de las cifras las realicé yo.
- **Prompts utilizados (resumidos y reformulados):**
  1. «Analiza la pauta de la EFT y el post-mortem del docente, y propón un plan de trabajo que cubra cada indicador en orden.»
  2. «Genera la configuración comentada de Prometheus y el generador de los tres dashboards de Grafana (Infraestructura, Negocio, Costos y Pérdidas), con unidades y umbrales alineados a los SLO del post-mortem.»
  3. «Escribe los scripts de CloudWatch que conviertan los logs JSON del incidente en métricas personalizadas, con una alarma, notificación por SNS y un dashboard unificado.»
  4. «Calcula la proyección financiera (costo anual de observabilidad frente a pérdidas evitables) con los datos del post-mortem y verifica que el informe cubra la pauta.»

---

## Índice
1. [Introducción](#1-introducción)
2. [Planteamiento del problema](#2-planteamiento-del-problema)
3. [Objetivos de la observabilidad](#3-objetivos-de-la-observabilidad)
4. [Desarrollo de la solución](#4-desarrollo-de-la-solución)
5. [Conclusiones](#5-conclusiones)
6. [Estructura del repositorio](#6-estructura-del-repositorio)
7. [Cómo reproducir](#7-cómo-reproducir)
8. [Bibliografía](#8-bibliografía)

---

## 1. Introducción

**AndysMotors** comercializa vehículos nuevos y usados de forma presencial en cinco sucursales (Santiago Centro,
Providencia, Maipú, Viña del Mar y Concepción). Su sitio web no vende: permite consultar y **agendar una visita**; la venta
se cierra en el CRM y se cobra en Pagos, que usa un proveedor externo. Por eso las fallas más costosas son las
**silenciosas**: la web responde bien pero la visita no queda registrada.

Este informe responde al encargo de la Gerencia de Tecnología tras el **incidente INC-2026-1114** («Sábado de agendas
fantasma»): implementar un plan de observabilidad que habría detectado el problema en minutos y no en horas. Se desarrolla
en el rol de **Ingeniero de Observabilidad e Infraestructura** y continúa las evaluaciones anteriores:

| Hito | Aporte | Se reutiliza aquí |
|---|---|---|
| EP1 | SLI, SLO, SLA y presupuesto de error | Se contrasta con los niveles del post-mortem (§2.3) |
| EP2 | Prometheus + Grafana con Terraform | `infra/`, `observabilidad/prometheus/` |
| EP3 | Logs en CloudWatch, filtros métricos, alarma y SNS | `finops/cloudwatch/` |
| EP4 | Auditoría FinOps: etiquetas, costos | `finops/` |

---

## 2. Planteamiento del problema

### 2.1 Qué pasó (post-mortem INC-2026-1114)
El sábado 14 de noviembre de 2026, durante la Feria de Usados Certificados, cuatro fallas se encadenaron sin que ninguna
alerta se disparara. Documento completo: [`docs/POST-MORTEM-docente.md`](docs/POST-MORTEM-docente.md).

| Hora (Chile) | Falla | Efecto |
|---|---|---|
| 10:12 | **Agenda silenciosa**: la v2.3.0 responde `201` sin guardar | 486 agendamientos confirmados al cliente y no guardados |
| 11:05 | **BD lenta**: reporte de Marketing sin índice en la BD primaria | +300 a 900 ms en todas las plataformas |
| 11:40 | **Gateway lento**: el proveedor de pagos pasa de ~250 ms a 3–8 s | Pagos lentos |
| 12:10 | **CRM huérfano**: se desactiva la vinculación cliente–oportunidad | 163 oportunidades sin cliente |
| 12:30 | **Gateway rechaza ~45 %** (lo normal es 4 %) | 229 de 412 pagos fallidos |
| 13:20 | **Detección por un reclamo de la sucursal Maipú**, no por una alerta | **MTTD 3 h 08 min**, 0 alertas automáticas |

**Causa raíz:** la observabilidad se había diseñado desde la infraestructura (CPU, health checks) y no desde los resultados
del negocio. La CPU máxima fue 46 % y todos los `/health` respondían `200` mientras el agendamiento fallaba al 100 %.
Las señales existían (métricas de negocio y logs JSON) pero nadie las recolectaba.

### 2.2 Comportamiento anómalo simulado
El script del docente [`scripts/simular_incidente.py`](scripts/simular_incidente.py) reproduce esa línea de tiempo con el
reloj acelerado **×12** (la jornada de 09:00 a 15:10 dura ~31 min). La ejecución del estudiante quedó registrada en la
bitácora [`evidencias/bitacora/bitacora_incidente_20261203-033655.csv`](evidencias/bitacora/bitacora_incidente_20261203-033655.csv)
(horas en UTC; Chile = UTC−3, por lo que 03:36:55 UTC son las 00:36:55 en Chile).

| Hora incidente | Hora real UTC | Evento | Efecto o acción |
|---|---|---|---|
| 09:00 | 03:36:55 | Abren sucursales | Inicio de la simulación |
| **10:12** | **03:42:56** | **`agenda_silenciosa` ON** | **Inicio de la falla crítica:** la Agenda 2.3.0 responde `201` sin guardar |
| 10:30 | 03:44:26 | Correo masivo de la campaña | Sube el tráfico (+9 req/s) |
| 11:05 | 03:47:20 | `db_lenta` ON | Reporte de Marketing sin índice degrada la base de datos |
| 11:40 | 03:50:16 | `gateway_lento` ON | El proveedor externo de pagos se satura |
| 12:10 | 03:52:45 | `crm_huerfano` ON | Las oportunidades se crean sin cliente asociado |
| 12:30 | 03:54:25 | `gateway_rechazos` ON | El antifraude del proveedor rechaza ~45 % de los pagos |
| 13:20 | 03:58:36 | Detección humana (sucursal Maipú) | Reclamo de clientes sin agenda: MTTD de 3 h 08 min en tiempo del incidente |
| 13:35 | 03:59:51 | Se declara Nivel 1 | Se abre la sala de crisis |
| 13:50 | 04:01:05 | `db_lenta` OFF | Mitigación: se cancela el reporte de Marketing |
| 14:05 | 04:02:20 | `gateway_lento` OFF | Mitigación: el proveedor redistribuye su carga |
| 14:20 | 04:03:35 | `gateway_rechazos` OFF | Mitigación: el proveedor ajusta su regla antifraude |
| 14:35 | 04:04:50 | `crm_huerfano` OFF | Mitigación: se reactiva la vinculación del CRM |
| 14:50 | 04:06:06 | `agenda_silenciosa` OFF | Mitigación: *rollback* de la Agenda a la versión 2.2.4 |
| 15:10 | 04:07:46 | Cierre del incidente | Fin de la simulación |

> **Escala.** El generador de tráfico produce pocas peticiones por segundo, por lo que los volúmenes de la simulación
> son menores que los del post-mortem. **El patrón es el mismo.** Las cifras del post-mortem se usan para la proyección
> financiera (§4.5) y las de la simulación para demostrar que los dashboards y la alarma detectan cada falla.

### 2.3 Acuerdos e indicadores de nivel de servicio afectados
Niveles corporativos del post-mortem (§2.3) contrastados con los de la EP1 del estudiante:

| Indicador | SLO post-mortem | SLA post-mortem | SLO que definí en la EP1 | Resultado del incidente (post-mortem §4.4) | ¿Afectado? |
|---|---|---|---|---|---|
| Disponibilidad técnica | ≥ 99,5 % | ≥ 99,0 % | 99,5 % | 98,6 % global; **Pagos 85,9 %** | **Sí, incumplido** |
| Latencia p95 | ≤ 2 s | ≤ 3 s | 95 % de peticiones < 500 ms | Web 1,9 s (al límite); **Pagos 7,4 s** | **Sí en Pagos, incumplido** |
| Éxito de negocio (agendamientos) | ≥ 99 % | ≥ 98 % | 98 % | **0 %** entre 10:12 y 14:50 | **Sí, incumplido** |

En la simulación se midió una latencia p95 de **~9,5 s** en Pagos y gateway (consulta 1, §4.1), la misma magnitud
que el 7,4 s del post-mortem. Para esta evaluación se adoptan los niveles del post-mortem (más holgados en latencia y más
exigentes en éxito de negocio: 99 % frente a mi 98 %), porque son los que la gerencia comprometió con el negocio. El presupuesto de error mensual de los tres SLO se
consumió **en un solo día**.

### 2.4 Impacto económico
Valores del post-mortem (§4.3). Es la base de la proyección financiera (§4.5) y del dashboard *Costos y Pérdidas*.

| Concepto | CLP |
|---|---:|
| Agendamientos perdidos definitivamente (272 × 279.720) | 76.083.840 |
| Oportunidades nunca recontactadas (65 × 186.480) | 12.121.200 |
| Reservas perdidas por pagos fallidos (47 × 1.132.200) | 53.213.400 |
| Costos operativos (sala de crisis, call center, compensaciones) | 13.425.000 |
| **Impacto directo total** (≈ USD 162.993) | **154.843.440** |

Sin contar el daño reputacional (38 reseñas de una estrella en 48 h).

---

## 3. Objetivos de la observabilidad

**Objetivo general:** detectar de forma temprana, explicar y contener fallas de infraestructura y de negocio en las
plataformas de AndysMotors, y justificar su costo frente a las pérdidas que evita.

**Objetivos específicos** (cada uno se verifica con una evidencia):

| # | Objetivo | Meta medible | Sección |
|---|---|---|---|
| 1 | Medir la **infraestructura** con Prometheus, exporters y PromQL | 11 targets *UP*; 5 consultas ejecutadas | §4.1 |
| 2 | Convertir los **logs** del incidente en **métricas de negocio** | 4 métricas personalizadas desde un solo Log Group | §4.2 |
| 3 | **Alertar** a soporte antes de que lo note el cliente | Detección ≪ 188 min (MTTD real) | §4.3 |
| 4 | Gobernar el costo con **etiquetas** | 100 % de recursos conformes | §4.4 |
| 5 | **Proyectar** costo vs. pérdidas evitadas | Retorno calculado con datos del post-mortem | §4.5 |
| 6 | Mostrar los **tres dashboards** reaccionando al incidente | Evidencia en video | §4.6 |

---

## 4. Desarrollo de la solución

### Arquitectura integral

```
                         ┌────────────── EC2 app (t3.medium) ───────────────┐
 Generador de tráfico ──►│ HAProxy(borde) ► web · stock · agenda · crm · pagos│
 + simular_incidente.py  │ gateway-externo · PostgreSQL · node-exporter       │
                         │ logs JSON  /var/log/andysmotors/<servicio>.log     │
                         └───────┬──────────────────────────┬─────────────────┘
                       métricas  │ /metrics :8081-8086      │ CloudWatch Agent
                                 ▼                          ▼
              ┌──── EC2 monitoreo (t3.medium) ───┐   CloudWatch Logs  /andysmotors/plataformas
              │ Prometheus ► Grafana (3 paneles) │          │ filtros métricos (4)
              └──────────────────────────────────┘          ▼
                                                   Métricas AndysMotors/…  ► Alarma ► SNS ► correo
                                                          │
                                                   Dashboard unificado (Logs Insights + métricas + alarma)
```

Infraestructura como código con Terraform ([`infra/`](infra/)): topología compacta (app + borde) más una tercera instancia
de monitoreo, todas `t3.medium`.

| Tipo de monitoreo | Herramienta | Pregunta que responde | Dashboard |
|---|---|---|---|
| **Infraestructura** | Prometheus + node-exporter + Grafana | ¿Tiene el servidor recursos? | Infraestructura |
| **Aplicación / negocio** | Logs → CloudWatch → filtros métricos; métricas `/metrics` | ¿Ocurre lo que el negocio espera? | Negocio |
| **Costos** | Parámetros del post-mortem + costo de la plataforma | ¿Cuánto cuesta observar y cuánto cuesta no hacerlo? | Costos y Pérdidas |

**La correlación de los tres es el argumento central.** Durante la simulación la CPU máxima fue **~12 %**
(captura 24) y aun así la brecha de agendamientos llegó a ~350 por ventana de 5 min (captura 23): solo la métrica de negocio
y el log lo revelaron.

### 4.1 Métricas de infraestructura
- Targets: `:8081–8086` (plataformas y gateway), `:8404` (HAProxy), `:9100` (node-exporter, ambas instancias) y `:9187` (postgres-exporter) y el propio Prometheus: **11 targets en UP**. Las plataformas llevan la etiqueta `sistema="andys-motors"`.
- Configuración **comentada línea a línea** (scrape, retención y evaluación): [`observabilidad/prometheus/prometheus.yml`](observabilidad/prometheus/prometheus.yml). Reglas propuestas: [`alertas.yml`](observabilidad/prometheus/alertas.yml) (no activas en el laboratorio; la alarma operativa es la de CloudWatch, §4.3). Exporters: [`exporters-y-contenedores.md`](observabilidad/prometheus/exporters-y-contenedores.md).
- Consultas PromQL con su justificación y evidencia: [`observabilidad/promql/consultas.md`](observabilidad/promql/consultas.md).

![Targets de Prometheus en UP](evidencias/estaticas/01-prometheus-targets.png)

| # | Consulta (resumen) | Evidencia |
|---|---|---|
| 1 | p95 de latencia por plataforma | [20](evidencias/estaticas/20-promql-1-latencia-p95.png) |
| 2 | p95 por dependencia externa (`destino`) | [21](evidencias/estaticas/21-promql-2-dependencias.png) |
| 3 | Errores 5xx por segundo por plataforma | [22](evidencias/estaticas/22-promql-3-errores-5xx.png) |
| 4 | Brecha agendamientos solicitados − confirmados | [23](evidencias/estaticas/23-promql-4-brecha-agenda.png) |
| 5 | CPU por servidor | [24](evidencias/estaticas/24-promql-5-cpu.png) |

![Brecha de agendamientos (consulta 4)](evidencias/estaticas/23-promql-4-brecha-agenda.png)

### 4.2 Instrumentación y logs
1. Cada plataforma escribe **logs JSON** (`ts`, `nivel`, `servicio`, `mensaje`, `sucursal`, `request_id`) en `/var/log/andysmotors/`.
2. El **CloudWatch Agent** los envía al Log Group `/andysmotors/plataformas` (un stream por plataforma, retención 7 días).
3. Cuatro **filtros métricos** transforman mensajes del log en métricas personalizadas del espacio de nombres `AndysMotors`:

| Métrica | Patrón del log | Falla que revela |
|---|---|---|
| `AgendamientosDescartados` | `"agendamiento descartado sin persistir"` | Agenda silenciosa |
| `OportunidadesSinCliente` | `"oportunidad creada sin cliente asociado"` | CRM huérfano |
| `ErroresDependencias` | timeouts / errores de red / error del proveedor | Gateway lento y BD lenta |
| `PagosNoRegistrados` | `"el pago no se pudo registrar en la base de datos"` | Pagos |

Script: [`finops/cloudwatch/setup-cloudwatch.sh`](finops/cloudwatch/setup-cloudwatch.sh). Las **métricas de negocio de la
aplicación** (`agendamientos_*`, `oportunidades_*`, `pagos_total`, `monto_transado_clp_total`) las recolecta Prometheus.

![Filtros métricos](evidencias/estaticas/16-filtros-metricos.png)

**Dashboard unificado de CloudWatch** `AndysMotors-Incidente-Unificado` ([`crear-dashboard.sh`](finops/cloudwatch/crear-dashboard.sh)):
texto explicativo, estado de la alarma, gráfico de la métrica personalizada y tres widgets de Logs Insights.

![Dashboard unificado de CloudWatch](evidencias/estaticas/13-cloudwatch-dashboard-unificado.png)

### 4.3 Alarmas y notificaciones

**Alarma** `AndysMotors-AgendamientosDescartados`: métrica personalizada `AgendamientosDescartados`, estadístico *Sum*,
período 60 s, **umbral ≥ 3**, sin datos = *notBreaching*, acciones en *ALARM* y *OK* hacia el tópico SNS
`andysmotors-eft-alertas` con suscripción por correo.

**Trazabilidad completa (log → métrica → alarma → correo)**, con las horas de la bitácora:

| Paso | Qué ocurre | Hora (UTC) | Evidencia |
|---|---|---|---|
| 1 | La agenda empieza a descartar agendamientos y los registra en el log | 03:42:56 | bitácora |
| 2 | El filtro métrico incrementa `AgendamientosDescartados` | ~03:43 | [14c](evidencias/estaticas/14c-alarma-metrica-zoom.png) |
| 3 | La suma supera el umbral y la alarma pasa a *En alarma* | **03:44:44** | [14](evidencias/estaticas/14-alarma-grafico.png), [14b](evidencias/estaticas/14b-alarma-historial.png) |
| 4 | SNS envía el correo a soporte | 03:44:44 | [15](evidencias/estaticas/15-correo-sns-alarm.png) |
| 5 | Al corregirse la falla vuelve a *OK* y llega el segundo correo | tras 04:06:06 | [15b](evidencias/estaticas/15b-correo-sns-ok.png) |

> ### Tiempo de detección: **1 min 48 s** frente a **3 h 08 min**
> Falla a las 03:42:56, alarma a las 03:44:44 → **108 s**. El post-mortem tardó 188 min (MTTD real). La detección es
> **~104 veces más rápida** y antes de la primera queja de una sucursal, que en la bitácora ocurre a las 03:58:36 (13 min 52 s después de la alarma).

| Evidencia | |
|---|---|
| Suscripción SNS confirmada | [17](evidencias/estaticas/17-sns-suscripcion-confirmada.png) |
| Correo de alarma (ALARM) | [15](evidencias/estaticas/15-correo-sns-alarm.png) |
| Correo de recuperación (OK) | [15b](evidencias/estaticas/15b-correo-sns-ok.png) |

![Alarma en el gráfico](evidencias/estaticas/14-alarma-grafico.png)
![Correo SNS recibido](evidencias/estaticas/15-correo-sns-alarm.png)

**Justificación del umbral.** El éxito de negocio exigido es ≥ 99 % (SLA 98 %): una falla de agendamiento no tiene
nivel tolerable, porque cada visita descartada es un cliente que cree tener una cita. Se usa *Sum ≥ 3 en 60 s*
(tres descartes seguidos no son ruido) y *notBreaching* ante ausencia de datos para no alertar por falta de tráfico
(madrugada, mantenimiento 02:00–06:00).

**Propuesta de umbrales de alerta.** AndysMotors vende vehículos de alto valor y casi todo contacto con el cliente pasa por un
agendamiento. Por eso la tolerancia a fallas del negocio es baja en lo que toca al cliente (agenda, CRM y pagos) y más holgada
en lo que no se nota (uso de recursos). Cada umbral se deriva de los niveles del post-mortem (§2.3):

| Señal | Umbral amarillo (alerta) | Umbral rojo (crítico) | Fundamento |
|---|---|---|---|
| Disponibilidad técnica | < 99,5 % (SLO) | < 99,0 % (SLA) | Niveles comprometidos por la gerencia |
| Latencia p95 por plataforma | > 2 s (SLO) | > 3 s (SLA) | El cliente compara y agenda en línea; sobre 3 s se pierde la visita |
| Agendamientos guardados | < 99 % (SLO) | < 98 % (SLA) | Cada agendamiento perdido vale CLP 279.720 esperados |
| **Alarma CloudWatch** `AgendamientosDescartados` | **Suma ≥ 3 en 60 s** | — | La falla es silenciosa y no tiene nivel tolerable |
| Oportunidades con cliente asociado | < 99 % | < 98 % | Cada oportunidad sin cliente vale CLP 186.480 |
| Pagos rechazados o con error | > 8 % | > 20 % | Lo normal es 4 %; 8 % deja un margen de ruido de 4 puntos |
| CPU, memoria y disco por servidor | > 70 % | > 85 % | Margen antes de que afecte el SLO de latencia; en el incidente real la CPU máxima fue 46 % |
| Pérdida estimada por minuto | > CLP 50.000 | > CLP 200.000 | Escala que justifica escalar a la gerencia |

Los umbrales de los dashboards están en [`grafana/generar_dashboards.py`](grafana/generar_dashboards.py) y los de infraestructura de
Prometheus en [`alertas.yml`](observabilidad/prometheus/alertas.yml).

**Limitación y ajuste para producción.** El umbral está calibrado con el ritmo de la simulación (+9 req/s en campaña).
En el post-mortem la falla produce en promedio 486 ÷ 278 min ≈ 1,7 agendamientos descartados por minuto, que en campaña
sube a ~4. Con ese ritmo conviene **período de 300 s con umbral ≥ 3**: detección esperada de 2 a 6 min, que sigue
siendo ~30 veces mejor que 188 min. La medición de 1 min 48 s corresponde al laboratorio, no una promesa para producción.

### 4.4 Estrategia FinOps: etiquetado
Taxonomía obligatoria + clave propia, aplicada a todos los recursos del proyecto
([`taxonomia-etiquetas.md`](finops/tagging/taxonomia-etiquetas.md)):

| Clave | Valores usados |
|---|---|
| `Entorno` | `laboratorio` |
| `Responsable` | `edua.urbina@duocuc.cl` |
| `CentroDeCostos` | `CC-INFRAESTRUCTURA`, `CC-OBSERVABILIDAD`, `CC-OPERACIONES` |
| `Proyecto` | `andys-motors` |
| `Plataforma` | `multi-plataforma`, `borde`, `base-de-datos`, `observabilidad` |

Resultado de la auditoría con la API *Resource Groups Tagging* ([`auditar-tags.sh`](finops/tagging/auditar-tags.sh)):

| Momento | Recursos revisados | Cumplen | No cumplen | Archivo |
|---|---:|---:|---:|---|
| **Antes** (solo etiquetas de Terraform) | 48 | 7 | 41 | [`auditoria-tags.txt`](evidencias/finops/auditoria-tags.txt) |
| **Después** (`aplicar-tags.sh` + `completar-tags-red-y-discos.sh`) | 48 | **48** | **0** | [`auditoria-tags-final.txt`](evidencias/finops/auditoria-tags-final.txt) |

Los 41 incumplimientos eran reglas de grupos de seguridad, volúmenes y recursos de CloudWatch/SNS creados sin etiquetas.
Permite atribuir el costo de observabilidad (`CC-OBSERVABILIDAD`) por separado del de infraestructura y operaciones.
La política preventiva está en [`tag-policy.json`](finops/tagging/tag-policy.json).

![Instancias EC2 t3.medium](evidencias/estaticas/18-ec2-instancias-t3medium.png)

*Limitación:* las etiquetas están aplicadas y auditadas (48/48), pero **no se pudieron activar como *Cost Allocation Tags***.
La consola de facturación responde «Acceso denegado: las etiquetas de asignación de costos se administran en el nivel de la
cuenta de pagador» ([captura 41](evidencias/estaticas/41-billing-etiquetas-acceso-denegado.png)). Es una restricción de AWS Academy:
la cuenta del laboratorio es miembro de una organización y solo la cuenta de pagador puede activarlas. En una cuenta propia, o
desde la cuenta de administración, el paso es *Etiquetas de asignación de costos → seleccionar las cinco claves → Activar*;
el costo por centro de costos aparece en Cost Explorer unas 24 h después.

![Acceso denegado al activar etiquetas de asignación de costos](evidencias/estaticas/41-billing-etiquetas-acceso-denegado.png)

### 4.5 Proyección financiera y costo-beneficio
Detalle, supuestos y sensibilidad: [`finops/proyeccion-financiera.md`](finops/proyeccion-financiera.md). Resumen:

| Concepto | CLP |
|---|---:|
| Costo mensual de observabilidad (USD 41,84 × 950) | 39.753 |
| **Costo anual de observabilidad** | **477.033** |
| Pérdida directa real del incidente | 154.843.440 |
| **Pérdida evitable con detección en ~2 min y mitigación en 75 min** (modelo conservador) | **88.299.134** |
| **Retorno con un incidente al año** | **185 veces** |
| Agendamientos que hay que salvar para pagar todo el año | **1,7** |

La inversión anual equivale a menos de dos visitas perdidas. Aun con un incidente cada cuatro años el retorno es de 46 veces.
La mayor partida es la EC2 de monitoreo (73 %); si hay que recortar, se baja de tamaño o se cambia a servicios gestionados
sin tocar las alarmas. Cifras con precios de lista, no factura real.

**Contraste con el gasto real.** La consola de facturación del laboratorio muestra un costo acumulado del mes de **USD 0,11**,
un total previsto de USD 0,46 y un total del mes anterior de **USD 2,90** ([captura 40](evidencias/estaticas/40-billing-resumen-costos.png)).
Es coherente: el laboratorio se enciende solo durante las pruebas, mientras que la proyección de USD 41,84 mensuales supone
operación continua 24/7. Los datos de facturación pueden tardar hasta 24 h en reflejar el uso del día.

![Resumen de costos de la consola de facturación](evidencias/estaticas/40-billing-resumen-costos.png)

### 4.6 Evidencias dinámicas y requisitos de los dashboards

| Dashboard | Herramienta | Audiencia | Paneles (tipos) | Semáforo |
|---|---|---|---|---|
| **Infraestructura** | Grafana | Técnica | 12 paneles: gauge, bargauge, stat, tabla, serie temporal (CPU, memoria, disco y red, más tasa, errores y latencia p95 por plataforma) | Umbrales sobre el SLO de latencia (2 s) y de uso de recursos |
| **Negocio** | Grafana | Ejecutiva | 8 paneles: gauge, stat, torta, serie temporal | Verde/amarillo/rojo sobre el SLO de éxito (99 %) |
| **Costos y Pérdidas** | Grafana | Ejecutiva | 8 paneles: gauge, stat, torta, serie temporal | Verde/rojo según pérdida en CLP vs costo de observabilidad |

Cada panel lleva título, unidades en los ejes (`s`, `req/s`, `%`, `CLP`) y umbrales de color. Se generan con
[`grafana/generar_dashboards.py`](grafana/generar_dashboards.py) y se cargan con [`cargar-dashboards.sh`](grafana/cargar-dashboards.sh);
los JSON están en [`grafana/dashboards/`](grafana/dashboards/). La fórmula de pérdida usa los valores esperados del
post-mortem: agenda `(solicitados − confirmados) × 279.720`, CRM `(creadas − vinculadas) × 186.480`, pagos
`máx(fallidos − 8 % del total, 0) × 22 % × 1.132.200`.

> Los paneles de **disco** y **red** se agregaron al dashboard de Infraestructura después de la simulación para cubrir AC-1
> por completo. Las capturas 10 y 30 a 32 muestran la versión anterior, de 10 paneles; el JSON del repositorio es la versión de 12.

**Evidencia estática en el pico del incidente**

![Infraestructura](evidencias/estaticas/10-grafana-infraestructura-pico.png)
![Negocio](evidencias/estaticas/11-grafana-negocio-pico.png)
![Costos y Pérdidas](evidencias/estaticas/12-grafana-costos-pico.png)

**Los tres dashboards antes, durante y después**

| Antes (calma) | Durante (incidente completo) | Después (fin de las fallas) |
|---|---|---|
| ![](evidencias/estaticas/30-grafana-3-dashboards-antes-calma.png) | ![](evidencias/estaticas/31-grafana-3-dashboards-incidente-completo.png) | ![](evidencias/estaticas/32-grafana-3-dashboards-fin-de-fallas.png) |

**Evidencia dinámica** (grabación de pantalla durante la simulación, con resúmenes editados de los dos videos largos):

| Video | Duración | Contenido |
|---|---|---|
| [`01-antes-calma.mp4`](evidencias/dinamicas/01-antes-calma.mp4) | 1 min | Tráfico normal, los tres dashboards en verde |
| [`02-durante-incidente.mp4`](evidencias/dinamicas/02-durante-incidente.mp4) | 1 min 9 s | Resumen del incidente: la pérdida estimada sube desde 0 CLP y la latencia p95 de Pagos pasa el SLO y llega a ~9,5 s |
| [`03-despues-recuperacion.mp4`](evidencias/dinamicas/03-despues-recuperacion.mp4) | 55 s | Resumen de la recuperación: alarma en estado *En alarma*, latencia de vuelta a ~470 ms y pérdida estabilizada |

> **Cómo se editaron.** Las grabaciones originales duraban 12 min 31 s (video 2) y 2 min 49 s (video 3). Se conservaron los tramos
> relevantes, se aceleraron los repetitivos (×2, ×10 o ×12, indicado en cada video con la marca «RESUMEN EDITADO») y se recortaron
> los tramos sin información. No se alteró ninguna cifra ni se montaron imágenes.
> Los dashboards de los videos y capturas muestran el costo mensual provisional de la plataforma, **CLP 33.411**; el valor definitivo
> calculado en la proyección financiera es **CLP 39.753** y es el que usa el JSON del repositorio.

---|---|
| [`01-antes-calma.mp4`](evidencias/dinamicas/01-antes-calma.mp4) | Tráfico normal, los tres dashboards en verde |
| [`02-durante-incidente.mp4`](evidencias/dinamicas/02-durante-incidente.mp4) | Las fallas entran una a una; la alarma se dispara |
| [`03-despues-recuperacion.mp4`](evidencias/dinamicas/03-despues-recuperacion.mp4) | Rollback y regreso a la normalidad |

---

## 5. Conclusiones

1. **La observabilidad implementada habría detectado el problema en minutos.** La alarma sobre `AgendamientosDescartados` se
   disparó **108 s** después de la falla; la sucursal Maipú tardó **13 min 52 s más**, y el post-mortem real tardó **188 min**.
   Con ~2 min de detección y 75 min de mitigación se evitaban unos **CLP 88,3 millones** (57 % de la pérdida directa).
2. **La infraestructura sola no basta.** En la simulación la CPU no superó **~12 %** y los servidores estaban sanos mientras
   la brecha de agendamientos llegaba a ~350 por ventana de 5 min. Solo las métricas y los logs de negocio muestran el daño;
   la correlación de los tres dashboards es lo que permite entender y priorizar.
3. **Arquitectura elegida.** Prometheus + Grafana aportan potencia de consulta (PromQL), portabilidad y paneles a medida
   para ejecutivos; CloudWatch aporta logs centralizados, filtros métricos y alarmas con SNS gestionados, sin operar un
   servidor de alertas. Cada una cubre lo que la otra hace peor, y su costo conjunto es pequeño frente al riesgo.
4. **Balance costo-beneficio.** Observar cuesta **CLP 477.033 al año**; no observar costó **CLP 154,8 millones en una tarde**
   (325 veces). Salvar 1,7 agendamientos paga el año.
5. **Límites y mejoras.**
   - El umbral de la alarma se calibró con el ritmo de la simulación; en producción debe recalibrarse (§4.3).
   - Las reglas de `alertas.yml` no estaban activas por falta de Alertmanager; es la siguiente mejora.
   - Añadir una alarma de **ausencia de datos** y otra sobre `OportunidadesSinCliente` y `ErroresDependencias`.
   - Las cifras de costo son estimaciones con precios de lista; validar con Cost Explorer en una cuenta real.
   - Las acciones de proceso del post-mortem (AC-8 a AC-10: congelar despliegues en campañas, réplica de lectura, pruebas de persistencia) no son parte técnica de este encargo, pero son las que evitan la falla de raíz.

---

## 6. Estructura del repositorio
```
.
├── README.md                      # este informe técnico
├── infra/                         # Terraform (app + borde + monitoreo)
├── demo/                          # aplicación del caso y generador de tráfico
├── observabilidad/
│   ├── prometheus/                # prometheus.yml, alertas.yml, exporters (comentados)
│   └── promql/consultas.md        # 5 consultas PromQL con evidencia
├── grafana/                       # generador y JSON de los 3 dashboards
├── finops/
│   ├── cloudwatch/                # logs, filtros métricos, alarma, SNS, dashboard unificado
│   ├── tagging/                   # taxonomía, aplicación y auditoría de etiquetas
│   ├── costos/ · pricing-calculator/ · alarma-presupuesto/ · metrics/
│   └── proyeccion-financiera.md   # costo anual vs pérdidas evitables
├── scripts/simular_incidente.py   # simulador del docente
├── evidencias/
│   ├── estaticas/                 # capturas numeradas
│   ├── dinamicas/                 # videos
│   ├── bitacora/                  # CSV y logs de la simulación
│   └── finops/                    # auditorías de etiquetas
└── docs/                          # post-mortem del docente y guía de despliegue
```
> Nunca se versionan credenciales: `terraform.tfvars`, `*.pem` y `.aws-credentials` están en `.gitignore`.

## 7. Cómo reproducir
Pasos de despliegue y de la simulación: [`docs/GUIA-DESPLIEGUE-EFT.md`](docs/GUIA-DESPLIEGUE-EFT.md).
Resumen: `terraform apply` → `setup-monitoreo.sh` → `setup-cloudwatch.sh` → `cargar-dashboards.sh` →
`simular_incidente.py --velocidad 12` (en la EC2 de la aplicación).

---

### 7.1 Dónde se cubre cada punto del encargo

| Acción | Dónde se cubre |
|---|---|
| AC-1 Dashboard de Infraestructura | §4.6 · [`01-infraestructura.json`](grafana/dashboards/01-infraestructura.json) · capturas 10, 20–24 |
| AC-2 Dashboard de Negocio | §4.6 · [`02-negocio.json`](grafana/dashboards/02-negocio.json) · captura 11 |
| AC-3 Dashboard de Costos y Pérdidas | §4.5 y §4.6 · [`03-costos-perdidas.json`](grafana/dashboards/03-costos-perdidas.json) · captura 12 |
| AC-4 Logs en CloudWatch y dashboard unificado | §4.2 · captura 13 |
| AC-5 Alarma de negocio con SNS | §4.3 · capturas 14 a 17 |
| AC-6 Etiquetado FinOps | §4.4 · auditorías en `evidencias/finops/` |
| AC-7 Proyección financiera | §4.5 · [`proyeccion-financiera.md`](finops/proyeccion-financiera.md) |

AC-8 a AC-10 son de proceso y de desarrollo y quedan fuera del encargo técnico; se mencionan en las conclusiones.

---

## 8. Bibliografía
- Amazon Web Services. (s. f.). *Amazon CloudWatch pricing*. https://aws.amazon.com/cloudwatch/pricing/
- Amazon Web Services. (s. f.). *Amazon CloudWatch User Guide*. https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/WhatIsCloudWatch.html
- Amazon Web Services. (s. f.). *Amazon EC2 on-demand pricing*. https://aws.amazon.com/ec2/pricing/on-demand/
- Beyer, B., Jones, C., Petoff, J., & Murphy, N. R. (Eds.). (2016). *Site reliability engineering*. O'Reilly Media.
- Grafana Labs. (s. f.). *Grafana documentation*. https://grafana.com/docs/
- Prometheus Authors. (s. f.). *Prometheus documentation*. https://prometheus.io/docs/
- Sánchez, P. (2026). *ADY1103-Activities: post-mortem INC-2026-1114 y script de simulación* [Repositorio]. GitHub. https://github.com/asanchezo-duoc/ADY1103-Activities
- Duoc UC. (2026). *ADY1103 Monitoreo y Observabilidad: material de clases* [Presentaciones].

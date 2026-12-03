# Escenario B — Diseño optimizado (AWS Pricing Calculator)

Mismo procedimiento que `escenario-A.md`, con los parámetros optimizados.
**Cada optimización mantiene o mejora la detección de fallas** definida en la
EP1 (ver justificación por parámetro, abajo) — ningún cambio aquí reduce la
capacidad de detectar una falla en agenda, CRM o pagos.

## Parámetros optimizados y su justificación frente a los SLO/Error Budget de la EP1

| Parámetro | Escenario A | Escenario B | Justificación (no compromete los SLO de la EP1) |
|---|---|---|---|
| Dimensión de métricas | `InstanceId` (600 series) | `Plataforma` + `Sucursal` (27 series) | Los SLO de la EP1 se evalúan **por plataforma de negocio**, nunca "por servidor individual"; las instancias son intercambiables detrás del balanceador (ver `infra/security.tf` del repo: el tráfico llega por `ServerBorde`, no por instancia) |
| Frecuencia y envío | 10 s, 1 métrica/llamada | 60 s, batching (todas las métricas de una instancia en 1 llamada) | El SLO de latencia de la EP1 evalúa P95 en ventanas de 500 ms a nivel de petición HTTP, no de métrica; el SLO de disponibilidad se evalúa mensualmente. Ninguno exige resolución de 10 s. Los dashboards de EP2/EP3 ya refrescan cada 30-60 s |
| Nivel de logs | DEBUG | INFO | El escenario de falla `agenda_silenciosa` (EP3) se detectó con un log de nivel **info/warn** (`"agendamiento descartado sin persistir"`), no con una traza DEBUG; bajar a INFO no pierde la señal que ya demostró funcionar |
| Retención de logs | Nunca expira | 14 días | El Error Budget de la EP1 se evalúa en ventanas mensuales; 14 días cubre dos ciclos de revisión quincenal con margen, sin acumular costo indefinidamente. Para auditorías regulatorias de largo plazo se usa exportación a S3 (frío), no retención en CloudWatch Logs (ver `../../repo/EA3/Act3-3/README.md`, sección "Retención") |
| Dashboards | 8 | 3 | Se consolidan en los 2 ya construidos y validados en EP3 (`AndysMotors-Infraestructura`, `AndysMotors-Negocio`) + 1 nuevo de FinOps (este mismo, con el gráfico de costo); un dashboard por cada posible corte de datos no agrega información nueva si varios quedan sin uso real |
| Alarmas | 25 estándar + 5 alta resolución | 10 estándar, 0 alta resolución | "Monitoreo por excepción": 2 alarmas por plataforma (1 de negocio + 1 técnica) × 5 plataformas = 10, igual que el patrón ya validado en EP3 (`AndysMotors-Agenda-Silenciosa`, período de 5 min, sin necesidad de alta resolución) |

## Pasos en calculator.aws

Repetir el procedimiento de `escenario-A.md`, cambiando únicamente los
valores de la tabla:

| Campo | Valor Escenario B |
|---|---|
| Number of metrics | **27** |
| Number of requests | **1.296.000** / mes |
| Logs: Data ingested | **270 GB** / mes |
| Logs: Data archived / storage | **126 GB** (acotado por retención de 14 días, no crece) |
| Number of dashboards | **3** |
| Number of alarms (standard) | **10** |
| Number of alarms (high resolution) | **0** |

Guardar/compartir o exportar a PDF igual que el Escenario A, y adjuntar el
enlace/PDF junto al de A.

## Total esperado (orden de magnitud)

| Componente | Costo mensual aproximado |
|---|---|
| Métricas personalizadas | ≈ USD 5,10 |
| Solicitudes a la API | ≈ USD 2,96 |
| Ingesta de logs | ≈ USD 132,50 |
| Almacenamiento de logs (constante, 14 días) | ≈ USD 3,78 |
| Dashboards (3 − 3 gratis = 0) | USD 0,00 |
| Alarmas (10 − 10 gratis = 0) | USD 0,00 |
| **Total aproximado** | **≈ USD 144,34 / mes** (constante; no crece mes a mes) |

Ver `comparacion.md` para la tabla por componente y el porcentaje de ahorro
exigido por la pauta.

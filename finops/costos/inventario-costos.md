# Inventario de costos de la telemetría actual (precios de lista)

Precios de lista verificados en
[aws.amazon.com/cloudwatch/pricing](https://aws.amazon.com/cloudwatch/pricing/)
(región US East N. Virginia, `us-east-1`, la región del caso). **Verificar la
tarifa vigente antes de citarla como definitiva en el informe final**: AWS
puede actualizar precios.

| Concepto | Precio de lista |
|---|---|
| Métricas personalizadas (resolución estándar) | USD 0,30 / métrica / mes (primeras 10.000); 10 métricas gratis |
| Solicitudes a la API (`PutMetricData`, etc.) | USD 0,01 / 1.000 solicitudes; 1.000.000 gratis / mes |
| Ingesta de logs | USD 0,50 / GB; 5 GB gratis / mes |
| Almacenamiento de logs | USD 0,03 / GB / mes |
| Dashboards | USD 3,00 / dashboard / mes; 3 dashboards gratis |
| Alarmas estándar | USD 0,10 / alarma / mes; 10 alarmas gratis |
| Alarmas de alta resolución | USD 0,30 / alarma / mes |

## Inventario actual (recursos reales de AndysMotors, EP2+EP3+EP4)

| Recurso | Cantidad | Detalle |
|---|---|---|
| Métricas custom — `CWAgent` (EP3) | 2 | `mem_used_percent`, `disk_used_percent` |
| Métricas custom — filtros métricos `AndysMotors` (EP3) | 2 | `AgendamientosDescartados`, `PagosLentos` |
| Métricas custom — namespace propio `AndysMotors/Negocio` (EP4) | 27 | 3 métricas × 3 plataformas × 3 sucursales (ver `../metrics/publicar-metricas.js`) |
| **Total métricas personalizadas** | **31** | 10 gratis + 21 facturables |
| Llamadas `PutMetricData` del script EP4 | ~1/min | Batching: 1 llamada agrupa 27 datapoints |
| Llamadas `PutMetricData` del CloudWatch Agent (EP3) | ~1/min | Agrupa `mem_used_percent` + `disk_used_percent` |
| Ingesta de logs (`/andysmotors/plataformas`) | ≈ 17 MB/hora observados (EP3) | ≈ 11 GB/mes si el tráfico fuera constante 24/7 (cifra ya reportada en el Informe EP3, sección 6.3) |
| Retención de logs | 7 días | Configurada en el CloudWatch Agent (Anexo A del Informe EP3) |
| Dashboards | 2 | `AndysMotors-Infraestructura`, `AndysMotors-Negocio` |
| Alarmas estándar | 2 | `AndysMotors-Agenda-Silenciosa` (EP3) + `AndysMotors-Presupuesto-Telemetria` (EP4) |

## Cálculo del costo mensual actual estimado

| Ítem | Cálculo | Costo mensual |
|---|---|---|
| Métricas personalizadas | (31 − 10 gratis) × USD 0,30 | **USD 6,30** |
| Llamadas API (script EP4 + Agent) | ≈ 2 llamadas/min × 43.200 min/mes = 86.400 llamadas; todas dentro del 1.000.000 gratis | **USD 0,00** |
| Ingesta de logs | 11 GB − 5 GB gratis = 6 GB × USD 0,50 | **USD 3,00** |
| Almacenamiento de logs (7 días de retención, no 30) | ≈ (11 GB × 7/30) × USD 0,03 ≈ 2,57 GB × 0,03 | **USD 0,08** |
| Dashboards | 2 − 3 gratis = 0 facturables | **USD 0,00** |
| Alarmas | 2 − 10 gratis = 0 facturables | **USD 0,00** |
| **Total estimado actual** | | **≈ USD 9,38 / mes** |

> Nota metodológica: este cálculo es una **estimación con precios de lista**,
> no una factura real (el resumen de facturación de la consola, `evidencias/estaticas/40-billing-resumen-costos.png`, se contrasta en `../proyeccion-financiera.md`). Su valor
> no es el número exacto, sino **demostrar el método** que se aplicaría en
> una cuenta de producción con Cost Explorer activo, y servir de línea base
> para comparar contra el Escenario de Producción (ver
> `../pricing-calculator/`), que es un salto de escala de más de dos órdenes
> de magnitud (de 1 instancia a 30).

Ver `hallazgos.md` para los 3 hallazgos analíticos exigidos por la pauta,
derivados de comparar esta línea base contra el diseño propuesto para
producción (Escenario A).

# Escenario A — Diseño propuesto por desarrollo (AWS Pricing Calculator)

Guía para construir esta estimación en **calculator.aws** (acceso público, sin
cuenta). El servicio a modelar es **Amazon CloudWatch**.

## Pasos

1. Ir a [calculator.aws](https://calculator.aws/) → **Create estimate** →
   buscar **Amazon CloudWatch** → **Configure**.
2. Región: **US East (N. Virginia)**.
3. Completar los campos del formulario de CloudWatch con estos valores
   (derivados literalmente de la tabla "Escenario de Producción" del
   instrumento de evaluación, y calculados en `../costos/hallazgos.md`):

| Campo del formulario de AWS Pricing Calculator | Valor a ingresar | Origen del número |
|---|---|---|
| Number of metrics (standard resolution) | **600** | 20 métricas × 30 instancias, dimensión `InstanceId` |
| Number of requests (API requests, ej. `PutMetricData`) | **155.520.000** / mes | 600 métricas × 1 por llamada × (86.400 s ÷ 10 s) × 30 días (ver Hallazgo 2) |
| Logs: Data ingested | **1.350 GB** / mes | 1,5 GB/instancia/día × 30 instancias × 30 días, nivel DEBUG (ver Hallazgo 3) |
| Logs: Data archived / storage | Sin límite (retención "Nunca expira") — modelar como **el acumulado de 12 meses**: 16.200 GB | Sin política de retención, el storage crece cada mes |
| Number of dashboards | **8** | Dado en el enunciado |
| Number of alarms (standard resolution) | **25** | Dado en el enunciado |
| Number of alarms (high resolution) | **5** | Dado en el enunciado |

4. **Guardar y compartir** (botón **Save and share** o **Save estimate**) para
   obtener el enlace público de la estimación, **o** exportar a **PDF**
   (botón de impresión/descarga del navegador sobre la vista de la
   estimación).
5. Adjuntar ese enlace o PDF en el informe (sección 6) y en
   `finops/pricing-calculator/` de este repositorio (archivo
   `escenario-A-estimate.pdf` o un `escenario-A-link.txt` con la URL).

## Total esperado (orden de magnitud, según `../costos/hallazgos.md`)

| Componente | Costo mensual aproximado |
|---|---|
| Métricas personalizadas | ≈ USD 177,00 |
| Solicitudes a la API | ≈ USD 1.545,20 |
| Ingesta de logs | ≈ USD 672,50 |
| Almacenamiento de logs (acumulado, mes 12) | ≈ USD 486,00 |
| Dashboards (8 − 3 gratis = 5) | ≈ USD 15,00 |
| Alarmas (25 est. + 5 alta res., descontando 10 gratis) | ≈ USD 3,00 |
| **Total aproximado** | **≈ USD 2.898,70 / mes** (mes 12; sube cada mes por el storage sin retención) |

> El número exacto que entregue AWS Pricing Calculator puede diferir
> ligeramente (la calculadora aplica la tarifa vigente al momento de
> consultarla y puede incluir redondeos distintos). Usar **el número de la
> calculadora** como cifra oficial en el informe; esta tabla es la
> verificación manual de que ese número es razonable.

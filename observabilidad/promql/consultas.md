# Consultas PromQL (indicador 4)

Cada consulta responde una pregunta operativa distinta y usa funciones de tasa, agregación o percentil.
Se ejecutaron en **Grafana → Explore → Prometheus** durante la simulación del incidente
(ventana 00:35 a 01:12, hora de Chile; el incidente corre de 00:36:55 a 01:07:46).
Las métricas de la aplicación llevan la etiqueta `servicio`; las de nodo, `instance`.

| # | Pregunta | Consulta | Qué muestra en el incidente | Evidencia |
|---|---|---|---|---|
| 1 | ¿Cuál es la latencia p95 por plataforma? | `histogram_quantile(0.95, sum by (le, servicio) (rate(http_request_duration_seconds_bucket[2m])))` | `pagos` y `gateway` suben de ~0,4 s a ~9,5 s (SLO ≤ 2 s); `web` queda en ~2 s | [`20-promql-1-latencia-p95.png`](../../evidencias/estaticas/20-promql-1-latencia-p95.png) |
| 2 | ¿Qué dependencia externa es la lenta? | `histogram_quantile(0.95, sum by (le, destino) (rate(dependencia_request_duration_seconds_bucket[2m])))` | `gateway-externo` sube a ~9,5 s; `stock-api` sube a ~1 s por la BD lenta | [`21-promql-2-dependencias.png`](../../evidencias/estaticas/21-promql-2-dependencias.png) |
| 3 | ¿Qué plataforma devuelve más errores 5xx por segundo? | `sum by (servicio) (rate(http_requests_total{status_code=~"5.."}[2m]))` | Solo `pagos` y `gateway` generan 5xx (hasta ~0,04 req/s) | [`22-promql-3-errores-5xx.png`](../../evidencias/estaticas/22-promql-3-errores-5xx.png) |
| 4 | ¿Cuántos agendamientos se confirman al cliente pero no se guardan? | `sum(increase(agendamientos_solicitados_total[5m])) - sum(increase(agendamientos_confirmados_total[5m]))` | Brecha de ~300 a ~350 agendamientos por ventana de 5 min mientras dura la falla silenciosa | [`23-promql-4-brecha-agenda.png`](../../evidencias/estaticas/23-promql-4-brecha-agenda.png) |
| 5 | ¿Qué servidor está saturado de CPU? | `100 - (avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[2m])) * 100)` | CPU máxima ~12 %: la infraestructura se ve sana aunque el negocio falla | [`24-promql-5-cpu.png`](../../evidencias/estaticas/24-promql-5-cpu.png) |

## Por qué están optimizadas
- **`rate` / `increase` sobre contadores** y nunca el contador crudo: un contador solo crece, lo útil es su velocidad.
- **`sum by (...)`** descarta etiquetas innecesarias antes de calcular el percentil, así se evalúan menos series.
- **`histogram_quantile` sobre `_bucket`** con `le` conservado: es la forma correcta de calcular p95 en Prometheus.
- **Ventana de 2 min** en las consultas de tasa: con un *scrape* de 15 s da 8 muestras, suficiente para suavizar y
  lo bastante corta para reaccionar rápido (la simulación dura ~31 min).
- **Consulta 4 compara dos contadores** que miden el mismo flujo. Es la señal que el post-mortem dice que nadie miraba.

## Consultas usadas por el dashboard de pérdidas
Las fórmulas con pesos (CLP) están en [`grafana/generar_dashboards.py`](../../grafana/generar_dashboards.py).
Ejemplo: `(sum(increase(agendamientos_solicitados_total[$__range])) or vector(0)) - (sum(increase(agendamientos_confirmados_total[$__range])) or vector(0))`
multiplicado por 279.720 CLP (valor esperado de un agendamiento perdido, post-mortem §4.2).
`or vector(0)` evita *No data* cuando una serie todavía no existe.

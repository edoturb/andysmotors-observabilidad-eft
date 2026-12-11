# Evidencia de alarmas: ejecución complementaria del 11-dic-2026

Esta ejecución se hizo después de un **Reset** del AWS Academy Learner Lab. Se volvió a desplegar toda la plataforma con Terraform (41 recursos, topología compacta, 3 instancias t3.medium) y se verificó que las 6 alarmas de CloudWatch recorren el ciclo completo **OK → ALARMA → OK**, con su correo de SNS.

Las cifras oficiales del incidente INC-2026-1114 (detección en 108 s, pérdida de CLP 154.843.440) **no cambian**: vienen de la ejecución original del EFT. Esta ejecución es complementaria y solo valida las alarmas.

## Resultado por alarma (horas en UTC; Chile = UTC-3)

| Alarma | Condición | Cómo se provocó | ALARMA | Vuelve a OK |
|---|---|---|---|---|
| AgendamientosDescartados | Suma ≥ 3 en 60 s | Simulador `simular_incidente.py` (falla `agenda_silenciosa`) | 11:33:24 | 11:57:24 |
| OportunidadesSinCliente | Suma ≥ 3 en 60 s | Simulador (falla `crm_huerfano`) | 11:43:26 | 11:56:26 |
| ErroresDependencias | Suma ≥ 5 en 60 s | Se detuvo el contenedor `andys-gateway-externo` por 75 s | 12:13:58 | 12:15:58 |
| PagosNoRegistrados | Suma ≥ 3 en 60 s | Se detuvo `andys-postgres` por 75 s con tráfico de mediodía | ≈12:35:28 | 12:36:28 |
| SinLogs | `IncomingLogEvents` < 1 en 300 s | Se detuvo `amazon-cloudwatch-agent` a las 12:42:49 | 12:58:41 | 13:07:41 (tras reiniciar el agente) |
| Presupuesto-Telemetria | Costo estimado ≥ USD 0,015 en 300 s | 2500 llamadas `PutMetricData` en 21 s (13:41:30 a 13:41:50) | 13:42:51 | 13:57:51 |

Todas notifican por SNS tanto la entrada en ALARMA como la vuelta a OK. Las cinco primeras usan el tópico `andysmotors-eft-alertas`; la de presupuesto usa `andysmotors-presupuesto`.

## Hallazgos honestos de la prueba

1. **El simulador por sí solo no disparó tres alarmas.** `ErroresDependencias`, `PagosNoRegistrados` y `SinLogs` quedaron en OK durante la simulación:
   - Los errores del proveedor externo ocurren a ~1 % de las peticiones (≈1 a 2 por minuto), bajo el umbral de 5 por minuto.
   - La falla `db_lenta` solo agrega latencia; el INSERT en Postgres no falla, por lo que no se registra el mensaje que cuenta el filtro.
   - Los logs nunca dejaron de llegar.
   Por eso se provocó cada una con una falla controlada y acotada (tabla anterior). Las alarmas funcionan; el simulador no cubre esos escenarios.
2. **`SinLogs` tarda ~16 minutos en reaccionar** (agente detenido 12:42:49, alarma 12:58:41). Se debe al retraso de publicación de la métrica `AWS/Logs` más la ventana de 300 s y el tratamiento de datos faltantes como incumplimiento. Es una alarma de «silencio prolongado», no de detección rápida.
3. **`Presupuesto-Telemetria`:** con 6 bucles paralelos de `aws cli` solo se llegaba a ~600 llamadas por 5 minutos (línea base). Hizo falta un proceso único con boto3 para superar las 1500 llamadas. El dato que cruzó el umbral (0,02686) está rotulado 13:37:00 porque es el inicio de su ventana de 5 minutos, que contiene las llamadas de las 13:41.
4. **Tiempo de detección distinto entre ejecuciones:** 108 s en la ejecución original y ≈50 s en esta (falla activada ≈11:32:34, ALARMA 11:33:24). Varía con el momento en que cae la falla respecto del ciclo de evaluación de 60 s. Se mantiene 108 s como cifra oficial.
5. Los paneles de costos de Grafana muestran valores provisionales (33.411 / 400.932 / 386×), distintos de los finales del informe (39.753 / 477.033 / 185×). Es una diferencia documentada, no un error de esta ejecución.

## Capturas

Guardar en `evidencias/estaticas/` (nombres sugeridos):

- `alarmas-6-en-correcto.png`: lista con las 6 alarmas en CORRECTO.
- `alarma-presupuesto-lista.png`: `Presupuesto-Telemetria` en modo alarma.
- `correo-alarm-agendamientos.png`, `correo-alarm-oportunidades.png`, `correo-alarm-errores-dependencias.png`, `correo-alarm-pagos-no-registrados.png`, `correo-alarm-sinlogs.png`, `correo-alarm-presupuesto.png`.
- `correo-ok-*.png`: los correos de vuelta a OK de cada alarma (al menos Presupuesto y SinLogs).
- `grafana-secuencia-*.png`: los 3 dashboards durante los 30 minutos de la simulación.

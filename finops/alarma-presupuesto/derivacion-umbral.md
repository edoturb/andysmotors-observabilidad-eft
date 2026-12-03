# Derivación del umbral de la alarma de presupuesto

La pauta exige: *"deriva el umbral de la estimación B (costo esperado por
período de evaluación más un margen de tolerancia)"*.

## 1. Costo esperado por período, según el Escenario B

El Escenario B (`../pricing-calculator/escenario-B.md`) proyecta
**1.296.000 llamadas `PutMetricData`/mes** para la producción completa (30
instancias, batching a 60 s).

La alarma evalúa la métrica cada **5 minutos** (300 s, igual que el filtro
métrico `AgendamientosDescartados` de la EP3, por consistencia). Un mes tiene
`30 días × 24 h × 60 min ÷ 5 min = 8.640` períodos de 5 minutos.

```
Llamadas esperadas por período = 1.296.000 ÷ 8.640 = 150 llamadas / período
Costo esperado por período = (150 / 1.000) × 0,01 = USD 0,0015
```

## 2. Margen de tolerancia

Se aplica un margen de **×10**, justificado por el propio Hallazgo 2
(`../costos/hallazgos.md`): ese es exactamente el factor de sobrecosto que
produce *un solo* error de configuración común (enviar cada 10 s en vez de
cada 60 s, es decir, 6× más seguido, combinado con perder el batching, que
multiplica aún más). Un margen de ×10 sobre el costo esperado:

- **No se dispara** por la variabilidad normal del tráfico (el SLO de éxito
  de negocio de la EP1 tolera hasta 2 % de operaciones fallidas; una pequeña
  fluctuación de llamadas por reintentos normales queda muy por debajo de
  10×).
- **Sí se dispara** ante los escenarios de error que importa detectar:
  un bucle sin control que reintenta `PutMetricData` sin límite, una
  frecuencia mal configurada (por ejemplo, alguien cambia
  `INTERVALO_SEGUNDOS` a 10 en vez de 60 sin revisar el impacto de costo), o
  un *fan-out* no previsto (el script corriendo duplicado en varias
  instancias a la vez).

```
Umbral = 0,0015 × 10 = USD 0,015 por período de 5 minutos
```

## 3. Umbral final configurado

```
UMBRAL_USD = 0.015   (ver ../alarma-presupuesto/crear-alarma-sns.sh)
```

## 4. Nota sobre la demostración en el Learner Lab

El entorno real de pruebas (Learner Lab) corre **una sola instancia**, no las
30 del Escenario B — el umbral de arriba está calculado para la escala de
**producción**, que es la que pide la pauta ("deriva el umbral de la
estimación B"). Para demostrar la alarma funcionando en el laboratorio (con
una sola instancia, muy por debajo del tráfico de producción), se usa
`provocar-desvio.sh`, que genera un desvío deliberado de ~1.800 llamadas en
pocos minutos — muy por encima de las 150 llamadas/período "normales" de
cualquier escala, incluida la de producción — precisamente para poder
evidenciar el estado `ALARM` y el correo sin tener que operar 30 instancias
reales dentro del Lab.

## 5. Qué escenarios de error detectaría esta alarma

| Escenario de error | ¿Lo detecta el umbral de 0,015 USD/5 min? |
|---|---|
| Frecuencia mal configurada (10 s en vez de 60 s) | Sí — sube el CallCount ~6× sobre lo esperado |
| Batching roto (1 métrica por llamada en vez de agrupar) | Sí — sube el CallCount hasta 20× (según cuántas métricas se dejen de agrupar) |
| Bucle de reintentos sin backoff ante un error transitorio | Sí — un bucle que reintenta sin límite dispara miles de llamadas en minutos |
| Variación normal de tráfico de negocio (hora punta vs. valle) | No (y no debería): el tráfico de negocio no cambia el número de llamadas `PutMetricData`, solo el valor de las métricas |
| Agregar una sexta plataforma nueva (expansión a otra sucursal) | Parcialmente — un crecimiento planificado y notificado debe ir acompañado de un ajuste consciente del umbral, no sorprender como alarma; se documenta como paso del proceso FinOps mensual (sección 8.3 del informe) |

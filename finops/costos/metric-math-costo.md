# Gráfico de costo simulado: AWS/Usage + Metric Math

Esto reproduce, en la **consola** de CloudWatch, exactamente la misma expresión
que ya usa la alarma de presupuesto (`../alarma-presupuesto/crear-alarma-sns.sh`),
para tomar la captura que pide la pauta en la sección 5 ("Costo observado").

## Pasos en consola

1. **CloudWatch** → **Metrics** → **All metrics** → pestaña **Metric Math** (o,
   desde cualquier gráfico, botón **Add math**).
2. Agregar la métrica fuente (se autocompleta como `m1`):
   - Espacio de nombres: `AWS/Usage`
   - Métrica: `CallCount`
   - Dimensiones: `Type = API`, `Resource = PutMetricData`,
     `Service = CloudWatch`, `Class = None`
   - Estadística: **Suma**, período: **5 minutos** (igual que la alarma)
3. Agregar la expresión matemática:
   ```
   (m1/1000)*0.01
   ```
   Esto convierte el conteo de llamadas (`CallCount`) en un costo aproximado
   en USD, usando el precio de lista de **0,01 USD por cada 1.000 solicitudes
   a la API** de CloudWatch (ver `inventario-costos.md` para la fuente).
4. Renombrar la serie resultante a `CostoEstimadoUSD_PutMetricData` (el mismo
   label que usa la alarma) y marcarla como visible (`ReturnData = true`,
   la de `m1` se puede ocultar).
5. Rango de tiempo: usar el mismo rango de la sesión de pruebas (por ejemplo,
   el tramo en que corrió `../metrics/publicar-metricas.js`), para que el
   gráfico muestre el costo subiendo de forma escalonada, un peldaño por
   cada llamada `PutMetricData`.
6. **Guardar** el gráfico como un widget nuevo, o simplemente capturar la
   pantalla: esta captura, junto con la del script en ejecución (HTTP 200),
   es la evidencia de la sección 3 **y** de la sección 5 del informe.

## Qué se espera ver

- Con el script de métricas corriendo a 1 llamada/minuto (ver
  `../metrics/README.md`), el `CallCount` sube de a 1 cada 5 minutos (período
  de la métrica), y el costo estimado sube en escalones de
  `(1/1000)*0.01 = 0.00001 USD` por llamada — prácticamente plano en una
  sesión corta, lo cual **es el punto**: a esta frecuencia, el costo de API
  es insignificante. El contraste con el Escenario A (sección "Hallazgos" y
  `../pricing-calculator/`) es precisamente que a 10 segundos y sin batching,
  el mismo gráfico subiría varios órdenes de magnitud más rápido.
- Si se corre `../alarma-presupuesto/provocar-desvio.sh`, el gráfico muestra
  un salto abrupto: eso es la evidencia visual del "desvío controlado" que
  pide la sección 7.

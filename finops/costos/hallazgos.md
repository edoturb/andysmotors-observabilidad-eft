# Hallazgos analíticos — Auditoría FinOps AndysMotors

Tres hallazgos, cada uno cuantificado en USD/mes con precios de lista (ver
`inventario-costos.md`), calculados sobre el **Escenario de Producción**
descrito en el instrumento de evaluación (5 plataformas, 30 instancias EC2,
20 métricas personalizadas/instancia con dimensión `InstanceId`, envío cada
10 s sin batching, logs DEBUG de 1,5 GB/instancia/día sin retención, 8
dashboards, 30 alarmas). Estos mismos cálculos son la base del Escenario A en
`../pricing-calculator/escenario-A.md`.

---

## Hallazgo 1 — Dimensión de alta cardinalidad (`InstanceId`)

**Problema:** el diseño propuesto etiqueta cada una de las 20 métricas por
instancia con la dimensión `InstanceId`. Con 30 instancias, eso crea
`20 × 30 = 600` series activas — una serie nueva y facturable por cada
combinación única de métrica + instancia, aunque la gerencia solo necesita
ver el comportamiento **por plataforma**, no por servidor individual.

**Cálculo** (restando las 10 métricas gratis del nivel sin costo, una sola vez
por cuenta, en ambos casos):
- Diseño propuesto (por instancia): (600 − 10) × USD 0,30 = **USD 177,00/mes**
- Diseño de este script EP4 (por plataforma + sucursal, sin `InstanceId`):
  3 métricas × 3 plataformas × 3 sucursales = 27 series; (27 − 10) × USD 0,30 =
  **USD 5,10/mes** (equivalente conceptual, aunque a escala de producción la
  cardinalidad correcta sería 3 métricas × 5 plataformas × N sucursales reales
  de AndysMotors, no 30 instancias)

**Impacto:** USD 171,90/mes de sobrecosto (**95 %** más caro) sin ganancia de
observabilidad real, porque ninguna decisión de negocio se toma "por
instancia" — las instancias son intercambiables detrás del balanceador.

**Relación con performance/escalabilidad:** la cardinalidad por instancia
**escala linealmente con el número de servidores**: duplicar las instancias
de una plataforma (por ejemplo, para absorber más tráfico) duplicaría también
el costo de métricas sin motivo, mientras que una dimensión por plataforma
permanece constante sin importar cuántas instancias haya detrás.

---

## Hallazgo 2 — Frecuencia de envío sin batching (10 s, 1 métrica/llamada)

**Problema:** el diseño propuesto envía cada una de las 20 métricas por
instancia **cada 10 segundos, una por llamada** (sin agrupar).

**Cálculo (llamadas `PutMetricData`/mes):**
```
20 métricas × 30 instancias = 600 métricas
600 métricas × (86.400 s/día ÷ 10 s) = 600 × 8.640 = 5.184.000 llamadas/día
5.184.000 × 30 días = 155.520.000 llamadas/mes
```
- Costo: (155.520.000 − 1.000.000 gratis) ÷ 1.000 × USD 0,01 ≈
  **USD 1.545,20/mes**

**Optimización (batching: las 20 métricas de cada instancia en 1 sola
llamada, cada 60 s — igual al diseño de `../metrics/publicar-metricas.js`):**
```
30 instancias × (86.400 s/día ÷ 60 s) = 30 × 1.440 = 43.200 llamadas/día
43.200 × 30 días = 1.296.000 llamadas/mes
```
- Costo: (1.296.000 − 1.000.000 gratis) ÷ 1.000 × USD 0,01 ≈
  **USD 2,96/mes**

**Impacto:** USD 1.542,24/mes de sobrecosto (**99,8 %** más caro) por no
agrupar y por enviar 6 veces más seguido de lo necesario.

**Relación con performance/escalabilidad:** `PutMetricData` tiene **límites
de tasa (rate limits) por cuenta y región**. 155 millones de llamadas/mes
(~60 llamadas/segundo sostenidas) se acerca a límites de throttling de la
API, lo que podría hacer que el propio script de métricas empiece a fallar
(`ThrottlingException`) — es decir, el diseño no solo es más caro, es **menos
escalable**: a más instancias, más cerca del límite de la API.

---

## Hallazgo 3 — Logs en nivel DEBUG sin política de retención

**Problema:** 1,5 GB/instancia/día en nivel `DEBUG`, con retención
"Nunca expira".

**Cálculo (ingesta mensual):**
```
1,5 GB × 30 instancias × 30 días = 1.350 GB/mes
```
- Ingesta: (1.350 − 5 gratis) × USD 0,50 ≈ **USD 672,50/mes**
- Almacenamiento acumulado SIN retención (crece cada mes, nunca se borra):
  al cabo de 12 meses, 1.350 × 12 = 16.200 GB almacenados ×
  USD 0,03/GB/mes ≈ **USD 486,00/mes adicionales, y creciendo cada mes
  siguiente** (el costo de almacenamiento del mes 24 sería el doble, etc.)

**Optimización (nivel `INFO` en vez de `DEBUG`, retención de 14 días):**
asumiendo una reducción típica de volumen de 70-80 % al bajar de `DEBUG` a
`INFO` (se descartan trazas de depuración, no eventos de negocio):
```
0,3 GB × 30 instancias × 30 días = 270 GB/mes de ingesta
```
- Ingesta: (270 − 5 gratis) × USD 0,50 ≈ **USD 132,50/mes**
- Almacenamiento acotado a 14 días: 270 × 14/30 ≈ 126 GB × USD 0,03 ≈
  **USD 3,78/mes** (constante, no crece mes a mes)

**Impacto:** ahorro combinado de ingesta + almacenamiento de
≈ **USD 1.022,22/mes** al cabo de un año (USD 540 solo en ingesta, el resto en
almacenamiento evitado), y el ahorro en almacenamiento **sigue creciendo**
cada mes que pasa sin retención, mientras que con retención el costo de
almacenamiento es plano.

**Relación con performance/escalabilidad:** un volumen de logs que crece sin
límite (nunca expira) es, por definición, **un costo no acotado**: cualquier
proyección de escalar a más sucursales multiplica un costo que ya de por sí
no tiene techo. Además, `DEBUG` en producción degrada el rendimiento de las
aplicaciones (I/O de escritura de logs) sin aportar valor de negocio una vez
que el sistema está estable — el nivel `DEBUG` se justifica en diagnóstico
puntual, no como configuración permanente.

---

## Resumen

| Hallazgo | Sobrecosto mensual (Escenario A) | % de reducción posible |
|---|---|---|
| 1. Cardinalidad (`InstanceId`) | ≈ USD 171,90 | 95 % |
| 2. Frecuencia sin batching | ≈ USD 1.542,24 | 99,8 % |
| 3. Logs DEBUG sin retención | ≈ USD 1.022,22 (año 1, creciente) | ≈ 76 % en ingesta, acotado en almacenamiento |

Estos tres hallazgos son, en conjunto, el fundamento numérico de la
diferencia entre el **Escenario A** y el **Escenario B** modelados en
`../pricing-calculator/`.

# Proyección financiera y costo-beneficio (AC-7, indicadores 9, 15 y 16)

Precios de lista de AWS, región `us-east-1`, tipo de cambio del post-mortem **1 USD = 950 CLP**.
Se calcula **sin capa gratuita** (criterio conservador: sobrestima el costo). Los precios de lista pueden cambiar;
verificar en <https://aws.amazon.com/cloudwatch/pricing/> y <https://aws.amazon.com/ec2/pricing/on-demand/>.

## 1. Costo de la observabilidad propuesta

| Concepto | Cálculo | USD / mes | CLP / mes |
|---|---|---:|---:|
| EC2 `t3.medium` de monitoreo (Prometheus + Grafana) | 0,0416 USD/h × 730 h | 30,37 | 28.850 |
| Disco EBS gp3 de 20 GB | 20 GB × 0,08 | 1,60 | 1.520 |
| Métricas personalizadas CloudWatch (4 filtros métricos) | 4 × 0,30 | 1,20 | 1.140 |
| Dashboard unificado CloudWatch | 1 × 3,00 | 3,00 | 2.850 |
| Alarma estándar sobre métrica personalizada | 1 × 0,10 | 0,10 | 95 |
| Ingesta de logs | 11 GB × 0,50 | 5,50 | 5.225 |
| Almacenamiento de logs (retención 7 días) | 11 GB × 7/30 × 0,03 | 0,08 | 73 |
| SNS (notificaciones por correo) | primeras 1.000 gratis | 0,00 | 0 |
| **Total mensual** | | **41,84** | **39.753** |
| **Total anual** | × 12 | **502,14** | **477.033** |

Supuestos declarados: el volumen de 11 GB/mes de logs es el estimado de la EP3/EP4 (≈ 17 MB/h, funcionamiento 24/7);
las instancias de aplicación y borde **no** se cargan a observabilidad porque existirían igual.
El valor `39.753` es el que usa el dashboard *Costos y Pérdidas* (`COSTO_MES_CLP`).

## 2. Pérdidas evitables (datos del post-mortem INC-2026-1114)

Pérdida directa real: **CLP 154.843.440** (ventas perdidas 141.418.440 + costos operativos 13.425.000).

Modelo conservador. Con la alarma, la falla se detecta en ~2 min (medido: 1 min 48 s). La mitigación tarda lo mismo
que tardó el equipo real una vez declarado el Nivel 1: **75 min**. Exposición = 2 + 75 = **77 min** (o la duración
real de la falla si fue menor). La pérdida es proporcional al tiempo de exposición.

| Falla | Ventas perdidas (post-mortem) | Duración real | Exposición con alarma | % evitado | CLP evitados |
|---|---:|---:|---:|---:|---:|
| Agenda silenciosa | 76.083.840 | 278 min | 77 min | 72,3 % | 55.010.258 |
| CRM huérfano | 12.121.200 | 145 min | 77 min | 46,9 % | 5.684.425 |
| Pagos (lentitud + rechazos) | 53.213.400 | 160 min | 77 min | 51,9 % | 27.604.451 |
| **Total evitado** | 141.418.440 | | | **62,4 % de las ventas** | **88.299.134** |

Equivale al **57,0 %** de la pérdida directa total. No se cuenta el daño reputacional (38 reseñas de una estrella)
ni los costos operativos, por lo que el beneficio real sería mayor.

## 3. Costo-beneficio

| Indicador | Valor |
|---|---:|
| Costo anual de observabilidad | CLP 477.033 |
| Pérdida evitable por incidente de esta clase | CLP 88.299.134 |
| **Retorno (1 incidente/año)** | **185 veces** lo invertido |
| Periodo de recuperación | 477.033 ÷ 88.299.134 × 365 ≈ **2 días** |
| Agendamientos que hay que salvar para pagar el año | 477.033 ÷ 279.720 ≈ **1,7** |
| Pérdida real del incidente ÷ costo anual | **325 veces** |

### Sensibilidad (frecuencia de incidentes)

| Incidentes de esta clase por año | Pérdida evitada (CLP) | Retorno |
|---:|---:|---:|
| 0,25 (uno cada 4 años) | 22.074.784 | 46 × |
| 0,5 (uno cada 2 años) | 44.149.567 | 92 × |
| 1 | 88.299.134 | 185 × |
| 2 | 176.598.269 | 370 × |

Incluso con un incidente cada cuatro años la inversión se recupera más de 46 veces.

## 4. Decisiones FinOps para sostener el costo
- **Etiquetado** (`Entorno`, `Responsable`, `CentroDeCostos`, `Proyecto`, `Plataforma`): 48/48 recursos conformes,
  lo que permite atribuir cada peso a observabilidad (`CC-OBSERVABILIDAD`) frente a infraestructura y operaciones.
- **Retención de logs de 7 días** y métricas por plataforma/sucursal (no por instancia) para no escalar el costo.
- **Un solo dashboard CloudWatch** (USD 3) y las alarmas mínimas necesarias.
- Mayor partida: la EC2 de monitoreo (73 % del costo). Si el costo apremia, se reemplaza por Amazon Managed Prometheus/Grafana
  o se baja a `t3.small`, sin tocar las alarmas de CloudWatch.

## 5. Contraste con el gasto real del laboratorio
La consola de facturación (`evidencias/estaticas/40-billing-resumen-costos.png`) muestra USD 0,11 acumulados en diciembre
(previsto USD 0,46) y USD 2,90 en todo noviembre. La proyección de USD 41,84 al mes es para operación continua 24/7; el
laboratorio solo estuvo encendido durante las pruebas. Los datos de facturación se actualizan con hasta 24 h de retraso.

## 6. Limitaciones
- Estimación con precios de lista, no factura real.
- El % evitado supone que el equipo mitigaría en 75 min tras la alerta; con runbooks sería menor.
- Los valores por evento (279.720 / 186.480 / 1.132.200 CLP) son los entregados por la Gerencia Comercial.

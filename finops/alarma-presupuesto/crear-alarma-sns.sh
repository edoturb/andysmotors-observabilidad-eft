#!/usr/bin/env bash
#
# EP4 ADY1103 - Alarma de presupuesto sobre el costo SIMULADO de la
# telemetria de AndysMotors, usando AWS/Usage (CallCount de PutMetricData)
# y Metric Math, integrada con Amazon SNS (notificacion por correo).
#
# Expresion de costo exigida por la pauta: (m1/1000)*0.01
#   m1 = AWS/Usage, CallCount, Type=API, Resource=PutMetricData, Class=None,
#        Service=CloudWatch  -> numero de llamadas PutMetricData en la cuenta
#   (m1/1000)*0.01 aproxima el costo en USD asumiendo 0.01 USD cada 1000
#   llamadas a la API (tarifa de referencia de CloudWatch API requests;
#   verificar la tarifa vigente en https://aws.amazon.com/cloudwatch/pricing/
#   antes de citarla en el informe como precio de lista).
#
# El UMBRAL se deriva de la estimacion B de AWS Pricing Calculator: costo
# esperado de llamadas PutMetricData por periodo de 5 minutos (1.296.000
# llamadas/mes del Escenario B / 8.640 periodos de 5 min/mes = 150 llamadas
# por periodo = USD 0,0015), mas un margen de tolerancia de x10 (justificado
# porque ese es el mismo factor de sobrecosto del Hallazgo 2). Ver la
# derivacion completa, paso a paso, en ./derivacion-umbral.md.
#
# Uso:
#   cd finops/alarma-presupuesto
#   EMAIL_NOTIFICACION="tu.correo@duocuc.cl" ./crear-alarma-sns.sh

set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
TOPIC_NAME="${TOPIC_NAME:-andysmotors-presupuesto}"
ALARM_NAME="${ALARM_NAME:-AndysMotors-Presupuesto-Telemetria}"
EMAIL_NOTIFICACION="${EMAIL_NOTIFICACION:?Define EMAIL_NOTIFICACION, ej: EMAIL_NOTIFICACION=tu.correo@duocuc.cl ./crear-alarma-sns.sh}"

# Umbral derivado en ./derivacion-umbral.md: USD 0,0015 esperado por periodo
# de 5 min (Escenario B) x10 de margen de tolerancia = USD 0,015.
UMBRAL_USD="${UMBRAL_USD:-0.015}"
PERIODO_SEGUNDOS="${PERIODO_SEGUNDOS:-300}"       # 5 minutos
PUNTOS_EVALUACION="${PUNTOS_EVALUACION:-1}"

command -v aws >/dev/null 2>&1 || { echo "ERROR: falta 'aws-cli'." >&2; exit 1; }

echo "==> [1/3] Creando/asegurando el topico SNS '$TOPIC_NAME'..."
TOPIC_ARN="$(aws sns create-topic --region "$REGION" --name "$TOPIC_NAME" --query TopicArn --output text)"
echo "    ARN: $TOPIC_ARN"

echo ""
echo "==> [2/3] Suscribiendo $EMAIL_NOTIFICACION (requiere confirmar el correo de AWS)..."
aws sns subscribe \
  --region "$REGION" \
  --topic-arn "$TOPIC_ARN" \
  --protocol email \
  --notification-endpoint "$EMAIL_NOTIFICACION" \
  --query SubscriptionArn --output text
echo "    Revisa tu correo y confirma la suscripcion ANTES de provocar el desvio,"
echo "    o la notificacion no llegara."

echo ""
echo "==> [3/3] Creando la alarma '$ALARM_NAME' sobre Metric Math..."

# La alarma se define con dos metricas (metric-data-queries): m1 (la metrica
# bruta de AWS/Usage) y e1 (la expresion de costo). Solo e1 se marca como
# ReturnData=true: es la que CloudWatch evalua contra el umbral.
cat > /tmp/metric-data-queries.json <<JSON
[
  {
    "Id": "m1",
    "MetricStat": {
      "Metric": {
        "Namespace": "AWS/Usage",
        "MetricName": "CallCount",
        "Dimensions": [
          { "Name": "Type",     "Value": "API" },
          { "Name": "Resource", "Value": "PutMetricData" },
          { "Name": "Service",  "Value": "CloudWatch" },
          { "Name": "Class",    "Value": "None" }
        ]
      },
      "Period": ${PERIODO_SEGUNDOS},
      "Stat": "Sum"
    },
    "ReturnData": false
  },
  {
    "Id": "e1",
    "Expression": "(m1/1000)*0.01",
    "Label": "CostoEstimadoUSD_PutMetricData",
    "Period": ${PERIODO_SEGUNDOS},
    "ReturnData": true
  }
]
JSON

aws cloudwatch put-metric-alarm \
  --region "$REGION" \
  --alarm-name "$ALARM_NAME" \
  --alarm-description "Costo simulado (USD) de llamadas PutMetricData de la telemetria de AndysMotors. Umbral derivado de la estimacion B de AWS Pricing Calculator + margen de tolerancia (ver finops/pricing-calculator/escenario-B.md)." \
  --metrics file:///tmp/metric-data-queries.json \
  --comparison-operator GreaterThanOrEqualToThreshold \
  --threshold "$UMBRAL_USD" \
  --evaluation-periods "$PUNTOS_EVALUACION" \
  --datapoints-to-alarm "$PUNTOS_EVALUACION" \
  --treat-missing-data notBreaching \
  --alarm-actions "$TOPIC_ARN" \
  --ok-actions "$TOPIC_ARN"

rm -f /tmp/metric-data-queries.json

echo ""
echo "==> Listo."
echo "    Alarma:  $ALARM_NAME  (umbral >= \$${UMBRAL_USD} USD, ${PERIODO_SEGUNDOS}s, ${PUNTOS_EVALUACION} de ${PUNTOS_EVALUACION})"
echo "    Topico:  $TOPIC_NAME  ($TOPIC_ARN)"
echo ""
echo "    Para provocar el desvio controlado (evidencia de notificacion):"
echo "      ver ./provocar-desvio.sh"

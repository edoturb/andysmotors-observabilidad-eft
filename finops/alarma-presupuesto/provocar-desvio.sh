#!/usr/bin/env bash
#
# EP4 ADY1103 - Provoca un desvio CONTROLADO de llamadas PutMetricData para
# generar la evidencia de notificacion exigida por la pauta (seccion 7):
# la alarma debe pasar a ALARM y debe llegar el correo de SNS.
#
# A diferencia de finops/metrics/publicar-metricas.js (que hace batching
# a proposito para SER costo-eficiente), este script hace lo contrario
# ADREDE: dispara muchas llamadas PutMetricData individuales (1 metrica por
# llamada, sin agrupar) en poco tiempo, para que el CallCount de AWS/Usage
# suba rapido y cruce el umbral de la alarma. Es, en si mismo, la
# demostracion practica de por que el batching del script principal importa:
# aqui se ve el CallCount (y el costo estimado) crecer mucho mas rapido.
#
# Uso:
#   cd finops/alarma-presupuesto
#   LLAMADAS=200 ./provocar-desvio.sh
#
# IMPORTANTE: confirma primero la suscripcion de correo (crear-alarma-sns.sh)
# o no recibiras la notificacion.

set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
NAMESPACE="${CW_NAMESPACE:-AndysMotors/Negocio}"
# El umbral de la alarma (ver ../alarma-presupuesto/derivacion-umbral.md) es
# USD 0,015 por periodo de 5 min, equivalente a 1.500 llamadas PutMetricData
# en esa ventana. Se dispara un poco por encima (1.800, a 0,15 s de pausa =
# ~270 s, dentro de la ventana de 5 min) para cruzar el umbral con margen.
LLAMADAS="${LLAMADAS:-1800}"
PAUSA_SEGUNDOS="${PAUSA_SEGUNDOS:-0.15}"

echo "==> Disparando $LLAMADAS llamadas PutMetricData individuales (sin batching)..."
echo "    namespace=$NAMESPACE region=$REGION"

for i in $(seq 1 "$LLAMADAS"); do
  aws cloudwatch put-metric-data \
    --region "$REGION" \
    --namespace "$NAMESPACE" \
    --metric-name "DesvioControladoPrueba" \
    --value 1 \
    --unit Count >/dev/null
  if (( i % 20 == 0 )); then
    echo "    ... $i/$LLAMADAS llamadas enviadas"
  fi
  sleep "$PAUSA_SEGUNDOS"
done

echo ""
echo "==> Listo. Espera 2-5 minutos (el periodo de la alarma es de 5 min) y revisa:"
echo "    - CloudWatch > Alarms > AndysMotors-Presupuesto-Telemetria (debe pasar a ALARM)"
echo "    - Tu correo (la suscripcion a andysmotors-presupuesto debe estar CONFIRMADA)"
echo ""
echo "    Captura ambas evidencias para la seccion 7 del informe."

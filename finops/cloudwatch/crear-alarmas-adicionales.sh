#!/usr/bin/env bash
#
# EFT ADY1103 (IL 3.2) - Alarmas adicionales sobre las metricas personalizadas y de ausencia de datos.
#
# Complementa a setup-cloudwatch.sh (que crea la alarma de AgendamientosDescartados).
# Crea 4 alarmas con el MISMO topico SNS (andysmotors-eft-alertas):
#   1. OportunidadesSinCliente  >= 3 en 60 s   (CRM con oportunidades huerfanas)
#   2. ErroresDependencias      >= 5 en 60 s   (gateway/BD lentos o caidos)
#   3. PagosNoRegistrados       >= 3 en 60 s   (pago cobrado pero no guardado)
#   4. Ausencia de logs: IncomingLogEvents < 1 en 5 min (si dejan de llegar logs, no hay observabilidad)
#
# Los umbrales 1 a 3 son INICIALES: se calibraron con el ritmo de la simulacion y deben recalibrarse
# con trafico real (ver README 4.3). La alarma 4 usa treat-missing-data=breaching a proposito: sin
# datos significa que el agente o la aplicacion dejaron de enviar logs.
#
# DONDE SE EJECUTA: en la EC2 de la aplicacion (LabInstanceProfile). Idempotente.
# Costo aproximado: USD 0,10 por alarma estandar al mes (se prorratea por hora de existencia).
#
# Uso:  EMAIL="tu.correo@duocuc.cl" ./crear-alarmas-adicionales.sh
# Para borrarlas al terminar:  aws cloudwatch delete-alarms --alarm-names <nombres>

set -euo pipefail
EMAIL="${EMAIL:?Define EMAIL, ej: EMAIL=tu.correo@duocuc.cl ./crear-alarmas-adicionales.sh}"
REGION="${AWS_REGION:-us-east-1}"
export AWS_DEFAULT_REGION="$REGION"
NAMESPACE="AndysMotors"
LOG_GROUP="/andysmotors/plataformas"
TOPICO="andysmotors-eft-alertas"

TOPIC_ARN=$(aws sns list-topics --query "Topics[?contains(TopicArn, '$TOPICO')].TopicArn | [0]" --output text)
[ "$TOPIC_ARN" != "None" ] && [ -n "$TOPIC_ARN" ] || { echo "No existe el topico $TOPICO: ejecuta antes setup-cloudwatch.sh" >&2; exit 1; }

# Mismas etiquetas FinOps del resto de los recursos
TAGS=("Key=Entorno,Value=laboratorio" "Key=Responsable,Value=${EMAIL}" "Key=CentroDeCostos,Value=CC-OBSERVABILIDAD" "Key=Proyecto,Value=andys-motors" "Key=Plataforma,Value=observabilidad")

alarma_metrica() {  # nombre metrica umbral descripcion
  aws cloudwatch put-metric-alarm --alarm-name "AndysMotors-$1" --alarm-description "$4" \
    --namespace "$NAMESPACE" --metric-name "$2" --statistic Sum --period 60 \
    --evaluation-periods 1 --datapoints-to-alarm 1 --threshold "$3" \
    --comparison-operator GreaterThanOrEqualToThreshold --treat-missing-data notBreaching \
    --alarm-actions "$TOPIC_ARN" --ok-actions "$TOPIC_ARN" --tags "${TAGS[@]}"
  echo "    AndysMotors-$1 (umbral >= $3 en 60 s)"
}

echo "==> Alarmas sobre metricas personalizadas"
alarma_metrica OportunidadesSinCliente OportunidadesSinCliente 3 "AC-4: oportunidades creadas sin cliente asociado (CRM huerfano, INC-2026-1114)."
alarma_metrica ErroresDependencias ErroresDependencias 5 "AC-4: timeouts o errores en dependencias externas (gateway o base de datos lentos)."
alarma_metrica PagosNoRegistrados PagosNoRegistrados 3 "AC-4: pagos que no se pudieron registrar en la base de datos."

echo "==> Alarma de ausencia de datos (si dejan de llegar logs, se pierde la observabilidad)"
aws cloudwatch put-metric-alarm --alarm-name "AndysMotors-SinLogs" \
  --alarm-description "Dejaron de llegar logs al grupo $LOG_GROUP: el agente o las plataformas pueden estar caidos." \
  --namespace AWS/Logs --metric-name IncomingLogEvents --dimensions "Name=LogGroupName,Value=$LOG_GROUP" \
  --statistic Sum --period 300 --evaluation-periods 1 --datapoints-to-alarm 1 --threshold 1 \
  --comparison-operator LessThanThreshold --treat-missing-data breaching \
  --alarm-actions "$TOPIC_ARN" --ok-actions "$TOPIC_ARN" --tags "${TAGS[@]}"
echo "    AndysMotors-SinLogs (< 1 evento en 5 min)"

echo
aws cloudwatch describe-alarms --alarm-name-prefix AndysMotors- --query 'MetricAlarms[].[AlarmName,StateValue]' --output table

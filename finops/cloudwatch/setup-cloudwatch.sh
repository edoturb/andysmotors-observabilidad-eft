#!/usr/bin/env bash
#
# EFT ADY1103 - Logs centralizados + metrica personalizada + alarma + SNS.
# Cubre AC-4, AC-5 y AC-6 del post-mortem INC-2026-1114.
#
# DONDE SE EJECUTA: en la instancia EC2 de la aplicacion (ahi estan los logs en
# /var/log/andysmotors/ y el LabInstanceProfile da permisos a CloudWatch/SNS).
#
# Uso:  EMAIL="tu.correo@duocuc.cl" ./setup-cloudwatch.sh
#
# Es idempotente: se puede ejecutar mas de una vez.

set -euo pipefail

EMAIL="${EMAIL:?Define EMAIL, ej: EMAIL=tu.correo@duocuc.cl ./setup-cloudwatch.sh}"
REGION="${AWS_REGION:-us-east-1}"
export AWS_DEFAULT_REGION="$REGION"

LOG_GROUP="/andysmotors/plataformas"
RETENCION_DIAS=7                      # un Log Group sin retencion es un hallazgo de costo
TOPICO="andysmotors-eft-alertas"
NAMESPACE="AndysMotors"
ALARMA="AndysMotors-AgendamientosDescartados"
UMBRAL=3                              # >=3 descartes en 1 min: en operacion normal son 0

# Taxonomia FinOps (EP4): mismas claves en todos los recursos
TAG_ENTORNO="laboratorio"
TAG_RESP="$EMAIL"
TAG_CC="CC-OBSERVABILIDAD"
TAG_PROY="andys-motors"
TAG_PLAT="observabilidad"

echo "==> 1/6 Instalando CloudWatch Agent"
if ! rpm -q amazon-cloudwatch-agent >/dev/null 2>&1; then
  sudo dnf install -y amazon-cloudwatch-agent
fi

echo "==> 2/6 Configurando el agente: 6 archivos de log -> $LOG_GROUP (un stream por plataforma)"
sudo mkdir -p /opt/aws/amazon-cloudwatch-agent/etc
sudo tee /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json >/dev/null <<JSON
{
  "agent": { "run_as_user": "root" },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
$(for s in web stock agenda crm pagos gateway; do
cat <<ITEM
          { "file_path": "/var/log/andysmotors/$s.log", "log_group_name": "$LOG_GROUP", "log_stream_name": "$s", "retention_in_days": $RETENCION_DIAS },
ITEM
done | sed '$ s/,$//')
        ]
      }
    }
  }
}
JSON
sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -s -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json

echo "==> 3/6 Log Group con retencion y etiquetas"
aws logs create-log-group --log-group-name "$LOG_GROUP" \
  --tags "Entorno=$TAG_ENTORNO,Responsable=$TAG_RESP,CentroDeCostos=$TAG_CC,Proyecto=$TAG_PROY,Plataforma=$TAG_PLAT" 2>/dev/null || echo "    (ya existia)"
aws logs put-retention-policy --log-group-name "$LOG_GROUP" --retention-in-days "$RETENCION_DIAS"

echo "==> 4/6 Topico SNS y suscripcion por correo"
TOPIC_ARN=$(aws sns create-topic --name "$TOPICO" \
  --tags "Key=Entorno,Value=$TAG_ENTORNO" "Key=Responsable,Value=$TAG_RESP" "Key=CentroDeCostos,Value=$TAG_CC" "Key=Proyecto,Value=$TAG_PROY" "Key=Plataforma,Value=$TAG_PLAT" \
  --query TopicArn --output text)
aws sns subscribe --topic-arn "$TOPIC_ARN" --protocol email --notification-endpoint "$EMAIL" >/dev/null
echo "    Topico: $TOPIC_ARN"
echo "    >>> REVISA TU CORREO y confirma la suscripcion (Confirm subscription) <<<"

echo "==> 5/6 Filtros metricos (namespace $NAMESPACE). Solo cuentan eventos POSTERIORES a su creacion"
filtro() {  # nombre metrica patron
  aws logs put-metric-filter --log-group-name "$LOG_GROUP" --filter-name "$1" \
    --filter-pattern "$3" \
    --metric-transformations "metricName=$2,metricNamespace=$NAMESPACE,metricValue=1,defaultValue=0"
  echo "    $2"
}
filtro f-agendamientos-descartados AgendamientosDescartados '{ $.mensaje = "agendamiento descartado sin persistir" }'
filtro f-oportunidades-sin-cliente OportunidadesSinCliente '{ $.mensaje = "oportunidad creada sin cliente asociado" }'
filtro f-errores-dependencias ErroresDependencias '{ ($.mensaje = "timeout llamando a una dependencia") || ($.mensaje = "error de red llamando a una dependencia") || ($.mensaje = "el proveedor externo devolvio un error") }'
filtro f-pagos-no-registrados PagosNoRegistrados '{ $.mensaje = "el pago no se pudo registrar en la base de datos" }'

echo "==> 6/6 Alarma sobre la metrica personalizada AgendamientosDescartados"
aws cloudwatch put-metric-alarm --alarm-name "$ALARMA" \
  --alarm-description "AC-5: agendamientos confirmados al cliente pero no guardados (INC-2026-1114). Avisa a soporte por SNS." \
  --namespace "$NAMESPACE" --metric-name AgendamientosDescartados \
  --statistic Sum --period 60 --evaluation-periods 1 --datapoints-to-alarm 1 \
  --threshold "$UMBRAL" --comparison-operator GreaterThanOrEqualToThreshold \
  --treat-missing-data notBreaching \
  --alarm-actions "$TOPIC_ARN" --ok-actions "$TOPIC_ARN" \
  --tags "Key=Entorno,Value=$TAG_ENTORNO" "Key=Responsable,Value=$TAG_RESP" "Key=CentroDeCostos,Value=$TAG_CC" "Key=Proyecto,Value=$TAG_PROY" "Key=Plataforma,Value=$TAG_PLAT"

echo
echo "Listo. Verificacion rapida:"
aws logs describe-metric-filters --log-group-name "$LOG_GROUP" --query 'metricFilters[].filterName' --output text
aws cloudwatch describe-alarms --alarm-names "$ALARMA" --query 'MetricAlarms[0].[AlarmName,StateValue]' --output text

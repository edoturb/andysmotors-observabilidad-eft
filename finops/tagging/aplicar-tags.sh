#!/usr/bin/env bash
#
# EP4 ADY1103 - Aplica la taxonomia de etiquetas (taxonomia-etiquetas.md) a
# TODOS los recursos del caso AndysMotors, usando la misma API que respalda
# la consola de Tag Editor: Resource Groups Tagging API
# (resourcegroupstaggingapi:TagResources).
#
# Esto NO reemplaza la captura de pantalla pedida por la pauta: se debe
# etiquetar una vez tambien desde la consola -> Resource Groups & Tag Editor
# -> "Add tags" (para la evidencia visual), y correr este script para que el
# etiquetado sea reproducible e identico cada vez que se recrea el entorno
# (por ejemplo, despues de un terraform destroy/apply).
#
# Requisitos: aws-cli v2 configurado con las credenciales del Learner Lab,
# jq.
#
# Uso:
#   cd finops/tagging
#   RESPONSABLE="tu.correo@duocuc.cl" ./aplicar-tags.sh

set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
PROYECTO="${PROYECTO:-andys-motors}"
ENTORNO="${ENTORNO:-laboratorio}"
RESPONSABLE="${RESPONSABLE:?Define RESPONSABLE, ej: RESPONSABLE=tu.nombre@andysmotors-consultoria.cl ./aplicar-tags.sh}"

command -v jq >/dev/null 2>&1 || { echo "ERROR: falta 'jq'." >&2; exit 1; }
command -v aws >/dev/null 2>&1 || { echo "ERROR: falta 'aws-cli'." >&2; exit 1; }

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
echo "==> Cuenta: $ACCOUNT_ID | Region: $REGION"

# --- Helper: tagea un lote de ARNs con un set de tags dado -------------------
tag_lote() {
  local tags_json="$1"; shift
  # No usar "local arns=("$@")" a secas: cuando el array de origen esta vacio,
  # el patron "${ARR[@]:-}" usado en cada llamada (necesario para no romper
  # con `set -u` si ARR tiene 0 elementos) en realidad SI inyecta un argumento
  # (una cadena vacia), no cero argumentos. Sin este filtro, ${#arns[@]} daba
  # 1 en vez de 0 y el script intentaba taggear un ARN vacio contra la API.
  local arns=()
  for a in "$@"; do
    [[ -n "$a" ]] && arns+=("$a")
  done

  if [[ ${#arns[@]} -eq 0 ]]; then
    echo "    (sin recursos de este tipo, se omite)"
    return 0
  fi

  echo "    Etiquetando ${#arns[@]} recurso(s)..."
  aws resourcegroupstaggingapi tag-resources \
    --region "$REGION" \
    --resource-arn-list "${arns[@]}" \
    --tags "$tags_json" \
    --output json | jq -c '.FailedResourcesMap // {}'
}

# --- 1) Instancias EC2 del caso ----------------------------------------------
#
# El entorno real de AndysMotors (EP3/EP4) corre en una sola instancia
# "andys-motors" con las 6 plataformas + Postgres + HAProxy en contenedores
# Docker (ver Informe EP3, seccion 3.1). Si tu despliegue usa en cambio el
# Terraform multi-instancia de infra/ (topologia "completa" o "compacta" con
# tag Proyecto=andys-motors), el script detecta ambos casos.
echo ""
echo "==> [1/5] Instancias EC2"

mapfile -t EC2_ARNS < <(
  { aws ec2 describe-instances --region "$REGION" \
      --filters "Name=tag:Name,Values=andys-motors,andys-motors-*" "Name=instance-state-name,Values=running,stopped" \
      --query "Reservations[].Instances[].InstanceId" --output text
    aws ec2 describe-instances --region "$REGION" \
      --filters "Name=tag:Proyecto,Values=${PROYECTO}" "Name=instance-state-name,Values=running,stopped" \
      --query "Reservations[].Instances[].InstanceId" --output text
  } | tr '\t' '\n' | sort -u | sed "/^$/d" \
    | sed "s#^#arn:aws:ec2:${REGION}:${ACCOUNT_ID}:instance/#"
)

# Cada instancia conoce su propio Rol (etiqueta Terraform) o, si no existe
# (caso de la instancia unica "andys-motors" de EP3/EP4, creada manualmente),
# se asume que aloja todas las plataformas de negocio ("multi-plataforma").
for arn in "${EC2_ARNS[@]:-}"; do
  [[ -z "$arn" ]] && continue
  instance_id="${arn##*/}"
  rol="$(aws ec2 describe-tags --region "$REGION" \
    --filters "Name=resource-id,Values=${instance_id}" "Name=key,Values=Rol" \
    --query "Tags[0].Value" --output text 2>/dev/null || true)"
  [[ -z "$rol" || "$rol" == "None" ]] && rol="aplicacion"

  case "$rol" in
    aplicacion)     plataforma="multi-plataforma"; cc="CC-OPERACIONES" ;;
    borde)          plataforma="borde";            cc="CC-INFRAESTRUCTURA" ;;
    base-de-datos)  plataforma="base-de-datos";    cc="CC-INFRAESTRUCTURA" ;;
    monitoreo*)     plataforma="observabilidad";   cc="CC-OBSERVABILIDAD" ;;
    # El patron "monitoreo*" cubre tanto Rol=monitoreo (infra/compute.tf) como
    # Rol=monitoreo-estudiante (infra/monitoreo_estudiante.tf, Prometheus/Grafana
    # de la EP2): con un match exacto "monitoreo)" esta ultima caia en el
    # default "sin-clasificar", perdiendo su CentroDeCostos de observabilidad.
    *)              plataforma="sin-clasificar";   cc="CC-INFRAESTRUCTURA" ;;
  esac

  tags_json=$(jq -n \
    --arg entorno "$ENTORNO" --arg resp "$RESPONSABLE" --arg cc "$cc" \
    --arg proyecto "$PROYECTO" --arg plataforma "$plataforma" \
    '{Entorno:$entorno, Responsable:$resp, CentroDeCostos:$cc, Proyecto:$proyecto, Plataforma:$plataforma}')

  echo "    $instance_id (Rol=$rol) -> CentroDeCostos=$cc Plataforma=$plataforma"
  tag_lote "$tags_json" "$arn"
done

# --- 2) Log Groups de CloudWatch ---------------------------------------------
#
# En EP3 se creo /andysmotors/plataformas (6 Log Streams: web, stock, agenda,
# crm, pagos, gateway). El filtro cubre ese nombre y cualquier otro que
# empiece por /andysmotors o /andys-motors.
echo ""
echo "==> [2/5] Log Groups (prefijo /andysmotors o /andys-motors)"

mapfile -t LOG_ARNS < <(
  aws logs describe-log-groups --region "$REGION" \
    --query "logGroups[?starts_with(logGroupName, '/andysmotors') || starts_with(logGroupName, '/andys-motors')].arn" \
    --output text | tr '\t' '\n' | sed 's/:\*$//'
)
# describe-log-groups devuelve el ARN con un sufijo ":*" (formato interno de
# CloudWatch Logs, usado para IAM). La Resource Groups Tagging API -y el
# TagResource nativo de Logs- exigen el ARN exacto del log group, sin ese
# sufijo: con el "*" incluido, tag-resources falla la validacion del ARN.

tags_obs=$(jq -n \
  --arg entorno "$ENTORNO" --arg resp "$RESPONSABLE" \
  --arg proyecto "$PROYECTO" \
  '{Entorno:$entorno, Responsable:$resp, CentroDeCostos:"CC-OBSERVABILIDAD", Proyecto:$proyecto, Plataforma:"observabilidad"}')

tag_lote "$tags_obs" "${LOG_ARNS[@]:-}"

# --- 3) Topicos SNS (alertas de EP3 + presupuesto de EP4) -------------------
#
# EP3 ya creo el topico "andysmotors-alertas" (alarma AndysMotors-Agenda-
# Silenciosa). EP4 agrega "andysmotors-presupuesto" (ver
# ../alarma-presupuesto/crear-alarma-sns.sh). Se etiquetan ambos si existen.
echo ""
echo "==> [3/5] Topicos SNS (andysmotors-alertas, andysmotors-presupuesto)"

mapfile -t SNS_ARNS < <(
  aws sns list-topics --region "$REGION" \
    --query "Topics[?contains(TopicArn, 'andysmotors-alertas') || contains(TopicArn, 'andysmotors-presupuesto') || contains(TopicArn, 'andys-motors') || contains(TopicArn, 'andysmotors-eft')].TopicArn" \
    --output text | tr '\t' '\n'
)

if [[ -n "${SNS_ARNS[*]:-}" ]]; then
  tag_lote "$tags_obs" "${SNS_ARNS[@]}"
else
  echo "    (ningun topico SNS encontrado aun; correr alarma-presupuesto/crear-alarma-sns.sh)"
fi

# --- 4) Alarmas de CloudWatch -------------------------------------------------
#
# EP3 ya creo la alarma "AndysMotors-Agenda-Silenciosa". EP4 agrega una
# alarma de presupuesto con nombre que tambien empieza por "AndysMotors-".
echo ""
echo "==> [4/5] Alarmas de CloudWatch (prefijo AndysMotors-)"

mapfile -t ALARM_ARNS < <(
  aws cloudwatch describe-alarms --region "$REGION" \
    --alarm-name-prefix "AndysMotors-" \
    --query "MetricAlarms[].AlarmArn" --output text | tr '\t' '\n'
)
tag_lote "$tags_obs" "${ALARM_ARNS[@]:-}"

# --- 5) Dashboards de CloudWatch ----------------------------------------------
#
# EP3 ya creo "AndysMotors-Infraestructura" y "AndysMotors-Negocio".
echo ""
echo "==> [5/5] Dashboards de CloudWatch (prefijo AndysMotors-)"

mapfile -t DASH_ARNS < <(
  aws cloudwatch list-dashboards --region "$REGION" \
    --dashboard-name-prefix "AndysMotors-" \
    --query "DashboardEntries[].DashboardArn" --output text | tr '\t' '\n'
)
tag_lote "$tags_obs" "${DASH_ARNS[@]:-}"

echo ""
echo "==> Listo. Verifica cada tipo de recurso en su propia consola (EC2 > Tags,"
echo "    CloudWatch Logs > Tags, SNS > Tags, CloudWatch Alarms/Dashboards > Tags)"
echo "    y luego corre ./auditar-tags.sh para la evidencia de auditoria por CLI."

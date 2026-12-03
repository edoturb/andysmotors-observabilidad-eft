#!/usr/bin/env bash
#
# EFT ADY1103 (AC-6) - Completa la taxonomia en los recursos que Terraform crea
# con una sola etiqueta (Proyecto): volumenes EBS, grupos de seguridad y sus reglas.
# Criterio de atribucion de costo:
#   - Volumen EBS      -> hereda CentroDeCostos y Plataforma de la instancia a la que esta adjunto.
#   - Grupo de seguridad -> segun su nombre (monitoreo -> observabilidad, borde -> borde, app -> multi-plataforma).
#   - Regla de SG      -> hereda del grupo de seguridad al que pertenece.
# Uso:  RESPONSABLE="tu.correo@duocuc.cl" ./completar-tags-red-y-discos.sh
set -euo pipefail
REGION="${AWS_REGION:-us-east-1}"; export AWS_DEFAULT_REGION="$REGION"
PROYECTO="${PROYECTO:-andys-motors}"; ENTORNO="${ENTORNO:-laboratorio}"
RESPONSABLE="${RESPONSABLE:?Define RESPONSABLE}"

etiquetar() {  # cc plataforma recurso...
  local cc="$1" pl="$2"; shift 2
  [[ $# -eq 0 ]] && return 0
  aws ec2 create-tags --resources "$@" --tags \
    "Key=Entorno,Value=$ENTORNO" "Key=Responsable,Value=$RESPONSABLE" \
    "Key=CentroDeCostos,Value=$cc" "Key=Proyecto,Value=$PROYECTO" "Key=Plataforma,Value=$pl"
  echo "    $# recurso(s) -> CentroDeCostos=$cc Plataforma=$pl"
}

echo "==> [1/3] Volumenes EBS (heredan de su instancia)"
while read -r vol inst; do
  [[ -z "$vol" || "$inst" == "None" ]] && continue
  cc=$(aws ec2 describe-tags --filters "Name=resource-id,Values=$inst" "Name=key,Values=CentroDeCostos" --query 'Tags[0].Value' --output text)
  pl=$(aws ec2 describe-tags --filters "Name=resource-id,Values=$inst" "Name=key,Values=Plataforma" --query 'Tags[0].Value' --output text)
  echo "    $vol (instancia $inst)"; etiquetar "$cc" "$pl" "$vol"
done < <(aws ec2 describe-volumes --filters "Name=tag:Proyecto,Values=$PROYECTO" --query 'Volumes[].[VolumeId,Attachments[0].InstanceId]' --output text)

echo "==> [2/3] Grupos de seguridad (segun su nombre)"
declare -A CC PL
while read -r sg nombre; do
  case "$nombre" in
    *monitoreo*) c="CC-OBSERVABILIDAD"; p="observabilidad" ;;
    *borde*)     c="CC-INFRAESTRUCTURA"; p="borde" ;;
    *datos*)     c="CC-INFRAESTRUCTURA"; p="base-de-datos" ;;
    *)           c="CC-INFRAESTRUCTURA"; p="multi-plataforma" ;;
  esac
  CC[$sg]="$c"; PL[$sg]="$p"
  echo "    $sg ($nombre)"; etiquetar "$c" "$p" "$sg"
done < <(aws ec2 describe-security-groups --filters "Name=tag:Proyecto,Values=$PROYECTO" --query 'SecurityGroups[].[GroupId,GroupName]' --output text)

echo "==> [3/3] Reglas de grupos de seguridad (heredan del grupo)"
declare -A LOTE
while read -r regla sg; do
  [[ -z "${CC[$sg]:-}" ]] && continue
  LOTE[$sg]+="$regla "
done < <(aws ec2 describe-security-group-rules --filters "Name=tag:Proyecto,Values=$PROYECTO" --query 'SecurityGroupRules[].[SecurityGroupRuleId,GroupId]' --output text)
for sg in "${!LOTE[@]}"; do
  # shellcheck disable=SC2086
  etiquetar "${CC[$sg]}" "${PL[$sg]}" ${LOTE[$sg]}
done
echo "Listo. Verifica con: ./auditar-tags.sh"

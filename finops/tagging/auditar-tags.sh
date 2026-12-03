#!/usr/bin/env bash
#
# EP4 ADY1103 - Auditoria de cumplimiento de la taxonomia de etiquetas, via
# Resource Groups Tagging API (la misma API que usa Tag Editor), sin
# depender de la consola.
#
# Para cada recurso del caso AndysMotors, reporta que claves obligatorias de
# la taxonomia (Entorno, Responsable, CentroDeCostos, Proyecto, Plataforma)
# tiene y cuales le faltan.
#
# Uso:
#   cd finops/tagging
#   ./auditar-tags.sh                 # imprime tabla en pantalla
#   ./auditar-tags.sh > auditoria.txt # guarda la evidencia para el informe

set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
CLAVES_OBLIGATORIAS=("Entorno" "Responsable" "CentroDeCostos" "Proyecto" "Plataforma")

command -v jq >/dev/null 2>&1 || { echo "ERROR: falta 'jq'." >&2; exit 1; }

echo "=== Auditoria de etiquetado FinOps - AndysMotors ==="
echo "Region: $REGION | Fecha: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "Claves obligatorias: ${CLAVES_OBLIGATORIAS[*]}"
echo ""

# get-resources devuelve TODOS los recursos con al menos una etiqueta, de
# cualquier tipo soportado por la Resource Groups Tagging API (EC2, Log
# Groups, SNS, alarmas, dashboards, entre otros). Se filtra despues por
# nombre para quedarnos solo con los del caso.
RAW="$(aws resourcegroupstaggingapi get-resources --region "$REGION" --output json)"

# El filtro no puede depender solo del ARN: el ARN de una instancia EC2 es
# arn:aws:ec2:region:cuenta:instance/i-xxxxx (sin "andys-motors" en ningun
# lado), a diferencia de Log Groups, topicos SNS, alarmas y dashboards, cuyo
# ARN si incluye el nombre. Con el filtro original, las instancias EC2 -ya
# etiquetadas correctamente por aplicar-tags.sh- quedaban excluidas de la
# auditoria sin ningun aviso. Se agrega una segunda condicion que matchea
# por el VALOR de la etiqueta Proyecto, cubriendo tambien el caso EC2.
echo "$RAW" | jq -r '
  .ResourceTagMappingList[]
  | select(
      (.ResourceARN | test("andysmotors|andys-motors"; "i"))
      or ((.Tags // []) | any(.Key == "Proyecto" and (.Value | test("andys-motors"; "i"))))
    )
  | {arn: .ResourceARN, tags: (.Tags // [] | map({(.Key): .Value}) | add // {})}
' | jq -s '.' > /tmp/auditoria_recursos.json 2>/dev/null || echo '[]' > /tmp/auditoria_recursos.json

TOTAL=$(jq 'length' /tmp/auditoria_recursos.json)

if [[ "$TOTAL" -eq 0 ]]; then
  echo "No se encontraron recursos con el nombre 'andysmotors' o 'andys-motors' con al menos"
  echo "una etiqueta. Corre primero ./aplicar-tags.sh."
  exit 0
fi

printf "%-70s %-10s %-12s %-18s %-10s %-16s %s\n" \
  "RECURSO (ARN)" "Entorno" "Responsable" "CentroDeCostos" "Proyecto" "Plataforma" "CUMPLE"
printf '%.0s-' {1..160}; echo ""

CUMPLEN=0
NO_CUMPLEN=0

jq -c '.[]' /tmp/auditoria_recursos.json | while read -r recurso; do
  arn=$(echo "$recurso" | jq -r '.arn')
  entorno=$(echo "$recurso" | jq -r '.tags.Entorno // "-"')
  resp=$(echo "$recurso" | jq -r '.tags.Responsable // "-"')
  cc=$(echo "$recurso" | jq -r '.tags.CentroDeCostos // "-"')
  proyecto=$(echo "$recurso" | jq -r '.tags.Proyecto // "-"')
  plataforma=$(echo "$recurso" | jq -r '.tags.Plataforma // "-"')

  faltantes=""
  for clave in "${CLAVES_OBLIGATORIAS[@]}"; do
    valor=$(echo "$recurso" | jq -r --arg k "$clave" '.tags[$k] // "-"')
    [[ "$valor" == "-" ]] && faltantes="${faltantes}${clave} "
  done

  if [[ -z "$faltantes" ]]; then
    estado="CUMPLE"
  else
    estado="NO CUMPLE (falta: ${faltantes% })"
  fi

  arn_corto="${arn:0:68}"
  printf "%-70s %-10s %-12s %-18s %-10s %-16s %s\n" \
    "$arn_corto" "$entorno" "${resp:0:12}" "$cc" "$proyecto" "$plataforma" "$estado"
done

echo ""
echo "=== Resumen ==="
echo "Total de recursos revisados: $TOTAL"
jq -r --argjson claves "$(printf '%s\n' "${CLAVES_OBLIGATORIAS[@]}" | jq -R . | jq -s .)" '
  [.[] | select(($claves - (.tags | keys)) == [])] | length
' /tmp/auditoria_recursos.json | xargs -I{} echo "Recursos que CUMPLEN la taxonomia completa: {}"
jq -r --argjson claves "$(printf '%s\n' "${CLAVES_OBLIGATORIAS[@]}" | jq -R . | jq -s .)" '
  [.[] | select(($claves - (.tags | keys)) != [])] | length
' /tmp/auditoria_recursos.json | xargs -I{} echo "Recursos que NO cumplen (incompletos): {}"

rm -f /tmp/auditoria_recursos.json

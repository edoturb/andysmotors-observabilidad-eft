#!/usr/bin/env bash
# Carga los 3 dashboards en Grafana por API.
# Uso (desde la carpeta grafana/):  GRAFANA_IP=54.x.x.x GRAFANA_PASSWORD='...' ./cargar-dashboards.sh
set -euo pipefail
IP="${GRAFANA_IP:?Define GRAFANA_IP}"; PASS="${GRAFANA_PASSWORD:?Define GRAFANA_PASSWORD}"
BASE="http://$IP:3000"
UID_DS=$(curl -s -u "admin:$PASS" "$BASE/api/datasources/name/Prometheus" | sed -E 's/.*"uid":"([^"]+)".*/\1/')
echo "Datasource uid: $UID_DS"
for f in dashboards/*.json; do
  echo -n "Cargando $f ... "
  sed "s/__DS_UID__/$UID_DS/g" "$f" | curl -s -u "admin:$PASS" -X POST "$BASE/api/dashboards/db" -H 'Content-Type: application/json' --data-binary @- ; echo
done
echo "Listo: $BASE/dashboards"

#!/usr/bin/env bash
# EFT ADY1103 - Dashboard unificado de CloudWatch del incidente (AC-4, indicador 6).
# Une en una pantalla: estado de la alarma, las 4 metricas personalizadas (nacidas
# de los logs por filtros metricos) y consultas Logs Insights sobre el Log Group.
# Se ejecuta en la instancia de la app:  bash crear-dashboard.sh
# Prueba variantes del grafico de metricas de la mas completa a la mas simple y
# conserva la primera que la API de CloudWatch acepte.
set -euo pipefail
export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
export R="$AWS_DEFAULT_REGION" NOMBRE="AndysMotors-Incidente-Unificado" LG="/andysmotors/plataformas"
export ACC=$(aws sts get-caller-identity --query Account --output text)
export EMAIL="${EMAIL:-edua.urbina@duocuc.cl}"

python3 - <<'PY'
import json, os, subprocess, sys
R, N, LG, ACC = os.environ["R"], os.environ["NOMBRE"], os.environ["LG"], os.environ["ACC"]
ARN = f"arn:aws:cloudwatch:{R}:{ACC}:alarm:AndysMotors-AgendamientosDescartados"
METRICAS = [["AndysMotors","AgendamientosDescartados",{"label":"Agendamientos descartados sin guardar"}],
            ["AndysMotors","OportunidadesSinCliente",{"label":"Oportunidades sin cliente"}],
            ["AndysMotors","ErroresDependencias",{"label":"Errores de dependencias"}],
            ["AndysMotors","PagosNoRegistrados",{"label":"Pagos no registrados en BD"}]]

def grafico(nivel):
    p = {"title":"Eventos de negocio detectados en los logs (por minuto)","region":R,"view":"timeSeries",
         "stat":"Sum","period":60,"metrics":METRICAS}
    if nivel <= 1: p["yAxis"] = {"left":{"min":0}}
    if nivel == 0: p["annotations"] = {"alarms":[ARN]}
    return {"type":"metric","x":6,"y":2,"width":18,"height":6,"properties":p}

def cuerpo(nivel):
    q = lambda s: f"SOURCE '{LG}' | {s}"
    return {"widgets":[
     {"type":"text","x":0,"y":0,"width":24,"height":2,"properties":{"markdown":f"# Andys Motors - Incidente INC-2026-1114 (vista unificada)\nLogs de las 6 plataformas en **{LG}** -> filtros metricos -> metricas **AndysMotors** -> alarma -> SNS."}},
     {"type":"alarm","x":0,"y":2,"width":6,"height":6,"properties":{"title":"Estado de la alarma de negocio","alarms":[ARN]}},
     grafico(nivel),
     {"type":"log","x":0,"y":8,"width":12,"height":7,"properties":{"title":"Warnings y errores por plataforma (por minuto)","region":R,"view":"timeSeries","stacked":True,
       "query":q("filter nivel in ['warn','error'] | stats count(*) as eventos by bin(1m), servicio")}},
     {"type":"log","x":12,"y":8,"width":12,"height":7,"properties":{"title":"Eventos criticos por mensaje","region":R,"view":"bar",
       "query":q("filter nivel in ['warn','error'] | stats count(*) as total by mensaje | sort total desc")}},
     {"type":"log","x":0,"y":15,"width":24,"height":8,"properties":{"title":"Ultimos agendamientos descartados (log original con sucursal y request_id)","region":R,"view":"table",
       "query":q("fields @timestamp, servicio, nivel, mensaje, sucursal, request_id | filter mensaje = 'agendamiento descartado sin persistir' | sort @timestamp desc | limit 20")}}]}

for nivel in (0, 1, 2):
    open("/tmp/dash.json","w").write(json.dumps(cuerpo(nivel)))
    r = subprocess.run(["aws","cloudwatch","put-dashboard","--dashboard-name",N,"--dashboard-body","file:///tmp/dash.json"],capture_output=True,text=True)
    if r.returncode == 0:
        print(f"Dashboard creado (variante {nivel}): {N}"); break
    print(f"Variante {nivel} rechazada:", (r.stderr or r.stdout).strip()[:400])
else:
    sys.exit("No se pudo crear el dashboard")
PY

aws cloudwatch tag-resource --resource-arn "arn:aws:cloudwatch::$ACC:dashboard/$NOMBRE" \
  --tags Key=Entorno,Value=laboratorio Key=Responsable,Value="$EMAIL" Key=CentroDeCostos,Value=CC-OBSERVABILIDAD Key=Proyecto,Value=andys-motors Key=Plataforma,Value=observabilidad 2>/dev/null \
  || echo "(etiquetas del dashboard: se aplican despues con finops/tagging/aplicar-tags.sh)"
echo "Abrelo en: https://$R.console.aws.amazon.com/cloudwatch/home?region=$R#dashboards:name=$NOMBRE"

#!/usr/bin/env python3
"""Genera los 3 dashboards de Grafana (JSON) del EFT. Solo stdlib.
Uso: python3 generar_dashboards.py   -> escribe dashboards/*.json
El placeholder __DS_UID__ lo reemplaza cargar-dashboards.sh con el uid real del datasource."""
import json, pathlib

DS = {"type": "prometheus", "uid": "__DS_UID__"}
OUT = pathlib.Path(__file__).parent / "dashboards"
OUT.mkdir(exist_ok=True)

def steps(*pairs):
    # pairs: (valor_desde, color); el primero es la base (None)
    return {"mode": "absolute", "steps": [{"value": v, "color": c} for v, c in pairs]}

def target(expr, legend="", instant=False, fmt=None, ref="A"):
    t = {"datasource": DS, "expr": expr, "legendFormat": legend, "refId": ref, "instant": instant, "range": not instant}
    if fmt: t["format"] = fmt
    return t

_id = [0]
def panel(tipo, titulo, x, y, w, h, targets, unit="short", th=None, desc="", mn=None, mx=None, extra=None, axis=None, decimals=None, opts=None):
    _id[0] += 1
    defaults = {"unit": unit, "thresholds": th or steps((None, "green")), "color": {"mode": "thresholds"} if th else {"mode": "palette-classic"}}
    if mn is not None: defaults["min"] = mn
    if mx is not None: defaults["max"] = mx
    if decimals is not None: defaults["decimals"] = decimals
    if tipo == "timeseries":
        defaults["custom"] = {"drawStyle": "line", "lineWidth": 2, "fillOpacity": 15, "showPoints": "never",
                              "axisLabel": axis or "", "thresholdsStyle": {"mode": "line"} if th else {"mode": "off"}}
        if extra: defaults["custom"].update(extra)
    p = {"id": _id[0], "type": tipo, "title": titulo, "description": desc, "datasource": DS,
         "gridPos": {"x": x, "y": y, "w": w, "h": h}, "targets": targets,
         "fieldConfig": {"defaults": defaults, "overrides": []}, "options": opts or {}}
    return p

def dash(uid, titulo, tags, paneles):
    return {"dashboard": {"uid": uid, "title": titulo, "tags": tags, "timezone": "browser", "schemaVersion": 39,
            "refresh": "10s", "time": {"from": "now-30m", "to": "now"}, "panels": paneles, "editable": True,
            "id": None, "version": 0}, "overwrite": True}

STAT_OPTS = {"reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}, "colorMode": "background", "graphMode": "area", "textMode": "value"}
GAUGE_OPTS = {"reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}, "showThresholdLabels": True, "showThresholdMarkers": True}
LEG = {"legend": {"displayMode": "table", "placement": "bottom", "calcs": ["lastNotNull", "max"]}, "tooltip": {"mode": "multi"}}

# ============================ 1. INFRAESTRUCTURA ============================
P95 = 'histogram_quantile(0.95, sum by (le, servicio) (rate(http_request_duration_seconds_bucket[2m])))'
infra = [
 panel("stat", "Targets monitoreados activos (%)", 0, 0, 6, 4,
       [target("100 * sum(up) / count(up)", instant=True)], "percent",
       steps((None, "red"), (90, "yellow"), (100, "green")), "Prometheus: porcentaje de targets que responden (up=1).", 0, 100, opts=STAT_OPTS, decimals=0),
 panel("gauge", "Disponibilidad técnica (%) - SLO 99,5 / SLA 99,0", 6, 0, 6, 4,
       [target('100 * (1 - (sum(rate(http_requests_total{status_code=~"5.."}[2m])) or vector(0)) / sum(rate(http_requests_total[2m])))', instant=True)],
       "percent", steps((None, "red"), (99.0, "yellow"), (99.5, "green")), "Respuestas no-5xx / totales, todas las plataformas. Rojo bajo el SLA (99,0 %), amarillo bajo el SLO (99,5 %).", 90, 100, opts=GAUGE_OPTS, decimals=2),
 panel("gauge", "Memoria usada por servidor (%)", 12, 0, 6, 4,
       [target("(1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes) * 100", "{{instance}}", instant=True)],
       "percent", steps((None, "green"), (70, "yellow"), (85, "red")), "node_exporter. Umbrales alineados con la alerta MemoriaAlta (>85 %).", 0, 100, opts=GAUGE_OPTS, decimals=0),
 panel("stat", "Latencia p95 de Pagos (s) - SLO 2 s / SLA 3 s", 18, 0, 6, 4,
       [target('histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{servicio="pagos"}[2m])))', instant=True)],
       "s", steps((None, "green"), (2, "yellow"), (3, "red")), "Post-mortem 4.4: Pagos llego a 7,4 s p95 durante el incidente.", opts=STAT_OPTS, decimals=2),
 panel("timeseries", "CPU por servidor (%)", 0, 4, 12, 8,
       [target('100 - (avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[2m])) * 100)', "{{instance}}")],
       "percent", steps((None, "green"), (70, "yellow"), (85, "red")), "En el incidente real la CPU maxima fue 46 %: la infraestructura 'estaba sana'.", 0, 100, axis="CPU (%)", opts=LEG),
 panel("timeseries", "Latencia p95 por plataforma (s)", 12, 4, 12, 8,
       [target(P95, "{{servicio}}")], "s", steps((None, "green"), (2, "yellow"), (3, "red")),
       "Metrica RED (Duration). Linea amarilla = SLO 2 s, roja = SLA 3 s.", 0, axis="Segundos (p95)", opts=LEG),
 panel("timeseries", "Latencia p95 de dependencias (s): proveedor externo y BD", 0, 12, 12, 8,
       [target("histogram_quantile(0.95, sum by (le, destino) (rate(dependencia_request_duration_seconds_bucket[2m])))", "{{destino}}")],
       "s", steps((None, "green"), (2, "yellow"), (3, "red")), "Lo que otra plataforma o el proveedor tarda en responder. Escenario gateway_lento.", 0, axis="Segundos (p95)", opts=LEG),
 panel("timeseries", "Errores 5xx por plataforma (req/s)", 12, 12, 12, 8,
       [target('sum by (servicio) (rate(http_requests_total{status_code=~"5.."}[2m])) or label_replace(vector(0), "servicio", "sin errores", "", "")', "{{servicio}}")],
       "reqps", steps((None, "green"), (0.1, "red")), "Metrica RED (Errors).", 0, axis="Peticiones/s", opts=LEG),
 panel("bargauge", "Peticiones por segundo por plataforma (req/s)", 0, 20, 12, 7,
       [target("sum by (servicio) (rate(http_requests_total[2m]))", "{{servicio}}", instant=True)],
       "reqps", steps((None, "blue")), "Metrica RED (Rate).", 0, opts={"reduceOptions": {"calcs": ["lastNotNull"]}, "orientation": "horizontal", "displayMode": "gradient"}, decimals=2),
 panel("gauge", "Disco usado por servidor (%)", 0, 27, 8, 7,
       [target('100 * (1 - node_filesystem_avail_bytes{mountpoint="/",fstype!~"tmpfs|overlay"} / node_filesystem_size_bytes{mountpoint="/",fstype!~"tmpfs|overlay"})', "{{instance}}", instant=True)],
       "percent", steps((None, "green"), (70, "yellow"), (85, "red")), "node_exporter (sistema de archivos raiz). Umbrales alineados con la alerta DiscoLleno (>85 %).", 0, 100, opts=GAUGE_OPTS, decimals=0),
 panel("timeseries", "Red por servidor: recibido y enviado (bytes/s)", 8, 27, 16, 7,
       [target('sum by (instance) (rate(node_network_receive_bytes_total{device!~"lo|docker.*|br-.*|veth.*"}[2m]))', "{{instance}} recibido", ref="A"),
        target('sum by (instance) (rate(node_network_transmit_bytes_total{device!~"lo|docker.*|br-.*|veth.*"}[2m]))', "{{instance}} enviado", ref="B")],
       "Bps", None, "node_exporter. Trafico de red de cada instancia; sube con el correo masivo de la campana.", 0, axis="Bytes por segundo", opts=LEG),
 panel("table", "Estado de cada target de Prometheus (1 = UP)", 12, 20, 12, 7,
       [target("up", instant=True, fmt="table")], "short", steps((None, "red"), (1, "green")),
       "Prueba de que todos los exporters responden.", opts={"showHeader": True}),
]
# columnas utiles de la tabla
infra[-1]["transformations"] = [{"id": "organize", "options": {"excludeByName": {"Time": True, "__name__": True}}}]

# ============================ 2. NEGOCIO ============================
W = "[5m]"
neg = [
 panel("gauge", "Agendamientos realmente guardados (%) - SLO 99 / SLA 98", 0, 0, 6, 5,
       [target(f"100 * (sum(increase(agendamientos_confirmados_total{W})) or vector(0)) / (sum(increase(agendamientos_solicitados_total{W})) or vector(0))", instant=True)],
       "percent", steps((None, "red"), (98, "yellow"), (99, "green")), "Confirmados en BD / solicitados por el cliente. Es la senal que el post-mortem no tenia.", 0, 100, opts=GAUGE_OPTS, decimals=1),
 panel("gauge", "Oportunidades con cliente asociado (%)", 6, 0, 6, 5,
       [target(f"100 * (sum(increase(oportunidades_vinculadas_total{W})) or vector(0)) / (sum(increase(oportunidades_creadas_total{W})) or vector(0))", instant=True)],
       "percent", steps((None, "red"), (98, "yellow"), (99, "green")), "Vinculadas / creadas en el CRM.", 0, 100, opts=GAUGE_OPTS, decimals=1),
 panel("stat", "Pagos rechazados o con error (%) - normal 4 %", 12, 0, 6, 5,
       [target(f'100 * (sum(increase(pagos_total{{resultado!="aprobado"}}{W})) or vector(0)) / (sum(increase(pagos_total{W})) or vector(0))', instant=True)],
       "percent", steps((None, "green"), (8, "yellow"), (20, "red")), "Normal 4 % segun el post-mortem; en la simulacion el nivel base ronda 5-6 % (incluye pagos con error). Durante el incidente llego a 55,6 %.", 0, 100, opts=STAT_OPTS, decimals=1),
 panel("stat", "Monto transado en la ultima hora (CLP)", 18, 0, 6, 5,
       [target("(sum(increase(monto_transado_clp_total[1h])) or vector(0))", instant=True)],
       "suffix: CLP", steps((None, "blue")), "Pagos aprobados.", opts=STAT_OPTS, decimals=0),
 panel("timeseries", "Agendamientos: solicitados vs. confirmados (cada 5 min)", 0, 5, 12, 8,
       [target(f"(sum(increase(agendamientos_solicitados_total{W})) or vector(0))", "Solicitados por clientes"),
        target(f"(sum(increase(agendamientos_confirmados_total{W})) or vector(0))", "Guardados en la base de datos", ref="B")],
       "short", None, "Cuando las dos curvas se separan, hay clientes con confirmacion que no existe (agenda_silenciosa).", 0, axis="Agendamientos / 5 min", opts=LEG),
 panel("timeseries", "Oportunidades: creadas vs. vinculadas a un cliente (cada 5 min)", 12, 5, 12, 8,
       [target(f"(sum(increase(oportunidades_creadas_total{W})) or vector(0))", "Creadas"),
        target(f"(sum(increase(oportunidades_vinculadas_total{W})) or vector(0))", "Con cliente asociado", ref="B")],
       "short", None, "Cuando se separan, los vendedores no ven a sus clientes (crm_huerfano).", 0, axis="Oportunidades / 5 min", opts=LEG),
 panel("timeseries", "Pagos por resultado (cada 5 min)", 0, 13, 12, 8,
       [target(f"sum by (resultado) (increase(pagos_total{W}))", "{{resultado}}")],
       "short", None, "aprobado / rechazado / error.", 0, axis="Pagos / 5 min", opts=LEG,
       extra={"drawStyle": "bars", "stacking": {"mode": "normal"}, "fillOpacity": 70}),
 panel("piechart", "Reparto de pagos en los ultimos 30 min", 12, 13, 12, 8,
       [target("sum by (resultado) (increase(pagos_total[30m]))", "{{resultado}}", instant=True)],
       "short", None, "Proporcion de pagos aprobados vs. fallidos.", opts={"reduceOptions": {"calcs": ["lastNotNull"]}, "legend": {"displayMode": "table", "placement": "right", "values": ["value", "percent"]}, "pieType": "donut"}),
]

# ============================ 3. COSTOS Y PERDIDAS ============================
V_AG, V_CRM, V_PAG, ABAND = 279720, 186480, 1132200, 0.22
def perd(w):
    ag = f"(((sum(increase(agendamientos_solicitados_total{w})) or vector(0)) - (sum(increase(agendamientos_confirmados_total{w})) or vector(0))) * {V_AG})"
    crm = f"(((sum(increase(oportunidades_creadas_total{w})) or vector(0)) - (sum(increase(oportunidades_vinculadas_total{w})) or vector(0))) * {V_CRM})"
    pag = f'(clamp_min((sum(increase(pagos_total{{resultado!="aprobado"}}{w})) or vector(0)) - 0.08 * (sum(increase(pagos_total{w})) or vector(0)), 0) * {ABAND} * {V_PAG})'
    return ag, crm, pag
ag_r, crm_r, pag_r = perd("[$__range]")
ag_5, crm_5, pag_5 = perd("[5m]")
COSTO_MES_CLP = 39753   # ver finops/proyeccion-financiera.md (USD 41,84/mes a 950 CLP/USD)
PM = 154843440
cost = [
 panel("stat", "Perdida estimada en el periodo seleccionado (CLP)", 0, 0, 8, 5,
       [target(f"clamp_min({ag_r} + {crm_r} + {pag_r}, 0)", instant=True)],
       "suffix: CLP", steps((None, "green"), (1000000, "yellow"), (10000000, "red")),
       "Agenda: no guardados x $279.720. CRM: sin cliente x $186.480. Pagos: fallidos sobre 8 % (4 % normal + margen de ruido de la simulacion) x 22 % abandono x $1.132.200 (post-mortem 4.2/4.3).", opts=STAT_OPTS, decimals=0),
 panel("stat", "Perdida por minuto en este instante (CLP/min)", 8, 0, 8, 5,
       [target(f"clamp_min(({ag_5} + {crm_5} + {pag_5}) / 5, 0)", instant=True)],
       "suffix: CLP", steps((None, "green"), (50000, "yellow"), (200000, "red")),
       "Responde la pregunta que nadie podia contestar el 14 de noviembre: cuanto dinero perdemos por minuto.", opts=STAT_OPTS, decimals=0),
 panel("stat", "Costo mensual estimado de la observabilidad (CLP)", 16, 0, 8, 5,
       [target(f"vector({COSTO_MES_CLP})", instant=True)],
       "suffix: CLP", steps((None, "blue")), "Instancia de monitoreo + CloudWatch (logs, 4 metricas, alarma, dashboard). Detalle en la proyeccion financiera.", opts=STAT_OPTS, decimals=0),
 panel("timeseries", "Perdida estimada cada 5 minutos por causa (CLP)", 0, 5, 16, 9,
       [target(f"clamp_min({ag_5}, 0)", "Agenda (agendamientos no guardados)"),
        target(f"clamp_min({crm_5}, 0)", "CRM (oportunidades sin cliente)", ref="B"),
        target(f"clamp_min({pag_5}, 0)", "Pagos (rechazos sobre lo normal)", ref="C")],
       "suffix: CLP", None, "Se activa con agenda_silenciosa, crm_huerfano y gateway_rechazos.", 0, axis="CLP / 5 min", opts=LEG,
       extra={"drawStyle": "bars", "stacking": {"mode": "normal"}, "fillOpacity": 70}),
 panel("piechart", "De donde viene la perdida del periodo (CLP)", 16, 5, 8, 9,
       [target(f"clamp_min({ag_r}, 0)", "Agenda", instant=True), target(f"clamp_min({crm_r}, 0)", "CRM", instant=True, ref="B"),
        target(f"clamp_min({pag_r}, 0)", "Pagos", instant=True, ref="C")],
       "suffix: CLP", None, "Composicion de la perdida por causa.", opts={"reduceOptions": {"calcs": ["lastNotNull"]}, "legend": {"displayMode": "table", "placement": "bottom", "values": ["value", "percent"]}, "pieType": "donut"}),
 panel("stat", "Perdida real del incidente INC-2026-1114 (CLP)", 0, 14, 8, 5,
       [target(f"vector({PM})", instant=True)], "suffix: CLP", steps((None, "red")),
       "Post-mortem 4.3: impacto directo total.", opts=STAT_OPTS, decimals=0),
 panel("stat", "Costo anual de observar (CLP)", 8, 14, 8, 5,
       [target(f"vector({COSTO_MES_CLP} * 12)", instant=True)], "suffix: CLP", steps((None, "blue")),
       "Costo mensual x 12.", opts=STAT_OPTS, decimals=0),
 panel("gauge", "Perdida del incidente por cada peso invertido en observar (x)", 16, 14, 8, 5,
       [target(f"vector({PM}) / vector({COSTO_MES_CLP} * 12)", instant=True)], "short",
       steps((None, "red"), (1, "yellow"), (10, "green")), "Mientras mas alto, mas se justifica la inversion. Verde = la perdida de un solo incidente supera 10 veces el costo anual.",
       0, 600, opts=GAUGE_OPTS, decimals=0),
]

for nombre, uid, titulo, tags, ps in [
    ("01-infraestructura", "andys-infra", "Andys Motors - Infraestructura", ["eft", "tecnico"], infra),
    ("02-negocio", "andys-negocio", "Andys Motors - Negocio", ["eft", "ejecutivo"], neg),
    ("03-costos-perdidas", "andys-costos", "Andys Motors - Costos y Perdidas", ["eft", "ejecutivo", "finops"], cost)]:
    (OUT / f"{nombre}.json").write_text(json.dumps(dash(uid, titulo, tags, ps), indent=2, ensure_ascii=False))
    print("OK", nombre, len(ps), "paneles")

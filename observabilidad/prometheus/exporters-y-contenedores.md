# Exporters y contenedores del stack de monitoreo (comentado línea por línea)

> **Dónde se ejecuta cada bloque** está indicado con 🌐 **[EC2 app]**, 🌐 **[EC2 borde]**
> o 🌐 **[EC2 monitoreo]**. Todo esto lo automatiza `infra/scripts/setup-monitoreo.sh`
> desde tu Mac (🖥️ **[MAC]**); aquí se explica qué hace cada comando.

## 🌐 [EC2 app] y [EC2 borde] · Node Exporter (métricas de CPU, memoria, disco y red)

```bash
docker run -d --name node-exporter --restart unless-stopped \  # contenedor en segundo plano; se reinicia solo
  --net="host" \            # usa la red del servidor: expone :9100 directamente en la EC2
  --pid="host" \            # ve los procesos reales del servidor, no solo los del contenedor
  -v "/:/host:ro" \         # monta el disco del servidor en solo lectura para leer sus estadísticas
  prom/node-exporter:latest --path.rootfs=/host   # le indica dónde está el sistema de archivos real
```
Verificación: `curl -s localhost:9100/metrics | head`

## 🌐 [EC2 app] · Postgres Exporter (métricas de la base de datos)

```bash
docker run -d --name postgres-exporter --restart unless-stopped --net="host" \
  -e DATA_SOURCE_NAME="postgresql://<usuario>:<clave>@localhost:5432/andysmotors?sslmode=disable" \
  quay.io/prometheuscommunity/postgres-exporter:latest   # expone :9187
```
`DATA_SOURCE_NAME` es la cadena de conexión; la clave se pasa como variable y **nunca** se escribe en un archivo del repositorio.

## 🌐 [EC2 monitoreo] · Prometheus

```bash
docker run -d --name prometheus --restart unless-stopped \
  -v ~/monitoring/prometheus/prometheus.yml:/etc/prometheus/prometheus.yml:ro \  # configuración (ver prometheus.yml)
  -v prometheus_data:/prometheus \          # volumen persistente: los datos sobreviven a reinicios del contenedor
  -p 9090:9090 \                            # interfaz web y API de consultas PromQL
  prom/prometheus:latest \
  --config.file=/etc/prometheus/prometheus.yml \
  --storage.tsdb.path=/prometheus \         # carpeta donde guarda las series
  --storage.tsdb.retention.time=15d \       # ROTACIÓN: borra datos con más de 15 días
  --storage.tsdb.retention.size=5GB         # ROTACIÓN: o al superar 5 GB, lo que ocurra primero
```

## 🌐 [EC2 monitoreo] · Grafana

```bash
docker run -d --name grafana --restart unless-stopped --net="host" \
  -e GF_SECURITY_ADMIN_USER=admin \
  -e GF_SECURITY_ADMIN_PASSWORD="<tu-clave-grafana>" \   # se pasa por variable de entorno, no se versiona
  -v grafana_data:/var/lib/grafana \                     # volumen persistente: dashboards y datasources
  grafana/grafana:latest                                 # interfaz en :3000
```
Fuente de datos: `http://localhost:9090` (Prometheus, mismo servidor).

# Script de inyección de métricas de negocio — EP4

Publica métricas de negocio de AndysMotors en un namespace propio de CloudWatch
(`AndysMotors/Negocio` por defecto), usando **AWS SDK v3** y **sin credenciales
escritas en el código**.

## Qué mide

| Métrica | Qué representa | Unidad |
|---|---|---|
| `AgendamientosRegistrados` | Visitas agendadas en la plataforma de agenda | Count |
| `OportunidadesCRM` | Oportunidades comerciales creadas en el CRM | Count |
| `PagosProcesados` | Pagos procesados al cerrar una venta | Count |

Cada punto lleva dos dimensiones de **baja cardinalidad**, justificadas en los
comentarios del script:

- `Plataforma`: `agenda` \| `crm` \| `pagos` (3 valores fijos)
- `Sucursal`: `Centro` \| `Norte` \| `Sur` (3 valores fijos)

3 métricas × 3 plataformas × 3 sucursales = **27 series activas**, un número
acotado y conocido de antemano (ver `../costos/inventario-costos.md`).

## Cómo correrlo

### Opción A — AWS CloudShell (recomendado, cero configuración de credenciales)

```bash
# Dentro de CloudShell, en la consola de AWS Academy
git clone https://github.com/edoturb/andysmotors-observabilidad-ep2.git
cd andysmotors-observabilidad-ep2/finops/metrics
npm install
AWS_REGION=us-east-1 DURACION_SEGUNDOS=600 INTERVALO_SEGUNDOS=60 node publicar-metricas.js
```

CloudShell ya corre con las credenciales de tu sesión del Learner Lab: no hay
nada que exportar.

### Opción B — Una EC2 del propio caso (con LabInstanceProfile)

Las instancias de `infra/compute.tf` ya tienen asociado
`data.aws_iam_instance_profile.lab` (el `LabInstanceProfile` del Learner Lab),
así que el script corre igual sin tocar credenciales:

```bash
ssh -i labsuser.pem ec2-user@<IP_PUBLICA_APP>
sudo dnf install -y nodejs   # o: sudo yum install -y nodejs
git clone https://github.com/edoturb/andysmotors-observabilidad-ep2.git
cd andysmotors-observabilidad-ep2/finops/metrics
npm install
node publicar-metricas.js
```

### Opción C — Local (Mac), solo para probar

Exporta las credenciales temporales del Lab como variables de entorno (NUNCA
en un archivo de este repo):

```bash
export AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY="..."
export AWS_SESSION_TOKEN="..."
export AWS_REGION="us-east-1"

cd finops/metrics
npm install
DURACION_SEGUNDOS=300 node publicar-metricas.js
```

## Variables de entorno

| Variable | Default | Descripción |
|---|---|---|
| `AWS_REGION` | `us-east-1` | Región donde se publican las métricas. |
| `CW_NAMESPACE` | `AndysMotors/Negocio` | Namespace propio de CloudWatch. |
| `INTERVALO_SEGUNDOS` | `60` | Frecuencia de publicación. Ver justificación en el script: atada a los SLO de la EP1, no a 10 s como el Escenario A. |
| `DURACION_SEGUNDOS` | `600` | Cuánto tiempo corre el script (simula carga continua). |

## Evidencia a capturar para el informe (sección 3 del EP4)

1. **Código**: este archivo (`publicar-metricas.js`) adjunto de forma independiente.
2. **Ejecución HTTP 200**: captura de la terminal mostrando varias líneas
   `PutMetricData -> HTTP 200` seguidas.
3. **Gráfico en CloudWatch**: Consola → **CloudWatch** → **Metrics** → **All metrics**
   → namespace `AndysMotors/Negocio` → selecciona las 3 métricas (puedes
   agrupar por `Plataforma` o por `Sucursal`) → captura el gráfico con varias
   series visibles.

## Permisos IAM necesarios

El `LabInstanceProfile` del Learner Lab normalmente ya incluye
`cloudwatch:PutMetricData`. Si usas un rol propio, la política mínima es:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "cloudwatch:PutMetricData",
      "Resource": "*",
      "Condition": {
        "StringEquals": { "cloudwatch:namespace": "AndysMotors/Negocio" }
      }
    }
  ]
}
```

La condición por `cloudwatch:namespace` es, en sí misma, una buena práctica de
gobernanza FinOps: limita el permiso a publicar solo en el namespace propio del
caso, evitando que el script (o quien use esas credenciales) escriba métricas
en namespaces de otros equipos.

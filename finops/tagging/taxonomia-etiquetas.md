# Taxonomía de etiquetas — Auditoría FinOps AndysMotors (EP4)

Objetivo: que **todo peso gastado en AWS tenga un dueño** (`Responsable`), un
**motivo de negocio** (`CentroDeCostos`), un **entorno** (`Entorno`) y un
**proyecto** (`Proyecto`) — más una quinta clave propia del rubro
(`Plataforma`) que permite bajar el costo hasta el sistema de negocio
específico (agenda, CRM, pagos, etc.).

## Tabla de la taxonomía

| Clave | Obligatoria | Pregunta que responde | Valores permitidos | Convención de escritura |
|---|---|---|---|---|
| `Entorno` | Sí | ¿Este recurso es de laboratorio o de producción? | `laboratorio`, `produccion` | minúsculas, sin tildes, sin espacios |
| `Responsable` | Sí | ¿Quién responde por este recurso si genera un costo inesperado? | correo corporativo de la persona a cargo, ej. `tu.correo@duocuc.cl` (el mismo correo ya suscrito al tópico SNS `andysmotors-eft-alertas` de esta EFT) | correo completo en minúsculas (formato institucional) |
| `CentroDeCostos` | Sí | ¿A qué área del negocio se le factura este gasto? | `CC-OBSERVABILIDAD`, `CC-COMERCIAL`, `CC-OPERACIONES`, `CC-INFRAESTRUCTURA` (ver tabla de mapeo abajo) | prefijo fijo `CC-` + nombre en mayúsculas, sin espacios |
| `Proyecto` | Sí | ¿A qué iniciativa pertenece este recurso? | `andys-motors` (= `var.project_name` de `infra/variables.tf`, para que Terraform y Tag Editor usen el mismo valor) | igual al valor de `project_name`: minúsculas, números y guiones |
| `Plataforma` *(propia del negocio)* | Sí (1 clave propia) | ¿Qué sistema de negocio de AndysMotors genera o consume este recurso? | `sitio-web`, `stock`, `agenda`, `crm`, `pagos`, `borde`, `base-de-datos`, `observabilidad` | minúsculas, con guiones, sin abreviar |

### Mapeo de `CentroDeCostos` por tipo de recurso

| CentroDeCostos | A qué recursos aplica | Por qué |
|---|---|---|
| `CC-INFRAESTRUCTURA` | Instancias EC2 base, RDS (si `enable_rds=true`), VPC/Security Groups | Costo de cómputo y red que soporta a todas las plataformas por igual |
| `CC-OBSERVABILIDAD` | Instancia de monitoreo, Log Groups, namespace `AndysMotors/Negocio`, dashboards, alarmas, tópico SNS | Es exactamente el gasto que esta auditoría FinOps busca aislar y explicar (pregunta de la gerencia: "¿cuánto cuesta observar la plataforma?") |
| `CC-COMERCIAL` | Plataformas `crm` y `pagos` | Sistemas que participan directamente en el cierre de una venta |
| `CC-OPERACIONES` | Plataformas `sitio-web`, `stock`, `agenda` | Sistemas de cara al cliente antes de la venta (consulta y agendamiento) |

> Nota de diseño: un mismo servidor EC2 puede alojar varias plataformas
> (topología `compacta` de `infra/variables.tf`). En ese caso se etiqueta
> `Plataforma` con el rol predominante del servidor (por ejemplo,
> `app` → se documenta como `multi-plataforma` en el valor, listando el
> detalle real en la descripción del recurso) y `CentroDeCostos` con el que
> más tráfico recibe. Esto se declara explícitamente para que la auditoría
> (ver `auditar-tags.sh`) no lo marque como ambiguo.

## Por qué estas 4 claves obligatorias + 1 propia

- **Entorno** evita que un recurso de laboratorio se confunda con uno de
  producción al proyectar el Escenario A/B con AWS Pricing Calculator.
- **Responsable** es la clave que habilita *showback* (mostrar el gasto a
  quien lo generó) y, a futuro, *chargeback* (facturarlo internamente):
  sin ella, el hallazgo de la gerencia ("nadie puede explicar... quién es
  responsable de cada gasto") no se resuelve.
- **CentroDeCostos** es la clave que separa el gasto de observabilidad
  (`CC-OBSERVABILIDAD`) del gasto operativo del negocio — exactamente la
  pregunta que originó esta auditoría.
- **Proyecto** liga cada recurso a la iniciativa `andys-motors`, para que un
  reporte de Cost Explorer en una cuenta real (sección 5 del informe) pueda
  filtrar por proyecto sin ambigüedad.
- **Plataforma** (propia del negocio) es la que permite bajar el análisis al
  nivel de sistema (agenda, CRM, pagos...), que es el nivel al que la
  gerencia comercial realmente quiere comparar costo vs. impacto de negocio.

## Aplicación y auditoría

- `aplicar-tags.sh`: aplica la taxonomía vía CLI (equivalente reproducible a
  lo que se hace una vez en la consola de **Tag Editor**, donde además se
  debe tomar la captura de evidencia).
- `auditar-tags.sh`: usa la **Resource Groups Tagging API**
  (`aws resourcegroupstaggingapi get-resources`) para listar qué recursos
  cumplen la taxonomía completa y cuáles no.
- `tag-policy.json`: propuesta de política preventiva (Tag Policy / SCP) que
  impide crear recursos sin `CentroDeCostos`.

#!/usr/bin/env node
//
// EP4 ADY1103 - Auditoria FinOps de AndysMotors
// ------------------------------------------------------------------------
// Publica metricas de NEGOCIO (no de infraestructura) en un namespace propio
// de CloudWatch, usando AWS SDK v3. Es el insumo para:
//
//   - IL 4.1: evidenciar la ingesta (HTTP 200 + grafico en CloudWatch) y
//     razonar sobre las dimensiones de costo (cardinalidad, frecuencia).
//   - El analisis financiero (seccion 5 del informe): este mismo script, con
//     la frecuencia y el namespace de aqui, es lo que se mide despues con
//     AWS/Usage (CallCount de PutMetricData) y Metric Math.
//
// Diseno costo-eficiente (justificacion exigida por la pauta):
//
//   1. BATCHING: cada llamada PutMetricData envia todas las series de un
//      "tick" en un solo array de MetricData (hasta 1000 datapoints por
//      llamada segun el limite vigente del API; aqui se envian decenas).
//      Menos llamadas = menos costo, porque CloudWatch cobra por cada
//      llamada a la API (CallCount), no solo por cada metrica.
//
//   2. CARDINALIDAD BAJA Y JUSTIFICADA: las dimensiones son "Plataforma"
//      (agenda | crm | pagos: 3 valores fijos, uno por sistema de negocio
//      del caso) y "Sucursal" (Centro | Norte | Sur: 3 valores fijos,
//      representando las sucursales de AndysMotors). NO se usa una
//      dimension de alta cardinalidad como un InstanceId, un ID de cliente
//      o un timestamp: cada valor unico de una combinacion de dimensiones
//      crea una serie temporal nueva y facturable. Con 3 metricas x 3
//      plataformas x 3 sucursales = 27 series activas, un numero acotado y
//      conocido de antemano (ver finops/costos/inventario-costos.md).
//
//   3. FRECUENCIA ATADA A LOS SLO DE LA EP1: se publica una vez por minuto
//      (60 s), no cada 10 s como el Escenario A del enunciado. Los SLO de
//      AndysMotors se evaluan en ventanas de minutos (no de segundos), y
//      los dashboards de EP2/EP3 refrescan cada 30-60 s: publicar mas
//      seguido no mejora la deteccion de fallas, solo multiplica el
//      CallCount y el costo por 6x sin beneficio real de observabilidad.
//
//   4. CREDENCIALES: el cliente de CloudWatch se crea SIN pasar
//      credenciales explicitas. El SDK v3 resuelve automaticamente la
//      cadena de credenciales por defecto (variables de entorno, perfil de
//      CloudShell, o el LabInstanceProfile si corre en una EC2 del
//      Learner Lab). Un script con AccessKeyId/SecretAccessKey escritos en
//      el codigo se considera un hallazgo critico de seguridad y NO debe
//      hacerse asi.
//
// Uso:
//   cd finops/metrics
//   npm install
//   AWS_REGION=us-east-1 DURACION_SEGUNDOS=600 node publicar-metricas.js
//
// Requisitos de entorno (NO credenciales en este archivo):
//   - Ejecutar desde AWS CloudShell, o desde una EC2 con el rol
//     LabInstanceProfile asociado (el mismo que usan las instancias de
//     infra/compute.tf), o localmente con
//     AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY / AWS_SESSION_TOKEN ya
//     exportadas en el entorno (nunca en este archivo).

"use strict";

const { CloudWatchClient, PutMetricDataCommand } = require("@aws-sdk/client-cloudwatch");

// --- Configuracion (via variables de entorno, con valores por defecto) -----

const REGION = process.env.AWS_REGION || "us-east-1";
const NAMESPACE = process.env.CW_NAMESPACE || "AndysMotors/Negocio";
const INTERVALO_SEGUNDOS = Number(process.env.INTERVALO_SEGUNDOS || 60);
const DURACION_SEGUNDOS = Number(process.env.DURACION_SEGUNDOS || 600); // 10 min por defecto

// Dimensiones de baja cardinalidad: valores fijos y conocidos de antemano.
const PLATAFORMAS = ["agenda", "crm", "pagos"];
const SUCURSALES = ["Centro", "Norte", "Sur"];

// Cliente SIN credenciales explicitas: usa la cadena de credenciales por
// defecto del SDK (default credential provider chain).
const cw = new CloudWatchClient({ region: REGION });

// --- Simulacion de carga -----------------------------------------------------
//
// Reproduce, de forma simplificada, la curva horaria del negocio ya descrita
// en la EP1/EP2: trafico casi nulo de madrugada y maximo en horario
// comercial (09:00-19:00). No es una copia del script Python del docente:
// es la simulacion propia de ESTE script, orientada a generar CallCount y
// volumen de datapoints representativos para el analisis de costo.

function factorHorario(fecha) {
  const hora = fecha.getHours();
  if (hora >= 2 && hora < 6) return 0.05; // madrugada: trafico casi nulo
  if (hora >= 6 && hora < 9) return 0.4; // incremento progresivo
  if (hora >= 9 && hora < 19) return 1.0; // horario comercial: maximo
  if (hora >= 19 && hora < 22) return 0.5; // trafico medio
  return 0.2; // 22:00-02:00: trafico bajo
}

function entero(min, max) {
  return Math.floor(min + Math.random() * (max - min));
}

// Genera el conteo del minuto para una metrica de negocio, en una
// plataforma y sucursal dadas, modulado por el factor horario.
function generarConteo(base) {
  const factor = factorHorario(new Date());
  return entero(0, Math.max(1, Math.round(base * factor)));
}

// --- Construccion del lote (batching) ---------------------------------------
//
// Arma UN array de MetricData con las 3 metricas de negocio x 3 plataformas
// x 3 sucursales = 27 datapoints, y los envia en una sola llamada
// PutMetricData. Esto es lo que hace que el CallCount (lo que se grafica
// despues con AWS/Usage + Metric Math) crezca 1 vez por minuto, y no 27
// veces por minuto.

function construirLote(timestamp) {
  const metricas = [
    { nombre: "AgendamientosRegistrados", base: 6, unidad: "Count" },
    { nombre: "OportunidadesCRM", base: 4, unidad: "Count" },
    { nombre: "PagosProcesados", base: 3, unidad: "Count" },
  ];

  const lote = [];

  for (const metrica of metricas) {
    for (const plataforma of PLATAFORMAS) {
      for (const sucursal of SUCURSALES) {
        lote.push({
          MetricName: metrica.nombre,
          Timestamp: timestamp,
          Unit: metrica.unidad,
          Value: generarConteo(metrica.base),
          Dimensions: [
            { Name: "Plataforma", Value: plataforma },
            { Name: "Sucursal", Value: sucursal },
          ],
        });
      }
    }
  }

  return lote;
}

// --- Publicacion --------------------------------------------------------------

async function publicarLote() {
  const timestamp = new Date();
  const metricData = construirLote(timestamp);

  const comando = new PutMetricDataCommand({
    Namespace: NAMESPACE,
    MetricData: metricData,
  });

  const respuesta = await cw.send(comando);
  const httpStatus = respuesta.$metadata?.httpStatusCode;

  console.log(
    `[${timestamp.toISOString()}] PutMetricData -> HTTP ${httpStatus} | ` +
      `namespace=${NAMESPACE} | datapoints=${metricData.length} | 1 llamada API`
  );

  if (httpStatus !== 200) {
    console.error("ADVERTENCIA: la respuesta no fue HTTP 200. Revisar permisos del rol/credenciales.");
  }

  return httpStatus;
}

// --- Ciclo principal ----------------------------------------------------------

async function main() {
  console.log("=== EP4 - Inyeccion de metricas de negocio AndysMotors ===");
  console.log(`Region:            ${REGION}`);
  console.log(`Namespace:         ${NAMESPACE}`);
  console.log(`Intervalo:         ${INTERVALO_SEGUNDOS} s`);
  console.log(`Duracion total:    ${DURACION_SEGUNDOS} s`);
  console.log(`Plataformas:       ${PLATAFORMAS.join(", ")}`);
  console.log(`Sucursales:        ${SUCURSALES.join(", ")}`);
  console.log(`Datapoints/llamada:${PLATAFORMAS.length * SUCURSALES.length * 3}`);
  console.log("");

  const inicio = Date.now();
  let llamadas = 0;
  let fallos = 0;

  while ((Date.now() - inicio) / 1000 < DURACION_SEGUNDOS) {
    try {
      const status = await publicarLote();
      llamadas += 1;
      if (status !== 200) fallos += 1;
    } catch (err) {
      fallos += 1;
      console.error("ERROR al publicar metricas:", err.message);
    }

    const restante = DURACION_SEGUNDOS - (Date.now() - inicio) / 1000;
    if (restante <= 0) break;
    await new Promise((resolve) => setTimeout(resolve, Math.min(INTERVALO_SEGUNDOS, restante) * 1000));
  }

  console.log("");
  console.log(`=== Fin. Llamadas PutMetricData: ${llamadas} | Fallos: ${fallos} ===`);
  console.log(
    `CallCount esperado en CloudWatch (AWS/Usage, metric PutMetricData, servicio CloudWatch): ~${llamadas}`
  );
}

main().catch((err) => {
  console.error("ERROR fatal:", err);
  process.exit(1);
});

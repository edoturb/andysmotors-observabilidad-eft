# Comparación A vs. B y porcentaje de ahorro

Tabla por componente exigida por la pauta (sección 6 del informe), con los
**totales exactos entregados por AWS Pricing Calculator** (generados el
27/11/2026):

- Escenario A: https://calculator.aws/#/estimate?id=c77762110b101f06a5f4504f69ba73971bf3947c
- Escenario B: https://calculator.aws/#/estimate?id=3dfd6869b2bbbfd8dbd2e726d14f8052197ad5e8 (fila 2, "Costo mensual" = 158,28 USD)

| Componente | Escenario A (USD/mes) | Escenario B (USD/mes) | Ahorro (USD/mes) | Ahorro (%) |
|---|---|---|---|---|
| Métricas personalizadas | 180,00 | 8,10 | 171,90 | 95,5 % |
| Solicitudes a la API | 1.555,20 | 12,96 | 1.542,24 | 99,2 % |
| Logs (incorporación + almacenamiento) | 681,08 | 136,22 | 544,86 | 80,0 % |
| Paneles y alarmas | 19,00 | 1,00 | 18,00 | 94,7 % |
| **Total (calculadora, cifra oficial mes 1)** | **2.435,28** | **158,28** | **2.277,00** | **93,5 %** |

## Notas metodológicas (discrepancias frente a `hallazgos.md`)

1. **Retención de logs**: la calculadora asume por defecto 1 mes de
   retención (15 % de compresión del volumen incorporado), no el escenario
   real "nunca expira" del Escenario A. El cálculo manual de
   `../costos/hallazgos.md` proyecta a 12 meses sin límite de retención,
   llegando a ≈ 2.898,70 USD/mes en el mes 12 — esa es la cifra que debe
   citarse para argumentar el riesgo de **crecimiento indefinido**, mientras
   que 2.435,28 USD es la cifra oficial y estable del mes 1 según la
   calculadora.
2. **Capa gratuita**: las líneas de desglose de la calculadora **no
   incluyen los descuentos de la capa gratuita** (lo indica explícitamente
   la propia herramienta), por lo que el total del Escenario B (158,28 USD)
   es ligeramente superior al cálculo manual de `escenario-B.md` (≈ 144,34
   USD), que sí descontaba los free tiers de dashboards/alarmas/solicitudes.

Ambas discrepancias son coherentes y están documentadas en
`escenario-A-link.txt` y `escenario-B-link.txt`.

## Lectura para la gerencia

- El Escenario A, tal como lo propuso desarrollo, costaría a AndysMotors
  **cerca de USD 2.900 al mes** solo en observabilidad — y ese número
  **sigue subiendo cada mes** porque los logs nunca expiran.
- El Escenario B optimizado llega a una observabilidad **igual de efectiva**
  (misma capacidad de detectar `agenda_silenciosa`, `gateway_lento` u otras
  fallas de negocio, ver tabla de justificación en `escenario-B.md`) por
  **cerca de USD 144 al mes, de forma estable** — sin crecer con el tiempo.
- El ahorro de ≈ 95 % no es "hacer menos observabilidad": es eliminar
  cardinalidad, frecuencia y retención que no aportaban señal, manteniendo
  intactos los SLO definidos en la EP1.

## Checklist de evidencia para el informe (sección 6)

- [x] Enlace público/PDF de la estimación A (`escenario-A-link.txt`)
- [x] Enlace público/PDF de la estimación B (`escenario-B-link.txt`)
- [x] Esta tabla comparativa, con los totales **exactos** de ambas estimaciones
- [ ] Párrafo de justificación citando la tabla de `escenario-B.md` (SLO/Error Budget de la EP1)

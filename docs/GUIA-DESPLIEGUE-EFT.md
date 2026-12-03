# Guía de despliegue (con la terminal de cada paso)

🖥️ **[MAC]** = terminal local · 🌐 **[EC2]** = terminal de la instancia (SSH / EC2 Instance Connect) · 🌍 **[CONSOLA AWS]** = navegador.

1. 🌍 **[CONSOLA AWS]** Iniciar el Lab en AWS Academy → *AWS Details* → copiar credenciales y descargar `labsuser.pem`.
2. 🖥️ **[MAC]** `cd infra && cp terraform.tfvars.example terraform.tfvars` y completar `admin_cidr`, claves.
3. 🖥️ **[MAC]** `TF_LOCAL=1 ./scripts/tf.sh init && TF_LOCAL=1 ./scripts/tf.sh apply`
4. 🖥️ **[MAC]** `DB_PASSWORD="<clave>" GRAFANA_PASSWORD="<clave>" ./scripts/setup-monitoreo.sh`
5. 🌍 **[CONSOLA AWS]** Prometheus → `http://<IP_MONITOREO>:9090/targets` (todos *UP*) · Grafana → `:3000`.
6. 🖥️ **[MAC]** `GRAFANA_URL="http://<IP_MONITOREO>:3000" GRAFANA_PASSWORD="<clave>" ./scripts/crear-dashboards.sh`
7. 🌐 **[EC2 app]** Instalar y configurar el CloudWatch Agent (como en la EP3) y ejecutar el script del docente.
8. 🖥️ **[MAC]** `cd finops/tagging && RESPONSABLE="tu.correo@duocuc.cl" ./aplicar-tags.sh`
9. Grabar GIF de cada dashboard durante el incidente (ver `evidencias/README.md`).
10. 🌍 **[CONSOLA AWS]** **Terminar (Terminate)** las instancias al finalizar para no gastar créditos.

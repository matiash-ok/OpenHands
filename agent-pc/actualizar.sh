#!/usr/bin/env bash
# Agrega el coordinador: un agente sin terminal que arranca y dirige workers,
# cada uno en su micro-VM. Reinicia el OpenHands central (las micro-VM siguen).
# Correr con: sudo bash actualizar.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Correr con sudo"; exit 1; }
DIR=$(cd "$(dirname "$0")" && pwd)
# Imagen nueva del Canvas, si la copiaron despues de la ultima carga.
if [[ "$DIR/agent-canvas.tar.zst" -nt /srv/agente-pc/.imagen-cargada ]]; then
  zstd -dc "$DIR/agent-canvas.tar.zst" | docker load
  touch /srv/agente-pc/.imagen-cargada
fi
install -d -m 755 /srv/agente-pc/lib
install -m 644 "$DIR/lib/workers_mcp.py" "$DIR/lib/coordinator_prompt.md" "$DIR/lib/reviewer_prompt.md" "$DIR/lib/configurar.py" /srv/agente-pc/lib/
install -m 755 "$DIR/agente-pc" /usr/local/sbin/agente-pc
# Skills compartidos con todos los agentes (solo lectura para ellos).
install -d -m 755 /srv/agente-pc/skills
cp -a "$DIR/skills/." /srv/agente-pc/skills/
# Tambien para el OpenHands central: asi aparecen en su lista de skills.
install -d -o 1000 -g 1000 /srv/agente-pc/home/.agents /srv/agente-pc/home/.agents/skills
cp -a "$DIR/skills/." /srv/agente-pc/home/.agents/skills/
chown -R 1000:1000 /srv/agente-pc/home/.agents
chown -R root:root /srv/agente-pc/skills
# La imagen de las maquinas de los agentes: si falta (la borro una limpieza de
# Docker, por ejemplo), se arma de nuevo.
if ! docker image inspect agente-pc:latest >/dev/null 2>&1; then
  echo "== Falta la imagen agente-pc:latest; armandola de nuevo"
  docker build -t agente-pc:latest "$DIR/imagen"
fi
# Registro de quien borra imagenes de Docker: journalctl -u agente-pc-eventos
cat > /etc/systemd/system/agente-pc-eventos.service <<'UNIT'
[Unit]
Description=agente-pc: registro de imagenes de Docker borradas
After=docker.service
Requires=docker.service
[Service]
ExecStart=/usr/bin/docker events --filter type=image --filter event=delete --filter event=untag
Restart=always
RestartSec=10
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now agente-pc-eventos >/dev/null 2>&1 || echo "!! No arranco agente-pc-eventos"
agente-pc start
agente-pc configurar
echo "== Prueba: arrancar una maquina de agente"
if docker run --rm --runtime kata --network agentes --entrypoint uname agente-pc:latest -r; then
  echo "OK: las maquinas de los agentes arrancan."
else
  echo "!! No arranca una maquina de agente. Copia el error de arriba."
fi

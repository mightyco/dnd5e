#!/usr/bin/env bash
# Installs and starts the simulator's units on the dev server, which is this machine.
set -euo pipefail
source "$(dirname "$0")/settings.sh"

render dev-app.service.in | sudo tee "/etc/systemd/system/$DEV_APP_UNIT.service" >/dev/null
render dev-web.service.in | sudo tee "/etc/systemd/system/$DEV_WEB_UNIT.service" >/dev/null
sudo systemctl daemon-reload
sudo systemctl enable -q "$DEV_APP_UNIT" "$DEV_WEB_UNIT"
sudo systemctl restart "$DEV_APP_UNIT" "$DEV_WEB_UNIT"
systemctl --no-pager --lines=0 status "$DEV_APP_UNIT" "$DEV_WEB_UNIT"

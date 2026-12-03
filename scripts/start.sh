#!/usr/bin/env bash
set -e

# Start the stack (port-aware, with a mkcert certificate) and, when run interactively,
# offer a setup wizard for the optional one-time steps (fix wp-config.php / import a DB).
# Usage: ./scripts/start.sh [--no-wizard]

# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
load_env
require_vars SITE_HOST

WIZARD=1
case "${1:-}" in --no-wizard) WIZARD=0 ;; esac

# Certificates come from mkcert, whose CA the browser trusts after a one-time `mkcert -install`.
if ! command -v mkcert >/dev/null || [ ! -f "$(mkcert -CAROOT)/rootCA.pem" ]; then
  echo "❌ mkcert with a trusted CA is missing. Install it (https://github.com/FiloSottile/mkcert#installation), then run: mkcert -install"
  exit 1
fi

# Our own running caddy holds the ports already.
if [ -z "$(docker compose ps -q --status running caddy)" ]; then
  echo "🔌 Checking required host ports ..."
  for port in $(compose_published_ports); do
    free_port "$port"
  done
fi
if [ -n "${WP_MULTISITE:-}" ] && [ "${HTTPS_PORT:-443}" != 443 ]; then
  echo "⚠️  Multisite only works on HTTPS port 443, HTTPS_PORT is ${HTTPS_PORT}."
fi
echo "👤 PHP-FPM and wp-cli run as ${WP_USER}."

# Caddy does not start without a certificate.
[ -f certs/cert.pem ] || make_cert "$SITE_HOST" "*.$SITE_HOST"

echo "🚀 Starting containers ..."
docker compose up -d --remove-orphans

# Verify the provided WordPress files in one step (scan-wp-files.sh): Layer 0 aborts if
# core is incomplete; Layers 1–2 then report files that don't belong or look edited
# (checksums). We only check — never download or modify. Abort + tear down on Layer 0.
if ! scripts/scan-wp-files.sh; then
  echo "🛑 Core is incomplete — aborting and bringing the stack down ..."
  docker compose down
  exit 1
fi

# Further multisite domains come from the database, which needs a few seconds after a fresh start.
if wait_for_db; then
  update_cert
else
  echo "⚠️  Database not reachable, the certificate covers only ${SITE_HOST}. Run ./scripts/start.sh again once it is up."
fi

URL="https://$SITE_HOST"
[ "${HTTPS_PORT:-443}" = 443 ] || URL+=":$HTTPS_PORT"
echo "✅ Stack is up. Visit: $URL"

# --- Setup wizard (interactive terminals only) -------------------------------
{ [ "$WIZARD" -eq 1 ] && [ -t 0 ]; } || exit 0

echo
confirm "Run the setup wizard (fix wp-config.php / import DB)?" || exit 0

# 1) DB credentials and multisite settings — needed when you brought your own ./wordpress.
if [ -f wordpress/wp-config.php ] && confirm "  → Update wp-config.php from .env?"; then
  scripts/update-wp-config.sh || echo "     ❌ update-wp-config.sh failed — skipped."
fi

# 2) Import a database dump; import-db.sh then replaces its domains.
if confirm "  → Import a database dump now?"; then
  read -r -p "     SQL file [db.sql]: " f
  scripts/import-db.sh "${f:-db.sql}" || echo "     ❌ Import failed — skipped."
fi

echo "🧙 Wizard complete."

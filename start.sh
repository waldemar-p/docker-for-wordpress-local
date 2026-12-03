#!/usr/bin/env bash
set -e
. "$(dirname "$0")/lib.sh"
HTTP_PORT="${HTTP_PORT:-80}"
HTTPS_PORT="${HTTPS_PORT:-443}"
if [ -z "$WP_DOMAIN" ]; then
  echo "Set WP_DOMAIN in .env."
  exit 1
fi

# Certificates come from mkcert, whose CA the browser trusts after a one-time `mkcert -install`.
if ! command -v mkcert >/dev/null || [ ! -f "$(mkcert -CAROOT)/rootCA.pem" ]; then
  echo "mkcert with a trusted CA is missing. Install it (https://github.com/FiloSottile/mkcert#installation), then run: mkcert -install"
  exit 1
fi

# Offers to stop whatever holds the port.
free_port() {
  local port="$1" containers what pid unit stop
  containers=$(docker ps -q --filter "publish=$port")
  if [ -n "$containers" ]; then
    what="container $(docker ps --filter "publish=$port" --format '{{.Names}}' | xargs)"
    stop=(docker stop $containers)
  elif [ -n "$(ss -ltnH "sport = :$port")" ]; then
    pid=$(sudo ss -ltnpH "sport = :$port" | grep -oP 'pid=\K[0-9]+' | head -n1)
    unit=$(ps -o unit= -p "$pid" | xargs)
    if [[ "$unit" == *.service ]]; then
      what="service $unit"
      stop=(sudo systemctl stop "$unit")
    else
      what="$(ps -o comm= -p "$pid") (pid $pid)"
      stop=(sudo kill "$pid")
    fi
  else
    return 0
  fi
  if ! confirm "Port $port is used by $what. Stop it?"; then
    echo "Not started. Set other ports in .env to run both."
    exit 1
  fi
  "${stop[@]}"
}

# Our own caddy holds the ports when it already runs.
if [ -z "$(docker compose ps -q --status running caddy)" ]; then
  free_port "$HTTP_PORT"
  free_port "$HTTPS_PORT"
fi
if [ -n "$WP_MULTISITE" ] && [ "$HTTPS_PORT" != 443 ]; then
  echo "Warning: multisite only works on HTTPS port 443, HTTPS_PORT is $HTTPS_PORT."
fi

# Caddy does not start without a certificate.
[ -f certs/cert.pem ] || make_cert "$WP_DOMAIN" "*.$WP_DOMAIN"

docker compose up -d --remove-orphans

# Further multisite domains come from the database, which needs a few seconds after a fresh start.
for i in $(seq 30); do
  if db_mysql -e "SELECT 1" >/dev/null 2>&1; then
    update_cert
    break
  fi
  if [ "$i" = 30 ]; then
    echo "Warning: database not reachable, the certificate covers only $WP_DOMAIN. Run ./start.sh again once it is up."
  fi
  sleep 1
done

URL="https://$WP_DOMAIN"
[ "$HTTPS_PORT" = 443 ] || URL+=":$HTTPS_PORT"
echo "Running on $URL"

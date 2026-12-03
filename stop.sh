#!/usr/bin/env bash
# Removes the containers. --purge also deletes the images, volumes, database (db/) and certificates (certs/).
set -e
. "$(dirname "$0")/lib.sh"

case "$1" in
  "")
    docker compose --profile tools down --remove-orphans
    ;;
  --purge)
    confirm "This deletes database $MYSQL_DATABASE (db/), the certificates (certs/) and the images. Continue?" || exit 1
    docker compose --profile tools down --remove-orphans
    # db/ belongs to root. The caddy image is still local and goes with the images below.
    docker run --rm -v "$PWD:/w" caddy:2 rm -rf /w/db /w/certs
    docker compose --profile tools down --rmi all -v
    ;;
  *)
    echo "Usage: ./stop.sh [--purge]"
    exit 1
    ;;
esac

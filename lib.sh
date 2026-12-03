# Sourced by the project's scripts: moves to the project folder and loads .env.
cd "$(dirname "${BASH_SOURCE[0]}")"
if [ ! -f .env ]; then
  echo ".env not found. Run: cp .env.example .env"
  exit 1
fi
set -a
. ./.env
set +a

# The password goes to docker by name, so it stays out of the process list.
db_mysql() {
  MYSQL_PWD="$MYSQL_ROOT_PASSWORD" docker compose exec -T -e MYSQL_PWD db mysql -uroot "$@"
}

db_query() {
  db_mysql -N "$MYSQL_DATABASE" -e "$1"
}

# Asks a y/N question. Without a terminal to ask on, YES=1 answers yes.
confirm() {
  local answer
  if [ -t 0 ]; then
    read -rp "$1 [y/N] " answer
  elif [ "$YES" = 1 ]; then
    echo "$1 yes (YES=1)"
    answer=y
  else
    echo "$1 No terminal to answer on. Run again with YES=1 to answer yes."
  fi
  [[ "$answer" =~ ^[yY]$ ]]
}

make_cert() {
  mkdir -p certs
  mkcert -cert-file certs/cert.pem -key-file certs/key.pem "$@"
  echo "$*" > certs/hosts
}

# Remakes the certificate when the multisite gained or lost a domain outside WP_DOMAIN, then reloads a running Caddy.
update_cert() {
  local hosts=("$WP_DOMAIN" "*.$WP_DOMAIN") domain
  if [ -n "$(db_query "SHOW TABLES LIKE '${WORDPRESS_TABLE_PREFIX}blogs'")" ]; then
    for domain in $(db_query "SELECT DISTINCT domain FROM ${WORDPRESS_TABLE_PREFIX}blogs"); do
      case "$domain" in
        "$WP_DOMAIN" | *."$WP_DOMAIN") ;;
        *) hosts+=("$domain") ;;
      esac
    done
  fi
  if [ "${hosts[*]}" != "$(cat certs/hosts 2>/dev/null)" ]; then
    make_cert "${hosts[@]}"
    if [ -n "$(docker compose ps -q --status running caddy)" ]; then
      # --force: the Caddyfile is unchanged, only the certificate files are new.
      docker compose exec -T caddy caddy reload --config /etc/caddy/Caddyfile --force
    fi
  fi
}

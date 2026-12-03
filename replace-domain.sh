#!/usr/bin/env bash
# Replaces a domain and its subdomains in all tables, e.g. after importing a live dump.
# Without arguments it reads the domains from the database: the main one becomes WP_DOMAIN, any other X becomes X.localhost.
set -e
. "$(dirname "$0")/lib.sh"
P="$WORDPRESS_TABLE_PREFIX"

replace() {
  local old="$1" new="$2" old_re suffix
  # An empty pattern would match everywhere.
  if [ -z "$old" ]; then
    echo "No old domain found. Does WORDPRESS_TABLE_PREFIX match the database?"
    exit 1
  fi
  if [ "$old" = "$new" ]; then
    echo "$old: nothing to replace."
    return
  fi
  echo "Replacing $old with $new"
  old_re="(?<![a-z0-9-])${old//./\\.}(?![a-z0-9-])"
  # Keeps a second run from doubling the suffix when the new domain extends the old one (pma.local to pma.localhost).
  if [[ "$new" == "$old"* ]]; then
    suffix="${new#"$old"}"
    old_re+="(?!${suffix//./\\.})"
  fi
  # --url makes a multisite load through the old domain, which the database still holds.
  local args=(--regex --regex-delimiter='#' --all-tables --report-changed-only --url="$old")
  # Also matches JSON-escaped URLs (http:\/\/).
  docker compose run --rm wpcli search-replace 'http:(\\?/\\?/)((?:[a-z0-9-]+\.)*'"$old_re)" 'https:$1$2' "${args[@]}"
  docker compose run --rm wpcli search-replace "$old_re" "$new" "${args[@]}"
}

# search-replace silently skips tables without a primary key, which an aborted import leaves behind.
NO_PK=$(db_query "
  SELECT t.TABLE_NAME FROM information_schema.TABLES t
  LEFT JOIN information_schema.TABLE_CONSTRAINTS c
    ON c.TABLE_SCHEMA = t.TABLE_SCHEMA AND c.TABLE_NAME = t.TABLE_NAME AND c.CONSTRAINT_TYPE = 'PRIMARY KEY'
  WHERE t.TABLE_SCHEMA = DATABASE() AND c.CONSTRAINT_NAME IS NULL")
if [ -n "$NO_PK" ]; then
  echo "Warning: these tables have no primary key, search-replace skips them. An aborted import can cause this."
  echo "$NO_PK"
fi

if [ $# -gt 0 ]; then
  replace "$1" "${2:-$WP_DOMAIN}"
else
  if [ -n "$(db_query "SHOW TABLES LIKE '${P}site'")" ]; then
    MAIN=$(db_query "SELECT domain FROM ${P}site WHERE id = 1")
    OTHERS=$(db_query "SELECT DISTINCT domain FROM ${P}blogs")
  else
    MAIN=$(db_query "SELECT option_value FROM ${P}options WHERE option_name = 'siteurl'" | sed -E 's#^[a-z]+://##; s#[/:].*##')
  fi
  replace "$MAIN" "$WP_DOMAIN"
  for DOMAIN in $OTHERS; do
    case "$DOMAIN" in
      "$MAIN" | *."$MAIN" | *.localhost) ;;
      *) replace "$DOMAIN" "$DOMAIN.localhost" ;;
    esac
  done
fi

update_cert

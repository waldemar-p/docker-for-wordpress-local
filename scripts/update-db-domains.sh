#!/usr/bin/env bash
set -e

# Replace a domain and its subdomains in all tables, e.g. after importing a live dump.
# Usage: ./scripts/update-db-domains.sh [<old-domain> [<new-domain>]]
#   Without arguments it reads the domains from the database: the main one becomes SITE_HOST,
#   any other X becomes X.localhost. new-domain defaults to SITE_HOST.
# Afterwards it reports the old domains hard-coded in wp-content/ and offers to replace them
# there too (default No, YES=1 without a terminal).

# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
load_env
require_vars MYSQL_ROOT_PASSWORD MYSQL_DATABASE WORDPRESS_TABLE_PREFIX SITE_HOST
require_db_running
# wp-cli needs a complete core.
check_wp_complete || exit 1
P="$WORDPRESS_TABLE_PREFIX"
REPLACED=()

# PCRE for the domain $1 as a whole name. When the new domain $2 extends it (live.de to live.de.localhost),
# a lookahead for the suffix keeps a second run from doubling it.
domain_re() {
  local re="(?<![a-z0-9-])${1//./\\.}(?![a-z0-9-])"
  if [[ "$2" == "$1"* ]]; then
    local suffix="${2#"$1"}"
    re+="(?!${suffix//./\\.})"
  fi
  echo "$re"
}

replace() {
  local old="$1" new="$2" old_re
  # An empty pattern would match everywhere.
  if [ -z "$old" ]; then
    echo "❌ No old domain found. Does WORDPRESS_TABLE_PREFIX match the database?"
    exit 1
  fi
  if [ "$old" = "$new" ]; then
    echo "ℹ️  $old: nothing to replace."
    return 0
  fi
  echo "🔄 Replacing $old with $new ..."
  old_re="$(domain_re "$old" "$new")"
  # --url makes a multisite load through the old domain, which the database still holds.
  local args=(--regex --regex-delimiter='#' --all-tables --report-changed-only --url="$old")
  # Also matches JSON-escaped URLs (http:\/\/).
  docker compose run --rm wpcli wp search-replace 'http:(\\?/\\?/)((?:[a-z0-9-]+\.)*'"$old_re)" 'https:$1$2' "${args[@]}"
  docker compose run --rm wpcli wp search-replace "$old_re" "$new" "${args[@]}"
  REPLACED+=("$old:$new")
}

# search-replace silently skips tables without a primary key, which an aborted import leaves behind.
NO_PK=$(db_query "
  SELECT t.TABLE_NAME FROM information_schema.TABLES t
  LEFT JOIN information_schema.TABLE_CONSTRAINTS c
    ON c.TABLE_SCHEMA = t.TABLE_SCHEMA AND c.TABLE_NAME = t.TABLE_NAME AND c.CONSTRAINT_TYPE = 'PRIMARY KEY'
  WHERE t.TABLE_SCHEMA = DATABASE() AND c.CONSTRAINT_NAME IS NULL")
if [ -n "$NO_PK" ]; then
  echo "⚠️  These tables have no primary key, search-replace skips them. An aborted import can cause this."
  # shellcheck disable=SC2001  # per-line prefix on multi-line output — sed is clearest here
  echo "$NO_PK" | sed 's/^/   • /'
fi

if [ $# -gt 0 ]; then
  replace "$1" "${2:-$SITE_HOST}"
else
  if [ -n "$(db_query "SHOW TABLES LIKE '${P}site'")" ]; then
    MAIN=$(db_query "SELECT domain FROM ${P}site WHERE id = 1")
    OTHERS=$(db_query "SELECT DISTINCT domain FROM ${P}blogs")
  else
    MAIN=$(db_query "SELECT option_value FROM ${P}options WHERE option_name = 'siteurl'" | sed -E 's#^[a-z]+://##; s#[/:].*##')
  fi
  replace "$MAIN" "$SITE_HOST"
  for DOMAIN in $OTHERS; do
    case "$DOMAIN" in
      "$MAIN" | *."$MAIN" | *.localhost) ;;
      *) replace "$DOMAIN" "$DOMAIN.localhost" ;;
    esac
  done
fi

update_cert

# Literal occurrences on disk that wp-cli can't reach (theme/plugin source, page caches).
for pair in "${REPLACED[@]}"; do
  OLD="${pair%%:*}"
  NEW="${pair#*:}"
  RE="$(domain_re "$OLD" "$NEW")"
  hits="$(grep -rIlP "$RE" wordpress/wp-content 2>/dev/null || true)"
  [ -n "$hits" ] || continue
  echo "⚠️  '$OLD' also appears hard-coded in these files:"
  # shellcheck disable=SC2001  # per-line prefix on multi-line $hits — sed is clearest here
  echo "$hits" | sed 's/^/   • /'
  if confirm "   Replace '$OLD' → '$NEW' in these files too?"; then
    # shellcheck disable=SC2016  # perl reads $ENV itself
    echo "$hits" | RE="$RE" NEW="$NEW" xargs -d '\n' perl -pi -e 's/$ENV{RE}/$ENV{NEW}/g'
    echo "   ✅ Replaced in $(echo "$hits" | grep -c .) file(s)."
  else
    echo "   ↩️  Left unchanged (review/replace manually)."
  fi
done

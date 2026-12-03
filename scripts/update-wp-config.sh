#!/usr/bin/env bash
set -e

# Update an EXISTING wordpress/wp-config.php to match .env: DB credentials, table prefix,
# DB host and the multisite settings (WP_MULTISITE). Needed when you bring your own
# ./wordpress (e.g. a migrated site): the official WordPress image only generates
# wp-config.php when it is MISSING, so an imported one keeps its stale values.
# On an image-generated wp-config.php (which reads creds from the environment) the
# credential replacements simply don't match.
# Usage: ./scripts/update-wp-config.sh

# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
load_env
require_vars MYSQL_DATABASE MYSQL_USER MYSQL_PASSWORD WORDPRESS_TABLE_PREFIX SITE_HOST

WP_CONFIG="wordpress/wp-config.php"

if [ ! -f "$WP_CONFIG" ]; then
  echo "ℹ️  No $WP_CONFIG yet — the WordPress image generates it from .env on first"
  echo "   boot. Start the stack first (./scripts/start.sh), then run this again."
  exit 0
fi
if ! grep -q "require_once.*wp-settings\.php" "$WP_CONFIG"; then
  echo "❌ No wp-settings.php include found in $WP_CONFIG."
  exit 1
fi

# $1 as the body of a PHP single-quoted string, escaped for a sed replacement with @ as delimiter.
php_str() {
  local v="$1" bs=\\
  v="${v//"$bs"/"$bs$bs"}"
  v="${v//"'"/"$bs'"}"
  v="${v//"$bs"/"$bs$bs"}"
  v="${v//@/"$bs@"}"
  v="${v//&/"$bs&"}"
  printf '%s' "$v"
}

echo "⚙️  Updating $WP_CONFIG from .env ..."
sed -i "s@define(\s*['\"]DB_NAME['\"],\s*['\"].*['\"]\s*);@define( 'DB_NAME', '$(php_str "$MYSQL_DATABASE")' );@"         "$WP_CONFIG"
sed -i "s@define(\s*['\"]DB_USER['\"],\s*['\"].*['\"]\s*);@define( 'DB_USER', '$(php_str "$MYSQL_USER")' );@"             "$WP_CONFIG"
sed -i "s@define(\s*['\"]DB_PASSWORD['\"],\s*['\"].*['\"]\s*);@define( 'DB_PASSWORD', '$(php_str "$MYSQL_PASSWORD")' );@" "$WP_CONFIG"
sed -i "s@define(\s*['\"]DB_HOST['\"],\s*['\"].*['\"]\s*);@define( 'DB_HOST', 'db:3306' );@"                               "$WP_CONFIG"
sed -i "s@^\$table_prefix\s*=\s*['\"].*\s*;@\$table_prefix = '$(php_str "$WORDPRESS_TABLE_PREFIX")';@"                    "$WP_CONFIG"

# Multisite constants: drop old definitions, then write one marked block before wp-settings.php loads.
BLOCK="// BEGIN docker-local\ndefine( 'WP_ALLOW_MULTISITE', true );"
case "${WP_MULTISITE:-}" in
  "") ;;
  subdomain|subdirectory)
    SUBDOMAIN=$([ "$WP_MULTISITE" = subdomain ] && echo true || echo false)
    BLOCK+="\ndefine( 'MULTISITE', true );"
    BLOCK+="\ndefine( 'SUBDOMAIN_INSTALL', $SUBDOMAIN );"
    BLOCK+="\ndefine( 'DOMAIN_CURRENT_SITE', '$SITE_HOST' );"
    BLOCK+="\ndefine( 'PATH_CURRENT_SITE', '/' );"
    BLOCK+="\ndefine( 'SITE_ID_CURRENT_SITE', 1 );"
    BLOCK+="\ndefine( 'BLOG_ID_CURRENT_SITE', 1 );"
    # Host-only cookies, so logins work on mapped domains.
    BLOCK+="\ndefine( 'COOKIE_DOMAIN', '' );"
    ;;
  *)
    echo "❌ WP_MULTISITE must be empty, subdomain or subdirectory."
    exit 1
    ;;
esac
BLOCK+="\n// END docker-local"

# WP_HOME and WP_SITEURL go too: the database holds the URLs, and in a multisite they would force every site onto one URL.
MANAGED_CONSTS="WP_ALLOW_MULTISITE|MULTISITE|SUBDOMAIN_INSTALL|DOMAIN_CURRENT_SITE|PATH_CURRENT_SITE|SITE_ID_CURRENT_SITE|BLOG_ID_CURRENT_SITE|COOKIE_DOMAIN|WP_HOME|WP_SITEURL"
sed -i "/^\/\/ BEGIN docker-local/,/^\/\/ END docker-local/d" "$WP_CONFIG"
sed -Ei "/^\s*define\(\s*['\"]($MANAGED_CONSTS)['\"]/d" "$WP_CONFIG"
awk -v block="$BLOCK" '/require_once.*wp-settings\.php/ { print block } { print }' "$WP_CONFIG" > "$WP_CONFIG.tmp"
mv "$WP_CONFIG.tmp" "$WP_CONFIG"

echo "✅ Done — DB creds from .env, DB_HOST db:3306, prefix '${WORDPRESS_TABLE_PREFIX}', multisite: ${WP_MULTISITE:-off}."
echo "   (No container restart needed; PHP reads wp-config.php on each request.)"

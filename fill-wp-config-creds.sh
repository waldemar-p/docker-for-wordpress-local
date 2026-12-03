#!/usr/bin/env bash
set -e
. "$(dirname "$0")/lib.sh"

WP_DIR="wordpress"

# Get required variables
REQUIRED_VARS=("MYSQL_DATABASE" "MYSQL_USER" "MYSQL_PASSWORD" "WORDPRESS_TABLE_PREFIX")
for var in "${REQUIRED_VARS[@]}"; do
  if [ -z "${!var}" ]; then
    echo "❌ Missing required variable: $var"
    exit 1
  fi
done

# Check if wordpress folder exists
if [ ! -d "$WP_DIR" ]; then
  echo "❌ WordPress folder '$WP_DIR' not found!"
  exit 1
fi

WP_CONFIG="$WP_DIR/wp-config.php"
WP_SAMPLE="$WP_DIR/wp-config-sample.php"

# If wp-config.php doesn't exist, copy from sample
if [ ! -f "$WP_CONFIG" ]; then
  echo "📄 No wp-config.php found — creating from sample..."
  if [ ! -f "$WP_SAMPLE" ]; then
    echo "❌ wp-config-sample.php not found!"
    exit 1
  fi
  cp "$WP_SAMPLE" "$WP_CONFIG"
fi

echo "⚙️  Configuring wp-config.php ..."

sed -i "s@define(\s*['\"]DB_NAME['\"],\s*['\"].*['\"]\s*);@define( 'DB_NAME', '${MYSQL_DATABASE}' );@" "$WP_CONFIG"
sed -i "s@define(\s*['\"]DB_USER['\"],\s*['\"].*['\"]\s*);@define( 'DB_USER', '${MYSQL_USER}' );@" "$WP_CONFIG"
sed -i "s@define(\s*['\"]DB_PASSWORD['\"],\s*['\"].*['\"]\s*);@define( 'DB_PASSWORD', '${MYSQL_PASSWORD}' );@" "$WP_CONFIG"
sed -i "s@define(\s*['\"]DB_HOST['\"],\s*['\"].*['\"]\s*);@define( 'DB_HOST', 'db:3306' );@" "$WP_CONFIG"


# Update table prefix
sed -i "s@^\$table_prefix\s*=\s*['\"].*\s*;@\$table_prefix = '${WORDPRESS_TABLE_PREFIX}';@" "$WP_CONFIG"

# Multisite constants: drop old definitions, then write one marked block before wp-settings.php loads.
BLOCK="// BEGIN docker-local\ndefine( 'WP_ALLOW_MULTISITE', true );"
case "$WP_MULTISITE" in
  "") ;;
  subdomain|subdirectory)
    SUBDOMAIN=$([ "$WP_MULTISITE" = subdomain ] && echo true || echo false)
    BLOCK+="\ndefine( 'MULTISITE', true );"
    BLOCK+="\ndefine( 'SUBDOMAIN_INSTALL', $SUBDOMAIN );"
    BLOCK+="\ndefine( 'DOMAIN_CURRENT_SITE', '$WP_DOMAIN' );"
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

if ! grep -q "require_once.*wp-settings\.php" "$WP_CONFIG"; then
  echo "❌ No wp-settings.php include found in $WP_CONFIG."
  exit 1
fi
# WP_HOME and WP_SITEURL go too: the database holds the URLs, and in a multisite they would force every site onto one URL.
MANAGED_CONSTS="WP_ALLOW_MULTISITE|MULTISITE|SUBDOMAIN_INSTALL|DOMAIN_CURRENT_SITE|PATH_CURRENT_SITE|SITE_ID_CURRENT_SITE|BLOG_ID_CURRENT_SITE|COOKIE_DOMAIN|WP_HOME|WP_SITEURL"
sed -i "/^\/\/ BEGIN docker-local/,/^\/\/ END docker-local/d" "$WP_CONFIG"
sed -Ei "/^\s*define\(\s*['\"]($MANAGED_CONSTS)['\"]/d" "$WP_CONFIG"
awk -v block="$BLOCK" '/require_once.*wp-settings\.php/ { print block } { print }' "$WP_CONFIG" > "$WP_CONFIG.tmp"
mv "$WP_CONFIG.tmp" "$WP_CONFIG"

echo "✅ WordPress config ready in $WP_CONFIG (multisite: ${WP_MULTISITE:-off})."

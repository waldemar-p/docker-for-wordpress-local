#!/usr/bin/env bash
set -e

# Replace the database with a dump, then its domains with local ones (update-db-domains.sh).
# Usage: ./scripts/import-db.sh [file.sql]   (defaults to db.sql in the project root)

# Absolute, since lib.sh moves to the project root.
FILE="${1:+$(realpath -m "$1")}"
FILE="${FILE:-db.sql}"

# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
load_env
require_vars MYSQL_ROOT_PASSWORD MYSQL_DATABASE

if [ ! -f "$FILE" ]; then
  echo "❌ SQL file '$FILE' not found!"
  exit 1
fi
require_db_running

# A dump does not remove rows or tables it already finds, so the import always starts from an empty database.
confirm "⚠️  This deletes database ${MYSQL_DATABASE} and imports ${FILE}. Continue?" || exit 1
wait_for_db || { echo "❌ Database not ready."; exit 1; }
db_mysql -e "DROP DATABASE IF EXISTS \`$MYSQL_DATABASE\`; CREATE DATABASE \`$MYSQL_DATABASE\`"

echo "⛁  Importing '$FILE' into database '${MYSQL_DATABASE}' ..."
# --force imports everything it can, so one failing statement does not drop all that follow.
ERRORS=$(db_mysql --force "$MYSQL_DATABASE" < "$FILE" 2>&1 >/dev/null) || true
if [ -n "$ERRORS" ]; then
  echo "⚠️  Import errors:"
  echo "$ERRORS"
fi
echo "✅ Import complete."

scripts/update-db-domains.sh

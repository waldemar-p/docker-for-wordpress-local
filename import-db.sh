#!/usr/bin/env bash
# Replaces the database with a dump, then its domains with local ones.
set -e
# Absolute, since lib.sh changes into the project folder.
DUMP="${1:+$(realpath "$1")}"
. "$(dirname "$0")/lib.sh"
if [ ! -f "$DUMP" ]; then
  echo "Usage: ./import-db.sh <dump.sql>"
  exit 1
fi

confirm "This deletes database $MYSQL_DATABASE and imports $DUMP. Continue?" || exit 1
db_mysql -e "DROP DATABASE IF EXISTS \`$MYSQL_DATABASE\`; CREATE DATABASE \`$MYSQL_DATABASE\`"

# --force imports everything it can, so one failing statement does not drop all that follow.
ERRORS=$(db_mysql --force "$MYSQL_DATABASE" < "$DUMP" 2>&1 >/dev/null) || true
if [ -n "$ERRORS" ]; then
  echo "Import errors:"
  echo "$ERRORS"
fi

./replace-domain.sh

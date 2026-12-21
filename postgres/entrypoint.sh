#!/bin/bash
set -euo pipefail

: "${PGDATA:=/var/lib/pgsql/data}"
: "${POSTGRES_USER:=app}"
: "${POSTGRES_PASSWORD:=workshop}"
: "${POSTGRES_DB:=appdb}"

if [ ! -s "$PGDATA/PG_VERSION" ]; then
  echo "$POSTGRES_PASSWORD" > /tmp/.pgpass-init
  initdb -D "$PGDATA" --username=postgres --pwfile=/tmp/.pgpass-init
  rm -f /tmp/.pgpass-init
  echo "listen_addresses='*'" >> "$PGDATA/postgresql.conf"
  echo "host all all 0.0.0.0/0 md5" >> "$PGDATA/pg_hba.conf"
  pg_ctl -D "$PGDATA" -o "-c listen_addresses='localhost'" -w start
  psql -v ON_ERROR_STOP=1 --username=postgres <<EOSQL
CREATE USER ${POSTGRES_USER} WITH PASSWORD '${POSTGRES_PASSWORD}';
CREATE DATABASE ${POSTGRES_DB} OWNER ${POSTGRES_USER};
GRANT ALL PRIVILEGES ON DATABASE ${POSTGRES_DB} TO ${POSTGRES_USER};
EOSQL
  pg_ctl -D "$PGDATA" -m fast -w stop
fi

exec postgres -D "$PGDATA"

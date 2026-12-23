#!/bin/bash
set -euo pipefail

: "${PGDATA:=/var/lib/pgsql/data}"
: "${POSTGRES_USER:=app}"
: "${POSTGRES_PASSWORD:=workshop}"
: "${POSTGRES_DB:=appdb}"

pending="$PGDATA/.workshop-init-in-progress"
restored="$PGDATA/.workshop-rpm-restored"
archive=${WORKSHOP_RPM_DUMP:-}
if [[ -e "$pending" || ( -s "$PGDATA/PG_VERSION" && -n "$archive" && ! -f "$restored" ) ]]; then
  echo "Workshop PostgreSQL initialization/restore incomplete or PGDATA already exists; refusing to start." >&2
  exit 1
fi

if [[ ! -s "$PGDATA/PG_VERSION" ]]; then
  if [[ -n "$archive" && ! -r "$archive" ]]; then
    echo "Cannot read staged workshop dump: $archive" >&2
    exit 1
  fi

  # Only the bootstrap process can reach the temporary server; no TCP until restore succeeds.
  socket_dir=$(mktemp -d)
  server_started=false
  cleanup() {
    if [[ "$server_started" == true ]]; then
      pg_ctl -D "$PGDATA" -m fast -w stop || true
    fi
    rm -rf -- "$socket_dir"
  }
  trap cleanup EXIT

  printf '%s\n' "$POSTGRES_PASSWORD" > "$socket_dir/init-password"
  initdb -D "$PGDATA" --username=postgres --pwfile="$socket_dir/init-password"
  rm -f -- "$socket_dir/init-password"
  touch "$pending"
  echo "listen_addresses='*'" >> "$PGDATA/postgresql.conf"
  echo "host all all all scram-sha-256" >> "$PGDATA/pg_hba.conf"
  server_started=true
  pg_ctl -D "$PGDATA" -o "-c listen_addresses='' -c unix_socket_directories='$socket_dir'" -w start
  psql -X -h "$socket_dir" -U postgres -d postgres -v ON_ERROR_STOP=1 \
    -v app_user="$POSTGRES_USER" -v app_password="$POSTGRES_PASSWORD" -v app_db="$POSTGRES_DB" <<'EOSQL'
CREATE ROLE :"app_user" LOGIN PASSWORD :'app_password';
CREATE DATABASE :"app_db" OWNER :"app_user";
EOSQL
  if [[ -n "$archive" ]]; then
    echo "Restoring staged RPM database into $POSTGRES_DB"
    pg_restore --host="$socket_dir" --username="$POSTGRES_USER" --dbname="$POSTGRES_DB" \
      --single-transaction --no-owner --no-acl "$archive"
  fi
  pg_ctl -D "$PGDATA" -m fast -w stop
  server_started=false
  if [[ -n "$archive" ]]; then
    touch "$restored"
  fi
  rm -f -- "$pending"
  cleanup
  trap - EXIT
fi

exec postgres -D "$PGDATA"

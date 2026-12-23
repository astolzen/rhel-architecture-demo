#!/usr/bin/env bash
# Run as the rootless Podman user while the native PostgreSQL service is running.
set -euo pipefail

if [[ $# != 6 ]]; then
  echo "Usage: $0 PGDATA ARCHIVE SOCKET_DIR PORT USER DATABASE" >&2
  exit 2
fi
pgdata=$1
archive=$2
socket_dir=$3
port=$4
user=$5
database=$6

if [[ -e "$archive" || -L "$archive" ]]; then
  echo "Refusing to overwrite staged archive: $archive" >&2
  exit 1
fi

umask 077
mkdir -p -- "$pgdata" "$(dirname -- "$archive")"
existing=$(find "$pgdata" -mindepth 1 -maxdepth 1 -print -quit)
if [[ -n "$existing" ]]; then
  echo "Refusing to stage a restore for nonempty PGDATA: $pgdata" >&2
  exit 1
fi

# Podman publishes a TCP port, not this native PostgreSQL socket.
if [[ ! -S "$socket_dir/.s.PGSQL.$port" ]]; then
  echo "Native PostgreSQL socket not found: $socket_dir/.s.PGSQL.$port" >&2
  exit 1
fi
unset PGHOSTADDR

# Same directory as the final archive: publish atomically and never clobber.
tmp=$(mktemp -- "${archive}.tmp.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
/usr/bin/pg_dump --host="$socket_dir" --port="$port" --username="$user" \
  --dbname="$database" --no-password --format=custom --file="$tmp"
# Read all archive entries, including table data, without connecting to a DB.
/usr/bin/pg_restore --exit-on-error --file=/dev/null "$tmp"
ln -T -- "$tmp" "$archive"
printf 'Staged verified PostgreSQL dump: %s\n' "$archive"

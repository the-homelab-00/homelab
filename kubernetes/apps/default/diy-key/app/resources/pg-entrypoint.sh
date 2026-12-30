#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Console-only SSL access, as upstream's deploy/macos/pg_init.sh. The rules are rewritten on
# every start, outside the data volume, so they also apply to an existing database.
set -euo pipefail

console=${DIYKEY_CONSOLE_HOST:?set DIYKEY_CONSOLE_HOST to the Protect console address}
mounted=/etc/diy-key/pg-ssl
ssl=/var/lib/postgresql/ssl
hba=/var/lib/postgresql/pg_hba.conf

mkdir -p "$ssl"
if [ -f "$mounted/server.crt" ] && [ -f "$mounted/server.key" ]; then
    # Copied, because PostgreSQL refuses a key it does not own or that others can read.
    cp "$mounted/server.crt" "$ssl/server.crt"
    cp "$mounted/server.key" "$ssl/server.key"
    echo "diy-key: PostgreSQL SSL certificate from $mounted"
elif [ ! -f "$ssl/server.key" ]; then
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=diy-key" \
        -keyout "$ssl/server.key" -out "$ssl/server.crt" 2>/dev/null
    echo "diy-key: made a self-signed PostgreSQL SSL certificate"
fi
chown -R postgres:postgres "$ssl"
chmod 600 "$ssl/server.key"

case "$console" in
    */*) addr=$console ;;                 # already a CIDR
    *:*) addr=$console/128 ;;             # IPv6 address
    *[!0-9.]*) addr=$console ;;           # host name: pg_hba resolves and checks it
    *) addr=$console/32 ;;                # IPv4 address
esac
cat > "$hba" <<EOF
# Written by pg-entrypoint.sh on every start; edits here are lost.
# TYPE  DATABASE       USER           ADDRESS   METHOD
local   all            all                      trust
hostssl unifi-protect  unifi-protect  $addr     scram-sha-256
EOF
chown postgres:postgres "$hba"
chmod 600 "$hba"
echo "diy-key: PostgreSQL admits unifi-protect from $addr over SSL only"

exec docker-entrypoint.sh postgres \
    -c listen_addresses='*' \
    -c ssl=on -c ssl_cert_file="$ssl/server.crt" -c ssl_key_file="$ssl/server.key" \
    -c password_encryption=scram-sha-256 \
    -c hba_file="$hba" \
    "$@"

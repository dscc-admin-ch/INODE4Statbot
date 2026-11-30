#!/bin/bash

set -euo pipefail

echo "Waiting for PostgreSQL..."

until pg_isready \
    -h "${DB_HOST}" \
    -p "${DB_PORT:-5432}" \
    -U "${DB_USERNAME}" \
    -d postgres
do
    sleep 2
done

echo "PostgreSQL is ready."

echo "Creating ${DB_DATABASE} if necessary..."

# Export PGPASSWORD so psql and pg_isready can pick it up automatically
export PGPASSWORD="${DB_PASS}"

# Run psql and let it fail if credentials or connections are broken
psql \
    -h "${DB_HOST}" \
    -p "${DB_PORT:-5432}" \
    -U "${DB_USERNAME}" \
    -d postgres \
    -v ON_ERROR_STOP=1 \
    -c "CREATE DATABASE \"${DB_DATABASE}\";"

echo "Downloading database backup..."

mkdir -p /tmp/statbot

# Export standard AWS environment variables so mc picks them up automatically
export AWS_ACCESS_KEY_ID="${S3_ACCESS_KEY}"
export AWS_SECRET_ACCESS_KEY="${S3_SECRET_KEY}"
export AWS_SESSION_TOKEN="${S3_SESSION_TOKEN}"

# Copy directly using the endpoint URL or the configured alias environment variable
mc cp \
    "${S3_ENDPOINT}/jonasmorin/diffusion/statbot_db/statbot.tar.gz" \
    /tmp/statbot/statbot.tar.gz

echo "Extracting database backup..."

tar -xvzf \
    /tmp/statbot/statbot.tar.gz \
    -C /tmp/statbot

echo "Restoring database..."

sed \
    -e 's|COPY|\\copy|g' \
    -e 's|\$\$PATH\$\$/||g' \
    /tmp/statbot/restore.sql \
    | psql \
        -h "${DB_HOST}" \
        -p "${DB_PORT:-5432}" \
        -U "${DB_USERNAME}" \
        -d "${DB_DATABASE}" \
        -v ON_ERROR_STOP=1

# Optional: If you need to set a default schema search path after restore
if [ -n "${DB_SCHEMA:-}" ]; then
    echo "Setting default search path to schema: ${DB_SCHEMA}"
    psql \
        -h "${DB_HOST}" \
        -p "${DB_PORT:-5432}" \
        -U "${DB_USERNAME}" \
        -d "${DB_DATABASE}" \
        -c "CREATE SCHEMA IF NOT EXISTS ${DB_SCHEMA};"
fi

echo "Database deployment completed successfully."
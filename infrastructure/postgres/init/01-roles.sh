#!/bin/sh
# Executado pelo entrypoint da imagem postgres apenas na PRIMEIRA criação do volume,
# como superusuário de inicialização. Cria os papéis ii_* com senhas vindas do ambiente.
set -eu

: "${II_MIGRATOR_PASSWORD:?defina II_MIGRATOR_PASSWORD}"
: "${II_APP_PASSWORD:?defina II_APP_PASSWORD}"
: "${II_WORKER_PASSWORD:?defina II_WORKER_PASSWORD}"
: "${II_BACKUP_PASSWORD:?defina II_BACKUP_PASSWORD}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v owner_password= \
  -v migrator_password="$II_MIGRATOR_PASSWORD" \
  -v app_password="$II_APP_PASSWORD" \
  -v worker_password="$II_WORKER_PASSWORD" \
  -v backup_password="$II_BACKUP_PASSWORD" \
  -f /docker-entrypoint-initdb.d/roles.sql

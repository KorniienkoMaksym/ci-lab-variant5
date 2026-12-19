#!/usr/bin/env bash
# Відтворює базу ПР7 у порожньому контейнері PostgreSQL конвеєра pr8-kb.
# ВАЖЛИВО: команди мають збігатися з тими, що створюють базу у вашому .github/workflows/pr7-db.yml.
# Якщо там інакше (інші шляхи, додаткові файли) — скопіюйте звідти.
set -euo pipefail
psql -v ON_ERROR_STOP=1 -c "ALTER DATABASE cityair SET search_path = airq, public"
psql -v ON_ERROR_STOP=1 -f pr7/db/migrate.sql
for f in pr7/db/seed/*.sql; do
  echo "seed: $f"
  psql -v ON_ERROR_STOP=1 -q -f "$f"
done

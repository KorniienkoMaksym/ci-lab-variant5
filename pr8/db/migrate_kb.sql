-- migrate_kb.sql — міграції бази знань ПР8 (V7–V9) у базі cityair.
-- Працює так само, як pr7/db/migrate.sql: версія виконується, лише якщо її ще немає в airq.schema_history.
-- Запуск у PSQL Tool (pgAdmin) або в терміналі:  \i <шлях до репозиторію>/pr8/db/migrate_kb.sql
\set ON_ERROR_STOP on
SET client_encoding = 'UTF8';
SET search_path = airq, public;

-- ---------- V7 ----------
SELECT NOT EXISTS (SELECT 1 FROM schema_history
                   WHERE version = 10) AS todo \gset
\if :todo
  \echo 'V7__kb_core.sql: applying'
  BEGIN;
  \ir migration/V7__kb_core.sql
  INSERT INTO schema_history (version, script)
  VALUES (10, 'V7__kb_core.sql');
  COMMIT;
\endif

-- ---------- V8 ----------
SELECT NOT EXISTS (SELECT 1 FROM schema_history
                   WHERE version = 11) AS todo \gset
\if :todo
  \echo 'V8__kb_air_demo.sql: applying'
  BEGIN;
  \ir migration/V8__kb_air_demo.sql
  INSERT INTO schema_history (version, script)
  VALUES (11, 'V8__kb_air_demo.sql');
  COMMIT;
\endif

-- ---------- V9 (ваш варіант; розкоментуйте на кроці 10) ----------
SELECT NOT EXISTS (SELECT 1 FROM schema_history
                   WHERE version = 12) AS todo \gset
\if :todo
  \echo 'V9__kb_storm.sql: applying'
  BEGIN;
  \ir migration/V9__kb_storm.sql
  INSERT INTO schema_history (version, script)
  VALUES (12, 'V9__kb_storm.sql');
  COMMIT;
\endif

SELECT version, script FROM schema_history ORDER BY version;

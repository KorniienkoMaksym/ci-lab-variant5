-- run_tests.sql — автоматична перевірка бази знань (локально і в GitHub Actions).
-- Для КОЖНОГО зареєстрованого домену: еталонні випадки + перевірка цілісності правил.
-- Якщо хоча б одна перевірка не пройшла — помилка, і конвеєр стає червоним.
\set ON_ERROR_STOP on
SET client_encoding = 'UTF8';
SET search_path = airq, public;

SELECT d.domain, t.case_id, t.conclusion, t.expected, t.actual_cf,
       CASE WHEN t.passed THEN 'OK' ELSE 'FAIL' END AS result
FROM kb.domain d CROSS JOIN LATERAL kb.run_tests(d.domain) t
ORDER BY d.domain, t.case_id, t.conclusion;

SELECT d.domain, c.* FROM kb.domain d CROSS JOIN LATERAL kb.check_rules(d.domain) c;

DO $$
DECLARE n_fail integer; n_prob integer; n_rules integer;
BEGIN
  SELECT count(*) INTO n_fail FROM kb.domain d CROSS JOIN LATERAL kb.run_tests(d.domain) t WHERE NOT t.passed;
  SELECT count(*) INTO n_prob FROM kb.domain d CROSS JOIN LATERAL kb.check_rules(d.domain) c;
  IF n_fail > 0 THEN RAISE EXCEPTION 'Не пройдено перевірок еталонних випадків: %', n_fail; END IF;
  IF n_prob > 0 THEN RAISE EXCEPTION 'Проблем у базі правил: %', n_prob; END IF;
  -- вимога ПР8 до власного домену: 8–12 правил і щонайменше 4 еталонні випадки
  FOR n_rules IN SELECT count(*) FROM kb.rule r WHERE r.domain <> 'air' GROUP BY r.domain LOOP
    IF n_rules NOT BETWEEN 8 AND 12 THEN
      RAISE EXCEPTION 'У домені варіанта має бути 8–12 правил, зараз %', n_rules;
    END IF;
  END LOOP;
  RAISE NOTICE 'Усі перевірки бази знань пройдено';
END $$;

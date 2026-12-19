SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- k03. Пряме виведення за тестовий тиждень і журнал спрацювань за 07.01.2026
SELECT * FROM kb.infer('air', date '2026-01-01', date '2026-01-07');

SELECT fr.obj, fr.iteration AS it, fr.rule_id, r.conclusion, fr.cf
FROM kb.firing fr JOIN kb.rule r USING (rule_id)
WHERE fr.domain = 'air' AND fr.day = date '2026-01-07'
ORDER BY fr.obj, fr.iteration, fr.rule_id;
